import SwiftUI

/// What Wordy says, in a cloud floating under it.
///
/// Text in the middle of a screen is the app talking. Text in a cloud with a
/// small bubble trailing up to the creature is *somebody* thinking aloud, and
/// the whole of this screen rests on there being somebody there — so every
/// line it says is in one of these, and everything the learner does (a field,
/// buttons, the card) is outside them.
///
/// Drawn after the thought-balloon emoji (DECISIONS п. 205): round puffs all
/// the way round the edge, each one a soft white ball shaded grey at its rim,
/// the lower ones in front of the upper ones so the creases between them show,
/// a fine grey outline, a smooth white middle for the text, and one small ball
/// floating off it towards Wordy. White in the dark as well, as the emoji is,
/// so the text in it is always dark.
struct SpeechBubble<Content: View>: View {

    @ViewBuilder var content: Content

    var body: some View {
        content
            .multilineTextAlignment(.center)
            .environment(\.colorScheme, .light)
            // Narrow enough to wrap: the emoji is nearly as tall as it is
            // wide, and a long thin row of puffs looks like bubble wrap.
            .frame(maxWidth: 330)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 44)
            .padding(.top, CloudPuffs.trail + 36)
            .padding(.bottom, 36)
            .background {
                Canvas { context, size in
                    CloudPuffs(size: size).draw(in: &context)
                }
                .shadow(color: .black.opacity(0.14), radius: 14, y: 7)
            }
    }
}

