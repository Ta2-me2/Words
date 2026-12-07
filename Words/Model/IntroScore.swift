import Foundation

/// A sound of the introduction (F50).
nonisolated enum IntroCue: Hashable, Sendable {
    /// Wordy edges out from behind the corner: a soft, questioning two notes.
    case peek
    /// It sees the learner: a bright, quick rise.
    case surprise
    /// Out from behind the corner: a light spring.
    case hop
    /// Glad: a little run of notes upwards.
    case happy
    /// The jump to the middle.
    case whoosh
    /// The landing: a soft thump.
    case land
    /// A spark landing on the outline; several pitches, so a run of them is a tune.
    case spark(Int)
    /// The glass filling: a chord that blooms.
    case settle
    /// A letter of what Wordy says being typed.
    case tick(Int)
    /// The field or the buttons arriving under what Wordy said.
    case pop
    /// It did not understand: two notes down.
    case unsure
    /// The wordmark has formed.
    case chime

    static let sparkVariants = 5
    static let tickVariants = 4

    /// Every cue, each variant once.
    static var all: [IntroCue] {
        [.peek, .surprise, .hop, .happy, .whoosh, .land, .settle, .pop, .unsure, .chime]
            + (0 ..< sparkVariants).map { .spark($0) }
            + (0 ..< tickVariants).map { .tick($0) }
    }
}

