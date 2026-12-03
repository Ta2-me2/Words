import Foundation

/// An AI reached over the network: OpenAI and the services that speak its
/// language, Anthropic, Gemini — or Ollama and LM Studio on this very Mac.
final class APIEngine: AIEngine {

    let choice = AIEngineChoice.api
    let connection: APIConnection?
    private let key: String?
    private let transport: any APITransport
    private let pace: APIPace

    init(connection: APIConnection?, keys: any APIKeyStore, transport: any APITransport, pace: APIPace = .shared) {
        self.connection = connection
        // Read once: the learner changing a key in Settings makes a new engine.
        self.key = connection.flatMap { keys.key(for: $0.keyAccount) }
        self.transport = transport
        self.pace = pace
    }

    /// The model's name as the learner typed it.
    var name: String {
        let model = connection?.model.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return model.isEmpty ? "API" : model
    }

    var place: String {
        guard let connection else { return "API" }
        if connection.isOnThisMac { return String(localized: "on this Mac") }
        return connection.provider == .openAICompatible ? connection.host : connection.provider.title
    }

    /// An engine that is not known to be on this Mac is in the cloud: words
    /// must not leave unannounced.
    var isCloud: Bool { !(connection?.isOnThisMac ?? false) }

    var capabilities: AICapabilities {
        connection.map(APIModels.capabilities(of:)) ?? []
    }

    var readiness: AIReadiness {
        guard let connection else { return .needsSetup("API") }
        guard connection.isComplete else { return .needsSetup(connection.provider.title) }
        if connection.needsKey, (key ?? "").isEmpty { return .needsSetup(connection.provider.title) }
        return .ready
    }

    func makeSession(instructions: String, tools: [AITool], history: [AIHistoryEntry]) -> any AISession {
        APISession(
            connection: connection, key: key, capabilities: capabilities,
            instructions: instructions, tools: tools, transport: transport, pace: pace, history: history
        )
    }

    func unload() async {}
}

/// One conversation over the network. It keeps its history itself, because a
/// service remembers nothing between requests.
final class APISession: AISession {

    /// A model that keeps asking for tools is stopped after this many requests
    /// for one question.
    static let maximumRounds = 5

    private let connection: APIConnection?
    private let key: String?
    private let capabilities: AICapabilities
    private let instructions: String
    private let tools: [AITool]
    private let transport: any APITransport
    private let pace: APIPace
    private(set) var history: [APIMessage] = []
    /// Cleared when the service says it refuses a temperature.
    private var sendsTemperature = true

    init(
        connection: APIConnection?, key: String?, capabilities: AICapabilities,
        instructions: String, tools: [AITool], transport: any APITransport, pace: APIPace = .shared,
        history: [AIHistoryEntry] = []
    ) {
        self.history = history.map {
            $0.role == .user ? .user(text: $0.text, image: nil) : .assistant(text: $0.text, calls: [])
        }
        self.connection = connection
        self.key = key
        self.capabilities = capabilities
        self.instructions = instructions
        self.tools = tools
        self.transport = transport
        self.pace = pace
    }

    /// Nothing to load.
    func prewarm() {}

    func stream(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<String, any Error> {
        let replies = replies(prompt, options: options)
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    var told = ""
                    for try await reply in replies where reply.text != told {
                        told = reply.text
                        continuation.yield(told)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func replies(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<AIReply, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                // A question that fails is not left in the conversation, so
                // asking again starts clean.
                let saved = history
                do {
                    try await answer(prompt, options: options) { continuation.yield($0) }
                    try Task.checkCancellation()
                    continuation.finish()
                } catch {
                    history = saved
                    if error is CancellationError || Task.isCancelled {
                        continuation.finish(throwing: CancellationError())
                    } else {
                        continuation.finish(throwing: (error as? AIFailure) ?? .other(error.localizedDescription))
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func answer(_ prompt: AIPrompt, options: AIOptions, yield: (AIReply) -> Void) async throws {
        // An engine that cannot see is never sent a picture.
        let image = capabilities.contains(.seesPictures) ? prompt.image.flatMap(APIImage.init(data:)) : nil
        history.append(.user(text: prompt.text, image: image))

        var answered = AIReply()
        // Only a model that can think is asked to.
        var options = options
        options.thinks = options.thinks && capabilities.contains(.thinks)
        for round in 1...Self.maximumRounds {
            guard let connection else {
                throw AIFailure.other(AIText.problem(.needsSetup("API")) ?? "")
            }
            var parts = APIRequestParts(
                connection: connection, key: key, instructions: instructions, history: history,
                tools: tools.map(APIToolSpec.init), options: options, sendsTemperature: sendsTemperature)

            let kept = answered
            let state = try await APIExchange.run(&parts, transport: transport, pace: pace) {
                yield(Self.join(kept, $0))
            }
            sendsTemperature = parts.sendsTemperature
            answered = Self.join(answered, AIReply(text: state.text, thought: state.thought))

            // On the last round a call would leave the history ending in a
            // question nobody answered, which the service refuses next time.
            let calls = (tools.isEmpty || round == Self.maximumRounds) ? [] : state.calls
            history.append(.assistant(text: state.text, calls: calls, blocks: state.orderedBlocks(keeping: calls)))
            if calls.isEmpty { break }

            var results: [APIToolResult] = []
            for call in calls {
                let content: String
                if let tool = tools.first(where: { $0.name == call.name }) {
                    do {
                        content = try await tool.call(call.arguments)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        content = "The tool failed: \(error.localizedDescription)" // not UI: a tool result for the model
                    }
                } else {
                    content = "There is no tool named \(call.name)." // not UI: a tool result for the model
                }
                results.append(APIToolResult(callID: call.id, name: call.name, content: content))
            }
            history.append(.toolResults(results))
        }
    }

    /// What was said in earlier rounds, then this one's.
    static func join(_ earlier: String, _ latest: String) -> String {
        if earlier.isEmpty { return latest }
        if latest.isEmpty { return earlier }
        return earlier + "\n\n" + latest
    }

    static func join(_ earlier: AIReply, _ latest: AIReply) -> AIReply {
        AIReply(text: join(earlier.text, latest.text), thought: join(earlier.thought, latest.thought))
    }
}
