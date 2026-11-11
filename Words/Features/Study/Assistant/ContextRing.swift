import SwiftUI

/// How full the conversation's context is: a small ring in the chat's field,
/// blue turning red, with a mark where compacting is advised. Pressing it
/// opens the details and the Compact button (DECISIONS п. 137).
struct ContextRing: View {
    let gauge: ContextGauge
    let canCompact: Bool
    let isCompacting: Bool
    let problem: String?
    let compact: () -> Void

    @State private var showsDetails = false
    @State private var showsTooltip = false

    private var percent: Int { Int((gauge.fraction * 100).rounded()) }
    private var tint: Color { Color.blue.mix(with: .red, by: gauge.redness) }

    var body: some View {
        Button { showsDetails.toggle() } label: {
            ring
                .frame(width: 14, height: 14)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { showsTooltip = $0 }
        .overlay(alignment: .topTrailing) {
            if showsTooltip, !showsDetails {
                tooltip.alignmentGuide(.top) { $0[.bottom] + 10 }
            }
        }
        .animation(.easeOut(duration: 0.12), value: showsTooltip)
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

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Compact summarises the earlier messages so the chat can go on, and the context empties.")
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if isCompacting {
                    ProgressView().controlSize(.small)
                    Text("Summarising…").font(.callout)
                } else {
                    Button("Compact") {
                        showsDetails = false
                        compact()
                    }
                    .disabled(!canCompact)
                }
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    /// Hovering the ring: how much of the window is used, as a small dark card.
    private var tooltip: some View {
        VStack(spacing: 6) {
            Text("Context window:")
                .foregroundStyle(.white.opacity(0.6))
            Text("\(percent)% used (\(100 - percent)% left)")
            Text("\(Self.short(gauge.usedTokens)) / \(Self.short(gauge.window.tokens)) tokens used")
        }
        .font(.callout)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .fixedSize()
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(Color(white: 0.16), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08))
        }
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .allowsHitTesting(false)
    }

    /// 36 000 → "36k", 258 000 → "258k"; under a thousand as it is.
    static func short(_ tokens: Int) -> String {
        tokens < 1_000 ? "\(tokens)" : "\(Int((Double(tokens) / 1_000).rounded()))k"
    }
}
