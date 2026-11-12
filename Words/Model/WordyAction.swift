import Foundation

/// A field Wordy may write on a word that is already here (F29).
///
/// The meaning is not in the list, and neither is anything of the schedule:
/// what Wordy may change is what a card says, never what the learner has
/// answered.
nonisolated enum WordyField: String, Codable, CaseIterable, Hashable, Sendable {
    case spelling, gender, transcription, example, exampleTranslation, note

    var entryField: EntryField {
        switch self {
        case .spelling: .term
        case .gender: .gender
        case .transcription: .transcription
        case .example: .example
        case .exampleTranslation: .exampleTranslation
        case .note: .note
        }
    }
}

/// What a tool call asks for, before anything has checked it.
nonisolated enum WordyAction: Hashable, Sendable {
    case addWords(profileID: UUID, deckName: String?, words: [WordyNewWord])
    case editWords(profileID: UUID, edits: [WordyEdit])
    case changeSettings(profileID: UUID, change: WordySettingsChange)
}

nonisolated struct WordyNewWord: Hashable, Sendable {
    var term: String
    var meaning: String
    /// Known apart from the spelling: a list that names it in a column of
    /// its own. An article typed in front of the word still wins.
    var gender: Gender? = nil
    var example: String = ""
    var exampleTranslation: String = ""
    var transcription: String = ""
    var note: String = ""
}

nonisolated struct WordyEdit: Hashable, Sendable {
    var entryID: UUID
    var field: WordyField
    var value: String
}

nonisolated enum WordyDays: String, Codable, Hashable, Sendable {
    case all, weekdays, weekends
}

nonisolated enum WordyReviewLimit: Hashable, Sendable {
    case none
    case limit(Int)
}

nonisolated struct WordySettingsChange: Hashable, Sendable {
    var newPerDay: Int? = nil
    var days: WordyDays = .all
    /// `nil` leaves the review limit as it is.
    var reviewsPerDay: WordyReviewLimit? = nil
    var direction: StudyDirection? = nil
    /// A share, 0.80…0.97.
    var retention: Double? = nil
}
