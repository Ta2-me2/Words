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
        /// Words of the learner's library a question names, found by the app
        /// and shown by it: the model on the Mac, even told, still answered
        /// "do I know Wasser?" with "no".
        var libraryWords: [WordFact] = []
        /// The AI that answered, for a message read back from a file.
        var model: String?

        init(
            id: UUID = UUID(), isLearner: Bool, text: String, isProblem: Bool = false,
            date: Date = .now, libraryWords: [WordFact] = [], model: String? = nil
        ) {
            self.id = id
            self.isLearner = isLearner
            self.text = text
            self.isProblem = isProblem
            self.date = date
            self.libraryWords = libraryWords
            self.model = model
        }
    }

    init() {}

    /// A conversation that goes on from messages kept earlier.
    init(history: [ChatMessage]) {
        messages = history.map {
            Message(id: $0.id, isLearner: $0.role == .learner, text: $0.text,
                    isProblem: $0.isProblem, date: $0.date, model: $0.model)
        }
    }

    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    private(set) var turn = 0

    /// Whether `turn` is the one being answered now.
    func isCurrent(_ turn: Int) -> Bool { turn == self.turn && isResponding }

    /// The question and an empty answer under it; the turn they make, or nil
    /// while another is still answering.
    mutating func begin(_ question: String, libraryWords: [WordFact]) -> Int? {
        guard !isResponding else { return nil }
        turn += 1
        messages.append(Message(isLearner: true, text: question, libraryWords: libraryWords))
        messages.append(Message(isLearner: false, text: ""))
        isResponding = true
        return turn
    }

    /// What the answer of `turn` says so far; empty for a turn that is over.
    func answer(of turn: Int) -> String {
        isCurrent(turn) ? (messages.last?.text ?? "") : ""
    }

    mutating func write(_ text: String, isProblem: Bool = false, turn: Int) {
        guard isCurrent(turn), let last = messages.indices.last, !messages[last].isLearner else { return }
        messages[last].text = text
        messages[last].isProblem = isProblem
    }

    /// The turn was stopped: an answer that never started goes with it.
    mutating func cancel(turn: Int) {
        guard isCurrent(turn) else { return }
        if let last = messages.last, !last.isLearner, last.text.isEmpty { messages.removeLast() }
    }

    mutating func finish(turn: Int) {
        if isCurrent(turn) { isResponding = false }
    }

    /// Forgets everything. The turn number still moves on, so an answer that
    /// is still arriving finds its turn gone.
    mutating func startOver() {
        turn += 1
        messages = []
        isResponding = false
    }
}
