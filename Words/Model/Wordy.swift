import Foundation

// Wordy's states, poses and motion. Numbers only — no window, no drawing — so
// everything here is checked without one. The picture is `WordyView`'s.

/// A direction, as fractions of how far the pupil may travel.
nonisolated struct WordyVector: Equatable, Sendable {
    var x = 0.0
    var y = 0.0
}

nonisolated enum WordyState: String, CaseIterable, Identifiable, Sendable {
    case rest, thinking, talking, happy, sympathy, greeting, sleeping, error
    /// No engine can answer. Looks like `error`; the text beside it tells them apart.
    case noModel

    var id: Self { self }

    var pose: Pose {
        switch self {
        case .rest:
            Pose()
        case .thinking:
            Pose(eyeOpen: 0.95, lid: 0.07, gaze: WordyVector(x: -0.75, y: -0.8), tilt: -5,
                 squash: -0.03, bob: 3, breath: 2.6)
        case .talking:
            Pose(gaze: WordyVector(x: 0, y: 0.05), bob: 3, breath: 3.0)
        case .happy:
            Pose(scale: 1.02)
        case .sympathy:
            Pose(lid: 0.3, lidSlant: 16, gaze: WordyVector(x: 0, y: 0.35), tilt: 6, squash: 0.04,
                 bob: 2, breath: 4.6, scale: 0.98)
        case .greeting:
            Pose()
        case .sleeping:
            Pose(eyeOpen: 1, closed: 1, tilt: -3, squash: 0.07, bob: 1.5, breath: 5.2, scale: 0.96)
        case .error, .noModel:
            Pose(eyeOpen: 1.12, gaze: WordyVector(x: 0.55, y: -0.5), tilt: 8, squash: -0.03,
                 bob: 3, breath: 3.2)
        }
    }

    /// How Wordy looks beside a row of the chat it wrote: a problem is an
    /// error, an answer not yet begun is thinking, anything else is rest.
    /// Rows of a chat are drawn still, so this is a pose, not an animation.
    static func forAnswerRow(text: String, isProblem: Bool) -> WordyState {
        if isProblem { return .error }
        return text.isEmpty ? .thinking : .rest
    }

    /// A reaction that plays once and goes back to whatever Wordy was.
    var isOneShot: Bool {
        switch self {
        case .happy, .sympathy, .greeting: true
        default: false
        }
    }

    /// Seconds one round of the reaction lasts (the cycle length in `Motion.at`).
    var duration: Double? {
        switch self {
        case .happy: 2.6
        case .sympathy: 3.4
        case .greeting: 3.2
        default: nil
        }
    }

    /// The states Wordy may move to from this one. Asleep it is woken first
    /// (rest); while it thinks or talks, no reaction and no sleep.
    var allowedNext: Set<WordyState> {
        switch self {
        case .rest:
            [.thinking, .talking, .happy, .sympathy, .greeting, .sleeping, .error, .noModel]
        case .thinking:
            [.talking, .rest, .error, .noModel]
        case .talking:
            [.thinking, .rest, .error, .noModel]
        case .happy:
            [.rest, .thinking, .talking, .error, .noModel, .sympathy, .greeting]
        case .sympathy:
            [.rest, .thinking, .talking, .error, .noModel, .happy, .greeting]
        case .greeting:
            [.rest, .thinking, .talking, .error, .noModel, .happy, .sympathy]
        case .sleeping:
            [.rest, .thinking, .talking, .error, .noModel, .happy, .sympathy, .greeting]
        case .error:
            [.rest, .thinking, .talking, .noModel, .happy, .sympathy, .greeting]
        case .noModel:
            [.rest, .thinking, .talking, .error, .happy, .sympathy, .greeting]
        }
    }
}

/// Everything the face and body are drawn from, for one state. Motion that
/// belongs to a state (a hop, a nod, talking) is added on top in `Motion`.
nonisolated struct Pose: Equatable, Sendable {
    var eyeOpen = 1.0
    /// How far the upper lid has come down, 0…1.
    var lid = 0.0
    /// Degrees the lid droops towards the outer corners: the sad, soft look.
    var lidSlant = 0.0
    /// Eyes closed into two happy upward arcs.
    var happiness = 0.0
    /// Eyes closed into two relaxed lines.
    var closed = 0.0
    var gaze = WordyVector()
    /// Degrees.
    var tilt = 0.0
    /// Wider and shorter above zero.
    var squash = 0.0
    /// Points of rise and fall at 300 pt.
    var bob = 5.0
    /// Seconds per breath.
    var breath = 3.4
    var scale = 1.0

    static func between(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return Pose(
            eyeOpen: mix(a.eyeOpen, b.eyeOpen), lid: mix(a.lid, b.lid), lidSlant: mix(a.lidSlant, b.lidSlant),
            happiness: mix(a.happiness, b.happiness), closed: mix(a.closed, b.closed),
            gaze: WordyVector(x: mix(a.gaze.x, b.gaze.x), y: mix(a.gaze.y, b.gaze.y)),
            tilt: mix(a.tilt, b.tilt), squash: mix(a.squash, b.squash), bob: mix(a.bob, b.bob),
            breath: mix(a.breath, b.breath), scale: mix(a.scale, b.scale)
        )
    }
}

