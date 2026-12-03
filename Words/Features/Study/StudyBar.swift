import SwiftUI

/// How far a sitting has got and what it still has (F49): filled in the
/// accent colour for what is done, and the rest tinted, dimmed, by kind —
/// reviews, new words, words that come back. A word that is answered moves
/// from its tint into the fill, or, sent back, to the end of the bar.
struct StudyBar: View {
    let mix: StudyMix

    /// Dim enough that the fill is what reads as progress.
    private static let tint = 0.3
    /// The fill stands proud of the track, and glows a little: what is done
    /// is the line that moves, the tints only say what it still has to cover.
    private static let fillHeight: CGFloat = 8
    private static let trackHeight: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            let shares = mix.shares
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: width * shares[0])
                    part(Palette.dueReview, shares[1], width)
                    part(Palette.newWord, shares[2], width)
                    part(Palette.stillLearning, shares[3], width)
                }
                .frame(height: Self.trackHeight)
                .background(Palette.subtleFill)
                .clipShape(.capsule)

                Capsule()
                    .fill(Palette.selection)
                    .frame(width: width * shares[0], height: Self.fillHeight)
                    .shadow(color: Palette.selection.opacity(0.6), radius: 3)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: Self.fillHeight)
        .animation(.easeInOut(duration: 0.25), value: mix)
        .help(Text(summary))
        .accessibilityElement()
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue(Text(summary))
    }

    private func part(_ color: Color, _ share: Double, _ width: CGFloat) -> some View {
        color.opacity(Self.tint).frame(width: width * share)
    }

    private var summary: LocalizedStringResource {
        "Done: \(mix.done) · Reviews: \(mix.reviews) · New: \(mix.new) · Learning: \(mix.learning)"
    }
}
