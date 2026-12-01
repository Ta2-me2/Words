import Darwin
import Foundation

/// What `words-bridge` does with the requests of the browser.
///
/// The commands of version 1 are answered on the spot by `BridgeHandler`. The
/// `ai.*` and `keys.*` ones go to Words over its socket, and Words is started
/// without a window for `ai.ask` and `keys.*` when nobody listens. Reading from the browser and
/// reading from Words are separate: a stream coming back never stops the next
/// request from the browser (an `ai.cancel`, say) from being read and passed on.
///
/// Foundation and Darwin only, so the broker is built from it and the checks
/// run it without a browser or a Words.
nonisolated final class BridgeRelay: @unchecked Sendable {

    /// One connection to Words and the requests still waiting for a final frame.
    private final class Link: @unchecked Sendable {
        let fd: Int32
        /// By id, the operation: a lost answer is named by what was asked.
        var pending: [String: String] = [:]
        /// Answers cut short because a frame was too big: the rest of them is not passed on.
        var dropped: Set<String> = []
        init(fd: Int32) { self.fd = fd }
    }

    private enum Reached {
        case link(Link)
        /// Nobody listens and Words may not be started for this request.
        case absent
        case failed(String)
    }

    private let wake: BridgeWake
    private let socketPath: String
    private let handle: @Sendable (Data) -> Data
    private let output: @Sendable (Data) -> Void
    private let outputLock = NSLock()
    private let queue = DispatchQueue(label: "words.bridge.relay")
    private let lock = NSLock()
    private var current: Link?

    /// - Parameters:
    ///   - handle: answers a request of version 1, bytes to bytes.
    ///   - output: gets the body of each frame for the browser, one at a time.
    init(
        socketPath: String, wake: BridgeWake,
        handle: @escaping @Sendable (Data) -> Data,
        output: @escaping @Sendable (Data) -> Void
    ) {
        self.socketPath = socketPath
        self.wake = wake
        self.handle = handle
        self.output = output
    }

    /// One request from the browser. Returns at once: waiting for Words
    /// happens on the relay's own queue.
    func receive(_ body: Data) {
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        guard let op = object?["op"] as? String, Self.goesToWords(op), let id = object?["id"] as? String else {
            emit(handle(body))
            return
        }
        queue.async { self.forward(body, id: id, op: op) }
    }

    /// The browser closed its end.
    func close() {
        lock.lock()
        let link = current
        current = nil
        lock.unlock()
        if let link { shutdown(link.fd, SHUT_RDWR) }
    }

    private static func goesToWords(_ op: String) -> Bool { op.hasPrefix("ai.") || isKeys(op) }
    private static func isKeys(_ op: String) -> Bool { op.hasPrefix("keys.") }

    // MARK: - To Words

    private func forward(_ body: Data, id: String, op: String) {
        for _ in 0 ..< 2 {
            switch reach(wakes: op == "ai.ask" || Self.isKeys(op)) {
            case .failed(let message):
                return emit(Self.failure(id: id, code: "no-words", message))
            case .absent:
                return emit(Self.absentAnswer(id: id, op: op))
            case .link(let link):
                lock.lock()
                link.pending[id] = op
                lock.unlock()
                if BridgeSocket.write(BridgeFrame.encode(body), to: link.fd) { return }
                // Words went away since the last request: forget this link
                // (its reader closes it) and try once more from the top.
                lock.lock()
                link.pending[id] = nil
                if current === link { current = nil }
                lock.unlock()
                shutdown(link.fd, SHUT_RDWR)
            }
        }
        emit(Self.failure(id: id, code: "io", "Words closed the connection"))
    }

    private func reach(wakes: Bool) -> Reached {
        lock.lock()
        let existing = current
        lock.unlock()
        if let existing { return .link(existing) }

        let fd: Int32
        if wakes {
            switch wake.connectOrLaunch(path: socketPath) {
            case .success(let outcome): fd = outcome.fd
            case .failure(.timeout): return .failed("Words did not start within 20 seconds")
            case .failure(.pathTooLong): return .failed("The Words data folder path is too long for the bridge socket")
            case .failure(.launch(let why)): return .failed("Words could not be started: \(why)")
            }
        } else {
            guard let connected = BridgeSocket.connect(to: socketPath) else { return .absent }
            fd = connected
        }
        let link = Link(fd: fd)
        lock.lock()
        current = link
        lock.unlock()
        Thread.detachNewThread { self.read(link) }
        return .link(link)
    }

    // MARK: - From Words

    /// Runs on a thread of its own for as long as the connection lives.
    private func read(_ link: Link) {
        var reader = BridgeFrameReader()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = Darwin.read(link.fd, &chunk, chunk.count)
            guard count > 0, let frames = reader.feed(Data(chunk[0 ..< count])) else { break }
            for frame in frames { pass(frame, from: link) }
        }
        lock.lock()
        let lost = link.pending
        link.pending = [:]
        if current === link { current = nil }
        lock.unlock()
        Darwin.close(link.fd)
        for (id, op) in lost.sorted(by: { $0.key < $1.key }) {
            emit(Self.isKeys(op) ? Self.failure(id: id, code: "io", "Words stopped answering") :
                Self.failure(id: id, code: "ai-failed", reason: "interrupted", "Words stopped answering"))
        }
    }

    private func pass(_ frame: Data, from link: Link) {
        guard let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any],
              let id = object["id"] as? String, !id.isEmpty
        else {
            emit(frame)
            return
        }
        let isFinal = object["ok"] != nil
        let oversized = frame.count > BridgeFrame.maxReply
        lock.lock()
        let skip = link.dropped.contains(id)
        if isFinal {
            link.pending[id] = nil
            link.dropped.remove(id)
        } else if oversized, !skip {
            link.pending[id] = nil
            link.dropped.insert(id)
        }
        lock.unlock()
        if skip { return }
        if oversized {
            emit(Self.failure(id: id, code: "ai-failed", reason: "other", "The answer is too long for the browser."))
        } else {
            emit(frame)
        }
    }

    // MARK: - To the browser

    private func emit(_ body: Data) {
        outputLock.lock()
        output(body)
        outputLock.unlock()
    }

    private static func absentAnswer(id: String, op: String) -> Data {
        let value: [String: Any] = op == "ai.status" ? ["running": false] : [:]
        return json(["v": 1, "id": id, "ok": true, "value": value])
    }

    private static func failure(id: String, code: String, reason: String? = nil, _ message: String) -> Data {
        var out: [String: Any] = ["v": 1, "id": id, "ok": false, "code": code, "error": message]
        if let reason { out["reason"] = reason }
        return json(out)
    }

    private static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])) ?? Data()
    }
}
