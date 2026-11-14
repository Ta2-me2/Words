import SwiftUI

/// The numbers and fonts of a card, in one place.
///
/// Two views draw a card: `CardFace`, which shows one, and `WordCardEditor`,
/// which is one being made (F33). They are meant to be the same thing to look
/// at, and what keeps them so is that neither has a number of its own.
nonisolated enum CardStyle {

    // MARK: - Gaps

    /// Between the rows of a card: the word, the picture, the line, the answer.
    static let spacing: CGFloat = 16
    /// Between the parts of the answer: the meaning, the listen button, the example.
    static let answerSpacing: CGFloat = 8
    /// Between the example and its translation, and above the pair.
    static let exampleSpacing: CGFloat = 2
    /// Between the word and how it is said.
    static let wordSpacing: CGFloat = 4
    /// Between the example and its listen button.
    static let exampleButtonSpacing: CGFloat = 6
    /// The line between what is asked and what answers it.
    static let ruleWidth: CGFloat = 96

    // MARK: - The picture

    static let pictureRadius: CGFloat = 8
    static let pictureHeights: ClosedRange<CGFloat> = 64...240
    static let pictureMaxWidth: CGFloat = 360

    // MARK: - Fonts

    static let word = Font.largeTitle.weight(.semibold)
    static let transcription = Font.title3
    static let example = Font.callout.italic()
    static let translation = Font.callout
    static let note = Font.caption

    // MARK: - The gender mark

    /// An article is set in the word's own size; a label is a note beside it.
    static func font(for mark: GenderMark) -> Font {
        mark.isSpoken ? word : .callout
    }

    /// Nothing between an elided article and its word — *l'eau* is one thing
    /// to look at, not two — and the usual gap after everything else.
    static func spacing(after mark: GenderMark?) -> CGFloat {
        guard let mark else { return 12 }
        return mark.spacer.isEmpty ? 0 : 12
    }

    // MARK: - The meaning

    /// How a meaning is set, which depends on how much of it there is.
    enum MeaningSize {
        /// A word or two: as big as the word it answers.
        case word
        /// A sentence or three.
        case lines
        /// A paragraph or a table: set to be read, from the leading edge.
        case text

        var font: Font {
            switch self {
            case .word: .largeTitle
            case .lines: .title2
            case .text: .body
            }
        }

        var alignment: TextAlignment {
            self == .text ? .leading : .center
        }
    }

    static func meaningSize(of meaning: String) -> MeaningSize {
        let lines = meaning.split(separator: "\n").count
        if meaning.count <= 40 && lines <= 1 { return .word }
        if meaning.count <= 140 && lines <= 3 { return .lines }
        return .text
    }
}
