import Foundation

/// A chat that Words EX sends over the bridge (`task: "chat"`).
///
/// Words answers it with Wordy's instructions and what Wordy remembers about
/// the learner, but writes nothing: the library, the chats and the memory have
/// one writer, the app, and saving the chat is stage 24b; in a chat from the browser Wordy only reads the memory.
enum BridgeChat {

    nonisolated struct Request: Equatable, Sendable {
        var chatID: UUID?
        var turns: [AIHistoryEntry]
        var learningCode: String
        var nativeCode: String
    }

    /// `nil` when the `chat` object is missing or does not say which languages
    /// the chat is in, or a turn is not a user's or an assistant's.
    nonisolated static func request(from object: Any?) -> Request? {
        guard let fields = object as? [String: Any],
              let learning = fields["learningCode"] as? String, !learning.isEmpty,
              let native = fields["nativeCode"] as? String, !native.isEmpty
        else { return nil }
        var turns: [AIHistoryEntry] = []
        if let raw = fields["turns"] {
            guard let list = raw as? [Any] else { return nil }
            for element in list {
                guard let turn = element as? [String: Any],
                      let text = turn["text"] as? String,
                      let role = turn["role"] as? String
                else { return nil }
                switch role {
                case "user": turns.append(AIHistoryEntry(role: .user, text: text))
                case "assistant": turns.append(AIHistoryEntry(role: .assistant, text: text))
                default: return nil
                }
            }
        }
        // An id that does not read as a uuid only costs the chat its name.
        let chatID = (fields["chatID"] as? String).flatMap { UUID(uuidString: $0) }
        return Request(chatID: chatID, turns: turns, learningCode: learning, nativeCode: native)
    }

    /// The chat as it stands after one answered ask from Words EX, or `nil`
    /// when nothing is to be kept: no chat id, no profile of that language
    /// pair in the library, no answer, or a chat of the same id that is not one
    /// of Words EX's. The first ask brings the turns the browser already had;
    /// later ones add the question and the answer to the chat on disk.
    nonisolated static func record(
        existing: Chat?, request: Request, question: String, answer: String,
        profileID: UUID?, engine: ChatModel, now: Date
    ) -> Chat? {
        guard let chatID = request.chatID, let profileID, !answer.isEmpty else { return nil }
        if let existing, existing.origin != .wordsEX { return nil }
        let asked = ChatMessage(role: .learner, text: question, date: now)
        let answered = ChatMessage(role: .wordy, text: answer, date: now, model: engine.name)
        if var chat = existing {
            chat.messages += [asked, answered]
            chat.updatedAt = now
            chat.model = engine
            return chat
        }
        let earlier = request.turns.map { turn in
            ChatMessage(role: turn.role == .user ? .learner : .wordy, text: turn.text, date: now)
        }
        return Chat(
            id: chatID, origin: .wordsEX, profileID: profileID,
            learningCode: request.learningCode, nativeCode: request.nativeCode,
            model: engine, createdAt: now, updatedAt: now,
            messages: earlier + [asked, answered])
    }

    /// Wordy's instructions for a chat about the language, with the memory
    /// block of that language's profile when memory is on — the same text
    /// `CardAssistant` gives a free chat. No tools: nothing here may change
    /// the library.
    static func instructions(
        for request: Request, library: Library?, memory: WordyMemory?,
        window: ContextWindow, now: Date
    ) -> String {
        let profile = library?.profiles.first {
            $0.learningCode == request.learningCode && $0.nativeCode == request.nativeCode
        }
        let brief: LearnerBrief
        if let profile, let library {
            brief = LearnerBrief(profile: profile, library: library, streakAsOf: now, isPractice: false)
        } else {
            brief = LearnerBrief(
                learning: LanguageCatalog.englishName(for: request.learningCode),
                meanings: LanguageCatalog.englishName(for: request.nativeCode),
                words: 0, knownWell: 0, streakDays: 0, isPractice: false)
        }
        let base = AssistantText.instructions(for: brief, canSearchLibrary: false, hasCard: false)
        let facts = (memory?.isOn == true) ? (memory?.facts(for: profile?.id) ?? []) : []
        var trends: LearnerTrends?
        if let profile, let library {
            trends = LearnerTrends.make(library: library, profile: profile, asOf: now)
        }
        guard let block = MemoryText.block(
            facts: facts, trends: trends, budgetTokens: MemoryText.budget(for: window))
        else { return base }
        return base + "\n\n" + block
    }
}
