import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// Stage 8b spike: Wordy as one picture of its body (docs/wordy/wordy-body.png)
// with eyes and motion drawn by code. Not part of the app.
//
//     ./preview.sh                 # the window
//     ./preview.sh --snapshot DIR  # contact sheets, for checking without a window

// MARK: - Geometry, measured off docs/wordy/master.png (make-body.sh)

/// Everything is a fraction of the body's width, so Wordy scales from one number.
enum Geometry {
    /// wordy-body.png is the body's box (679×578) plus a 6 px margin round it.
    static let pictureWidth = 691.0 / 679.0
    static let pictureHeight = 590.0 / 679.0
    static let pictureInset = 6.0 / 679.0

    /// Height of the body's box over its width.
    static let aspect = 578.0 / 679.0

    /// Eye centres, as fractions of the body's box.
    static let leftEye = CGPoint(x: 0.3557, y: 0.4133)
    static let rightEye = CGPoint(x: 0.6753, y: 0.4133)

    /// Of the body's width.
    static let eyeWidth = 0.162
    static let eyeHeight = 0.227
    static let pupilWidth = 0.130
    static let pupilHeight = 0.175
    /// The pupil sits a little below the middle of the white.
    static let pupilDrop = 0.006
}

// MARK: - States and poses

enum WordyState: String, CaseIterable, Identifiable, Sendable {
    case rest, thinking, talking, happy, sympathy, greeting, sleeping, error
    var id: Self { self }

    var title: String {
        switch self {
        case .rest: "Покой"
        case .thinking: "Думает"
        case .talking: "Говорит"
        case .happy: "Радуется"
        case .sympathy: "Сочувствует"
        case .greeting: "Приветствует"
        case .sleeping: "Спит"
        case .error: "Ошибка"
        }
    }

    var pose: Pose {
        switch self {
        case .rest:
            Pose()
        case .thinking:
            Pose(eyeOpen: 0.95, lid: 0.07, gaze: CGSize(width: -0.75, height: -0.8), tilt: -5,
                 squash: -0.03, bob: 3, breath: 2.6)
        case .talking:
            Pose(gaze: CGSize(width: 0, height: 0.05), bob: 3, breath: 3.0)
        case .happy:
            Pose(scale: 1.02)
        case .sympathy:
            Pose(lid: 0.3, lidSlant: 16, gaze: CGSize(width: 0, height: 0.35), tilt: 6, squash: 0.04,
                 bob: 2, breath: 4.6, scale: 0.98)
        case .greeting:
            Pose()
        case .sleeping:
            Pose(eyeOpen: 1, closed: 1, tilt: -3, squash: 0.07, bob: 1.5, breath: 5.2, scale: 0.96)
        case .error:
            Pose(eyeOpen: 1.12, gaze: CGSize(width: 0.55, height: -0.5), tilt: 8, squash: -0.03,
                 bob: 3, breath: 3.2)
        }
    }
}

/// Everything the face and body are drawn from, for one state. Motion that
/// belongs to a state (a hop, a nod, talking) is added on top in `Action`.
struct Pose: Sendable {
    var eyeOpen = 1.0
    /// How far the upper lid has come down, 0…1.
    var lid = 0.0
    /// Degrees the lid droops towards the outer corners: the sad, soft look.
    var lidSlant = 0.0
    /// Eyes closed into two happy upward arcs.
    var happiness = 0.0
    /// Eyes closed into two relaxed lines.
    var closed = 0.0
    var gaze = CGSize.zero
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
            gaze: CGSize(width: mix(a.gaze.width, b.gaze.width), height: mix(a.gaze.height, b.gaze.height)),
            tilt: mix(a.tilt, b.tilt), squash: mix(a.squash, b.squash), bob: mix(a.bob, b.bob),
            breath: mix(a.breath, b.breath), scale: mix(a.scale, b.scale)
        )
    }
}

