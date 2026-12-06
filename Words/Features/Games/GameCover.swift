import SwiftUI

/// One game on the shelf: a cover, what the game is, how it has been going,
/// the words it would be played with, and the button that opens it.
struct GameCover<DeckMenu: View>: View {
    let game: GameKind
    let figures: [ShelfFigure]
    /// Shown instead of the deck menu when the game cannot be played at all.
    var missing: String?
    var note: String?
    var canPlay = true
    @ViewBuilder var picker: DeckMenu
    let play: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GameArtwork(game: game)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .accessibilityHidden(true)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(game.title)
                        .font(.title3.weight(.semibold))
                    Text(game.summary)
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: 26) {
                    ForEach(figures, id: \.label) { FigureView(figure: $0) }
                }

                HStack(alignment: .center, spacing: 8) {
                    if let missing {
                        Text(missing)
                            .font(.callout)
                            .foregroundStyle(Palette.secondaryText)
                    } else {
                        // Never `fixedSize`: a menu is as wide as its longest
                        // deck name, and one long name would push the row out
                        // of the card. It gives way; Play does not.
                        picker
                            .labelsHidden()
                            .help("Which words the game is played with")
                    }

                    Spacer(minLength: 8)

                    Button("Play", action: play)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .fixedSize()
                        .disabled(!canPlay)
                }

                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Metrics.cardPadding)
        }
        .background(Palette.card)
        .clipShape(.rect(cornerRadius: Metrics.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .strokeBorder(Palette.separator)
        }
    }
}

/// A number and what it counts; a dash is quieter than a number.
private struct FigureView: View {
    let figure: ShelfFigure

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(figure.value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(figure.value == GameShelf.dash ? Palette.tertiaryText : Palette.primaryText)
            Text(figure.label)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The picture at the top of a cover. A game with artwork of its own gets the
/// night of its menu behind it; one drawn from a symbol, the app's tint.
private struct GameArtwork: View {
    let game: GameKind

    /// Where the stars sit, as shares of the width and height. Fixed, so the
    /// cover never looks different from one visit to the next.
    private static let stars: [(Double, Double)] = [
        (0.08, 0.18), (0.17, 0.62), (0.26, 0.30), (0.34, 0.80), (0.45, 0.14), (0.58, 0.70),
        (0.66, 0.24), (0.74, 0.55), (0.83, 0.12), (0.90, 0.40), (0.95, 0.78), (0.52, 0.42),
    ]

    var body: some View {
        switch game.icon {
        case .artwork(let name):
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0x17 / 255, green: 0x1C / 255, blue: 0x2C / 255),
                        Color(red: 0x2A / 255, green: 0x33 / 255, blue: 0x50 / 255),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                GeometryReader { proxy in
                    ForEach(Array(Self.stars.enumerated()), id: \.offset) { _, star in
                        Circle()
                            .fill(.white.opacity(0.55))
                            .frame(width: 2, height: 2)
                            .position(x: proxy.size.width * star.0, y: proxy.size.height * star.1)
                    }
                }
                Image(name)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 88, height: 88)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            }
        case .symbol(let name):
            ZStack {
                LinearGradient(
                    colors: [Palette.selection.opacity(0.22), Palette.selection.opacity(0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack(spacing: 10) {
                    Image(systemName: name)
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(Palette.selection)
                    if let caption = game.coverCaption {
                        Text(caption)
                            .font(.system(.title2, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.selection.opacity(0.8))
                    }
                }
            }
        }
    }
}
