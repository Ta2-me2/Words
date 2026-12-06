import SwiftUI

/// The complete colour vocabulary.
///
/// Nothing here is picked by eye. Every value comes from the system, which is
/// what keeps the app correct in both themes, at any accent colour, and in the
/// next version of macOS.
enum Palette {

    // MARK: - Meaning
    //
    // A colour of state goes on a symbol, never on the words beside it: system
    // orange, green and red on white are 2.2–3.6:1, and the text they would
    // colour is the error, the refusal or the answer — what most needs reading.
    // The words stay `primaryText`; `StatusLabel` puts the two together.

    /// Selection and interactive emphasis. Follows the user's accent colour.
    static let selection = Color.accentColor

    /// A word that was known and has been forgotten.
    static let critical = Color.red

    /// Something that wants attention but is not wrong.
    static let warning = Color.orange

    /// A word that came back easily; a finished session.
    static let complete = Color.green

    /// A day that kept the streak going.
    static let streak = Color.orange

    /// A day the streak was frozen.
    static let frozen = Color.cyan

    /// A symbol or text on a bright fill — a streak day, a frozen day, the
    /// save-failure bar. Those fills are bright in both themes, so this is dark
    /// in both: white on them is 1.8–3.6:1, this is 5.2:1 and better.
    static let onBrightFill = Color.black.opacity(0.85)

    // MARK: - What a sitting has left (F49)

    /// Only on the bar over the card, and there dimmed: the accent colour
    /// filling it is what moves, these only say what it still has to cover.
    /// Words learned before, due today.
    static let dueReview = Color.green
    /// Words never answered.
    static let newWord = Color.purple
    /// Words that come back before the sitting ends.
    static let stillLearning = Color.orange

    // MARK: - Surfaces

    /// Card and row surface, sitting on the window background.
    static let card = Color(nsColor: .controlBackgroundColor)

    /// The page itself.
    static let page = Color(nsColor: .windowBackgroundColor)

    /// Hairline rules between rows and around cards.
    static let separator = Color(nsColor: .separatorColor)

    /// Fill for chips and wells.
    static let subtleFill = Color(nsColor: .quaternaryLabelColor).opacity(0.5)

    // MARK: - Text

    static let primaryText = Color.primary
    /// Anything meant to be read that is not the main thing: labels, hints,
    /// notes, keys. 3.95:1 on white is the system's own grey (DECISIONS п. 207).
    static let secondaryText = Color.secondary
    /// Only what can go unread: a dash for "nothing yet", a zero, a sample in an
    /// empty field, something switched off. It is 1.9:1 on white, so a word a
    /// learner has to read — or a control they have to find — never uses it.
    static let tertiaryText = Color(nsColor: .tertiaryLabelColor)
}

extension LearningStage {

    /// Stages are not colour-coded. Four coloured labels down a list of words
    /// stop being information and become decoration; the word is what the eye
    /// should land on.
    nonisolated var symbol: String {
        switch self {
        case .new: "circle.dotted"
        case .learning: "circle.lefthalf.filled"
        case .relearning: "arrow.counterclockwise.circle"
        case .review: "checkmark.circle"
        }
    }
}
