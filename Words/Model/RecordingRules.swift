import Foundation

/// A finished recording, before the library has taken a copy of it.
nonisolated struct RecordingTake: Equatable, Sendable {
    let url: URL
    let seconds: Double
    /// Whether the recorder stopped it at the limit rather than the learner.
    let wasCutAtLimit: Bool
}

/// What counts as a recording of a word, and what to do with one that ran out
/// of time.
///
/// A word is a word; anything longer than the limit is a mistake nobody meant.
/// But a recording that reaches the limit is still the learner's voice, so it
/// is kept — cut at the limit, with a note saying so — rather than thrown away
/// without a word.
nonisolated enum RecordingRules {
    static let limit: Double = 20
    static let shortest: Double = 0.25

    static func hasReachedLimit(_ seconds: Double) -> Bool {
        seconds >= limit
    }

    /// The recording to keep, or `nil` when it is too short to be a word. A
    /// recording stopped at the limit is never longer than the limit.
    static func take(at url: URL, length: Double, stoppedAtLimit: Bool) -> RecordingTake? {
        guard length >= shortest else { return nil }
        return RecordingTake(
            url: url,
            seconds: min(length, limit),
            wasCutAtLimit: stoppedAtLimit
        )
    }

    /// What to tell the learner about a take, if anything.
    static func note(for take: RecordingTake) -> String? {
        guard take.wasCutAtLimit else { return nil }
        return String(localized: "The recording reached \(Int(limit)) seconds and was cut there.")
    }
}

/// Where a recording that stopped by itself waits until the screen has taken
/// it. Without it, the file is written, nobody asks for it, and it stays in the
/// temporary folder while the button says "Record" again.
nonisolated struct RecordingShelf: Equatable, Sendable {
    private(set) var waiting: RecordingTake?

    /// Puts a take on the shelf. One already there is returned, so its file
    /// can be removed rather than forgotten.
    mutating func put(_ take: RecordingTake) -> RecordingTake? {
        defer { waiting = take }
        return waiting
    }

    /// Hands the waiting take over, once.
    mutating func collect() -> RecordingTake? {
        defer { waiting = nil }
        return waiting
    }
}
