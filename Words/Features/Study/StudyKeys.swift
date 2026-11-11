import Foundation

/// A key the sitting gives to the card.
nonisolated enum StudyKey: Hashable {
    /// Space: show the answer.
    case reveal
    /// 1–4.
    case grade(ReviewGrade)
    /// P.
    case hearWord
    /// ⇧P.
    case hearExample
    /// Esc: stop for now.
    case stop
}

/// Which keys belong to the card right now.
///
/// Kept out of the view so the choice between the card and the chat's field
/// can be checked without a window.
nonisolated enum StudyKeys {

    /// None while the learner types in the chat: a "3" in a question is typed,
    /// not an answer to the card, and Esc is the field's own, which takes the
    /// cursor out of it. An open chat that is not being typed in takes no keys
    /// from the card.
    static func active(isTypingInChat: Bool, isRevealed: Bool) -> Set<StudyKey> {
        guard !isTypingInChat else { return [] }

        var keys: Set<StudyKey> = [.stop, .hearWord, .hearExample]
        if isRevealed {
            for grade in ReviewGrade.allCases { keys.insert(.grade(grade)) }
        } else {
            keys.insert(.reveal)
        }
        return keys
    }
}