/// Motion on top of the pose: what the clock and the state's own action add.
struct Motion {
    var rise = 0.0        // fraction of body width
    var squash = 0.0
    var tilt = 0.0        // degrees
    var swell = 0.0
    var blink = 0.0       // 0 open … 1 shut
    var happiness = 0.0
    var gaze = CGSize.zero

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
            gaze: CGSize(width: mix(a.gaze.width, b.gaze.width), height: mix(a.gaze.height, b.gaze.height))
        )
    }

    /// - Parameters:
    ///   - clock: seconds, any origin.
    ///   - since: seconds since the state began.
    ///   - pose: the state's own pose, never one eased between two states,
    ///     so its rhythm stays fixed.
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
        m.gaze = CGSize(width: 0.12 * sin(clock * 0.37) + 0.05 * sin(clock * 1.3),
                        height: 0.08 * sin(clock * 0.29 + 1))

        switch state {
        case .rest, .sleeping:
            break
        case .thinking:
            m.tilt += 1.5 * sin(2 * .pi * clock / 4.5)
            m.gaze.width += 0.15 * sin(clock * 0.8)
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
        case .error:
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

// MARK: - The view

@MainActor
enum BodyPicture {
    static var picture: NSImage = NSImage()
}

struct WordyView: View {
    var state: WordyState
    /// Width of the body in points.
    var size: CGFloat
    var still = false
    /// Fixed time, for snapshots: seconds since the state began.
    var frozenAt: Double?

    @State private var previous: Pose = WordyState.rest.pose
    @State private var changedAt: Date = .distantPast
    @State private var previousState: WordyState = .rest
    @State private var previousChangedAt: Date = .distantPast
    private let settling = 0.6

    /// Clock origin: seconds since launch rather than since 2001 keep the
    /// numbers fed to `sin` small.
    private static let origin = Date.now

    /// One frame: the pose eased from the previous one, and the old state's
    /// motion mixed into the new state's while it settles.
    static func frame(clock: Double, state: WordyState, sinceChange: Double, previous: Pose,
                      previousState: WordyState, sincePreviousChange: Double,
                      settling: Double, still: Bool) -> (Pose, Motion) {
        let t = Motion.ease(min(sinceChange / settling, 1))
        let pose = Pose.between(previous, state.pose, t)
        let current = Motion.at(clock: clock, since: sinceChange, state: state, pose: state.pose, still: still)
        guard t < 1 else { return (pose, current) }
        let old = Motion.at(clock: clock, since: sincePreviousChange, state: previousState,
                            pose: previousState.pose, still: still)
        return (pose, Motion.between(old, current, t))
    }

    var body: some View {
        Group {
            if let frozenAt {
                creature(pose: state.pose, motion: Motion.at(clock: 100 + frozenAt, since: frozenAt,
                                                              state: state, pose: state.pose, still: still))
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: still)) { context in
                    let now = context.date
                    let (pose, motion) = Self.frame(
                        clock: now.timeIntervalSince(Self.origin), state: state,
                        sinceChange: now.timeIntervalSince(changedAt), previous: previous,
                        previousState: previousState, sincePreviousChange: now.timeIntervalSince(previousChangedAt),
                        settling: settling, still: still)
                    creature(pose: pose, motion: motion)
                }
            }
        }
        .frame(width: size * 1.25, height: size * 1.25)
        .onChange(of: state) { old, _ in
            let t = min(Date.now.timeIntervalSince(changedAt) / settling, 1)
            previous = Pose.between(previous, old.pose, Motion.ease(t))
            previousState = old
            previousChangedAt = changedAt
            changedAt = .now
        }
        .onAppear { previous = state.pose }
    }

    private func creature(pose: Pose, motion: Motion) -> some View {
        let w = size
        let h = size * Geometry.aspect
        let squash = pose.squash + motion.squash
        let scale = pose.scale * (1 + motion.swell)
        let rise = motion.rise * w

        return ZStack(alignment: .bottom) {
            // The shadow it floats over: smaller and fainter as it rises.
            Ellipse()
                .fill(Color.black.opacity(0.16 - min(rise / w, 0.2) * 0.4))
                .frame(width: w * (0.62 - min(rise / w, 0.2) * 0.5), height: w * 0.07)
                .blur(radius: w * 0.03)
                .offset(y: w * 0.03)

            ZStack(alignment: .topLeading) {
                Image(nsImage: BodyPicture.picture)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: w * Geometry.pictureWidth, height: w * Geometry.pictureHeight)
                    .offset(x: -w * Geometry.pictureInset, y: -w * Geometry.pictureInset)
                eye(at: Geometry.leftEye, pose: pose, motion: motion, w: w, h: h)
                eye(at: Geometry.rightEye, pose: pose, motion: motion, w: w, h: h)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .scaleEffect(x: scale * (1 + squash), y: scale * (1 - squash), anchor: .bottom)
            .rotationEffect(.degrees(pose.tilt + motion.tilt), anchor: .bottom)
            .offset(y: -rise - w * 0.02)
        }
        .frame(width: size * 1.25, height: size * 1.25, alignment: .bottom)
        .padding(.bottom, size * 0.04)
    }

    private func eye(at centre: CGPoint, pose: Pose, motion: Motion, w: CGFloat, h: CGFloat) -> some View {
        let ew = w * Geometry.eyeWidth
        let eh = w * Geometry.eyeHeight
        let happiness = min(1, pose.happiness + motion.happiness)
        let showingEye = (1 - Motion.ease(happiness / 0.5)) * (1 - Motion.ease(pose.closed / 0.5))
        let open = max(0.001, pose.eyeOpen * (1 - motion.blink))
        let gaze = CGSize(width: pose.gaze.width + motion.gaze.width, height: pose.gaze.height + motion.gaze.height)
        let travel = w * 0.016
        let stroke = max(w * 0.026, 1.2)

        return ZStack {
            // The open eye.
            ZStack {
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [.white, Color(red: 0.91, green: 0.92, blue: 0.95)],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.18), radius: w * 0.006, y: w * 0.004)
                Capsule(style: .continuous)
                    .fill(RadialGradient(colors: [Color(red: 0.13, green: 0.13, blue: 0.16), .black],
                                         center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: ew * 0.6))
                    .frame(width: w * Geometry.pupilWidth, height: w * Geometry.pupilHeight)
                    .overlay(alignment: .topLeading) {
                        Circle()
                            .fill(.white.opacity(0.95))
                            .frame(width: w * 0.036, height: w * 0.036)
                            .offset(x: w * 0.024, y: w * 0.024)
                    }
                    .offset(x: gaze.width * travel, y: gaze.height * travel + w * Geometry.pupilDrop)
            }
            .frame(width: ew, height: eh)
            .mask {
                // The upper lid comes down by cutting the top of the eye off,
                // so the body shows there.
                // Slanted so the outer corner is lower: left eye anticlockwise,
                // right eye clockwise.
                Rectangle()
                    .frame(width: ew * 3, height: eh * 3)
                    .offset(y: eh * 1.5 + eh * pose.lid - eh * 0.5)
                    .rotationEffect(.degrees(centre.x < 0.5 ? -pose.lidSlant : pose.lidSlant))
                    .frame(width: ew, height: eh)
            }
            .scaleEffect(y: open, anchor: .center)
            .opacity(showingEye)

            // Happy: two upward arcs.
            ArcEye(up: true)
                .stroke(Color(red: 0.08, green: 0.08, blue: 0.1), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .frame(width: ew * 0.95, height: eh * 0.32)
                .opacity(Motion.ease((happiness - 0.4) / 0.5))

            // Asleep: two relaxed lines.
            ArcEye(up: false)
                .stroke(Color(red: 0.08, green: 0.08, blue: 0.1), style: StrokeStyle(lineWidth: stroke * 0.85, lineCap: .round))
                .frame(width: ew * 0.85, height: eh * 0.14)
                .offset(y: eh * 0.12)
                .opacity(Motion.ease((pose.closed - 0.4) / 0.5) * (1 - Motion.ease((happiness - 0.4) / 0.5)))
        }
        .frame(width: ew, height: eh)
        .position(x: centre.x * w, y: centre.y * h)
    }
}

