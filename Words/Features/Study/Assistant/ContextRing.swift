import SwiftUI

/// How full the conversation's context is: a small ring in the chat's field,
/// blue turning red, with a mark where compacting is advised. Pressing it
/// opens the details and the Compact button (DECISIONS п. 137).
struct ContextRing: View {
    let gauge: ContextGauge
    let canCompact: Bool
    let isCompacting: Bool
    let compacted: ChatCompaction?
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
        .help("Context: \(percent)% full")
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
            Text("Context").font(.headline)
            Text("About \(gauge.usedTokens.formatted()) of \(gauge.window.tokens.formatted()) tokens used")
                .font(.callout)
            Text(gauge.isPastAdvice
                 ? "Past the mark, answers get slower. Compact summarises earlier messages so the chat can go on."
                 : "Past the mark on the ring, answers get slower. Compact before then to keep them quick.")
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let compacted {
                Text("Earlier messages were summarised \(compacted.date, style: .relative) ago.")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            }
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
                    Button("Compact", action: compact).disabled(!canCompact)
                }
            }
        }
        .padding(14)
        .frame(width: 260)
    }
}
