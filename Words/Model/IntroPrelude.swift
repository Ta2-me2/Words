import Foundation

// The first seconds of a first launch, before there is a window (F50): Wordy
// peeks out from behind the top right corner of the screen, looks round to see
// who is there, sees the learner and is surprised, hops out to be seen whole,
// is glad, jumps to the middle of the screen and draws the window round itself
// out of sparks. Only numbers and shapes live here, so that every moment of it
// can be checked without a screen.

/// What is happening at a moment of the prelude.
nonisolated enum PreludePhase: Int, CaseIterable, Comparable, Sendable {
    /// Half of Wordy edges out from behind the right edge, by the top corner,
    /// and looks into the screen: who is there?
    case peeking
    /// It sees the learner: a start of surprise.
    case noticing
    /// It hops out sideways, far enough to be seen whole.
    case hoppingOut
    /// Glad: a crouch, a hop, eyes as arcs.
    case rejoicing
    /// One big jump down to the middle of the screen.
    case jumping
    /// Sparks leave it and trace the window's outline.
    case tracing
    /// The glass fills from Wordy out to the edges.
    case filling
    /// The real window takes over from the drawn one.
    case handingOff
    /// Nothing left to draw.
    case over

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// How Wordy looks while it lasts.
    var wordy: WordyState {
        switch self {
        case .peeking: .thinking      // eyes up and to the left: into the screen
        case .noticing, .hoppingOut: .rest
        case .rejoicing: .happy
        case .jumping: .rest
        case .tracing: .talking
        case .filling, .handingOff, .over: .rest
        }
    }
}

