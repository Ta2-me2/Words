import Foundation

/// How much a model can hold, and the point after which the app advises
/// compacting (DECISIONS п. 133).
nonisolated struct ContextWindow: Equatable, Sendable {
    let tokens: Int
    let advisedTokens: Int
}

/// Everything one request is made of.
nonisolated struct ContextRequest: Sendable {
    var instructions: String
    /// The card as `AssistantText.card` writes it. Never dropped.
    var card: String?
    var summary: String?
    var history: [ChatMessage]
    var question: String
    var hasPicture = false
}

/// A request cut to fit.
nonisolated struct ContextSlice: Equatable, Sendable {
    var card: String?
    var summary: String?
    /// A tail of the history that goes to the model, whole turns only.
    var history: [ChatMessage]
    var question: String
    /// Messages meant for the model that did not fit.
    var leftOut: Int
    /// Without the room kept for the answer.
    var usedTokens: Int
    var fits: Bool
}

nonisolated struct CompactionPlan: Equatable, Sendable {
    /// What the model is asked to summarise.
    var summarize: [ChatMessage]
    /// Older than what fits in the summarising request: let go unread.
    var dropped: [ChatMessage]
    /// The latest turns, which stay as they are.
    var keep: [ChatMessage]
    /// The last message the summary will cover.
    var throughMessageID: UUID?

    var isEmpty: Bool { summarize.isEmpty && dropped.isEmpty }
}

/// The ring: how full the context is.
nonisolated struct ContextGauge: Equatable, Sendable {
    let usedTokens: Int
    let window: ContextWindow
    /// 0…1.
    var fraction: Double
    /// Past the point where answers get slower and compacting is advised.
    var isPastAdvice: Bool
    /// 0 up to half full, then up to 1 at full: blue to red.
    var redness: Double
}

