import SwiftUI

/// How full the conversation's context is: a small pie in the chat's field —
/// a filled sector in a thin circle, the accent colour turning red — with a
/// mark where compacting is advised. Pressing it opens a card with the
/// numbers and the Compact button (DECISIONS пп. 137, 141, 208).
///
/// A sector rather than an arc: an arc from twelve o'clock beside the send
/// button is the shape of a spinner, and read as "still loading" after the
/// answer was in (В-001). The circle is drawn in `secondaryText`, not in a
/// faint fill, so that it is there at 3% too.
struct ContextRing: View {
    let gauge: ContextGauge
    let canCompact: Bool
    let isCompacting: Bool
    let problem: String?
    let compact: () -> Void

    @State private var showsDetails = false

    private var percent: Int { Int((gauge.fraction * 100).rounded()) }
    private var tint: Color { Palette.selection.mix(with: .red, by: gauge.redness) }

    var body: some View {
        Button { showsDetails.toggle() } label: {
            ring
                .frame(width: 14, height: 14)
                .iconTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Context \(percent)% full")
        .popover(isPresented: $showsDetails, arrowEdge: .top) { details }
    }

    private var ring: some View {
        ZStack {
            PieSlice(fraction: gauge.fraction)
                .fill(tint)
                .padding(0.5)
            Circle()
                .strokeBorder(Palette.secondaryText, lineWidth: 1)
            // The mark: where answers start to get slower. Inside the circle,
            // from its edge towards the middle.
            Capsule()
                .fill(Palette.secondaryText)
                .frame(width: 1.5, height: 3.5)
                .offset(y: -5.25)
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

/// A filled sector from twelve o'clock, clockwise: the part of a circle that
/// `fraction` covers.
nonisolated private struct PieSlice: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let share = min(max(fraction, 0), 1)
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        guard share < 1 else { return Path(ellipseIn: rect) }
        var path = Path()
        guard share > 0 else { return path }
        path.move(to: centre)
        path.addArc(
            center: centre, radius: radius,
            startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * share),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
