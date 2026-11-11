import AppKit
import SwiftUI

// Wordy: one picture of the body (`wordy-body.png`) with eyes, shadow and all
// motion drawn by code. The states, poses and numbers are in `Model/Wordy.swift`;
// how it was made is in docs/WORDY.md.

/// Everything is a fraction of the body's width, so Wordy scales from one number.
/// Measured off docs/wordy/master.png (Spikes/WordySpike/make-body.sh).
enum WordyGeometry {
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

enum WordyBody {
    static let image: NSImage = Bundle.main.url(forResource: "wordy-body", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) } ?? NSImage()
}

struct WordyView: View {
    var state: WordyState
    /// Width of the body in points.
    var size: CGFloat
    /// No motion, whatever the system says (the gallery's switch).
    var still = false
    /// Fixed time, for snapshots: seconds since the state began.
    var frozenAt: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var transition: WordyTransition
    @State private var visible = true

    init(state: WordyState, size: CGFloat, still: Bool = false, frozenAt: Double? = nil) {
        self.state = state
        self.size = size
        self.still = still
        self.frozenAt = frozenAt
        _transition = State(initialValue: WordyTransition(state: state, at: WordyClock.now()))
    }

    private var isStill: Bool { still || reduceMotion }

    var body: some View {
        Group {
            if let frozenAt {
                creature(pose: state.pose,
                         motion: Motion.at(clock: 100 + frozenAt, since: frozenAt, state: state,
                                           pose: state.pose, still: isStill))
            } else {
                // Not drawn while the window cannot be seen, nor when motion is reduced.
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: isStill || !visible)) { context in
                    let frame = transition.frame(at: context.date.timeIntervalSince(WordyClock.origin), still: isStill)
                    creature(pose: frame.pose, motion: frame.motion)
                }
            }
        }
        .frame(width: size * 1.25, height: size * 1.25)
        .onChange(of: state) { _, new in
            transition.change(to: new, at: WordyClock.now())
        }
        .background(WindowVisibility { visible = $0 })
        .accessibilityHidden(true)
    }

    private func creature(pose: Pose, motion: Motion) -> some View {
        let w = size
        let h = size * WordyGeometry.aspect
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
                Image(nsImage: WordyBody.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: w * WordyGeometry.pictureWidth, height: w * WordyGeometry.pictureHeight)
                    .offset(x: -w * WordyGeometry.pictureInset, y: -w * WordyGeometry.pictureInset)
                eye(at: WordyGeometry.leftEye, pose: pose, motion: motion, w: w, h: h)
                eye(at: WordyGeometry.rightEye, pose: pose, motion: motion, w: w, h: h)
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
        let ew = w * WordyGeometry.eyeWidth
        let eh = w * WordyGeometry.eyeHeight
        let happiness = min(1, pose.happiness + motion.happiness)
        let showingEye = (1 - Motion.ease(happiness / 0.5)) * (1 - Motion.ease(pose.closed / 0.5))
        let open = max(0.001, pose.eyeOpen * (1 - motion.blink))
        let gazeX = pose.gaze.x + motion.gaze.x
        let gazeY = pose.gaze.y + motion.gaze.y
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
                    .frame(width: w * WordyGeometry.pupilWidth, height: w * WordyGeometry.pupilHeight)
                    .overlay(alignment: .topLeading) {
                        Circle()
                            .fill(.white.opacity(0.95))
                            .frame(width: w * 0.036, height: w * 0.036)
                            .offset(x: w * 0.024, y: w * 0.024)
                    }
                    .offset(x: gazeX * travel, y: gazeY * travel + w * WordyGeometry.pupilDrop)
            }
            .frame(width: ew, height: eh)
            .mask {
                // The upper lid comes down by cutting the top of the eye off,
                // so the body shows there. Slanted so the outer corner is
                // lower: left eye anticlockwise, right eye clockwise.
                Rectangle()
                    .frame(width: ew * 3, height: eh * 3)
                    .offset(y: eh * 1.5 + eh * pose.lid - eh * 0.5)
                    .rotationEffect(.degrees(centre.x < 0.5 ? -pose.lidSlant : pose.lidSlant))
                    .frame(width: ew, height: eh)
            }
            .scaleEffect(y: open, anchor: .center)
            .opacity(showingEye)

            // Happy: two upward arcs.
            WordyArcEye(up: true)
                .stroke(Color(red: 0.08, green: 0.08, blue: 0.1), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .frame(width: ew * 0.95, height: eh * 0.32)
                .opacity(Motion.ease((happiness - 0.4) / 0.5))

            // Asleep: two relaxed lines.
            WordyArcEye(up: false)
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
private nonisolated struct WordyArcEye: Shape {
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

// MARK: - Whether the window can be seen

/// Reports whether the window this view is in is visible at all: not
/// minimised, not hidden, not covered. Wordy stops redrawing when it is not.
struct WindowVisibility: NSViewRepresentable {
    var onChange: (Bool) -> Void

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.onChange = onChange
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.onChange = onChange
    }

    final class Probe: NSView {
        var onChange: (Bool) -> Void = { _ in }
        nonisolated(unsafe) private var token: (any NSObjectProtocol)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else {
                report(false)
                return
            }
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            report()
        }

        private func report() {
            report(window?.occlusionState.contains(.visible) ?? false)
        }

        /// Told after the current view update, not during it.
        private func report(_ visible: Bool) {
            let callback = onChange
            DispatchQueue.main.async { callback(visible) }
        }

        deinit {
            if let token { NotificationCenter.default.removeObserver(token) }
        }
    }
}
