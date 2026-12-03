import Foundation

/// What an engine can do beyond plain text.
nonisolated struct AICapabilities: OptionSet, Hashable, Sendable {
    let rawValue: Int
    static let seesPictures = AICapabilities(rawValue: 1 << 0)
    static let toolCalling = AICapabilities(rawValue: 1 << 1)
    /// Thinks before it answers when asked to, and shows what it thought
    /// (F47). Only models reached over the network: a local Qwen thought for
    /// a minute and a half without answering, and Apple Intelligence cannot
    /// (DECISIONS п. 200).
    static let thinks = AICapabilities(rawValue: 1 << 2)
}

/// Which engine the learner chose. Stored as the string it always was:
/// "apple", "api", or a local model's id — so a choice made before this type
/// existed is still the choice.
nonisolated enum AIEngineChoice: Hashable, Sendable {
    case apple
    /// A provider reached over the network; its address, model and key are
    /// kept apart (`APIConnection`).
    case api
    case local(String)

    init(stored: String) {
        switch stored {
        case "apple": self = .apple
        case "api": self = .api
        default: self = .local(stored)
        }
    }

    var stored: String {
        switch self {
        case .apple: "apple"
        case .api: "api"
        case .local(let id): id
        }
    }
}

/// Whether an engine can answer at all, and if not, why.
nonisolated enum AIReadiness: Equatable, Sendable {
    case ready
    /// Apple Intelligence is off in System Settings.
    case turnedOff
    /// The model is still being downloaded or prepared.
    case preparing
    /// This Mac cannot run it.
    case unsupported
    /// A model chosen in Settings that is not on disk; its name.
    case notInstalled(String)
    /// A model from an earlier version that the app no longer runs; its name.
    case retired(String)
    /// The API lacks an address, a model or a key; the provider's name, or
    /// "API" when nothing is set up at all.
    case needsSetup(String)
}

/// Why an answer failed, by kind (scenario С16) — never as a bare string, so
/// whoever asked can decide what to do and say it in its own words.
nonisolated enum AIFailure: Error, Equatable, Sendable {
    case noNetwork
    case badKey
    case rateLimited
    /// The free tier's requests for today are used up: waiting a minute will not help.
    case dailyLimit
    /// The model is gone; its name.
    case modelMissing(String)
    case contextFull
    case unsupportedLanguage
    /// A guardrail or a refusal.
    case refused
    case timeout
    /// The service failed on its side: a 5xx, "overloaded".
    case serverError
    /// The answer stopped before the service said it was finished.
    case interrupted
    /// Anything else, as the system describes it.
    case other(String)

    /// One of every kind, for checks that must cover all of them.
    static let examples: [AIFailure] = [
        .noNetwork, .badKey, .rateLimited, .dailyLimit, .modelMissing("Gemma 3 4B"),
        .contextFull, .unsupportedLanguage, .refused, .timeout, .serverError, .interrupted,
        .other("Something broke."), // not UI: a sample failure for the checks
    ]

    /// For engines that talk over the network: Private Cloud Compute and the
    /// API adapters.
    init(urlError: URLError) {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed:
            self = .noNetwork
        case .timedOut:
            self = .timeout
        case .userAuthenticationRequired:
            self = .badKey
        default:
            self = .other(urlError.localizedDescription)
        }
    }
}

/// One earlier message of a conversation, as an engine is given it when a
/// session starts (DECISIONS п. 135).
nonisolated struct AIHistoryEntry: Equatable, Sendable {
    nonisolated enum Role: Equatable, Sendable { case user, assistant }
    var role: Role
    var text: String

    /// Learner → user, Wordy → assistant; errors shown in the chat are skipped.
    static func from(_ messages: [ChatMessage]) -> [AIHistoryEntry] {
        ChatContext.modelBound(messages).map {
            AIHistoryEntry(role: $0.role == .learner ? .user : .assistant, text: $0.text)
        }
    }
}

/// One request: the text, and a picture when there is one to send.
nonisolated struct AIPrompt: Equatable, Sendable {
    var text: String
    /// Image file bytes (PNG, JPEG…). Engines that cannot see never get one.
    var image: Data?

    init(text: String, image: Data? = nil) {
        self.text = text
        self.image = image
    }
}

