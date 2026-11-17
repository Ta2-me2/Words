import Foundation

/// Where a conversation with Wordy began (DECISIONS п. 132).
nonisolated enum ChatOrigin: String, Codable, CaseIterable, Sendable {
    case review, practice, dictation, wordsEX, free
}

/// The card a conversation is about, as it was when the conversation began, so
/// that a chat about a word since deleted still says which word it was.
nonisolated struct ChatCard: Codable, Hashable, Sendable {
    var entryID: UUID
    var word: String
    var meaning: String
}

/// The AI that answered last.
nonisolated struct ChatModel: Codable, Hashable, Sendable {
    /// `AIEngineChoice.stored`.
    var choice: String
    var name: String
}

nonisolated struct ChatMessage: Codable, Identifiable, Hashable, Sendable {
    nonisolated enum Role: String, Codable, Sendable { case learner, wordy }

    var id: UUID
    var role: Role
    var text: String
    var date: Date
    /// An error shown in place of an answer. Kept, but never sent to a model.
    var isProblem: Bool = false
    /// The engine's name; Wordy's messages only.
    var model: String?

    init(id: UUID = UUID(), role: Role, text: String, date: Date = .now, isProblem: Bool = false, model: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.isProblem = isProblem
        self.model = model
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, text, date, isProblem, model
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A message of a kind this version does not know is dropped from the
        // list, not the whole chat (`decodeDroppingUnknown`).
        guard let role = container.decodeKnown(Role.self, forKey: .role) else { throw UnknownValue() }
        self.role = role
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        date = try container.decode(Date.self, forKey: .date)
        isProblem = try container.decodeIfPresent(Bool.self, forKey: .isProblem) ?? false
        model = try container.decodeIfPresent(String.self, forKey: .model)
    }

    /// A message of the conversation beside a card, as it is kept. An answer
    /// that has not started to arrive is not a message yet.
    init?(_ message: AssistantConversation.Message, model: String?) {
        if !message.isLearner, message.text.isEmpty, !message.isProblem { return nil }
        self.init(
            id: message.id,
            role: message.isLearner ? .learner : .wordy,
            text: message.text,
            date: message.date,
            isProblem: message.isProblem,
            model: message.isLearner ? nil : model
        )
    }
}

/// What an earlier part of a long conversation came to when the model
/// summarised it (stage 13a writes it).
nonisolated struct ChatCompaction: Codable, Hashable, Sendable {
    var summary: String
    /// The last message the summary covers.
    var throughMessageID: UUID
    var date: Date
}

/// Where in a chat a compaction happened, so that the place stays marked.
nonisolated struct CompactionMark: Codable, Hashable, Sendable {
    /// The message the summarising line comes after: the last one there was.
    var afterMessageID: UUID
    /// Tokens the summary saved, by the app's own count.
    var savedTokens: Int
    var date: Date
}

/// A line in a chat saying Wordy wrote a fact down; it stands above the
/// answer that gave rise to it (DECISIONS п. 143).
nonisolated struct MemoryMark: Codable, Hashable, Sendable {
    var beforeMessageID: UUID
    var factID: UUID
    var date: Date
}

/// A card of changes the learner applied, under the answer that proposed it,
/// with what Undo needs (DECISIONS пп. 146, 154). Unapplied cards are not kept.
nonisolated struct WordyChangeMark: Codable, Hashable, Sendable {
    var messageID: UUID
    var receipt: WordyReceipt
    var undoneAt: Date?
    /// What Undo left because the learner changed or studied it since.
    var kept: [String] = []

    init(messageID: UUID, receipt: WordyReceipt, undoneAt: Date? = nil, kept: [String] = []) {
        self.messageID = messageID
        self.receipt = receipt
        self.undoneAt = undoneAt
        self.kept = kept
    }

    private enum CodingKeys: String, CodingKey { case messageID, receipt, undoneAt, kept }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        messageID = try container.decode(UUID.self, forKey: .messageID)
        receipt = try container.decode(WordyReceipt.self, forKey: .receipt)
        undoneAt = try container.decodeIfPresent(Date.self, forKey: .undoneAt)
        kept = try container.decodeIfPresent([String].self, forKey: .kept) ?? []
    }
}

nonisolated enum ChatCardStatus: Equatable, Sendable {
    case none, present, deleted
}

