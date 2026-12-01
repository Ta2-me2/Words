import Foundation

extension AIFailure {
    /// The kind, in the words the bridge contract uses (`ai-failed` + `reason`).
    var bridgeReason: String {
        switch self {
        case .noNetwork: "no-network"
        case .badKey: "bad-key"
        case .rateLimited, .dailyLimit: "rate-limited"
        case .modelMissing: "model-missing"
        case .contextFull: "context-full"
        case .unsupportedLanguage: "unsupported-language"
        case .refused: "refused"
        case .timeout: "timeout"
        case .serverError: "server-error"
        case .interrupted: "interrupted"
        case .other: "other"
        }
    }
}

extension AIReadiness {
    /// Why an engine cannot answer (`ai-unavailable` + `reason`), or `nil` when it can.
    var bridgeReason: String? {
        switch self {
        case .ready: nil
        case .turnedOff: "turned-off"
        case .preparing: "preparing"
        case .unsupported: "unsupported"
        case .notInstalled: "not-installed"
        case .retired: "retired"
        case .needsSetup: "needs-setup"
        }
    }
}

/// Answers the requests that reach Words over the bridge socket: `ai.ask`
/// (streamed), `ai.cancel` and `ai.status`. Asks run one at a time, in the
/// order they came. Nothing here writes the library, the chats or the memory.
/// `keys.put` and `keys.get` are handed on as they are; no other answer ever
/// has an API key in it.
@MainActor
final class BridgeAIResponder {

    /// What an ask may be for; Words adds nothing to `system` for any but `chat`.
    private static let tasks: Set<String> = ["explain", "lookup", "translate", "prepare", "chat"]
    /// A longer piece is sent as several frames, far under the frame limit.
    private nonisolated static let pieceLimit = 100_000

    /// The longest answer a task may ask for: a batch of subtitles in JSON is long, a reply is not.
    nonisolated static func tokenLimit(for task: String) -> Int {
        task == "translate" || task == "prepare" ? 16_384 : 4096
    }

    nonisolated static let schemaLead = "Answer with JSON only, with no Markdown and no code fences, matching this JSON Schema:"

