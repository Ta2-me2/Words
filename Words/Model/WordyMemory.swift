import Foundation

/// Where a remembered fact came from.
nonisolated enum MemorySource: String, Codable, Sendable {
    /// Wordy wrote it down from a conversation.
    case chat
    /// The introduction (stage 18b) wrote it.
    case introduction
    /// The learner wrote or edited it.
    case learner
}

/// One thing Wordy remembers about the learner (F28).
nonisolated struct MemoryFact: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var text: String
    /// Nil is the general section; otherwise the language profile it is about.
    var profileID: UUID?
    var source: MemorySource
    /// The chat it came from, when it came from one.
    var chatID: UUID?
    var date: Date

    init(id: UUID = UUID(), text: String, profileID: UUID?, source: MemorySource, chatID: UUID?, date: Date = .now) {
        self.id = id
        self.text = text
        self.profileID = profileID
        self.source = source
        self.chatID = chatID
        self.date = date
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, profileID, source, chatID, date
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        profileID = try container.decodeIfPresent(UUID.self, forKey: .profileID)
        source = container.decodeKnown(MemorySource.self, forKey: .source) ?? .learner
        chatID = try container.decodeIfPresent(UUID.self, forKey: .chatID)
        date = try container.decode(Date.self, forKey: .date)
    }
}

/// What `Wordy/Memory.json` holds (DECISIONS п. 143).
nonisolated struct WordyMemory: Codable, Sendable {

    static let currentFormat = 1
    static let maxTextLength = 200
    static let maxPerSection = 40

    var format = WordyMemory.currentFormat
    /// Whether Wordy writes facts down and reads them back.
    var isOn = true
    var facts: [MemoryFact] = []

    init(isOn: Bool = true, facts: [MemoryFact] = []) {
        self.isOn = isOn
        self.facts = facts
    }

    private enum CodingKeys: String, CodingKey {
        case format, isOn, facts
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let format = try container.decodeIfPresent(Int.self, forKey: .format) ?? 1
        guard format <= Self.currentFormat else {
            throw DecodingError.dataCorruptedError(
                forKey: .format, in: container,
                debugDescription: "This memory was written by a newer version of Words (memory format \(format))." // not UI: a decoding error's debug description, not shown
            )
        }
        self.format = Self.currentFormat
        isOn = try container.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
        facts = try container.decodeDroppingUnknown([MemoryFact].self, forKey: .facts) ?? []
    }

    /// The general facts and those of one language, the newest first. A fact
    /// of another language is never among them.
    func facts(for profileID: UUID?) -> [MemoryFact] {
        facts
            .filter { $0.profileID == nil || ($0.profileID == profileID) }
            .sorted { $0.date > $1.date }
    }

    /// A fact's text as it is kept: one line, no longer than the limit.
    static func tidy(_ text: String) -> String {
        let flat = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return flat.count > maxTextLength ? String(flat.prefix(maxTextLength)) : flat
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    @discardableResult
    mutating func add(
        _ text: String,
        profileID: UUID?,
        source: MemorySource,
        chatID: UUID?,
        at date: Date = .now
    ) -> MemoryFact? {
        guard isOn else { return nil }
        let tidy = Self.tidy(text)
        guard !tidy.isEmpty else { return nil }
        if facts.contains(where: { $0.profileID == profileID && Self.same($0.text, tidy) }) { return nil }
        let fact = MemoryFact(text: tidy, profileID: profileID, source: source, chatID: chatID, date: date)
        facts.append(fact)
        let section = facts.filter { $0.profileID == profileID }
        if section.count > Self.maxPerSection {
            let surplus = section.count - Self.maxPerSection
            let oldest = Set(section.sorted { $0.date < $1.date }.prefix(surplus).map(\.id))
            facts.removeAll { oldest.contains($0.id) }
        }
        return fact
    }

    @discardableResult
    mutating func remove(id: UUID) -> MemoryFact? {
        guard let index = facts.firstIndex(where: { $0.id == id }) else { return nil }
        return facts.remove(at: index)
    }

    /// The learner's own words now; an empty text changes nothing.
    mutating func edit(id: UUID, text: String) -> Bool {
        let tidy = Self.tidy(text)
        guard !tidy.isEmpty, let index = facts.firstIndex(where: { $0.id == id }) else { return false }
        facts[index].text = tidy
        facts[index].source = .learner
        return true
    }

    mutating func forgetAll() {
        facts = []
    }
}
