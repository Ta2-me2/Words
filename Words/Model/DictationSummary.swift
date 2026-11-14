import Foundation

/// What one sitting of the dictation came to — the end screen's figures.
nonisolated struct DictationSummary: Equatable, Sendable {
    /// Phrases answered.
    var phrases: Int
    /// Words right out of words asked; 0 when nothing was asked.
    var accuracy: Double
    /// Phrases with every word right.
    var perfect: Int
    var bestRun: Int
    /// Distinct phrases graded `again`: they come round again.
    var missed: Int
}

/// How Wordy's face answers the game. A face only: no words in stage 20a.
nonisolated enum DictationWordy {

    /// After a phrase is checked. A phrase that was only "almost" gets none:
    /// it is not a mistake, and not worth a cheer either.
    static func reaction(to result: DictationResult, revealed: Bool) -> WordyState? {
        if revealed { return .sympathy }
        if result.isPerfect { return .happy }
        if result.isRight { return nil }
        return .sympathy
    }

    /// When the end screen appears.
    static func reaction(to summary: DictationSummary) -> WordyState? {
        summary.phrases > 0 ? .happy : nil
    }
}
