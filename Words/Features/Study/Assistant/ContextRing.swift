import SwiftUI

/// How full the conversation's context is: a small ring in the chat's field,
/// blue turning red, with a mark where compacting is advised. Pressing it
/// opens a card with the numbers and the Compact button (DECISIONS пп. 137, 141).
struct ContextRing: View {
    let gauge: ContextGauge
    let canCompact: Bool
    let isCompacting: Bool
    let problem: String?
    let compact: () -> Void

    @State private var showsDetails = false

    private var percent: Int { Int((gauge.fraction * 100).rounded()) }
    private var tint: Color { Color.blue.mix(with: .red, by: gauge.redness) }

    var body: some View {
        Button { showsDetails.toggle() } label: {
            ring
                .frame(width: 14, height: 14)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Context \(percent)% full")
        .popover(isPresented: $showsDetails, arrowEdge: .top) { details }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Palette.subtleFill, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: gauge.fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            // The mark: where answers start to get slower.
            Capsule()
                .fill(Palette.secondaryText)
                .frame(width: 1.5, height: 5)
                .offset(y: -7)
                .rotationEffect(.degrees(360 * Double(gauge.window.advisedTokens) / Double(gauge.window.tokens)))
        }
    }

    /// What the ring says, with Compact in it: a small card that opens on
    /// pressing the ring.
    private var details: some View {
        VStack(spacing: 8) {
            Text("Context window:")
                .foregroundStyle(Palette.secondaryText)
            Text("\(percent)% used (\(100 - percent)% left)")
                .fontWeight(.medium)
            Text("\(Self.short(gauge.usedTokens)) / \(Self.short(gauge.window.tokens)) tokens used")
                .fontWeight(.medium)
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Group {
                if isCompacting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Summarising…").font(.callout)
                    }
                } else {
                    Button("Compact") {
                        showsDetails = false
                        compact()
                    }
                    .disabled(!canCompact)
                }
            }
            .padding(.top, 4)
        }
        .font(.callout)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(width: 230)
    }

    /// 36 000 → "36k", 258 000 → "258k"; under a thousand as it is.
    static func short(_ tokens: Int) -> String {
        tokens < 1_000 ? "\(tokens)" : "\(Int((Double(tokens) / 1_000).rounded()))k"
    }
}
