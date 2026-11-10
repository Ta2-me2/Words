import Foundation

/// "Check the connection": finds out what an unfamiliar model can do, by
/// trying it. A model is text only until this has shown otherwise.
enum APIProbe {

    /// A 1×1 picture to ask about.
    static let pixel = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=") ?? Data()

    /// Fails only when plain text fails; a tool or a picture the model cannot
    /// take is a missing ability, not a failure.
    static func run(
        connection: APIConnection, key: String?, transport: any APITransport
    ) async -> Result<AICapabilities, AIFailure> {

        func ask(_ message: APIMessage, tools: [APIToolSpec] = [], tokens: Int) async throws -> APIStreamState {
            let parts = APIRequestParts(
                connection: connection, key: key, instructions: "", history: [message], tools: tools,
                options: AIOptions(temperature: 0, maximumTokens: tokens))
            guard let request = APIFormat.request(parts) else {
                throw AIFailure.other(AIText.problem(.needsSetup(connection.provider.title)) ?? "")
            }
            return try await APIExchange.run(
                request, provider: connection.provider, model: connection.model,
                transport: transport) { _ in }
        }

        do {
            _ = try await ask(.user(text: "Reply with the single word OK.", image: nil), tokens: 16)
        } catch let failure as AIFailure {
            return .failure(failure)
        } catch {
            return .failure(.other(error.localizedDescription))
        }

        var found: AICapabilities = []

        let echo = APIToolSpec(name: "echo", description: "Repeats a word.",
                               parameters: [.init(name: "word", description: "The word to repeat")])
        if let state = try? await ask(
            .user(text: "Call the tool echo with the word ok. Do not answer in text.", image: nil),
            tools: [echo], tokens: 64),
           !state.calls.isEmpty {
            found.insert(.toolCalling)
        }

        if (try? await ask(
            .user(text: "What colour is this picture? One word.", image: APIImage(data: pixel)), tokens: 16)) != nil {
            found.insert(.seesPictures)
        }
        return .success(found)
    }
}
