import SwiftUI

/// What the model thought before it answered (F47). While it thinks, its
/// thoughts run in a small grey window that keeps to the newest line; once
/// the answer begins they fold into "Thought for 12 s", which opens them again.
struct ThoughtView: View {
    let thought: String
    /// Nil while it is still thinking.
    let seconds: Double?
    /// The answer is still coming.
    let isArriving: Bool

    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if seconds == nil, isArriving {
            live
        } else {
            folded
        }
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Thinking…", systemImage: "brain")
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
            ScrollView {
                TypedText(text: thought, isArriving: true, color: Palette.secondaryText)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            .scrollIndicators(.never)
            .frame(maxHeight: 80)
            // The older lines fade out at the top as new ones push them up.
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3)],
                               startPoint: .top, endPoint: .bottom)
            }
            .quoteRule()
        }
    }

    private var folded: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.smooth(duration: 0.25)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "brain")
                    title
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            .help(isOpen ? "Hide what the AI thought" : "Show what the AI thought")

            if isOpen {
                Text(TypedText.formatted(thought))
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .quoteRule()
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var title: some View {
        if let seconds {
            let whole = Duration.seconds(max(1, Int(seconds.rounded())))
            Text("Thought for \(whole, format: .units(allowed: [.minutes, .seconds], width: .abbreviated))")
        } else {
            // Stopped before it finished thinking.
            Text("Thoughts")
        }
    }
}

private extension View {
    /// A thin line down the left, as a quotation has.
    func quoteRule() -> some View {
        padding(.leading, 10)
            .overlay(alignment: .leading) {
                Capsule().fill(Palette.subtleFill).frame(width: 2)
            }
    }
}
