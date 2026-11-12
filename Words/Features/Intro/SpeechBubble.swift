import SwiftUI

/// What Wordy says, in a thought cloud floating under it.
///
/// Text in the middle of a screen is the app talking. Text in a cloud with
/// two small puffs trailing up to the creature is *somebody* thinking aloud,
/// and the whole of this screen rests on there being somebody there — so every
/// line it says is in one of these, and everything the learner does (a field,
/// buttons, the card) is outside them.
struct SpeechBubble<Content: View>: View {

    @ViewBuilder var content: Content

    var body: some View {
        content
            .multilineTextAlignment(.center)
            .padding(.horizontal, ThoughtShape.edge + 14)
            .padding(.vertical, ThoughtShape.edge + 10)
            .padding(.top, ThoughtShape.trail)
            .background {
                ThoughtShape()
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
            }
            .compositingGroup()
    }
}

/// A scalloped cloud with two small puffs trailing off the top, towards the
/// one who is thinking.
///
/// Every piece is drawn the same way round and filled non-zero, so the
/// overlapping puffs come out as their union: one soft outline, no seams.
nonisolated struct ThoughtShape: Shape {

    /// How far the puffs stand out from the body.
    static let edge: CGFloat = 18
    /// The height reserved above the cloud for the trailing puffs.
    static let trail: CGFloat = 34

    func path(in rect: CGRect) -> Path {
        let r = Self.edge
        let body = CGRect(
            x: rect.minX + r, y: rect.minY + Self.trail + r,
            width: max(rect.width - r * 2, 1), height: max(rect.height - Self.trail - r * 2, 1)
        )

        var path = Path(roundedRect: body, cornerRadius: min(24, body.height / 2), style: .circular)

        func puff(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
            path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }

        let across = max(2, Int((body.width / (r * 1.7)).rounded(.up)))
        for i in 0...across {
            let x = body.minX + body.width * CGFloat(i) / CGFloat(across)
            puff(x, body.minY, r)
            puff(x, body.maxY, r)
        }
        let down = max(1, Int((body.height / (r * 1.7)).rounded(.up)))
        for i in 1..<down {
            let y = body.minY + body.height * CGFloat(i) / CGFloat(down)
            puff(body.minX, y, r)
            puff(body.maxX, y, r)
        }

        puff(rect.midX - 4, rect.minY + 4, 3.5)
        puff(rect.midX + 2, rect.minY + 16, 6)
        return path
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
