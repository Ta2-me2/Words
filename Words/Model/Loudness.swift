import Foundation

/// How loud a recording sounds, and how much to turn it up or down so that it
/// sits beside the system voice.
///
/// Recordings come from everywhere — the learner's microphone, an Anki deck,
/// Words EX — and each was made as loud as its maker liked: a word mastered for
/// a dictionary can be twice as loud as the voice reading the example after it.
/// The level is measured much as loudness meters measure it (ITU-R BS.1770,
/// without its frequency weighting): the sound is cut into short blocks, the
/// silent ones are left out, and what remains is averaged. Two changes for
/// short clips with sudden noises in them: the loudest tenth of the blocks is
/// left out too — a door slammed in the middle of a line would otherwise make
/// the whole line count as loud and be turned down — and the quiet blocks are
/// judged against the loud ones that are left, not against an average a slam
/// could drag up. The limiter after the gain takes care of the slam itself.
nonisolated enum Loudness {

    /// What the system voices measure on this scale: −17 to −19 dB for a word
    /// or a sentence, −18 in the middle (Ava, Anna, Milena, Audrey, Mónica,
    /// Daniel; DECISIONS п. 199).
    static let target: Double = -18
    /// A recording is moved this far at most. Film dialogue from Words EX
    /// measures −26 to −38 dB, so the quietest of it still reaches the voice;
    /// a whisper turned up by more would be mostly hiss.
    static let largestBoost: Double = 20
    static let largestCut: Double = 20

    /// Blocks of 100 ms, a quarter of BS.1770's 400 ms: a word is half a
    /// second long.
    static let blockSeconds: Double = 0.1
    /// Blocks under this are silence.
    static let absoluteGate: Double = -60
    /// Blocks this far under the loudest of those kept are breath and room.
    static let relativeGate: Double = -20
    /// The share of blocks, loudest first, that are sudden noises rather than
    /// the voice.
    static let loudestLeftOut = 0.1

    /// The level in dB of full scale, or nil for silence.
    static func level(_ samples: [Float], sampleRate: Double) -> Double? {
        let size = max(1, Int(sampleRate * blockSeconds))
        guard !samples.isEmpty else { return nil }

        // Blocks overlapping by half, so a word split between two blocks is
        // still measured whole in one of them.
        var powers: [Double] = []
        var start = 0
        repeat {
            let end = min(samples.count, start + size)
            var sum = 0.0
            for index in start ..< end { sum += Double(samples[index]) * Double(samples[index]) }
            powers.append(sum / Double(end - start))
            start += size / 2
        } while start + size / 2 < samples.count && size > 1

        let audible = powers.filter { decibels($0) > absoluteGate }.sorted()
        guard !audible.isEmpty else { return nil }
        let left = Int(Double(audible.count) * loudestLeftOut)
        let body = audible.dropLast(left)
        let gate = decibels(body.last ?? audible[0]) + relativeGate
        let kept = body.filter { decibels($0) > gate }
        return decibels(mean(kept.isEmpty ? Array(body) : kept))
    }

    /// The gain in dB that brings a level to the target, within bounds; none
    /// for silence.
    static func gain(for level: Double?) -> Double {
        guard let level else { return 0 }
        return min(largestBoost, max(-largestCut, target - level))
    }

    /// Several channels as one, for measuring.
    static func mono(_ channels: [[Float]]) -> [Float] {
        guard let first = channels.first else { return [] }
        guard channels.count > 1 else { return first }
        let scale = 1 / Float(channels.count)
        return first.indices.map { index in channels.reduce(0) { $0 + ($1.indices.contains(index) ? $1[index] : 0) } * scale }
    }

    static func decibels(_ power: Double) -> Double { 10 * log10(max(power, 1e-12)) }

    private static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
}
