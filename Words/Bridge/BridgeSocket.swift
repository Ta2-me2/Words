import Darwin
import Foundation

// The channel between the broker (`words-bridge`, started by the browser) and
// Words: a Unix-domain socket in the data folder, the same frames as Native
// Messaging (four bytes of length, then JSON). Foundation and Darwin only, so
// the broker and the checks can both build it.

nonisolated enum BridgeSocket {

    static let filename = "bridge.sock"

    /// `sun_path` is 104 bytes with the terminating zero.
    static let maxPath = 103

    static func path(in folder: URL) -> String {
        folder.appending(path: filename).path
    }

    /// A connected client socket, or `nil` when nobody listens there.
    static func connect(to path: String) -> Int32? {
        guard path.utf8.count <= maxPath else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = Self.address(path)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    static func address(_ path: String) -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in path.utf8.enumerated() where index < buffer.count - 1 {
                buffer[index] = byte
            }
        }
        return address
    }

    /// Writes all of `data`; `false` when the other end is gone.
    @discardableResult
    static func write(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let wrote = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if wrote <= 0 { return false }
                offset += wrote
            }
            return true
        }
    }
}

nonisolated enum BridgeSocketError: Error, Equatable {
    case pathTooLong(String)
    case failed(String)
    /// Another Words already answers on this socket: its file is not ours to remove.
    case alreadyListening
}

/// Where a request's answers go. Each call is one frame; the server frames and
/// writes it, in order, whatever thread asks.
nonisolated struct BridgeReply: Sendable {
    let send: @Sendable (Data) -> Void
}

/// Listens on the socket; one `onRequest` call per whole request.
nonisolated final class BridgeSocketServer: @unchecked Sendable {

    let path: String
    private let queue = DispatchQueue(label: "words.bridge.socket")
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var clients: [Int32: DispatchSourceRead] = [:]
    private let onRequest: @Sendable (Data, BridgeReply) -> Void

    init(path: String, onRequest: @escaping @Sendable (Data, BridgeReply) -> Void) {
        self.path = path
        self.onRequest = onRequest
    }

    func start() throws {
        guard path.utf8.count <= BridgeSocket.maxPath else { throw BridgeSocketError.pathTooLong(path) }
        // A live socket belongs to another Words: leave it alone.
        if let live = BridgeSocket.connect(to: path) {
            close(live)
            throw BridgeSocketError.alreadyListening
        }
        // A file left by a run that did not get to clean up.
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw BridgeSocketError.failed("socket: \(errno)") }
        var address = BridgeSocket.address(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            close(fd)
            throw BridgeSocketError.failed("bind: \(code)")
        }
        chmod(path, 0o600)
        guard listen(fd, 8) == 0 else {
            let code = errno
            close(fd)
            unlink(path)
            throw BridgeSocketError.failed("listen: \(code)")
        }
        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.accept() }
        acceptSource = source
        source.resume()
    }

    func stop() {
        queue.sync {
            acceptSource?.cancel()
            acceptSource = nil
            for (_, source) in clients { source.cancel() }
            clients = [:]
            if listenFD >= 0 {
                close(listenFD)
                listenFD = -1
                unlink(path)
            }
        }
    }

    /// Touched only on the server's queue.
    private final class ConnectionState: @unchecked Sendable {
        var reader = BridgeFrameReader()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
    }

    private func accept() {
        let fd = Darwin.accept(listenFD, nil, nil)
        guard fd >= 0 else { return }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let state = ConnectionState()
        let reply = BridgeReply { [queue] body in
            queue.async { BridgeSocket.write(BridgeFrame.encode(body), to: fd) }
        }
        source.setEventHandler { [weak self] in
            let count = read(fd, &state.chunk, state.chunk.count)
            guard count > 0, let messages = state.reader.feed(Data(state.chunk[0 ..< count])) else {
                source.cancel()
                return
            }
            for message in messages { self?.onRequest(message, reply) }
        }
        source.setCancelHandler { [weak self] in
            close(fd)
            self?.clients[fd] = nil
        }
        clients[fd] = source
        source.resume()
    }
}

// MARK: - Streaming an answer

/// Turns "the whole answer so far" (what an `AISession` yields) into the new
/// piece each time.
nonisolated struct BridgeChunker {

    enum Piece: Equatable {
        case nothing
        case chunk(String)
        /// The answer no longer starts with what was sent: start over.
        case reset(String)
    }

    private(set) var sent = ""

    mutating func next(_ whole: String) -> Piece {
        if whole == sent { return .nothing }
        if whole.hasPrefix(sent) {
            let piece = String(whole.dropFirst(sent.count))
            sent = whole
            return .chunk(piece)
        }
        sent = whole
        return .reset(whole)
    }
}

// MARK: - Waking Words

/// Connects to Words, starting it first when nobody is listening. The clock,
/// the pause and the launch are passed in, so the checks need no real Words and
/// no real twenty seconds.
nonisolated struct BridgeWake {

    enum Failure: Error, Equatable {
        case launch(String)
        case timeout
        /// The socket's path does not fit `sun_path`; Words is not started for it.
        case pathTooLong
    }

    struct Outcome: Equatable {
        var fd: Int32
        var launched: Bool
        /// From the first attempt to the connection, in milliseconds.
        var connectMs: Int
    }

    var connect: (String) -> Int32?
    var launch: () throws -> Void
    var pause: (TimeInterval) -> Void
    var now: () -> Date
    var budget: TimeInterval = 20
    var interval: TimeInterval = 0.05

    func connectOrLaunch(path: String) -> Result<Outcome, Failure> {
        guard path.utf8.count <= BridgeSocket.maxPath else { return .failure(.pathTooLong) }
        let start = now()
        func elapsed() -> Int { Int((now().timeIntervalSince(start) * 1000).rounded()) }
        if let fd = connect(path) {
            return .success(Outcome(fd: fd, launched: false, connectMs: elapsed()))
        }
        do { try launch() } catch { return .failure(.launch("\(error)")) }
        while now().timeIntervalSince(start) < budget {
            pause(interval)
            if let fd = connect(path) {
                return .success(Outcome(fd: fd, launched: true, connectMs: elapsed()))
            }
        }
        return .failure(.timeout)
    }
}