/// When each part of the prelude starts and ends, in seconds from the start.
nonisolated enum PreludeTimeline {

    /// The start of each phase, in order; `over` starts at `total`.
    static let starts: [PreludePhase: Double] = [
        .peeking: 0,
        .noticing: 2.3,
        .hoppingOut: 2.85,
        .rejoicing: 3.45,
        .jumping: 5.2,
        .tracing: 6.15,
        .filling: 7.7,
        .handingOff: 8.45,
        .over: 8.9,
    ]

    static var total: Double { start(of: .over) }

    static func start(of phase: PreludePhase) -> Double { starts[phase] ?? 0 }

    static func end(of phase: PreludePhase) -> Double {
        guard let next = PreludePhase(rawValue: phase.rawValue + 1) else { return total }
        return start(of: next)
    }

    static func phase(at t: Double) -> PreludePhase {
        PreludePhase.allCases.last { start(of: $0) <= t } ?? .peeking
    }

    /// How far through `phase` the moment `t` is, 0 before it and 1 after.
    static func progress(of phase: PreludePhase, at t: Double) -> Double {
        let from = start(of: phase), to = end(of: phase)
        guard to > from else { return t >= from ? 1 : 0 }
        return min(1, max(0, (t - from) / (to - from)))
    }

    /// Where a click or Escape jumps to: straight to the window, so a skipped
    /// prelude still ends the way an unskipped one does.
    static func skipped(from t: Double) -> Double {
        max(t, start(of: .handingOff))
    }

    // MARK: - The outline

    /// After the tracing starts, the first sparks are this long on their way
    /// before the line starts growing under them.
    static let traceLead = 0.38
    /// How long the line takes from the top of the window to the bottom.
    static let traceLength = 1.05

    /// How much of each half of the outline is drawn at `t`, 0…1.
    static func traced(at t: Double) -> Double {
        let local = (t - start(of: .tracing) - traceLead) / traceLength
        return easeInOut(min(1, max(0, local)))
    }

    /// When the line reaches `s` (0…1 along a half of the outline).
    static func reaches(_ s: Double) -> Double {
        start(of: .tracing) + traceLead + inverseEaseInOut(min(1, max(0, s))) * traceLength
    }

    /// How much of the glass is filled at `t`, 0…1.
    static func filled(at t: Double) -> Double {
        easeInOut(progress(of: .filling, at: t))
    }

    // MARK: - Sounds

    /// The sounds, by when they start. The sparks' ticks are spread over the
    /// tracing, so the outline is heard being drawn.
    static var cues: [(time: Double, cue: IntroCue)] {
        var list: [(Double, IntroCue)] = [
            (start(of: .peeking) + 0.35, .peek),
            (start(of: .noticing) + 0.05, .surprise),
            (start(of: .hoppingOut) + 0.05, .hop),
            (start(of: .rejoicing) + 0.3, .happy),
            (start(of: .jumping), .whoosh),
            (start(of: .jumping) + PreludeMoves.jumpAir * (end(of: .jumping) - start(of: .jumping)), .land),
            (start(of: .filling) - 0.1, .settle),
        ]
        let sparks = 9
        for index in 0 ..< sparks {
            let s = Double(index) / Double(sparks - 1)
            list.append((reaches(s * 0.96), .spark(index % IntroCue.sparkVariants)))
        }
        return list.sorted { $0.0 < $1.0 }
    }

    // MARK: - Easing

    static func easeInOut(_ x: Double) -> Double {
        let x = min(1, max(0, x))
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    /// The `x` for which `easeInOut(x) == y`.
    static func inverseEaseInOut(_ y: Double) -> Double {
        let y = min(1, max(0, y))
        return y < 0.5 ? cbrt(y / 4) : 1 - cbrt(2 * (1 - y)) / 2
    }

    static func easeOut(_ x: Double) -> Double {
        let x = min(1, max(0, x))
        return 1 - pow(1 - x, 3)
    }
}

/// Where Wordy is, how big, how it leans and how squashed, at every moment
/// before the window — worked out from the screen it is on and the place in
/// the window it has to end up at.
nonisolated struct PreludeMoves: Equatable, Sendable {
    /// The part of the screen that can be drawn on (no menu bar, no Dock), in
    /// the overlay's own points, y downwards.
    var screen: PlaneRect
    /// Where Wordy stands in the window once it is there.
    var to: PlanePoint
    /// Its size in the window.
    var size: Double

    /// Its size before the jump, as a part of its size in the window.
    static let cornerScale = 0.8
    /// The part of the jump spent in the air; the rest is the landing.
    static let jumpAir = 0.8

    /// One frame of it.
    struct Frame: Equatable, Sendable {
        var point: PlanePoint
        var scale: Double
        /// Degrees, clockwise.
        var lean: Double
        /// Wider and shorter above zero, as `Pose.squash`.
        var squash: Double
        var opacity: Double
    }

    private var cornerSize: Double { size * Self.cornerScale }

    /// Its height, from the body's proportions.
    private var cornerHeight: Double { cornerSize * 0.85 }

    /// Out of sight, just past the right edge by the top corner.
    var hidden: PlanePoint {
        PlanePoint(x: Double(screen.maxX) + cornerSize * 0.62, y: Double(screen.minY) + cornerHeight * 0.7)
    }

    /// The first look: one eye round the edge.
    var glimpse: PlanePoint {
        PlanePoint(x: Double(screen.maxX) + cornerSize * 0.2, y: Double(screen.minY) + cornerHeight * 0.7)
    }

    /// The longer look: both eyes and most of the face, still behind the edge.
    var peek: PlanePoint {
        PlanePoint(x: Double(screen.maxX) + cornerSize * 0.02, y: Double(screen.minY) + cornerHeight * 0.7)
    }

    /// Out from behind the corner, the whole of it on the screen.
    var perch: PlanePoint {
        PlanePoint(x: Double(screen.maxX) - cornerSize * 0.85, y: Double(screen.minY) + cornerHeight * 1.05)
    }

    func frame(at t: Double) -> Frame {
        let T = PreludeTimeline.self
        switch T.phase(at: t) {
        case .peeking:
            // In twice: a quick glance with one eye, a pause, a longer look.
            let p = T.progress(of: .peeking, at: t)
            let first = T.easeOut(min(1, p / 0.22))
            let second = T.easeInOut(min(1, max(0, (p - 0.5) / 0.28)))
            let x = Double(hidden.x) + (Double(glimpse.x) - Double(hidden.x)) * first
                + (Double(peek.x) - Double(glimpse.x)) * second
            // Leaning out from behind the edge, a little more as it looks longer.
            let lean = -10 - 6 * second
            return Frame(point: PlanePoint(x: x, y: Double(peek.y)), scale: Self.cornerScale,
                         lean: lean, squash: 0, opacity: 1)

        case .noticing:
            // A start: up and narrower for an instant, then back.
            let p = T.progress(of: .noticing, at: t)
            let jolt = sin(min(1, p / 0.45) * .pi)
            return Frame(point: PlanePoint(x: Double(peek.x), y: Double(peek.y) - 10 * jolt),
                         scale: Self.cornerScale, lean: -16 + 10 * T.easeOut(p),
                         squash: -0.09 * jolt, opacity: 1)

        case .hoppingOut:
            let p = T.progress(of: .hoppingOut, at: t)
            let u = T.easeInOut(p)
            let x = Double(peek.x) + (Double(perch.x) - Double(peek.x)) * u
            let y = Double(peek.y) + (Double(perch.y) - Double(peek.y)) * u - sin(p * .pi) * cornerHeight * 0.55
            let squash = p < 0.12 ? 0.1 * (p / 0.12) : (p > 0.85 ? 0.12 * sin((p - 0.85) / 0.15 * .pi) : -0.05)
            return Frame(point: PlanePoint(x: x, y: y), scale: Self.cornerScale,
                         lean: -6 * (1 - p) + 4 * sin(p * .pi), squash: squash, opacity: 1)

        case .rejoicing:
            // `happy` does the hopping itself; it stands where it landed.
            return Frame(point: perch, scale: Self.cornerScale, lean: 0, squash: 0, opacity: 1)

        case .jumping:
            let p = T.progress(of: .jumping, at: t)
            let air = min(1, p / Self.jumpAir)
            let land = max(0, (p - Self.jumpAir) / (1 - Self.jumpAir))
            // Across steadily, up and down as a thrown thing does.
            let x = Double(perch.x) + (Double(to.x) - Double(perch.x)) * T.easeInOut(air)
            let straight = Double(perch.y) + (Double(to.y) - Double(perch.y)) * air
            let height = max(80, min(220, abs(Double(to.y) - Double(perch.y)) * 0.6))
            let y = straight - 4 * height * air * (1 - air)
            let scale = Self.cornerScale + (1 - Self.cornerScale) * T.easeInOut(air)
            // Crouched on take-off, stretched in the air, squashed on landing.
            var squash = air < 0.1 ? 0.14 * (1 - air / 0.1) : -0.08 * sin(air * .pi)
            if land > 0 { squash = 0.16 * exp(-5 * land) * cos(3 * .pi * land) }
            let lean = land > 0 ? 0 : -14 * sin(air * .pi)
            return Frame(point: PlanePoint(x: x, y: y), scale: scale, lean: lean, squash: squash, opacity: 1)

        case .tracing, .filling, .handingOff, .over:
            return Frame(point: to, scale: 1, lean: 0, squash: 0, opacity: 1)
        }
    }
}

/// The outline of the window, walked as two halves from the middle of the top
/// to the middle of the bottom — the right half clockwise, the left half its
/// mirror. Coordinates are a screen's as SwiftUI draws it: y grows downwards.
nonisolated struct PreludeOutline: Equatable, Sendable {
    var rect: PlaneRect
    var radius: Double

    enum Side: Sendable { case left, right }

    private var r: Double { Double(min(radius, rect.width / 2, rect.height / 2)) }
    private var halfTop: Double { Double(rect.width) / 2 - r }
    private var straightSide: Double { Double(rect.height) - 2 * r }
    private var corner: Double { .pi * r / 2 }

    /// The length of one half.
    var halfLength: Double { 2 * halfTop + straightSide + 2 * corner }

    /// The point `s` of the way along one half (0 the top middle, 1 the bottom middle).
    func point(_ side: Side, at s: Double) -> PlanePoint {
        let right = rightPoint(at: min(1, max(0, s)) * halfLength)
        switch side {
        case .right: return right
        case .left: return PlanePoint(x: rect.midX * 2 - right.x, y: right.y)
        }
    }

    private func rightPoint(at d: Double) -> PlanePoint {
        let minX = Double(rect.minX), maxX = Double(rect.maxX)
        let minY = Double(rect.minY), maxY = Double(rect.maxY), midX = Double(rect.midX)
        var d = d
        if d <= halfTop { return PlanePoint(x: midX + d, y: minY) }
        d -= halfTop
        if d <= corner {
            let angle = -Double.pi / 2 + d / max(r, 0.0001)
            return PlanePoint(x: maxX - r + cos(angle) * r, y: minY + r + sin(angle) * r)
        }
        d -= corner
        if d <= straightSide { return PlanePoint(x: maxX, y: minY + r + d) }
        d -= straightSide
        if d <= corner {
            let angle = d / max(r, 0.0001)
            return PlanePoint(x: maxX - r + cos(angle) * r, y: maxY - r + sin(angle) * r)
        }
        d -= corner
        return PlanePoint(x: maxX - r - min(d, halfTop), y: maxY)
    }

    /// The first `s` of one half as points close enough together to draw as a line.
    func trail(_ side: Side, to s: Double, every step: Double = 6) -> [PlanePoint] {
        let s = min(1, max(0, s))
        guard s > 0 else { return [] }
        let count = max(2, Int((halfLength * s / step).rounded(.up)))
        return (0 ... count).map { point(side, at: s * Double($0) / Double(count)) }
    }
}

/// One spark on its way from Wordy to a place on the outline.
nonisolated struct PreludeSpark: Equatable, Sendable {
    var side: PreludeOutline.Side
    /// Where on its half of the outline it lands, 0…1.
    var along: Double
    /// Where in Wordy it leaves from, in a unit square of its body; also what
    /// colour it is.
    var origin: PlanePoint
    var leaves: Double
    var lands: Double
    /// How far off the straight line it bows, in points.
    var bow: Double
    var radius: Double

    /// How long a spark stays lit on the line after it lands.
    static let glow = 0.45

    /// Where it is and how bright at `t`, given where Wordy and the outline
    /// are; nil while it has not left or has gone out.
    func place(at t: Double, from wordy: PlanePoint, wordySize: Double, outline: PreludeOutline) -> (point: PlanePoint, brightness: Double)? {
        guard t >= leaves, t <= lands + Self.glow else { return nil }
        let target = outline.point(side, at: along)
        let start = PlanePoint(
            x: Double(wordy.x) + (Double(origin.x) - 0.5) * wordySize,
            y: Double(wordy.y) + (Double(origin.y) - 0.5) * wordySize * 0.85
        )
        if t >= lands {
            let fade = 1 - (t - lands) / Self.glow
            return (target, fade * fade)
        }
        let u = (t - leaves) / (lands - leaves)
        // Quick away, slow in: it arrives like something with weight.
        let eased = 1 - pow(1 - u, 3)
        let dx = Double(target.x - start.x), dy = Double(target.y - start.y)
        let length = max(1, hypot(dx, dy))
        let arc = sin(u * .pi) * bow
        return (
            PlanePoint(x: Double(start.x) + dx * eased - dy / length * arc,
                    y: Double(start.y) + dy * eased + dx / length * arc),
            min(1, u * 4)
        )
    }

    /// The sparks of one prelude: the same every time, so what is tuned is
    /// what everybody sees.
    static func all(count: Int = 240) -> [PreludeSpark] {
        var random = PreludeRandom(seed: 0x51A7_C0DE)
        return (0 ..< count).map { index in
            let side: PreludeOutline.Side = index.isMultiple(of: 2) ? .right : .left
            let along = min(1, max(0, (Double(index / 2) + random.unit()) / Double(count / 2)))
            // Inside an ellipse a little smaller than the body.
            var origin = PlanePoint(x: 0.5, y: 0.5)
            for _ in 0 ..< 16 {
                let x = random.unit(), y = random.unit()
                if pow((x - 0.5) / 0.42, 2) + pow((y - 0.5) / 0.38, 2) <= 1 {
                    origin = PlanePoint(x: x, y: y)
                    break
                }
            }
            let lands = PreludeTimeline.reaches(along) + (random.unit() - 0.5) * 0.08
            let travel = 0.30 + random.unit() * 0.16
            return PreludeSpark(
                side: side,
                along: along,
                origin: origin,
                leaves: max(PreludeTimeline.start(of: .tracing), lands - travel),
                lands: lands,
                bow: (random.unit() - 0.5) * 140,
                radius: 1.4 + random.unit() * 1.6
            )
        }
    }
}

/// A small repeatable generator (SplitMix64).
nonisolated struct PreludeRandom: Sendable {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

/// How a line of Wordy's is typed out in the introduction (F50): the title at
/// the pace of somebody saying it, a breath, then the detail quicker.
nonisolated enum IntroTyping {
    /// Letters a second.
    static let titleRate = 24.0
    static let detailRate = 45.0
    /// Seconds between the title and the detail.
    static let breath = 0.3
    /// Seconds before the first letter, while the cloud opens.
    static let lead = 0.35

    /// How many letters of the title and of the detail are shown `t` seconds
    /// after the line appeared.
    static func shown(title: Int, detail: Int, at t: Double) -> (title: Int, detail: Int) {
        let typing = max(0, t - lead)
        let titleTime = Double(title) / titleRate
        let first = min(title, Int((typing * titleRate).rounded(.down)))
        let second = typing <= titleTime + breath
            ? 0
            : min(detail, Int(((typing - titleTime - breath) * detailRate).rounded(.down)))
        return (first, second)
    }

    /// Seconds until the whole line is shown.
    static func duration(title: Int, detail: Int) -> Double {
        lead + Double(title) / titleRate + (detail > 0 ? breath + Double(detail) / detailRate : 0)
    }
}

/// One of the marks that pop up round Wordy before the window: question marks
/// while it peeks and looks round, exclamation marks when it sees who is
/// there. Several, one after another, on the side of it that is on the screen.
nonisolated struct PreludeMark: Equatable, Sendable {
    enum Kind: Sendable { case question, exclamation }

    var kind: Kind
    /// Degrees from straight up; negative is to the left, towards the screen.
    var angle: Double
    /// From Wordy's centre, as a part of its size.
    var distance: Double
    var appears: Double
    var vanishes: Double
    /// Points, at Wordy's size in the window.
    var size: Double
    /// Degrees it leans.
    var tilt: Double

    /// How long it takes to pop up, and to go.
    static let popping = 0.24
    static let going = 0.18

    /// Where it stands, from Wordy's centre, for a Wordy of `size` points.
    func offset(wordySize size: Double) -> PlanePoint {
        let radians = angle * .pi / 180
        return PlanePoint(x: sin(radians) * distance * size, y: -cos(radians) * distance * size)
    }

    /// How big and how solid it is at `t`, and how far it has floated up;
    /// nil while it is not there.
    func look(at t: Double) -> (scale: Double, opacity: Double, lift: Double)? {
        guard t >= appears, t <= vanishes + Self.going else { return nil }
        let local = t - appears
        // Up past its size and back, like something that has just occurred to it.
        // Up past its size and back down to it, like something that has just
        // occurred to it: 0 → 1.25 → 1.
        let p = min(1, local / Self.popping)
        var scale = p < 0.6 ? 1.25 * PreludeTimeline.easeOut(p / 0.6) : 1.25 - 0.25 * PreludeTimeline.easeInOut((p - 0.6) / 0.4)
        var opacity = min(1, local / 0.08)
        if t > vanishes {
            let gone = (t - vanishes) / Self.going
            scale *= 1 - 0.5 * gone
            opacity *= 1 - gone
        }
        let lift = sin(local * 4 + angle) * 3 + local * 4
        return (scale, max(0, opacity), lift)
    }

    /// Four question marks while it looks round, four exclamation marks when
    /// it sees the learner — fast, but one at a time.
    static let all: [PreludeMark] = {
        let T = PreludeTimeline.self
        let questions: [(Double, Double, Double, Double)] = [
            (-38, 0.66, 30, -12), (-80, 0.70, 24, 8), (-8, 0.70, 26, 10), (-122, 0.66, 20, -6),
        ]
        let exclamations: [(Double, Double, Double, Double)] = [
            (-20, 0.72, 36, -8), (-62, 0.74, 30, 10), (-104, 0.70, 28, -10), (-6, 0.76, 26, 12),
        ]
        let asked = T.start(of: .peeking) + 1.15
        let noticed = T.start(of: .noticing) + 0.04
        return questions.enumerated().map { index, mark in
            PreludeMark(kind: .question, angle: mark.0, distance: mark.1,
                        appears: asked + Double(index) * 0.17, vanishes: T.start(of: .noticing),
                        size: mark.2, tilt: mark.3)
        } + exclamations.enumerated().map { index, mark in
            PreludeMark(kind: .exclamation, angle: mark.0, distance: mark.1,
                        appears: noticed + Double(index) * 0.09, vanishes: T.start(of: .hoppingOut) + 0.4,
                        size: mark.2, tilt: mark.3)
        }
    }()
}
