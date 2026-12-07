import SwiftUI

/// What the prelude draws over the whole screen (F50): Wordy peeking out from
/// behind the corner and jumping to the middle, then the window it draws
/// round itself — sparks to the outline, a line along it, the glass filling.
///
/// Every moment is worked out from the clock by `PreludeMoves`,
/// `PreludeOutline` and `PreludeSpark`; this only draws it.
struct PreludeScene: View {

    let stage: PreludeStage
    let moves: PreludeMoves
    let outline: PreludeOutline

    @State private var sparks = PreludeSpark.all()
    @State private var colours: [Color] = []

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(stage.began)
            let phase = PreludeTimeline.phase(at: t)
            let wordy = moves.frame(at: t)

            ZStack(alignment: .topLeading) {
                // The rest of the screen dims a little, as a room does when
                // something is about to start.
                Color.black.opacity(dimming(at: t))

                glass(at: t, around: wordy.point.cg)
                line(at: t)
                specks(at: t, from: wordy.point.cg)

                creature(wordy, phase: phase)
                wonder(at: t, over: wordy)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .onAppear {
            colours = sparks.map { WordmarkPalette.colour(at: $0.origin.cg) }
        }
    }

    // MARK: - Wordy

    private func creature(_ frame: PreludeMoves.Frame, phase: PreludePhase) -> some View {
        WordyView(state: phase.wordy, size: IntroLayout.wordySize)
            .scaleEffect(x: 1 + frame.squash, y: 1 - frame.squash, anchor: .bottom)
            .rotationEffect(.degrees(frame.lean))
            .scaleEffect(frame.scale)
            .position(frame.point.cg)
    }

    /// Question marks popping up round it, one after another, while it looks
    /// round; exclamation marks when it sees who is there. White, with a soft
    /// shadow so they read on a light screen too.
    private func wonder(at t: Double, over frame: PreludeMoves.Frame) -> some View {
        let size = Double(IntroLayout.wordySize) * frame.scale
        return ZStack(alignment: .topLeading) {
            ForEach(Array(PreludeMark.all.enumerated()), id: \.offset) { _, mark in
                if let look = mark.look(at: t) {
                    let offset = mark.offset(wordySize: size)
                    Text(verbatim: mark.kind == .question ? "?" : "!") // not UI: a mark, not a word
                        .font(.system(size: mark.size * frame.scale / PreludeMoves.cornerScale, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
                        .shadow(color: WordmarkPalette.sky.opacity(0.55), radius: 10)
                        .rotationEffect(.degrees(mark.tilt))
                        .scaleEffect(look.scale)
                        .opacity(look.opacity)
                        .position(x: frame.point.x + offset.x, y: frame.point.y + offset.y - look.lift)
                }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - The window it draws

    /// The window's backdrop, the very one the window has, filling outwards
    /// from Wordy with a soft edge.
    @ViewBuilder
    private func glass(at t: Double, around centre: CGPoint) -> some View {
        let filled = PreludeTimeline.filled(at: t)
        if filled > 0 {
            let rect = outline.rect
            let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                           CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
            let reach = corners.map { hypot($0.x - centre.x, $0.y - centre.y) }.max() ?? 800
            let edge: CGFloat = 160
            let radius = (reach + edge) * filled

            IntroBackdrop()
                .frame(width: rect.width, height: rect.height)
                .clipShape(RoundedRectangle(cornerRadius: outline.radius, style: .continuous))
                .mask {
                    RadialGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: max(0.001, (radius - edge) / max(radius, 1))),
                            .init(color: .clear, location: 1),
                        ],
                        center: UnitPoint(x: (centre.x - rect.minX) / rect.width, y: (centre.y - rect.minY) / rect.height),
                        startRadius: 0,
                        endRadius: max(radius, 1)
                    )
                }
                // About the shadow macOS gives a window, so that it does not
                // change when the real one takes over.
                .shadow(color: .black.opacity(0.32 * filled), radius: 24, y: 10)
                .offset(x: rect.minX, y: rect.minY)
        }
    }

    /// The outline, growing down both sides from the top as the sparks land,
    /// glowing, and fading once the glass is in.
    private func line(at t: Double) -> some View {
        let traced = PreludeTimeline.traced(at: t)
        // Gone by the time the glass is in: the real window has no line round it.
        let fade = 1 - PreludeTimeline.easeInOut(PreludeTimeline.progress(of: .filling, at: t))
        return Canvas { canvas, _ in
            guard traced > 0 else { return }
            let colours = Gradient(colors: [WordmarkPalette.lit, WordmarkPalette.sky, WordmarkPalette.lilac, WordmarkPalette.blush])
            let shading = GraphicsContext.Shading.linearGradient(
                colours,
                startPoint: CGPoint(x: outline.rect.midX, y: outline.rect.minY),
                endPoint: CGPoint(x: outline.rect.midX, y: outline.rect.maxY)
            )
            for side in [PreludeOutline.Side.left, .right] {
                let points = outline.trail(side, to: traced).map(\.cg)
                guard let first = points.first else { continue }
                var path = Path()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }

                var glow = canvas
                glow.addFilter(.blur(radius: 6))
                glow.opacity = 0.8 * fade
                glow.stroke(path, with: shading, style: StrokeStyle(lineWidth: 7, lineCap: .round))

                var stroke = canvas
                stroke.opacity = fade
                stroke.stroke(path, with: shading, style: StrokeStyle(lineWidth: 2, lineCap: .round))

                // The bright tip where the line is being drawn.
                if traced < 1, let head = points.last {
                    var tip = canvas
                    tip.addFilter(.blur(radius: 5))
                    tip.fill(Path(ellipseIn: CGRect(x: head.x - 9, y: head.y - 9, width: 18, height: 18)),
                             with: .color(.white.opacity(0.9)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// The sparks on their way from Wordy to the outline.
    private func specks(at t: Double, from wordy: CGPoint) -> some View {
        Canvas { canvas, _ in
            guard PreludeTimeline.phase(at: t) == .tracing || PreludeTimeline.phase(at: t) == .filling,
                  colours.count == sparks.count else { return }
            var glow = canvas
            glow.addFilter(.blur(radius: 3))
            for (index, spark) in sparks.enumerated() {
                guard let place = spark.place(at: t, from: PlanePoint(wordy), wordySize: Double(IntroLayout.wordySize), outline: outline)
                else { continue }
                let r = spark.radius
                let dot = CGRect(x: place.point.x - r, y: place.point.y - r, width: r * 2, height: r * 2)
                glow.fill(Path(ellipseIn: dot.insetBy(dx: -r, dy: -r)),
                          with: .color(colours[index].opacity(0.6 * place.brightness)))
                canvas.fill(Path(ellipseIn: dot), with: .color(colours[index].opacity(place.brightness)))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - The room

    /// Barely there while Wordy peeks (enough that a click is caught), deeper
    /// as the window is drawn, gone as the window takes over.
    private func dimming(at t: Double) -> Double {
        let T = PreludeTimeline.self
        let rise = T.easeInOut(min(1, max(0, (t - T.start(of: .rejoicing)) / (T.start(of: .tracing) - T.start(of: .rejoicing)))))
        let leave = T.progress(of: .handingOff, at: t)
        return (0.02 + 0.2 * rise) * (1 - leave)
    }
}
