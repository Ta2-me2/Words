import Foundation

/// One request to a service, read to its end.
enum APIExchange {

    /// Sends `request` and reads the stream until the service says it is done.
    /// `onText` hears the round's text each time it grows.
    ///
    /// Throws `AIFailure` or `CancellationError`, nothing else.
    static func run(
        _ request: URLRequest,
        provider: APIProvider,
        model: String,
        transport: any APITransport,
        onText: (String) -> Void
    ) async throws -> APIStreamState {
        var state = APIStreamState()
        do {
            let response = try await transport.send(request)

            guard (200...299).contains(response.status) else {
                var body = Data()
                for try await chunk in response.body {
                    body.append(chunk)
                    if body.count >= 65_536 { break }
                }
                throw APIFormat.failure(status: response.status, body: body, model: model)
            }

            var parser = SSEParser()
            func take(_ events: [SSEEvent]) throws {
                for event in events {
                    try APIFormat.take(event, provider: provider, model: model, into: &state)
                }
            }
            var told = ""
            reading: for try await chunk in response.body {
                try take(parser.feed(chunk))
                if state.text != told {
                    told = state.text
                    onText(told)
                }
                if state.isFinished { break reading }
            }
            try take(parser.finish())
            if state.text != told { onText(state.text) }
        } catch {
            throw translate(error)
        }
        // The service never said it was done: the connection broke or was cut.
        if Task.isCancelled { throw CancellationError() }
        guard state.isFinished else { throw AIFailure.interrupted }
        return state
    }

    private static func translate(_ error: any Error) -> any Error {
        if error is CancellationError || Task.isCancelled { return CancellationError() }
        if let failure = error as? AIFailure { return failure }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? CancellationError() : AIFailure(urlError: urlError)
        }
        return AIFailure.other(error.localizedDescription)
    }
}