    /// What the model is asked: the text and, when the browser sent a JSON
    /// Schema, a line asking for JSON in that shape. Words does not hold the
    /// model to it: the browser checks the answer (the contract: `schema` is a hint).
    nonisolated static func prompt(text: String, schema: [String: Any]?) -> String {
        guard let schema,
              let data = try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return text }
        return text + "\n\n" + schemaLead + "\n" + String(decoding: data, as: UTF8.self)
    }

    private let engine: () -> any AIEngine
    private let chatInstructions: (BridgeChat.Request, any AIEngine) async -> String
    private let provider: (any AIEngine) -> String?

    /// Whether the engine's model is in memory now.
    var modelLoaded: () -> Bool = { false }
    /// A request starts working (not when it is merely queued).
    var onStart: () -> Void = {}
    /// A request is over, whatever way: whether it was answered, and by whom.
    var onFinish: (_ answered: Bool, _ engine: any AIEngine) -> Void = { _, _ in }

    /// A chat from the browser has been answered: what was asked, the whole
    /// answer and who gave it. Runs inside the queue, so two turns of one chat
    /// are kept in the order they were asked.
    var onChatAnswer: (BridgeChat.Request, _ question: String, _ answer: String, _ engine: any AIEngine) async -> Void = { _, _, _, _ in }

    /// `keys.put` and `keys.get`: the value of the answer. Until somebody takes
    /// them, Words does not know these operations.
    var onKeys: ((_ op: String, _ request: [String: Any]) -> Result<[String: Any], BridgeKeys.Problem>)?

    /// Requests waiting or being answered.
    private(set) var busy = 0

    private var tail: Task<Void, Never>?
    private var running: [String: Task<Void, Never>] = [:]

    init(
        engine: @escaping () -> any AIEngine,
        chatInstructions: @escaping (BridgeChat.Request, any AIEngine) async -> String,
        provider: @escaping (any AIEngine) -> String? = { _ in nil }
    ) {
        self.engine = engine
        self.chatInstructions = chatInstructions
        self.provider = provider
    }

    nonisolated static func frame(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])) ?? Data()
    }

    private nonisolated static func failure(id: String, code: String, reason: String? = nil, _ message: String) -> Data {
        var out: [String: Any] = ["v": 1, "id": id, "ok": false, "code": code, "error": message]
        if let reason { out["reason"] = reason }
        return frame(out)
    }

    func handle(_ body: Data, reply: BridgeReply) {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let id = object["id"] as? String, !id.isEmpty, let op = object["op"] as? String
        else {
            reply.send(Self.failure(id: "", code: "bad-request", "The request could not be read"))
            return
        }
        guard let version = object["v"] as? NSNumber, version.intValue == 1, version.doubleValue == 1 else {
            reply.send(Self.failure(id: id, code: "version", "Unknown protocol version"))
            return
        }
        switch op {
        case "ai.ask":
            ask(id: id, request: object, reply: reply)
        case "ai.cancel":
            if let target = object["target"] as? String { running[target]?.cancel() }
            reply.send(Self.frame(["v": 1, "id": id, "ok": true, "value": [String: Any]()]))
        case "ai.status":
            let current = engine()
            reply.send(Self.frame(["v": 1, "id": id, "ok": true, "value": [
                "running": true,
                "modelLoaded": modelLoaded(),
                "engine": ["name": current.name, "isCloud": current.isCloud],
            ] as [String: Any]]))
        case "keys.put", "keys.get":
            guard let onKeys else { fallthrough }
            onStart()
            switch onKeys(op, object) {
            case .success(let value):
                reply.send(Self.frame(["v": 1, "id": id, "ok": true, "value": value] as [String: Any]))
            case .failure(let problem):
                reply.send(Self.failure(id: id, code: problem.code, problem.message))
            }
        default:
            reply.send(Self.failure(id: id, code: "bad-request", "Unknown operation: \(op)"))
        }
    }

    // MARK: - Asking

    private struct Ask {
        var id: String
        var task: String
        var system: String
        var text: String
        var maxTokens: Int
        var stream: Bool
        var chat: BridgeChat.Request?
        var prompt: String
    }

    private func ask(id: String, request: [String: Any], reply: BridgeReply) {
        guard let text = request["text"] as? String else {
            reply.send(Self.failure(id: id, code: "bad-request", "Needs text"))
            return
        }
        guard let task = request["task"] as? String, Self.tasks.contains(task) else {
            reply.send(Self.failure(id: id, code: "bad-request", "Needs task: explain, lookup, translate, prepare or chat"))
            return
        }
        var chat: BridgeChat.Request?
        if task == "chat" {
            chat = BridgeChat.request(from: request["chat"])
            guard chat != nil else {
                reply.send(Self.failure(id: id, code: "bad-request", "Needs chat with learningCode and nativeCode"))
                return
            }
        }
        var schema: [String: Any]?
        if let raw = request["schema"], !(raw is NSNull) {
            guard let object = raw as? [String: Any] else {
                reply.send(Self.failure(id: id, code: "bad-request", "schema must be a JSON object"))
                return
            }
            // A chat is Wordy talking, not a form to fill in.
            if task != "chat" { schema = object }
        }
        let wanted = (request["maxTokens"] as? NSNumber)?.intValue ?? 1024
        let item = Ask(
            id: id, task: task, system: request["system"] as? String ?? "", text: text,
            maxTokens: min(max(wanted, 1), Self.tokenLimit(for: task)),
            stream: (request["stream"] as? Bool) ?? true, chat: chat,
            prompt: Self.prompt(text: text, schema: schema))

        busy += 1
        let previous = tail
        let work = Task { @MainActor in
            await previous?.value
            await self.run(item, reply: reply)
            self.running[id] = nil
            self.busy -= 1
        }
        tail = work
        running[id] = work
    }

    private func run(_ item: Ask, reply: BridgeReply) async {
        func fail(_ code: String, _ reason: String?, _ message: String) {
            reply.send(Self.failure(id: item.id, code: code, reason: reason, message))
        }
        if Task.isCancelled { return fail("cancelled", nil, "Cancelled") }

        let current = engine()
        let readiness = current.readiness
        if let reason = readiness.bridgeReason {
            return fail("ai-unavailable", reason, AIText.problem(readiness) ?? "This AI can’t answer now.")
        }

        onStart()
        // The answer is being written for somebody waiting: the system must
        // not slow the app down because it has no window.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Answering Words EX")
        var answered = false
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            onFinish(answered, current)
        }

        let instructions: String
        var history: [AIHistoryEntry] = []
        if let chat = item.chat {
            instructions = await chatInstructions(chat, current)
            history = chat.turns
        } else {
            instructions = item.system
        }
        if Task.isCancelled { return fail("cancelled", nil, "Cancelled") }

        let session = current.makeSession(instructions: instructions, tools: [], history: history)
        var chunker = BridgeChunker()
        var last = ""
        do {
            let options = AIOptions(temperature: 0.3, maximumTokens: item.maxTokens)
            for try await whole in session.stream(AIPrompt(text: item.prompt), options: options) {
                last = whole
                guard item.stream else { continue }
                switch chunker.next(whole) {
                case .nothing:
                    break
                case .chunk(let piece):
                    for part in Self.pieces(of: piece) {
                        reply.send(Self.frame(["v": 1, "id": item.id, "chunk": part]))
                    }
                case .reset(let all):
                    reply.send(Self.frame(["v": 1, "id": item.id, "reset": all]))
                }
            }
            if Task.isCancelled { return fail("cancelled", nil, "Cancelled") }
        } catch is CancellationError {
            return fail("cancelled", nil, "Cancelled")
        } catch {
            let failure = (error as? AIFailure) ?? AIFailure.other(error.localizedDescription)
            let learning = LanguageCatalog.englishName(for: item.chat?.learningCode ?? "en")
            return fail("ai-failed", failure.bridgeReason,
                        AIText.chatProblem(failure, engineName: current.name, learning: learning))
        }

        var engineInfo: [String: Any] = ["name": current.name, "place": current.place, "isCloud": current.isCloud]
        if let name = provider(current) { engineInfo["provider"] = name }
        let final = Self.frame(["v": 1, "id": item.id, "ok": true, "value": ["text": last, "engine": engineInfo] as [String: Any]])
        guard final.count <= BridgeFrame.maxReply else {
            return fail("ai-failed", "other", "The answer is too long for the browser.")
        }
        answered = true
        reply.send(final)
        if let chat = item.chat { await onChatAnswer(chat, item.text, last, current) }
    }

    /// A piece cut into frames of at most `pieceLimit` characters.
    private nonisolated static func pieces(of text: String) -> [String] {
        guard text.count > pieceLimit else { return [text] }
        var out: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            out.append(String(rest.prefix(pieceLimit)))
            rest = rest.dropFirst(pieceLimit)
        }
        return out
    }
}
