import Foundation

/// One request to a service, read to its end.
enum APIExchange {

    /// Sends `request` and reads the stream until the service says it is done.
    /// `onChange` hears the round's text and thoughts each time they grow.
    ///
    /// Throws `APIRefusal`, `AIFailure` or `CancellationError`, nothing else.
    private static func run(
        _ request: URLRequest,
        provider: APIProvider,
        model: String,
        transport: any APITransport,
        onChange: (AIReply) -> Void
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
                throw APIRefusal(failure: APIFormat.failure(status: response.status, body: body, model: model),
                                 retryAfter: APIFormat.retryAfter(body: body))
            }

            var parser = SSEParser()
            func take(_ events: [SSEEvent]) throws {
                for event in events {
                    try APIFormat.take(event, provider: provider, model: model, into: &state)
                }
            }
            var told = AIReply()
            func tell() {
                let now = AIReply(text: state.text, thought: state.thought)
                if now != told {
                    told = now
                    onChange(now)
                }
            }
            reading: for try await chunk in response.body {
                try take(parser.feed(chunk))
                tell()
                if state.isFinished { break reading }
            }
            try take(parser.finish())
            tell()
        } catch {
            throw translate(error)
        }
        // The service never said it was done: the connection broke or was cut.
        if Task.isCancelled { throw CancellationError() }
        guard state.isFinished else { throw AIFailure.interrupted }
        return state
    }

    /// Builds the request from `parts` and runs it. A service that refuses the
    /// temperature (newer models do) gets the same request without it, once;
    /// `parts` remembers, so the next request does not ask twice. On a free
    /// tier the request waits for its turn, and once more when the service
    /// asks for a short wait.
    ///
    /// Throws `AIFailure` or `CancellationError`, nothing else.
    static func run(
        _ parts: inout APIRequestParts,
        transport: any APITransport,
        pace: APIPace = .shared,
        onChange: (AIReply) -> Void
    ) async throws -> APIStreamState {
        let connection = parts.connection
        func attempt(_ parts: APIRequestParts) async throws -> APIStreamState {
            guard let request = APIFormat.request(parts) else {
                throw AIFailure.other(AIText.problem(.needsSetup(connection.provider.title)) ?? "")
            }
            func send() async throws -> APIStreamState {
                do {
                    try await pace.waitForTurn(connection)
                    return try await run(request, provider: connection.provider, model: connection.model,
                                         transport: transport, onChange: onChange)
                } catch {
                    throw error is APIRefusal ? error : translate(error)
                }
            }
            do {
                do {
                    return try await send()
                } catch let refusal as APIRefusal {
                    // Nothing has been read yet: the refusal came instead of an answer.
                    guard try await pace.waitToRetry(refusal, connection) else { throw refusal }
                    return try await send()
                }
            } catch let refusal as APIRefusal {
                throw refusal.failure
            }
        }
        do {
            return try await attempt(parts)
        } catch AIFailure.other(let text) where parts.sendsTemperature && text.lowercased().contains("temperature") {
            parts.sendsTemperature = false
            return try await attempt(parts)
        }
    }

    private static func translate(_ error: any Error) -> any Error {
        if error is CancellationError || Task.isCancelled { return CancellationError() }
        if error is AIFailure || error is APIRefusal { return error }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? CancellationError() : AIFailure(urlError: urlError)
        }
        return AIFailure.other(error.localizedDescription)
    }
}
