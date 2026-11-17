import Foundation

/// Which way round a word is being asked.
///
/// The first version only ever makes recognition cards. The case that follows
/// it is why the model has a direction at all: adding production later is a new
/// card on an existing word, not a new kind of word.
nonisolated enum CardDirection: String, Codable, CaseIterable, Sendable {

    /// The foreign word is shown; its meaning is recalled.
    case recognition

    /// The meaning is shown; the foreign word is recalled. Not yet made.
    case production

    var title: String {
        switch self {
        case .recognition: String(localized: "Recognition")
        case .production: String(localized: "Production")
        }
    }
}

/// One question about one word, with its own schedule.
///
/// A word can carry several of these — both directions, a spelling drill, an
/// audio prompt — and each is scheduled separately, because knowing "Haus"
/// means "house" and being able to produce "Haus" are learned at different
/// speeds.
nonisolated struct Card: Identifiable, Codable, Hashable, Sendable {

    var id: UUID
    var direction: CardDirection
    var scheduling: SchedulingState

    init(id: UUID = UUID(), direction: CardDirection = .recognition, scheduling: SchedulingState = SchedulingState()) {
        self.id = id
        self.direction = direction
        self.scheduling = scheduling
    }

    /// A card of a direction this version cannot ask is not turned into a
    /// recognition card, which would put the same question to the learner
    /// twice; it is left out, and the word keeps the cards it can use.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        guard let direction = container.decodeKnown(CardDirection.self, forKey: .direction) else {
            throw UnknownValue()
        }
        self.direction = direction
        scheduling = try container.decode(SchedulingState.self, forKey: .scheduling)
    }
}