/// An arc across the width of its frame: ∩ when `up`, ∪ otherwise.
struct ArcEye: Shape {
    var up: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y0 = up ? rect.maxY : rect.minY
        let y1 = up ? rect.minY - rect.height * 0.6 : rect.maxY + rect.height * 0.6
        p.move(to: CGPoint(x: rect.minX, y: y0))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: y0), control: CGPoint(x: rect.midX, y: y1))
        return p
    }
}

// MARK: - The window

struct PreviewView: View {
    @State private var state: WordyState = .rest
    @State private var dark = false
    @State private var still = false

    private var page: Color { dark ? Color(white: 0.118) : Color(white: 0.925) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Picker("", selection: $state) {
                    ForEach(WordyState.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Toggle("Тёмная тема", isOn: $dark)
                Toggle("Уменьшить движение", isOn: $still)
            }
            .padding(12)
            .background(.bar)

            HStack(alignment: .bottom, spacing: 36) {
                ForEach([CGFloat(300), 120, 40, 20], id: \.self) { size in
                    VStack(spacing: 6) {
                        WordyView(state: state, size: size, still: still)
                        Text("\(Int(size)) pt").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(page)
        }
        .preferredColorScheme(dark ? .dark : .light)
        .frame(minWidth: 980, minHeight: 560)
    }
}

// MARK: - Snapshots

@MainActor
func snapshot(into folder: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let times: [Double] = [0.0, 0.3, 0.55, 1.0, 1.4]
    for (name, dark) in [("light", false), ("dark", true)] {
        let page = dark ? Color(white: 0.118) : Color(white: 0.925)
        let sheet = VStack(alignment: .leading, spacing: 4) {
            ForEach(WordyState.allCases) { state in
                HStack(alignment: .bottom, spacing: 8) {
                    Text(state.title).font(.system(size: 13)).frame(width: 96, alignment: .leading)
                        .foregroundStyle(dark ? Color.white : Color.black)
                    ForEach(times, id: \.self) { t in
                        WordyView(state: state, size: 120, frozenAt: t)
                    }
                    WordyView(state: state, size: 40, frozenAt: 0.3)
                    WordyView(state: state, size: 20, frozenAt: 0.3)
                }
            }
        }
        .padding(16)
        .background(page)

        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let image = renderer.cgImage else { print("could not render \(name)"); continue }
        let url = folder.appendingPathComponent("preview-\(name).png")
        if let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
            print("\(url.path) — \(image.width)×\(image.height)")
        }
    }
}

// MARK: - Transition check

/// Plays every change of state at 60 fps and compares the biggest jump from one
/// frame to the next with the biggest jump either state makes on its own. A
/// change should move no faster than the states themselves do.
///
/// Runs the same check on the first version, which eased the breathing rhythm
/// between states, and expects it to fail — so the check is known to catch it.
@MainActor
func checkTransitions() -> Bool {
    let fps = 60.0
    let settling = 0.6

    struct Jumps { var rise = 0.0, squash = 0.0, tilt = 0.0 }

    func jumps(_ frames: [(Pose, Motion)]) -> Jumps {
        var j = Jumps()
        for (a, b) in zip(frames, frames.dropFirst()) {
            j.rise = max(j.rise, abs(b.1.rise - a.1.rise))
            j.squash = max(j.squash, abs((b.0.squash + b.1.squash) - (a.0.squash + a.1.squash)))
            j.tilt = max(j.tilt, abs((b.0.tilt + b.1.tilt) - (a.0.tilt + a.1.tilt)))
        }
        return j
    }

    // Each state on its own, long enough for its action to come round twice.
    var alone: [WordyState: Jumps] = [:]
    for state in WordyState.allCases {
        let frames = (0 ..< Int(8 * fps)).map { i -> (Pose, Motion) in
            let s = Double(i) / fps
            return (state.pose, Motion.at(clock: 50 + s, since: s, state: state, pose: state.pose, still: false))
        }
        alone[state] = jumps(frames)
    }

    func run(eased: Bool) -> (failures: Int, worst: String) {
        var failures = 0
        var worst = (ratio: 0.0, text: "")
        for a in WordyState.allCases {
            for b in WordyState.allCases where a != b {
                for change in [37.0, 41.3, 44.85] {
                    let frames = (0 ..< Int(1.2 * fps)).map { i -> (Pose, Motion) in
                        let clock = change + Double(i) / fps
                        let since = clock - change
                        if eased {
                            let t = Motion.ease(min(since / settling, 1))
                            let pose = Pose.between(a.pose, b.pose, t)
                            return (pose, Motion.at(clock: 7e8 + clock, since: since, state: b, pose: pose, still: false))
                        }
                        return WordyView.frame(clock: clock, state: b, sinceChange: since, previous: a.pose,
                                               previousState: a, sincePreviousChange: since + 5,
                                               settling: settling, still: false)
                    }
                    let j = jumps(frames)
                    // The pose itself is allowed to travel at the fastest the
                    // easing moves it (smoothstep peaks at 1.5× the average).
                    let ease = 1.5 / (settling * fps)
                    let limit = Jumps(
                        rise: max(alone[a]!.rise, alone[b]!.rise) * 1.25 + 0.002,
                        squash: max(alone[a]!.squash, alone[b]!.squash) * 1.25 + 0.004
                            + abs(b.pose.squash - a.pose.squash) * ease,
                        tilt: max(alone[a]!.tilt, alone[b]!.tilt) * 1.25 + 0.3
                            + abs(b.pose.tilt - a.pose.tilt) * ease
                    )
                    let ratio = max(j.rise / limit.rise, j.squash / limit.squash, j.tilt / limit.tilt)
                    if ratio > 1 { failures += 1 }
                    if ratio > worst.ratio {
                        worst = (ratio, String(format: "%@ → %@ at %.2f: %.0f%% of the limit",
                                               a.rawValue, b.rawValue, change, ratio * 100))
                    }
                }
            }
        }
        return (failures, worst.text)
    }

    let now = run(eased: false)
    let before = run(eased: true)
    let pairs = WordyState.allCases.count * (WordyState.allCases.count - 1) * 3
    print("transitions: \(pairs - now.failures)/\(pairs) smooth; worst \(now.worst)")
    print("first version (eased rhythm): \(before.failures)/\(pairs) jerk; worst \(before.worst)")
    return now.failures == 0 && before.failures > 0
}

// MARK: - Entry

@main
struct WordyPreviewApp: App {
    init() {
        let arguments = CommandLine.arguments
        let bodyPath = arguments.firstIndex(of: "--body").map { arguments[$0 + 1] } ?? "../../docs/wordy/wordy-body.png"
        guard let picture = NSImage(contentsOfFile: bodyPath) else {
            print("cannot read \(bodyPath)")
            exit(1)
        }
        BodyPicture.picture = picture
        if arguments.contains("--check-transitions") {
            exit(checkTransitions() ? 0 : 1)
        }
        if let i = arguments.firstIndex(of: "--snapshot") {
            snapshot(into: URL(fileURLWithPath: arguments[i + 1]))
            exit(0)
        }
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate() }
    }

    var body: some Scene {
        WindowGroup("Wordy") { PreviewView() }
    }
}
