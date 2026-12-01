import Foundation

/// A transport that answers from recorded replies, one per request (the last
/// repeats), and keeps the requests it was given.
nonisolated final class RecordedTransport: APITransport, @unchecked Sendable {

    struct Reply {
        var status = 200
        var body: Data
        /// The body is handed over in pieces of this many bytes.
        var chunk = 64
        /// After this many pieces the connection breaks.
        var failAfter: Int?
        /// The request itself fails.
        var sendError: URLError?
        /// After the body, waits until it is cancelled.
        var hangs = false

        init(_ body: Data, status: Int = 200, chunk: Int = 64, failAfter: Int? = nil,
             sendError: URLError? = nil, hangs: Bool = false) {
            self.body = body
            self.status = status
            self.chunk = chunk
            self.failAfter = failAfter
            self.sendError = sendError
            self.hangs = hangs
        }
    }

    private let lock = NSLock()
    private let replies: [Reply]
    private var recorded: [URLRequest] = []
    private var cancelled = false

    init(_ replies: [Reply]) {
        self.replies = replies
    }

    var requests: [URLRequest] { lock.withLock { recorded } }
    var wasCancelled: Bool { lock.withLock { cancelled } }

    private func next(_ request: URLRequest) -> Reply {
        lock.withLock {
            recorded.append(request)
            return replies[min(recorded.count - 1, replies.count - 1)]
        }
    }

    private func markCancelled() {
        lock.withLock { cancelled = true }
    }

    func send(_ request: URLRequest) async throws -> APIResponse {
        let reply = next(request)
        if let error = reply.sendError { throw error }
        let body = AsyncThrowingStream<Data, any Error> { continuation in
            let task = Task {
                let bytes = [UInt8](reply.body)
                var index = 0
                var pieces = 0
                while index < bytes.count {
                    if let limit = reply.failAfter, pieces >= limit {
                        continuation.finish(throwing: URLError(.networkConnectionLost))
                        return
                    }
                    let end = min(index + reply.chunk, bytes.count)
                    continuation.yield(Data(bytes[index..<end]))
                    index = end
                    pieces += 1
                    await Task.yield()
                }
                if reply.hangs {
                    do { try await Task.sleep(for: .seconds(3600)) } catch { self.markCancelled() }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return APIResponse(status: reply.status, body: body)
    }
}

nonisolated final class MemoryKeyStore: APIKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: String] = [:]
    private var dates: [String: Date] = [:]
    /// Every key read, by account.
    private(set) var reads: [String] = []

    init(_ keys: [String: String] = [:], at date: Date = Date(timeIntervalSince1970: 1)) {
        stored = keys
        dates = keys.mapValues { _ in date }
    }

    func key(for account: String) -> String? { lock.withLock { reads.append(account); return stored[account] } }
    func setKey(_ key: String, for account: String) throws { lock.withLock { stored[account] = key; dates[account] = Date() } }
    func removeKey(for account: String) throws { lock.withLock { stored[account] = nil; dates[account] = nil } }
    func accounts() -> [String: Date] { lock.withLock { dates } }
}

/// The JSON body of a request.
func body(_ request: URLRequest) -> [String: Any] {
    guard let data = request.httpBody,
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

/// How often a check's tool was called, and with what.
nonisolated final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [[String: String]] = []
    var calls: [[String: String]] { lock.withLock { all } }
    func add(_ arguments: [String: String]) { lock.withLock { all.append(arguments) } }
}

func searchTool(_ log: CallLog) -> AITool {
    AITool(
        name: "search_library",
        description: "Looks up words.",
        parameters: [.init(name: "keyword", description: "A keyword")],
        call: { arguments in
            log.add(arguments)
            return "Wasser, Meer"
        }
    )
}