nonisolated struct AIOptions: Equatable, Sendable {
    var temperature: Double
    /// For the answer. Thinking gets its own room on top (`thinkingRoom`).
    var maximumTokens: Int
    /// Think before answering (the chat's Think button, F47). An engine
    /// without `.thinks` ignores it.
    var thinks = false

    /// Tokens a thinking model may spend on its thoughts besides the answer:
    /// the services count both against one limit.
    static let thinkingRoom = 16_000
}

/// An answer as it arrives: what the model thought, and what it says. Both
/// are whole so far, not the newest pieces.
nonisolated struct AIReply: Equatable, Sendable {
    var text = ""
    /// What the service shows of the model's thinking: a summary or the
    /// thoughts themselves. Empty when it shows none.
    var thought = ""
}

/// A tool the model may call. Every parameter is a string.
nonisolated struct AITool: Sendable {
    nonisolated struct Parameter: Equatable, Sendable {
        let name: String
        let description: String
        /// Whether the model has to give it. Told that every parameter was
        /// required, models filled in settings nobody asked for and named a
        /// deck "all" (DECISIONS п. 181); a parameter that is not required is
        /// left out of a call that does not need it.
        let isRequired: Bool
        /// The only texts it may take, when there is a short list of them:
        /// the engine's schema then holds the model to the list.
        let choices: [String]?

        init(name: String, description: String, isRequired: Bool = true, choices: [String]? = nil) {
            self.name = name
            self.description = description
            self.isRequired = isRequired
            self.choices = choices
        }
    }

    let name: String
    let description: String
    let parameters: [Parameter]
    let call: @Sendable ([String: String]) async throws -> String
}

/// One conversation with an engine. It keeps its own history.
@MainActor
protocol AISession: AnyObject {
    /// Starts loading the model before the first question.
    func prewarm()

    /// The answer as it arrives. Each element is the WHOLE answer so far, not
    /// the newest piece. The stream throws only `AIFailure` or
    /// `CancellationError`. Cancelling the task that reads it cancels the
    /// engine's work.
    func stream(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<String, any Error>

    /// The same, with what the model thought before it answered (F47). Only
    /// the chat asks for it; engines that cannot show thoughts give `stream`.
    func replies(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<AIReply, any Error>
}

extension AISession {
    func replies(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<AIReply, any Error> {
        let texts = stream(prompt, options: options)
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    for try await text in texts { continuation.yield(AIReply(text: text)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The finished answer: the last element of `stream`.
    func respond(_ prompt: AIPrompt, options: AIOptions) async throws -> String {
        var last = ""
        for try await text in stream(prompt, options: options) { last = text }
        // A stream whose reader was cancelled ends quietly, not with an error;
        // what it holds is half an answer nobody asked to keep.
        try Task.checkCancellation()
        return last
    }
}

/// Whoever answers: Apple Intelligence, a model on this Mac, later an API.
@MainActor
protocol AIEngine: AnyObject {
    var choice: AIEngineChoice { get }
    /// "Apple Intelligence", "Gemma 3 4B".
    var name: String { get }
    /// Where the answer is worked out: "on this Mac", "Private Cloud Compute".
    var place: String { get }
    /// Whether what is asked leaves this Mac.
    var isCloud: Bool { get }
    var capabilities: AICapabilities { get }
    /// Whether Wordy's actions (F29) are given to it: an engine that calls
    /// tools but does not call these ones right gets the paragraph for an AI
    /// that cannot act instead (DECISIONS п. 182).
    var canAct: Bool { get }
    /// Worked out each time it is read: Apple Intelligence can be turned on,
    /// a model can be installed, while the app runs.
    var readiness: AIReadiness { get }

    /// `history` is what was said before, in order; empty for a new conversation.
    func makeSession(instructions: String, tools: [AITool], history: [AIHistoryEntry]) -> any AISession
    /// Lets go of the model's memory until it is asked again.
    func unload() async
}

extension AIEngine {
    var canAct: Bool { capabilities.contains(.toolCalling) }

    func makeSession(instructions: String, tools: [AITool]) -> any AISession {
        makeSession(instructions: instructions, tools: tools, history: [])
    }
}
