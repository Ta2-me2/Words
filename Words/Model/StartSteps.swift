import Foundation

/// One card of the "Getting Started" block on Home (F32). The order here is
/// the order on screen: words first.
nonisolated enum StartStep: String, CaseIterable, Identifiable, Sendable {
    case words
    case ai
    case introduction
    case browser

    var id: String { rawValue }
}

/// What is already true about this library and this Mac. A step is done when
/// its fact is true. Three of the four are read from what is actually there,
/// so "done" can never disagree with it; the introduction is the exception.
nonisolated struct StartFacts: Equatable, Sendable {
    var hasWords: Bool
    var aiReady: Bool
    /// The one fact that is written down (`StartProgress`): the answers went
    /// into the profile's limits and Wordy's memory, and neither can say
    /// afterwards that they came from there.
    var introduced: Bool
    var browserConnected: Bool

    init(hasWords: Bool, aiReady: Bool, introduced: Bool, browserConnected: Bool) {
        self.hasWords = hasWords
        self.aiReady = aiReady
        self.introduced = introduced
        self.browserConnected = browserConnected
    }

    /// - Parameters:
    ///   - readiness: of the engine chosen in Settings. Only `ready` counts: a
    ///     model that is chosen but not on disk answers nobody.
    ///   - browserConnected: whether any browser's permission file points at
    ///     this copy of Words. Worked out by the caller: the model does not
    ///     know the bridge.
    init(library: Library, readiness: AIReadiness, introduced: Bool, browserConnected: Bool) {
        self.init(
            hasWords: !library.entries.isEmpty,
            aiReady: readiness == .ready,
            introduced: introduced,
            browserConnected: browserConnected
        )
    }
}

/// The rules of the block: which cards are still worth showing.
nonisolated enum StartBlock {

    static func isDone(_ step: StartStep, facts: StartFacts) -> Bool {
        switch step {
        case .words: facts.hasWords
        case .ai: facts.aiReady
        case .introduction: facts.introduced
        case .browser: facts.browserConnected
        }
    }

    /// The cards to show, in order: neither done nor hidden. Empty means the
    /// block is gone.
    static func remaining(hidden: Set<StartStep>, facts: StartFacts) -> [StartStep] {
        StartStep.allCases.filter { !hidden.contains($0) && !isDone($0, facts: facts) }
    }
}
