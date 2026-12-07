import SwiftUI

// Wordy moving from one place on a screen to another — from the card's corner
// into the header's chat button, from the middle of Chats into its corner —
// flies and changes size. With Reduce Motion it does neither: it fades out of
// one place and into the other (DESIGNER.md §6.6; design review Д-028). What it
// means — Wordy is now over there — survives; the travel does not.

extension View {
    /// Ties this Wordy to its other place on the screen, so that one flies
    /// into the other. Nothing with Reduce Motion.
    func wordyMatch(_ namespace: Namespace.ID) -> some View {
        modifier(WordyFlight(namespace: namespace))
    }

    /// How this Wordy comes and goes: shrinking or growing to `scale`, or,
    /// with Reduce Motion, only fading.
    func wordyTransition(scale: CGFloat) -> some View {
        modifier(WordyComing(scale: scale))
    }
}

private struct WordyFlight: ViewModifier {
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.matchedGeometryEffect(id: "wordy", in: namespace, properties: .position)
        }
    }
}

private struct WordyComing: ViewModifier {
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : .scale(scale: scale).combined(with: .opacity))
    }
}
