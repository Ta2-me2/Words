import Foundation

/// What a sitting has done and what it still holds, by kind (F49): the bar
/// over the card is filled for the first and tinted for the rest, so that how
/// far along it is and what is left are read at once.
nonisolated struct StudyMix: Equatable, Sendable {
    /// What is left of a sitting comes in three kinds.
    enum Kind: Equatable, Sendable {
        /// A word learned before, due again today.
        case review
        /// A word never answered.
        case new
        /// A word still being learned: new today and not yet held, learning
        /// since another day, forgotten and being learned again, or sent back
        /// with Again in practice. It comes back before the sitting ends.
        case learning
    }

    var done = 0
    var reviews = 0
    var new = 0
    var learning = 0

    var left: Int { reviews + new + learning }
    var total: Int { done + left }

    /// The share of the bar each part takes, in the order it is drawn: done,
    /// reviews, new, learning — what comes back goes to the end of the queue,
    /// and so to the end of the bar.
    var shares: [Double] {
        guard total > 0 else { return [0, 0, 0, 0] }
        return [done, reviews, new, learning].map { Double($0) / Double(total) }
    }

    /// A card that is left, by what it is now. `answered`: it has been
    /// answered in this sitting and is waiting to come again.
    static func kind(of stage: LearningStage?, answered: Bool) -> Kind {
        if answered { return .learning }
        switch stage {
        case .new: return .new
        case .learning, .relearning: return .learning
        case .review, nil: return .review
        }
    }

    init(done: Int = 0, reviews: Int = 0, new: Int = 0, learning: Int = 0) {
        self.done = done
        self.reviews = reviews
        self.new = new
        self.learning = learning
    }

    /// `kinds`: one for each card that is left.
    init(done: Int, left kinds: [Kind]) {
        self.done = done
        for kind in kinds {
            switch kind {
            case .review: reviews += 1
            case .new: new += 1
            case .learning: learning += 1
            }
        }
    }
}
