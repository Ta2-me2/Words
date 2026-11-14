import Foundation

/// The part of a recording that is kept (F33).
///
/// A recording is made whole and trimmed afterwards, from either end: pulling
/// a handle in cuts that much off, pulling it back out gives it back, because
/// the file itself is only cut once, when the word is added. Kept as a value
/// of its own so that the rules — never longer than the recording, never
/// shorter than a word, the two ends never crossing — are checked without a
/// window.
nonisolated struct TakeTrim: Equatable, Sendable {

    /// Shorter than this is not a word (`RecordingRules.shortest`).
    static let shortest: Double = 0.25

    /// The whole recording, in seconds.
    let duration: Double
    private(set) var start: Double
    private(set) var end: Double

    init(duration: Double) {
        let whole = max(0, duration)
        self.duration = whole
        start = 0
        end = whole
    }

    /// How much is kept.
    var length: Double { end - start }

    /// Nothing cut from either end, so the file can be used as it is.
    var isWhole: Bool { start <= 0.001 && end >= duration - 0.001 }

    mutating func moveStart(to time: Double) {
        start = min(max(0, time), max(0, end - Self.shortest))
    }

    mutating func moveEnd(to time: Double) {
        end = max(min(duration, time), min(duration, start + Self.shortest))
    }
}
