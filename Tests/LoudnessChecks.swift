import Foundation

// How loud a recording is, and how far it is moved to sit beside the voice.

func checkLoudness() {
    section("How loud a recording is")

    let rate = 16_000.0
    func tone(_ amplitude: Float, seconds: Double) -> [Float] {
        (0 ..< Int(rate * seconds)).map { amplitude * sin(Float($0) * 2 * .pi * 220 / Float(rate)) }
    }
    func silence(_ seconds: Double) -> [Float] { Array(repeating: 0, count: Int(rate * seconds)) }
    func near(_ value: Double?, _ expected: Double, within: Double = 0.5) -> Bool {
        value.map { abs($0 - expected) <= within } ?? false
    }

    // A sine of amplitude 0.1 has a power of 0.005: −23 dB.
    let speech = tone(0.1, seconds: 2)
    check("a steady sound is as loud as its power", near(Loudness.level(speech, sampleRate: rate), -23))
    check("silence has no level, and is not moved",
          Loudness.level(silence(1), sampleRate: rate) == nil && Loudness.gain(for: nil) == 0)
    check("silence around a word does not make it quieter",
          near(Loudness.level(silence(1) + tone(0.1, seconds: 0.6) + silence(1.5), sampleRate: rate), -23))
    check("nor a quiet breath after it",
          near(Loudness.level(speech + tone(0.003, seconds: 1), sampleRate: rate), -23))
    check("a door slammed in the middle does not make the line loud",
          near(Loudness.level(tone(0.1, seconds: 1.5) + tone(0.9, seconds: 0.1) + tone(0.1, seconds: 1.5), sampleRate: rate), -23, within: 1))
    check("two channels are measured as one",
          Loudness.mono([[1, 0.5], [0, 0.5]]) == [0.5, 0.5] && Loudness.mono([[0.25]]) == [0.25])

    section("How far a recording is moved")
    check("a quiet clip is turned up to the voice", Loudness.gain(for: -33) == Loudness.target + 33)
    check("a loud one is turned down", Loudness.gain(for: -8) == Loudness.target + 8)
    check("but never more than the bounds",
          Loudness.gain(for: -70) == Loudness.largestBoost && Loudness.gain(for: 20) == -Loudness.largestCut)
}