/// The music and the sounds of the introduction, made from nothing but sine
/// waves and noise (DECISIONS п. 205): no recordings to license, nothing in
/// the bundle, and the same on every Mac.
///
/// Everything is rendered ahead, once, into plain arrays of samples, mono;
/// what plays them and adds the room's reverb is the app's (`IntroSound`).
nonisolated enum IntroScore {

    static let sampleRate = 32_000.0

    // MARK: - Notes

    /// The frequency of a MIDI note.
    static func hertz(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }

    /// D major, open and unhurried: I – vi – IV – V, each with its ninth or
    /// sixth so nothing ever quite resolves.
    static let chords: [[Int]] = [
        [50, 57, 64, 66, 73],   // Dmaj9: D3 A3 E4 F#4 C#5
        [47, 54, 57, 62, 64],   // Bm11:  B2 F#3 A3 D4 E4
        [43, 50, 54, 59, 61],   // Gmaj7#11: G2 D3 F#3 B3 C#4
        [45, 52, 59, 62, 66],   // A6sus: A2 E3 B3 D4 F#4
    ]

    /// The plucked notes over the pad: D major pentatonic, around the middle
    /// of the keyboard — high enough to be heard over the pad, low enough to
    /// stay warm rather than ring (DECISIONS п. 205: the first version's
    /// bells, two octaves up, were too bright for an ambient wash).
    static let notes: [Int] = [62, 64, 66, 69, 71, 74, 76]

    /// Seconds each chord lasts; the loop is four of them.
    static let chordLength = 5.0

    static var loopLength: Double { chordLength * Double(chords.count) }

    // MARK: - The music

    /// The background: a slow pad under soft plucked notes now and then. Loops
    /// without a seam — what rings past the end is folded back to the start.
    static func music() -> [Float] {
        let count = Int(loopLength * sampleRate)
        var out = [Double](repeating: 0, count: count)
        var random = PreludeRandom(seed: 0xD_A7_E5)

        out.withUnsafeMutableBufferPointer { buffer in
            // The pad: every chord swells in over its neighbour's tail.
            let fade = 1.8
            for (index, chord) in chords.enumerated() {
                let begin = Double(index) * chordLength - fade / 2
                let length = chordLength + fade
                for note in chord {
                    let f = hertz(note)
                    let level = note < 50 ? 0.11 : 0.075
                    add(into: buffer, at: begin, length: length) { t in
                        let envelope = raisedCosine(t, length: length, edge: fade)
                        let tone = sin(2 * .pi * f * t)
                            + 0.6 * sin(2 * .pi * f * 1.0031 * t + 1.3)
                            + 0.6 * sin(2 * .pi * f * 0.9972 * t + 2.1)
                            + 0.12 * sin(2 * .pi * f * 2 * t)
                        let shimmer = 0.85 + 0.15 * sin(2 * .pi * 0.21 * t + Double(note))
                        return tone * envelope * shimmer * level / 2.3
                    }
                }
            }

            // The plucks: one every 1.2–2.6 s, now and then two together.
            var time = 0.7
            while time < loopLength {
                let note = notes[Int(random.unit() * Double(notes.count)) % notes.count]
                let level = 0.045 + random.unit() * 0.03
                add(into: buffer, at: time, length: 3.2) { t in pluck(hertz(note), t, decay: 1.6) * level }
                if random.unit() < 0.25 {
                    let second = notes[Int(random.unit() * Double(notes.count)) % notes.count] - 12
                    add(into: buffer, at: time + 0.18, length: 3.2) { t in pluck(hertz(second), t, decay: 1.6) * level * 0.7 }
                }
                time += 1.2 + random.unit() * 1.4
            }
        }
        return normalised(out, peak: 0.55)
    }

    // MARK: - The sounds

    /// Every sound is soft-edged and low-ish: plucks rather than bells, sines
    /// rather than chirps, nothing louder than about half of full scale.
    static func render(_ cue: IntroCue) -> [Float] {
        switch cue {
        case .peek:
            return made(1.4) { t in
                (tone(hertz(57), t, decay: 3.5) + tone(hertz(62), t - 0.22, decay: 3)) * 0.18
            }

        case .surprise:
            // A small rising "oh!", then two plucks.
            var phase = 0.0
            return made(1.4) { t in
                phase += 2 * .pi * (330 + 165 * (1 - pow(1 - min(1, t / 0.16), 3))) / sampleRate
                return sin(phase) * exp(-7 * t) * attack(t, over: 0.025) * 0.14
                    + pluck(hertz(69), t - 0.08) * 0.2 + pluck(hertz(74), t - 0.17) * 0.18
            }

        case .hop:
            var phase = 0.0
            return made(0.45) { t in
                phase += 2 * .pi * (220 + 200 * min(1, t / 0.14)) / sampleRate
                return sin(phase) * exp(-11 * t) * attack(t, over: 0.015) * 0.22
            }

        case .happy:
            return made(2.0) { t in
                (pluck(hertz(62), t) + pluck(hertz(66), t - 0.11)
                    + pluck(hertz(69), t - 0.22) + pluck(hertz(74), t - 0.36) * 1.1) * 0.13
            }

        case .whoosh:
            var random = PreludeRandom(seed: 0xB10)
            var low = 0.0, band = 0.0
            return made(1.2) { t in
                // Noise through a filter that opens a little and closes: air
                // going past, not wind.
                let u = t / 1.2
                let cutoff = 200 + 1100 * sin(min(1, u * 1.1) * .pi)
                let f = 2 * sin(.pi * cutoff / sampleRate)
                let noise = random.unit() * 2 - 1
                low += f * band
                let high = noise - low - 0.7 * band
                band += f * high
                return band * sin(u * .pi) * 0.3
            }

        case .land:
            var phase = 0.0
            return made(0.6) { t in
                phase += 2 * .pi * (110 * exp(-6 * t) + 55) / sampleRate
                return sin(phase) * exp(-11 * t) * attack(t, over: 0.008) * 0.4
            }

        case .spark(let variant):
            let note = notes[(variant * 2 + 1) % notes.count]
            return made(0.9) { t in pluck(hertz(note), t, decay: 4.5) * 0.12 }

        case .settle:
            // The glass filling: a soft chord that swells and goes.
            return made(3.2) { t in
                let swell = attack(t, over: 0.5) * exp(-1.1 * t)
                let chord = [50, 57, 62, 66].reduce(0.0) { $0 + sin(2 * .pi * hertz($1) * t) }
                return chord * swell * 0.06
                    + [62, 66, 69, 73].enumerated().reduce(0.0) { sum, item in
                        sum + pluck(hertz(item.element), t - 0.08 - Double(item.offset) * 0.09, decay: 2)
                    } * 0.07
            }

        case .tick(let variant):
            // A soft tap, like a key on a quiet keyboard.
            var random = PreludeRandom(seed: 0x71C + UInt64(variant))
            var low = 0.0
            let pitch = 900 + Double(variant) * 120
            return made(0.04) { t in
                low += 0.35 * ((random.unit() * 2 - 1) - low)
                return (sin(2 * .pi * pitch * t) * 0.6 + low * 0.6)
                    * exp(-170 * t) * attack(t, over: 0.002) * 0.16
            }

        case .pop:
            var phase = 0.0
            return made(0.3) { t in
                phase += 2 * .pi * (560 - 220 * min(1, t / 0.08)) / sampleRate
                return sin(phase) * exp(-20 * t) * attack(t, over: 0.006) * 0.2
            }

        case .unsure:
            return made(1.4) { t in
                (tone(hertz(57), t, decay: 3) + tone(hertz(54), t - 0.25, decay: 3)) * 0.16
            }

        case .chime:
            // The wordmark: not a peal of bells but the pad's own chord
            // swelling up once, with a few soft plucks on top, and away.
            return made(4.5) { t in
                let swell = attack(t, over: 0.7) * exp(-0.75 * t)
                let chord = [38, 50, 57, 62, 66].reduce(0.0) { sum, note in
                    sum + sin(2 * .pi * hertz(note) * t) + 0.3 * sin(2 * .pi * hertz(note) * 1.003 * t)
                }
                let plucks = [62, 66, 69, 74].enumerated().reduce(0.0) { sum, item in
                    sum + pluck(hertz(item.element), t - 0.25 - Double(item.offset) * 0.16, decay: 1.4)
                }
                return chord * swell * 0.05 + plucks * 0.08
            }
        }
    }

    // MARK: - Pieces

    /// A soft plucked note — a kalimba or a felted piano rather than a bell:
    /// the note itself, a little of its octave and a trace of the fifth above
    /// that, all harmonic, so nothing rings; and a soft start.
    static func pluck(_ f: Double, _ t: Double, decay: Double = 2.2) -> Double {
        guard t >= 0 else { return 0 }
        return attack(t, over: 0.012)
            * (sin(2 * .pi * f * t) * exp(-decay * t)
               + 0.16 * sin(2 * .pi * f * 2 * t) * exp(-decay * 2 * t)
               + 0.04 * sin(2 * .pi * f * 3 * t) * exp(-decay * 3 * t))
    }

    /// A rounder note: a sine with a soft octave, for the questioning sounds.
    static func tone(_ f: Double, _ t: Double, decay: Double) -> Double {
        guard t >= 0 else { return 0 }
        return attack(t, over: 0.02) * exp(-decay * t)
            * (sin(2 * .pi * f * t) + 0.25 * sin(2 * .pi * f * 2 * t))
    }

    /// Rises from silence over `over` seconds, so no sound starts with a click.
    static func attack(_ t: Double, over: Double = 0.01) -> Double {
        guard t > 0 else { return 0 }
        return t >= over ? 1 : 0.5 - 0.5 * cos(.pi * t / over)
    }

    /// 0 → 1 → 0 with `edge` seconds of cosine at each end.
    static func raisedCosine(_ t: Double, length: Double, edge: Double) -> Double {
        if t <= 0 || t >= length { return 0 }
        if t < edge { return 0.5 - 0.5 * cos(.pi * t / edge) }
        if t > length - edge { return 0.5 - 0.5 * cos(.pi * (length - t) / edge) }
        return 1
    }

    /// Adds a sound starting at `begin` seconds, wrapping round the end of the buffer.
    private static func add(into buffer: UnsafeMutableBufferPointer<Double>, at begin: Double, length: Double,
                            _ sample: (Double) -> Double) {
        let count = buffer.count
        let first = Int((begin * sampleRate).rounded())
        let samples = Int(length * sampleRate)
        for i in 0 ..< samples {
            var index = (first + i) % count
            if index < 0 { index += count }
            buffer[index] += sample(Double(i) / sampleRate)
        }
    }

    /// A sound `length` seconds long, its last 30 ms faded so it ends in silence.
    private static func made(_ length: Double, _ sample: (Double) -> Double) -> [Float] {
        let count = Int(length * sampleRate)
        let tail = Int(0.03 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        out.withUnsafeMutableBufferPointer { buffer in
            for i in 0 ..< count {
                var value = sample(Double(i) / sampleRate)
                if i >= count - tail { value *= Double(count - i) / Double(tail) }
                buffer[i] = Float(max(-1, min(1, value)))
            }
        }
        return out
    }

    private static func normalised(_ samples: [Double], peak: Double) -> [Float] {
        let loudest = samples.reduce(0) { max($0, abs($1)) }
        let gain = loudest > 0 ? peak / loudest : 0
        return samples.map { Float($0 * gain) }
    }
}
