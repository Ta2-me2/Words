import Foundation

/// What a fake session does with one request.
struct FakeScript {
    /// Whole-answer-so-far snapshots, in order.
    var chunks: [String] = ["Fine."]
    /// Thrown after the chunks.
    var failure: AIFailure?
    /// Waits, after the chunks, until it is cancelled.
    var hangsAfterChunks = false
    /// Called before chunk `i` is sent, so a check can look at the caller
    /// between two pieces.
    var beforeChunk: (@MainActor (Int) async -> Void)?
    /// Tools the model calls before it answers, as a model with tools would.
    var toolCalls: [WordyToolCall] = []
}

/// An engine that answers from a script, for checking everything that sits on
/// top of the AI layer without a model.
@MainActor
final class FakeAIEngine: AIEngine {
    let choice: AIEngineChoice
    let name: String
    var place = "on this Mac"
    var isCloud = false
    var capabilities: AICapabilities
    var readiness: AIReadiness = .ready
    /// Wordy's actions apart from calling tools, as Apple Intelligence has it.
    var actsOverride: Bool?
    var canAct: Bool { actsOverride ?? capabilities.contains(.toolCalling) }
    /// One script per request, in order; the last one repeats.
    var scripts: [FakeScript] = [FakeScript()]

    private(set) var sessions: [FakeAISession] = []
    private(set) var unloads = 0
    private var requests = 0

    var prompts: [AIPrompt] { sessions.flatMap(\.prompts) }

    init(_ id: String = "fake", name: String = "Fake", capabilities: AICapabilities = [], choice: AIEngineChoice? = nil) {
        self.choice = choice ?? .local(id)
        self.name = name
        self.capabilities = capabilities
    }

    func makeSession(instructions: String, tools: [AITool], history: [AIHistoryEntry]) -> any AISession {
        let session = FakeAISession(engine: self, instructions: instructions, tools: tools, history: history)
        sessions.append(session)
        return session
    }

    func unload() async {
        unloads += 1
    }

    func nextScript() -> FakeScript {
        defer { requests += 1 }
        return scripts[min(requests, scripts.count - 1)]
    }
}

@MainActor
final class FakeAISession: AISession {
    unowned let engine: FakeAIEngine
    let instructions: String
    let tools: [AITool]
    let history: [AIHistoryEntry]
    private(set) var prompts: [AIPrompt] = []
    private(set) var options: [AIOptions] = []
    private(set) var prewarmed = false
    private(set) var wasCancelled = false
    private(set) var sent = 0
    /// What each tool call returned, in order.
    private(set) var toolOutputs: [String] = []

    init(engine: FakeAIEngine, instructions: String, tools: [AITool], history: [AIHistoryEntry] = []) {
        self.history = history
        self.engine = engine
        self.instructions = instructions
        self.tools = tools
    }

    func prewarm() {
        prewarmed = true
    }

    func stream(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<String, any Error> {
        prompts.append(prompt)
        self.options.append(options)
        let script = engine.nextScript()
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    for call in script.toolCalls {
                        if let tool = self.tools.first(where: { $0.name == call.name }) {
                            self.toolOutputs.append(try await tool.call(call.arguments))
                        } else {
                            self.toolOutputs.append("no such tool: \(call.name)")
                        }
                    }
                    for (index, chunk) in script.chunks.enumerated() {
                        await script.beforeChunk?(index)
                        try Task.checkCancellation()
                        continuation.yield(chunk)
                        self.sent += 1
                    }
                    if script.hangsAfterChunks { try await Task.sleep(for: .seconds(3600)) }
                    if let failure = script.failure { throw failure }
                    continuation.finish()
                } catch {
                    if error is CancellationError { self.wasCancelled = true }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Yields until `condition` holds, or gives up after 10 000 turns.
@MainActor
func waitUntil(_ condition: () -> Bool) async {
    var turns = 0
    while !condition(), turns < 10_000 {
        await Task.yield()
        turns += 1
    }
}
