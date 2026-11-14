import SwiftUI

/// A recording drawn as a waveform that can be shortened from either end.
///
/// A bar of colour with the loudness drawn across it and a handle at each end
/// of what is kept: pull one in and that much goes dim, pull it back out and
/// it returns. Nothing is cut until the word is added, so nothing is lost by
/// pulling too far. While the take plays, a line moves across it.
struct TakeTrimView: View {
    let peaks: [Float]
    @Binding var trim: TakeTrim
    /// Seconds into the recording while it plays, otherwise `nil`.
    var position: Double?

    private let height: CGFloat = 38
    private let handleWidth: CGFloat = 10
    private let space = "waveform"

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let duration = max(trim.duration, 0.001)
            let left = width * trim.start / duration
            let right = width * trim.end / duration

            ZStack(alignment: .topLeading) {
                Palette.selection

                bars(width: width)

                // What is cut off, dimmed.
                Rectangle()
                    .fill(.black.opacity(0.5))
                    .frame(width: left)
                Rectangle()
                    .fill(.black.opacity(0.5))
                    .frame(width: max(0, width - right))
                    .offset(x: right)

                if let position {
                    Capsule()
                        .fill(.white)
                        .frame(width: 2, height: height - 12)
                        .offset(x: width * position / duration - 1, y: 6)
                }

                // The two ends of what is kept.
                handle
                    .offset(x: left)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                            .onChanged { trim.moveStart(to: Double($0.location.x / width) * duration) }
                    )
                    .accessibilityLabel("Start of the recording")
                handle
                    .offset(x: right - handleWidth)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                            .onChanged { trim.moveEnd(to: Double($0.location.x / width) * duration) }
                    )
                    .accessibilityLabel("End of the recording")
            }
            .coordinateSpace(.named(space))
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .overlay {
                Text(clock(trim.length))
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.35), in: .capsule)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: height)
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(.white.opacity(0.92))
            .frame(width: handleWidth, height: height)
            .overlay {
                Capsule()
                    .fill(Palette.selection.opacity(0.7))
                    .frame(width: 2, height: 12)
            }
            .contentShape(.rect.inset(by: -4))
    }

    private func bars(width: CGFloat) -> some View {
        Canvas { context, size in
            guard !peaks.isEmpty else { return }
            let slot = size.width / CGFloat(peaks.count)
            let barWidth = max(1.5, slot * 0.55)
            for (index, peak) in peaks.enumerated() {
                let barHeight = max(3, CGFloat(peak) * (size.height - 12))
                let rect = CGRect(
                    x: slot * CGFloat(index) + (slot - barWidth) / 2,
                    y: (size.height - barHeight) / 2,
                    width: barWidth,
                    height: barHeight
                )
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(.white.opacity(0.9)))
            }
        }
        .allowsHitTesting(false)
    }

    private func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }
}
