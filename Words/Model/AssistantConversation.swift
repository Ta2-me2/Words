import Foundation

/// The conversation beside a card, kept apart from the model that answers
/// so that what Start Over and Stop do to it can be checked without one.
///
/// Every question opens a turn. An answer that is still arriving belongs to
/// its turn, and once the learner has started over or asked again, nothing
/// it does reaches the conversation.
nonisolated struct AssistantConversation: Equatable, Sendable {

    nonisolated struct Message: Identifiable, Equatable, Sendable {
        let id: UUID
        let isLearner: Bool
        var text: String
        var isProblem = false
        let date: Date
        /// The AI that answered, for a message read back from a file.
        var model: String?
        /// What the model thought before answering, as far as it was shown (F47).
        var thought = ""
        /// From the question to the first word of the answer; set once the
        /// answer begins after thoughts, or when it ends with thoughts only.
        var thoughtSeconds: Double?

        init(
            id: UUID = UUID(), isLearner: Bool, text: String, isProblem: Bool = false,
            date: Date = .now, model: String? = nil, thought: String = "", thoughtSeconds: Double? = nil
        ) {
            self.id = id
            self.isLearner = isLearner
            self.text = text
            self.isProblem = isProblem
            self.date = date
            self.model = model
            self.thought = thought
            self.thoughtSeconds = thoughtSeconds
        }

        /// Thinking now: thoughts have come and the answer has not begun.
        var isThinking: Bool { !thought.isEmpty && thoughtSeconds == nil }
    }

    init() {}

    /// A conversation that goes on from messages kept earlier.
    init(history: [ChatMessage]) {
        messages = history.map {
            Message(id: $0.id, isLearner: $0.role == .learner, text: $0.text,
                    isProblem: $0.isProblem, date: $0.date, model: $0.model,
                    thought: $0.thought ?? "", thoughtSeconds: $0.thoughtSeconds)
        }
    }

    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    private(set) var turn = 0

    /// Whether `turn` is the one being answered now.
    func isCurrent(_ turn: Int) -> Bool { turn == self.turn && isResponding }

    /// The question and an empty answer under it; the turn they make, or nil
    /// while another is still answering.
    mutating func begin(_ question: String) -> Int? {
        guard !isResponding else { return nil }
        turn += 1
        messages.append(Message(isLearner: true, text: question))
        messages.append(Message(isLearner: false, text: ""))
        isResponding = true
        return turn
    }

    /// What the answer of `turn` says so far; empty for a turn that is over.
    func answer(of turn: Int) -> String {
        isCurrent(turn) ? (messages.last?.text ?? "") : ""
    }

    mutating func write(_ text: String, isProblem: Bool = false, turn: Int, at now: Date = .now) {
        guard isCurrent(turn), let last = messages.indices.last, !messages[last].isLearner else { return }
        messages[last].text = text
        messages[last].isProblem = isProblem
        if !text.isEmpty { settleThinking(last, at: now) }
    }

    /// An answer with what the model thought on the way (F47).
    mutating func write(_ reply: AIReply, turn: Int, at now: Date = .now) {
        guard isCurrent(turn), let last = messages.indices.last, !messages[last].isLearner else { return }
        messages[last].thought = reply.thought
        write(reply.text, turn: turn, at: now)
    }

    /// The thinking is over: how long it took is kept.
    private mutating func settleThinking(_ index: Int, at now: Date) {
        guard messages[index].isThinking else { return }
        messages[index].thoughtSeconds = max(0, now.timeIntervalSince(messages[index].date))
    }

    /// The turn was stopped: an answer that never started goes with it, unless
    /// there were thoughts — those stay, read as far as they got.
    mutating func cancel(turn: Int, at now: Date = .now) {
        guard isCurrent(turn), let last = messages.indices.last, !messages[last].isLearner else { return }
        if messages[last].text.isEmpty, messages[last].thought.isEmpty {
            messages.removeLast()
        } else {
            settleThinking(last, at: now)
        }
    }

    mutating func finish(turn: Int, at now: Date = .now) {
        guard isCurrent(turn) else { return }
        if let last = messages.indices.last, !messages[last].isLearner { settleThinking(last, at: now) }
        isResponding = false
    }

    /// Forgets everything. The turn number still moves on, so an answer that
    /// is still arriving finds its turn gone.
    mutating func startOver() {
        turn += 1
        messages = []
        isResponding = false
    }
}