/// The arithmetic of a conversation's context, without a model.
nonisolated enum ChatContext {

    static let appleTokens = 4_096
    static let apiTokens = 32_768
    static let advisedShare = 0.75
    static let answerReserve = 600
    static let summaryReserve = 600
    static let messageOverhead = 6
    static let pictureTokens = 1_024
    /// Turns that stay as they are when a conversation is compacted.
    static let keptTurns = 2

    static func tokens(for tier: LocalModel.Tier) -> Int {
        switch tier {
        case .fast: 16_384
        case .medium: 32_768
        case .heavy: 65_536
        }
    }

    /// Where a local model slows down on this Mac, by its memory.
    static func advisedLocalTokens(memoryBytes: UInt64) -> Int {
        let gigabytes = ModelAdvice.gigabytes(ofMemory: memoryBytes)
        if gigabytes < 12 { return 4_096 }
        if gigabytes < 24 { return 8_192 }
        return 16_384
    }

    static func window(for choice: AIEngineChoice, memoryBytes: UInt64) -> ContextWindow {
        switch choice {
        case .apple:
            return advised(appleTokens)
        case .api:
            return advised(apiTokens)
        case .local(let id):
            guard let model = LocalModel.named(id) else { return advised(appleTokens) }
            let tokens = tokens(for: model.tier)
            return ContextWindow(tokens: tokens, advisedTokens: min(tokens, advisedLocalTokens(memoryBytes: memoryBytes)))
        }
    }

    private static func advised(_ tokens: Int) -> ContextWindow {
        ContextWindow(tokens: tokens, advisedTokens: Int(Double(tokens) * advisedShare))
    }

    // MARK: - Counting

    /// Generous on purpose: a third of the bytes, rounded up.
    static func estimate(_ text: String) -> Int {
        (text.utf8.count + 2) / 3
    }

    static func estimate(_ message: ChatMessage) -> Int {
        estimate(message.text) + messageOverhead
    }

    /// What goes to the model: the errors shown in the chat do not.
    static func modelBound(_ messages: [ChatMessage]) -> [ChatMessage] {
        // An answer stopped while the model was still thinking has thoughts
        // and no words: there is nothing in it to send.
        messages.filter { !$0.isProblem && !($0.role == .wordy && $0.text.isEmpty) }
    }

    /// The messages after the one a compaction summarised through; all of them
    /// when there is no compaction or its message is not in the list.
    static func since(_ compaction: ChatCompaction?, in messages: [ChatMessage]) -> [ChatMessage] {
        guard let compaction, let index = messages.firstIndex(where: { $0.id == compaction.throughMessageID }) else {
            return messages
        }
        return Array(messages[(index + 1)...])
    }

    /// What can go to a model as history: no errors, and of the turns only
    /// those that have an answer, so the history alternates question and answer.
    static func answered(_ messages: [ChatMessage]) -> [ChatMessage] {
        turns(modelBound(messages)).filter { turn in
            turn.first?.role != .learner || turn.count > 1
        }.flatMap { $0 }
    }

    /// What a conversation sends as history before its next question.
    static func pending(messages: [ChatMessage], compaction: ChatCompaction?) -> [ChatMessage] {
        answered(since(compaction, in: messages))
    }

    /// A turn starts with each question of the learner.
    static func turns(_ messages: [ChatMessage]) -> [[ChatMessage]] {
        var result: [[ChatMessage]] = []
        for message in messages {
            if message.role == .learner || result.isEmpty {
                result.append([message])
            } else {
                result[result.count - 1].append(message)
            }
        }
        return result
    }

    static func used(_ request: ContextRequest) -> Int {
        estimate(request.instructions)
            + estimate(request.card ?? "")
            + estimate(request.summary ?? "")
            + modelBound(request.history).reduce(0) { $0 + estimate($1) }
            + estimate(request.question) + messageOverhead
            + (request.hasPicture ? pictureTokens : 0)
    }

    /// Whether the next request, with room for its answer, no longer fits.
    static func needsCompaction(_ request: ContextRequest, window: ContextWindow) -> Bool {
        used(request) + answerReserve > window.tokens
    }

    // MARK: - Cutting

    /// The request cut to the window without asking a model: the card and the
    /// question always stay; of the history, the latest whole turns that fit.
    static func slice(_ request: ContextRequest, window: ContextWindow) -> ContextSlice {
        let bound = modelBound(request.history)
        let fixed = estimate(request.instructions) + estimate(request.card ?? "")
            + estimate(request.question) + messageOverhead
            + (request.hasPicture ? pictureTokens : 0) + answerReserve
        var budget = window.tokens - fixed
        guard budget >= 0 else {
            return ContextSlice(
                card: request.card, summary: nil, history: [], question: request.question,
                leftOut: bound.count,
                usedTokens: used(ContextRequest(
                    instructions: request.instructions, card: request.card, summary: nil, history: [],
                    question: request.question, hasPicture: request.hasPicture)),
                fits: false
            )
        }

        var summary: String?
        if let text = request.summary, estimate(text) <= budget {
            summary = text
            budget -= estimate(text)
        }

        var kept: [[ChatMessage]] = []
        for turn in turns(bound).reversed() {
            let cost = turn.reduce(0) { $0 + estimate($1) }
            guard cost <= budget else { break }
            budget -= cost
            kept.insert(turn, at: 0)
        }
        let history = kept.flatMap { $0 }

        let usedTokens = used(ContextRequest(
            instructions: request.instructions, card: request.card, summary: summary, history: history,
            question: request.question, hasPicture: request.hasPicture))
        return ContextSlice(
            card: request.card, summary: summary, history: history, question: request.question,
            leftOut: bound.count - history.count,
            usedTokens: usedTokens,
            fits: usedTokens + answerReserve <= window.tokens
        )
    }

    /// What a compaction summarises, what it lets go and what stays.
    static func compactionPlan(messages: [ChatMessage], previousSummary: String?, window: ContextWindow) -> CompactionPlan {
        let bound = modelBound(messages)
        let all = turns(bound)
        guard all.count > keptTurns else {
            return CompactionPlan(summarize: [], dropped: [], keep: bound, throughMessageID: nil)
        }
        let keep = all.suffix(keptTurns).flatMap { $0 }
        let candidates = all.dropLast(keptTurns).flatMap { $0 }

        var budget = window.tokens - summaryReserve
            - estimate(AssistantText.compactionInstructions)
            - estimate(previousSummary ?? "")
        // The request's own wording around the messages.
        budget -= estimate(AssistantText.compactionRequest(previousSummary: nil, messages: []))

        var summarize: [ChatMessage] = []
        var cut = candidates.count
        for index in candidates.indices.reversed() {
            let cost = estimate(candidates[index])
            guard cost <= budget else { break }
            budget -= cost
            cut = index
        }
        summarize = Array(candidates[cut...])
        let dropped = Array(candidates[..<cut])
        return CompactionPlan(summarize: summarize, dropped: dropped, keep: keep, throughMessageID: candidates.last?.id)
    }

    static func gauge(usedTokens: Int, window: ContextWindow) -> ContextGauge {
        let fraction = min(1, max(0, Double(usedTokens) / Double(window.tokens)))
        return ContextGauge(
            usedTokens: usedTokens,
            window: window,
            fraction: fraction,
            isPastAdvice: usedTokens >= window.advisedTokens,
            redness: min(1, max(0, (fraction - 0.5) / 0.5))
        )
    }
}