/// One conversation with Wordy, one file in `Chats/` (DECISIONS п. 132).
nonisolated struct Chat: Codable, Identifiable, Sendable {

    static let currentFormat = 1

    var format: Int = Chat.currentFormat
    var id: UUID
    var origin: ChatOrigin
    var profileID: UUID?
    var learningCode: String?
    var nativeCode: String?
    var card: ChatCard?
    var model: ChatModel?
    var createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]
    var compaction: ChatCompaction?
    /// Every compaction the chat has had, in order.
    var compactionMarks: [CompactionMark] = []
    var memoryMarks: [MemoryMark] = []
    /// Cards of Wordy's changes the learner applied (stage 16b).
    var changeMarks: [WordyChangeMark] = []

    init(
        id: UUID = UUID(),
        origin: ChatOrigin,
        profileID: UUID? = nil,
        learningCode: String? = nil,
        nativeCode: String? = nil,
        card: ChatCard? = nil,
        model: ChatModel? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        messages: [ChatMessage] = [],
        compaction: ChatCompaction? = nil,
        compactionMarks: [CompactionMark] = [],
        memoryMarks: [MemoryMark] = [],
        changeMarks: [WordyChangeMark] = []
    ) {
        self.id = id
        self.origin = origin
        self.profileID = profileID
        self.learningCode = learningCode
        self.nativeCode = nativeCode
        self.card = card
        self.model = model
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
        self.compaction = compaction
        self.compactionMarks = compactionMarks
        self.memoryMarks = memoryMarks
        self.changeMarks = changeMarks
    }

    private enum CodingKeys: String, CodingKey {
        case format, id, origin, profileID, learningCode, nativeCode, card, model
        case createdAt, updatedAt, messages, compaction, compactionMarks, memoryMarks, changeMarks
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decodeIfPresent(Int.self, forKey: .format) ?? 1
        // Written by a newer version: not ours to read as current and write
        // back without what this version does not know.
        guard format <= Self.currentFormat else {
            throw DecodingError.dataCorruptedError(
                forKey: .format, in: container,
                debugDescription: "This chat was written by a newer version of Words (chat format \(format))." // not UI: a decoding error's debug description, not shown
            )
        }
        self.format = Self.currentFormat
        id = try container.decode(UUID.self, forKey: .id)
        origin = container.decodeKnown(ChatOrigin.self, forKey: .origin) ?? .free
        profileID = try container.decodeIfPresent(UUID.self, forKey: .profileID)
        learningCode = try container.decodeIfPresent(String.self, forKey: .learningCode)
        nativeCode = try container.decodeIfPresent(String.self, forKey: .nativeCode)
        card = try container.decodeIfPresent(ChatCard.self, forKey: .card)
        model = try container.decodeIfPresent(ChatModel.self, forKey: .model)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        messages = try container.decodeDroppingUnknown([ChatMessage].self, forKey: .messages) ?? []
        compaction = try container.decodeIfPresent(ChatCompaction.self, forKey: .compaction)
        compactionMarks = try container.decodeIfPresent([CompactionMark].self, forKey: .compactionMarks) ?? []
        memoryMarks = try container.decodeIfPresent([MemoryMark].self, forKey: .memoryMarks) ?? []
        changeMarks = try container.decodeIfPresent([WordyChangeMark].self, forKey: .changeMarks) ?? []
    }

    /// A new, empty conversation about a card.
    static func card(
        origin: ChatOrigin,
        profile: LanguageProfile,
        entryID: UUID,
        word: String,
        meaning: String,
        at now: Date = .now
    ) -> Chat {
        Chat(
            origin: origin,
            profileID: profile.id,
            learningCode: profile.learningCode,
            nativeCode: profile.nativeCode,
            card: ChatCard(entryID: entryID, word: word, meaning: meaning),
            createdAt: now,
            updatedAt: now
        )
    }

    /// A new, empty conversation about a phrase of the dictation. A phrase
    /// that belongs to a word remembers the word; one the learner wrote in the
    /// game belongs to none, and the chat is kept without a card.
    static func dictation(profile: LanguageProfile, item: DictationItem, at now: Date = .now) -> Chat {
        Chat(
            origin: .dictation,
            profileID: profile.id,
            learningCode: profile.learningCode,
            nativeCode: profile.nativeCode,
            card: item.entryID.map { ChatCard(entryID: $0, word: item.text, meaning: item.meaning) },
            createdAt: now,
            updatedAt: now
        )
    }

    /// The same card, profile and origin, a conversation of its own.
    func restarted(at now: Date = .now) -> Chat {
        var again = self
        again.id = UUID()
        again.messages = []
        again.model = nil
        again.compaction = nil
        again.compactionMarks = []
        again.memoryMarks = []
        again.changeMarks = []
        again.createdAt = now
        again.updatedAt = now
        return again
    }

    var hasQuestion: Bool {
        messages.contains { $0.role == .learner }
    }

    /// Worked out when it is asked, not kept in the file: deleting a word
    /// then has nothing to do with the chats on disk.
    func cardStatus(in library: Library) -> ChatCardStatus {
        guard let card else { return .none }
        return library.entry(id: card.entryID) == nil ? .deleted : .present
    }
}