/// The cloud's puffs for a given size, and how they are painted.
nonisolated struct CloudPuffs {

    /// The height reserved above the cloud for the small bubble.
    static let trail: CGFloat = 34
    /// How far in from the edge the puffs' centres are, in puffs.
    static let reach: CGFloat = 1.14

    struct Puff { var centre: CGPoint; var radius: CGFloat }

    let body: CGRect
    /// The typical puff's radius.
    let size: CGFloat
    let puffs: [Puff]
    let bubble: Puff

    init(size: CGSize) {
        let body = CGRect(x: 0, y: Self.trail, width: size.width, height: max(1, size.height - Self.trail))
        let r = min(48, max(24, min(body.width, body.height) * 0.3))
        self.body = body
        self.size = r

        // Centres along a rounded rectangle one puff in from the edge, about
        // a puff and a quarter apart, every one a little different in size and
        // a little in or out, as hand-drawn puffs are.
        // Far enough in that the biggest puff, pushed out a little, still
        // ends inside the canvas: the canvas clips, and a puff over its edge
        // came out cut off straight.
        let inner = body.insetBy(dx: r * Self.reach, dy: r * Self.reach)
        let w = max(inner.width, 0), h = max(inner.height, 0)
        let perimeter = 2 * (w + h)
        let count = max(7, Int((perimeter / (r * 1.42)).rounded()))
        var puffs: [Puff] = []
        for index in 0 ..< count {
            // Start at the bottom left corner and go round clockwise.
            var d = perimeter * CGFloat(index) / CGFloat(count)
            var point: CGPoint
            var outward: CGVector
            if d < h {
                point = CGPoint(x: inner.minX, y: inner.maxY - d); outward = CGVector(dx: -1, dy: 0)
            } else if (d - h) < w {
                d -= h; point = CGPoint(x: inner.minX + d, y: inner.minY); outward = CGVector(dx: 0, dy: -1)
            } else if (d - h - w) < h {
                d -= h + w; point = CGPoint(x: inner.maxX, y: inner.minY + d); outward = CGVector(dx: 1, dy: 0)
            } else {
                d -= 2 * h + w; point = CGPoint(x: inner.maxX - d, y: inner.maxY); outward = CGVector(dx: 0, dy: 1)
            }
            let wobble = CGFloat(sin(Double(index) * 2.39 + 0.7))
            let swell = CGFloat(sin(Double(index) * 1.31 + 2.1))
            let radius = r * (0.92 + 0.12 * swell)
            point.x += outward.dx * r * 0.08 * wobble
            point.y += outward.dy * r * 0.08 * wobble
            puffs.append(Puff(centre: point, radius: radius))
        }
        self.puffs = puffs

        // The small ball, above the cloud a little left of the middle, towards Wordy.
        bubble = Puff(centre: CGPoint(x: body.midX - r * 0.9, y: Self.trail * 0.5), radius: min(11, Self.trail * 0.32))
    }

    private var core: CGRect { body.insetBy(dx: size * Self.reach, dy: size * Self.reach) }

    /// The cloud's outline: all the puffs and the middle as one shape.
    var outline: Path {
        // The middle no further out than the line the puffs sit on, or its
        // straight sides show between them.
        var path = Path(roundedRect: core, cornerRadius: size * 0.3)
        for puff in puffs { path.addEllipse(in: circle(puff)) }
        return path
    }

    private func circle(_ puff: Puff, inset: CGFloat = 0) -> CGRect {
        let r = puff.radius - inset
        return CGRect(x: puff.centre.x - r, y: puff.centre.y - r, width: r * 2, height: r * 2)
    }

    private static let rim = Color(red: 0.60, green: 0.61, blue: 0.65)
    private static let shade = Color(red: 0.74, green: 0.76, blue: 0.80)
    private static let mist = Color(red: 0.93, green: 0.93, blue: 0.95)

    func draw(in context: inout GraphicsContext) {
        let shape = outline

        // A fine grey outline round the whole cloud and nowhere inside it:
        // the shape in grey, then every puff 1 pt smaller in white on top.
        context.fill(shape, with: .color(Self.rim))
        var white = Path(roundedRect: core.insetBy(dx: 1, dy: 1), cornerRadius: size * 0.3)
        for puff in puffs { white.addEllipse(in: circle(puff, inset: 1)) }
        context.fill(white, with: .color(.white))

        // Every puff a soft ball, shaded at the edge away from the light,
        // the lower ones over the upper ones: where one runs into the next,
        // its shaded rim is the crease between them. Drawn in a layer of its
        // own, from which the middle is then rubbed out softly, so the creases
        // show only round the rim and the text sits on plain white.
        context.drawLayer { layer in
            layer.clip(to: white)
            for puff in puffs.sorted(by: { $0.centre.y < $1.centre.y }) {
                let r = puff.radius
                layer.fill(
                    Path(ellipseIn: circle(puff, inset: 1)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: .white, location: 0),
                            .init(color: .white, location: 0.66),
                            .init(color: Self.mist, location: 0.86),
                            .init(color: Self.shade, location: 1),
                        ]),
                        center: CGPoint(x: puff.centre.x - r * 0.18, y: puff.centre.y - r * 0.24),
                        startRadius: 0,
                        endRadius: r * 1.16
                    )
                )
            }
            var eraser = layer
            eraser.blendMode = .destinationOut
            eraser.addFilter(.blur(radius: size * 0.26))
            eraser.fill(
                Path(roundedRect: body.insetBy(dx: size * 0.55, dy: size * 0.5), cornerRadius: size * 0.7),
                with: .color(.black)
            )
        }

        // The whole cloud a touch greyer towards the bottom.
        var under = context
        under.clip(to: white)
        under.blendMode = .multiply
        under.fill(white, with: .linearGradient(
            Gradient(colors: [.white, .white, Color(red: 0.90, green: 0.91, blue: 0.94)]),
            startPoint: CGPoint(x: body.midX, y: body.minY),
            endPoint: CGPoint(x: body.midX, y: body.maxY)
        ))

        // The small ball off the cloud, towards Wordy.
        context.fill(Path(ellipseIn: circle(bubble)), with: .color(Self.rim))
        let b = bubble.radius
        context.fill(
            Path(ellipseIn: circle(bubble, inset: 1)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: 0.45),
                    .init(color: Self.shade.opacity(0.8), location: 1),
                ]),
                center: CGPoint(x: bubble.centre.x - b * 0.3, y: bubble.centre.y - b * 0.35),
                startRadius: 0,
                endRadius: b * 1.3
            )
        )
    }
}

/// Three dots that think.
///
/// What the companion says while it is working out what was typed, because a
/// bubble with nothing in it is a bubble that failed to load.
struct ThinkingDots: View {

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 7) {
                ForEach(0 ..< 3, id: \.self) { index in
                    Circle()
                        .fill(Palette.secondaryText)
                        .frame(width: 8, height: 8)
                        .opacity(reduceMotion ? 0.6 : Self.lift(t, index) * 0.55 + 0.35)
                        .offset(y: reduceMotion ? 0 : -Self.lift(t, index) * 4)
                }
            }
            .frame(height: 22)
        }
    }

    /// Each dot a third of a beat behind the one before it.
    private static func lift(_ t: Double, _ index: Int) -> Double {
        let phase = t * 2.0 - Double(index) * 0.34
        return max(0, sin(phase * .pi))
    }
}
