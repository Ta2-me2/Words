import Foundation

/// The stage of a word as Words EX colours it (BRIDGE.md, "snapshot: стадия и страницы").
nonisolated enum BridgeStage {

    /// Where a word counts as known: the app's `SchedulingState.matureDays`
    /// (the checks keep the two equal).
    static let knownDays: Double = 21

    /// Only what the rule needs of a stored card; the broker cannot use the app's `Card`.
    struct Card: Decodable, Sendable {
        var direction: String?
        var scheduling: Scheduling?

        struct Scheduling: Decodable, Sendable {
            var stage: String?
            var intervalDays: Double?
        }
    }

    /// `new`, `learning` or `known`, from the recognition card (the first card
    /// when there is none).
    static func stage(of cards: [Card]) -> String {
        guard let card = cards.first(where: { $0.direction == "recognition" }) ?? cards.first else { return "new" }
        let stage = card.scheduling?.stage
        let days = card.scheduling?.intervalDays ?? 0
        switch stage {
        case "new": return "new"
        case "review" where days >= knownDays: return "known"
        case "learning", "relearning", "review": return "learning"
        default:
            // A stage this version does not know: what the interval says.
            if days >= knownDays { return "known" }
            return days > 0 ? "learning" : "new"
        }
    }
}
