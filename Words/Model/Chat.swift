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
    /// What the model thought before it answered, as far as its service
    /// showed it (F47). Kept to be read again, never sent to a model.
    var thought: String?
    /// How long it thought: from the question to the first word of the answer.
    var thoughtSeconds: Double?

    init(
        id: UUID = UUID(), role: Role, text: String, date: Date = .now, isProblem: Bool = false, model: String? = nil,
        thought: String? = nil, thoughtSeconds: Double? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.isProblem = isProblem
        self.model = model
        self.thought = thought
        self.thoughtSeconds = thoughtSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, text, date, isProblem, model, thought, thoughtSeconds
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
        thought = try container.decodeIfPresent(String.self, forKey: .thought)
        thoughtSeconds = try container.decodeIfPresent(Double.self, forKey: .thoughtSeconds)
    }

    /// A message of the conversation beside a card, as it is kept. An answer
    /// that has not started to arrive is not a message yet.
    init?(_ message: AssistantConversation.Message, model: String?) {
        if !message.isLearner, message.text.isEmpty, !message.isProblem, message.thought.isEmpty { return nil }
        self.init(
            id: message.id,
            role: message.isLearner ? .learner : .wordy,
            text: message.text,
            date: message.date,
            isProblem: message.isProblem,
            model: message.isLearner ? nil : model,
            thought: message.thought.isEmpty ? nil : message.thought,
            thoughtSeconds: message.thought.isEmpty ? nil : message.thoughtSeconds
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
    /// When the learner put the chat away into Archive; nil while it is
    /// among the current ones (DECISIONS п. 185).
    var archivedAt: Date?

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
        changeMarks: [WordyChangeMark] = [],
        archivedAt: Date? = nil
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
        self.archivedAt = archivedAt
    }

    private enum CodingKeys: String, CodingKey {
        case format, id, origin, profileID, learningCode, nativeCode, card, model
        case createdAt, updatedAt, messages, compaction, compactionMarks, memoryMarks, changeMarks, archivedAt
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
        archivedAt = try container.decodeIfPresent(Date.self, forKey: .archivedAt)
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
        again.archivedAt = nil
        again.createdAt = now
        again.updatedAt = now
        return again
    }

    var isArchived: Bool { archivedAt != nil }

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

/// Which chats of the Chats list are picked: one by a click, more with ⌘ and
/// ⇧ as in Finder, or after Select in a chat's menu, where every click adds or
/// takes away one. One picked outside Select is the chat that is open; more
/// are acted on together (archive, delete) (DECISIONS пп. 185, 186).
nonisolated struct ChatPicking: Equatable, Sendable {
    private(set) var picked: Set<UUID> = []
    /// Chosen Select in a menu: a plain click works as ⌘-click, and nothing
    /// opens, until Esc.
    private(set) var isSelecting = false
    /// Where a ⇧-click range starts: the last chat clicked without ⇧.
    private(set) var anchor: UUID?

    enum Click: Sendable { case plain, toggle, range }

    /// The one chat open, when exactly one is picked.
    var open: UUID? { !isSelecting && picked.count == 1 ? picked.first : nil }
    /// Several chats, or Select: the list is being picked from, not read.
    var isPicking: Bool { isSelecting || picked.count > 1 }
    var isEmpty: Bool { picked.isEmpty }
    var count: Int { picked.count }
    func contains(_ id: UUID) -> Bool { picked.contains(id) }

    /// `order` is the list as shown, for a range.
    mutating func click(_ id: UUID, _ click: Click, in order: [UUID]) {
        switch isSelecting && click == .plain ? .toggle : click {
        case .plain:
            picked = [id]
            anchor = id
        case .toggle:
            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
            anchor = id
        case .range:
            guard let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) else {
                self.click(id, .plain, in: order)
                return
            }
            picked = Set(order[min(from, to)...max(from, to)])
        }
    }

    /// One chat open, or none; ends Select.
    mutating func pick(_ id: UUID?) {
        picked = id.map { [$0] } ?? []
        anchor = id
        isSelecting = false
    }

    /// Select from a chat's menu: the chat is picked, and clicks go on picking.
    mutating func startSelecting(_ id: UUID) {
        if !isPicking { picked = [] }
        picked.insert(id)
        anchor = id
        isSelecting = true
    }

    mutating func pickAll(_ order: [UUID]) {
        picked = Set(order)
        anchor = order.first
    }

    /// Drops what is no longer in the list.
    mutating func keep(only ids: Set<UUID>) {
        picked.formIntersection(ids)
        if let anchor, !ids.contains(anchor) { self.anchor = nil }
    }
}