/// Motion on top of the pose: what the clock and the state's own action add.
nonisolated struct Motion: Equatable, Sendable {
    var rise = 0.0        // fraction of body width
    var squash = 0.0
    var tilt = 0.0        // degrees
    var swell = 0.0
    var blink = 0.0       // 0 open … 1 shut
    var happiness = 0.0
    var gaze = WordyVector()

    /// Two motions mixed. A change of state mixes the old state's motion into
    /// the new one's rather than mixing their rhythms: the breath is
    /// `sin(clock / period)`, and easing the period while the clock is large
    /// spins the phase round many times in a fraction of a second — Wordy
    /// shook up and down on every change.
    static func between(_ a: Motion, _ b: Motion, _ t: Double) -> Motion {
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return Motion(
            rise: mix(a.rise, b.rise), squash: mix(a.squash, b.squash), tilt: mix(a.tilt, b.tilt),
            swell: mix(a.swell, b.swell), blink: max(a.blink, b.blink), happiness: mix(a.happiness, b.happiness),
            gaze: WordyVector(x: mix(a.gaze.x, b.gaze.x), y: mix(a.gaze.y, b.gaze.y))
        )
    }

    /// - Parameters:
    ///   - clock: seconds, any origin.
    ///   - since: seconds since the state began.
    ///   - pose: the state's own pose, never one eased between two states,
    ///     so its rhythm stays fixed.
    ///   - still: "Reduce Motion": no motion at all.
    static func at(clock: Double, since: Double, state: WordyState, pose: Pose, still: Bool) -> Motion {
        var m = Motion()
        if still { return m }

        // Breathing and bobbing.
        let breath = sin(2 * .pi * clock / pose.breath)
        m.swell = 0.012 * breath
        m.rise = pose.bob / 300 * (0.5 + 0.5 * sin(2 * .pi * clock / (pose.breath * 1.3)))
        m.squash = -0.012 * breath

        // Blinks: one every 3–6 s, at a time picked from the interval number.
        let interval = 4.2
        let n = floor(clock / interval)
        let at = n * interval + 0.4 + 2.8 * noise(n)
        let d = clock - at
        if d >= 0 && d < 0.16 { m.blink = sin(.pi * d / 0.16) }

        // The eyes wander a little, as eyes do.
        m.gaze = WordyVector(x: 0.12 * sin(clock * 0.37) + 0.05 * sin(clock * 1.3),
                             y: 0.08 * sin(clock * 0.29 + 1))

        switch state {
        case .rest, .sleeping:
            break
        case .thinking:
            m.tilt += 1.5 * sin(2 * .pi * clock / 4.5)
            m.gaze.x += 0.15 * sin(clock * 0.8)
        case .talking:
            // Syllables: quick pulses whose size wanders, with gaps between "words".
            let syllable = abs(sin(2 * .pi * 3.1 * clock))
            let word = max(0, sin(2 * .pi * 0.55 * clock) + 0.35)
            let size = 0.6 + 0.4 * noise(floor(clock * 3.1))
            m.squash += 0.045 * syllable * word * size
            m.rise += 0.01 * syllable * word
            m.tilt += 2.0 * sin(2 * .pi * 0.7 * clock)
        case .happy:
            let t = since.truncatingRemainder(dividingBy: 2.6)
            if t < 0.25 {                                  // crouch
                m.squash += 0.12 * ease(t / 0.25)
            } else if t < 0.75 {                           // hop
                let u = (t - 0.25) / 0.5
                m.rise += 0.16 * sin(.pi * u)
                m.squash += u < 0.2 ? 0.12 - 0.3 * u / 0.2 * 0.6 : -0.06 * (1 - u)
            } else if t < 1.6 {                            // land and wobble
                let u = (t - 0.75) / 0.85
                m.squash += 0.1 * exp(-4 * u) * cos(3 * .pi * u)
            }
            m.happiness = window(t, from: 0.2, to: 1.7, fade: 0.15)
        case .greeting:
            let t = since.truncatingRemainder(dividingBy: 3.2)
            if t < 0.5 {
                let u = t / 0.5
                m.rise += 0.1 * sin(.pi * u)
                m.squash += -0.05 * sin(.pi * u)
            } else if t < 1.9 {
                let u = (t - 0.5) / 1.4
                m.tilt += 8 * sin(2 * .pi * 2.2 * u) * (1 - u)
                m.squash += 0.03 * abs(sin(2 * .pi * 2.2 * u)) * (1 - u)
            }
            m.happiness = window(t, from: 0.55, to: 1.9, fade: 0.15)
        case .sympathy:
            let t = since.truncatingRemainder(dividingBy: 3.4)
            if t > 0.4 && t < 1.6 {                        // a slow nod
                let u = (t - 0.4) / 1.2
                m.rise -= 0.025 * sin(.pi * u)
                m.squash += 0.04 * sin(.pi * u)
            }
        case .error, .noModel:
            m.tilt += 2 * sin(2 * .pi * clock / 3.0)
        }
        return m
    }

    static func noise(_ n: Double) -> Double {
        let x = sin(n * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }

    static func ease(_ t: Double) -> Double { let x = min(max(t, 0), 1); return x * x * (3 - 2 * x) }

    static func window(_ t: Double, from: Double, to: Double, fade: Double) -> Double {
        min(ease((t - from) / fade), ease((to - t) / fade))
    }
}

/// A change of state, played out: the pose eased from the old one, and the old
/// state's motion mixed into the new one's while it settles.
nonisolated struct WordyTransition: Equatable, Sendable {
    /// Seconds a change of state takes.
    static let settling = 0.6

    private(set) var state: WordyState
    private(set) var changedAt: Double
    private(set) var previous: Pose
    private(set) var previousState: WordyState
    private(set) var previousChangedAt: Double

    init(state: WordyState, at clock: Double) {
        self.state = state
        self.changedAt = clock
        self.previous = state.pose
        self.previousState = state
        self.previousChangedAt = clock
    }

    mutating func change(to new: WordyState, at clock: Double) {
        guard new != state else { return }
        let t = Motion.ease(min((clock - changedAt) / Self.settling, 1))
        previous = Pose.between(previous, state.pose, t)
        previousState = state
        previousChangedAt = changedAt
        changedAt = clock
        state = new
    }

    func frame(at clock: Double, still: Bool) -> (pose: Pose, motion: Motion) {
        if still { return (state.pose, Motion()) }
        let t = Motion.ease(min((clock - changedAt) / Self.settling, 1))
        let pose = Pose.between(previous, state.pose, t)
        let current = Motion.at(clock: clock, since: clock - changedAt, state: state, pose: state.pose, still: false)
        guard t < 1 else { return (pose, current) }
        let old = Motion.at(clock: clock, since: clock - previousChangedAt, state: previousState,
                            pose: previousState.pose, still: false)
        return (pose, Motion.between(old, current, t))
    }
}

/// What the AI layer says Wordy is doing, apart from any reaction.
nonisolated enum WordyLayer: Equatable, Sendable {
    case idle, thinking, talking, failed, noModel

    var isBusy: Bool { self == .thinking || self == .talking }

    /// Before any conversation: only whether an engine can answer at all.
    init(readiness: AIReadiness) {
        self.init(readiness: readiness, isResponding: false, answerSoFar: "", failure: nil)
    }

    init(readiness: AIReadiness, isResponding: Bool, answerSoFar: String, failure: AIFailure?) {
        if readiness != .ready {
            self = .noModel
        } else if isResponding {
            self = answerSoFar.isEmpty ? .thinking : .talking
        } else if failure != nil {
            self = .failed
        } else {
            self = .idle
        }
    }
}

/// Which state Wordy is in. From the top: thinking or talking, a reaction
/// still playing, a failure or no engine, asleep, rest. A reaction that ends
/// falls back to the base state under it.
nonisolated struct WordyMind: Equatable, Sendable {
    private(set) var layer: WordyLayer = .idle
    private(set) var reaction: WordyState?
    private(set) var reactionAt = 0.0
    private(set) var asleep = false

    mutating func setLayer(_ layer: WordyLayer) {
        self.layer = layer
        if layer != .idle { asleep = false }
        if layer.isBusy { reaction = nil }
    }

    /// False when the reaction is refused: not a reaction, the AI is busy, or
    /// it is already playing.
    @discardableResult
    mutating func react(_ state: WordyState, at clock: Double) -> Bool {
        guard state.isOneShot, !layer.isBusy, self.state(at: clock) != state else { return false }
        reaction = state
        reactionAt = clock
        asleep = false
        return true
    }

    /// Only from rest.
    @discardableResult
    mutating func sleep(at clock: Double) -> Bool {
        guard state(at: clock) == .rest else { return false }
        asleep = true
        return true
    }

    mutating func wake() { asleep = false }

    func state(at clock: Double) -> WordyState {
        switch layer {
        case .thinking: return .thinking
        case .talking: return .talking
        default: break
        }
        if let reaction, let duration = reaction.duration, clock < reactionAt + duration { return reaction }
        switch layer {
        case .failed: return .error
        case .noModel: return .noModel
        default: break
        }
        return asleep ? .sleeping : .rest
    }

    /// When the reaction now playing ends; nil if none is.
    func nextChange(after clock: Double) -> Double? {
        guard let reaction, let duration = reaction.duration else { return nil }
        let end = reactionAt + duration
        return end > clock ? end : nil
    }
}
