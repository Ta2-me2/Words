import Foundation

/// What came back from one request: the code, and the body as it arrives.
nonisolated struct APIResponse: Sendable {
    let status: Int
    let body: AsyncThrowingStream<Data, any Error>
}

/// The one place a request leaves the app. The checks put a recorded one here.
nonisolated protocol APITransport: Sendable {
    func send(_ request: URLRequest) async throws -> APIResponse
}

nonisolated struct URLSessionTransport: APITransport {
    private let session: URLSession

    init() {
        // Nothing is cached or written to disk: a request carries a key.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60
        session = URLSession(configuration: configuration)
    }

    func send(_ request: URLRequest) async throws -> APIResponse {
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        nonisolated(unsafe) let source = bytes
        let body = AsyncThrowingStream<Data, any Error> { continuation in
            let task = Task {
                do {
                    // A piece at each line end, so a stream reaches the reader
                    // as the service sends it and not in large blocks.
                    var piece = Data()
                    for try await byte in source {
                        piece.append(byte)
                        if byte == 0x0A || piece.count >= 1024 {
                            continuation.yield(piece)
                            piece = Data()
                        }
                    }
                    if !piece.isEmpty { continuation.yield(piece) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return APIResponse(status: status, body: body)
    }
}
