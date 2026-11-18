import Foundation

/// One field before and after, as text (`Entry.text(of:)`).
nonisolated struct WordyFieldChange: Codable, Hashable, Sendable {
    var entryID: UUID
    /// How the word reads now, for the card that shows the change.
    var term: String
    var field: EntryField
    var before: String
    var after: String
    /// Whether the field was marked as Wordy's before this change.
    var wasMarked: Bool
}

nonisolated enum WordySkipReason: String, Codable, Hashable, Sendable {
    case noTerm, noMeaning
    /// The same word earlier in the same list.
    case repeated
    /// The meaning is the word again, "Löffel = Löffel": what small models
    /// wrote when they did not know the meaning (stage 25d).
    case sameAsWord
    /// The meaning is not in the alphabet of the library's meanings: "spoon"
    /// in a library of Russian meanings (`MeaningScript`).
    case meaningLanguage
    /// The word is in the learner's own alphabet, not the one learned.
    case wordLanguage
}

nonisolated struct WordySkipped: Hashable, Sendable {
    var text: String
    var reason: WordySkipReason
}

/// Everything Apply would do, worked out before anything is written.
nonisolated struct WordyProposal: Hashable, Sendable {
    var profileID: UUID
    /// A deck to create; its identifier is already chosen.
    var newDeck: Deck? = nil
    /// Where the new words go: the new deck, an existing one, or nowhere.
    var targetDeckID: UUID? = nil
    var newEntries: [Entry] = []
    /// Words already here that get an example (and its translation).
    var fills: [WordyFieldChange] = []
    /// Words already here that the list had nothing to add to.
    var keptDuplicates: [String] = []
    var edits: [WordyFieldChange] = []
    var settingsBefore: StudySettings?
    var settingsAfter: StudySettings?
    var skipped: [WordySkipped] = []

    var isEmpty: Bool {
        newDeck == nil && newEntries.isEmpty && fills.isEmpty && edits.isEmpty && settingsAfter == nil
    }

    /// Short English lines for the model's answer to the tool call.
    var summary: [String] {
        var lines: [String] = []
        if let newDeck { lines.append("New deck “\(newDeck.name)”") }
        if !newEntries.isEmpty {
            lines.append("\(newEntries.count) new word\(newEntries.count == 1 ? "" : "s")")
        }
        if !keptDuplicates.isEmpty || !fills.isEmpty {
            let filled = fills.filter { $0.field == .example }.count
            let already = keptDuplicates.count + filled
            lines.append("\(already) already in your library (\(filled) get an example)")
        }
        for change in edits {
            lines.append("\(change.term) — \(change.field.promptName): “\(change.before)” → “\(change.after)”")
        }
        if let before = settingsBefore, let after = settingsAfter {
            lines += Self.settingsLines(from: before, to: after)
        }
        for skip in skipped {
            switch skip.reason {
            case .noTerm: lines.append("Skipped a line with no word")
            case .noMeaning: lines.append("Skipped “\(skip.text)”: no meaning")
            case .repeated: lines.append("Skipped “\(skip.text)”: listed twice")
            case .sameAsWord: lines.append("Skipped “\(skip.text)”: the meaning was the word again")
            case .meaningLanguage: lines.append("Skipped “\(skip.text)”: the meaning was not in the library's language")
            case .wordLanguage: lines.append("Skipped “\(skip.text)”: not a word of the language learned")
            }
        }
        return lines
    }

    /// The settings that change, in English for the model. The card of
    /// changes says the same in the interface language: `WordyCard.settingsRows`.
    static func settingsLines(from before: StudySettings, to after: StudySettings) -> [String] {
        func number(_ value: Int?) -> String { value.map(String.init) ?? "no limit" }
        var lines: [String] = []
        if before.dailyNewLimit != after.dailyNewLimit {
            lines.append("New words a day: \(before.dailyNewLimit) → \(after.dailyNewLimit)")
        }
        if before.weekdayNewLimit != after.weekdayNewLimit {
            lines.append("New words a day on weekdays: \(before.weekdayNewLimit.map(String.init) ?? "as usual") → \(after.weekdayNewLimit.map(String.init) ?? "as usual")")
        }
        if before.weekendNewLimit != after.weekendNewLimit {
            lines.append("New words a day on weekends: \(before.weekendNewLimit.map(String.init) ?? "as usual") → \(after.weekendNewLimit.map(String.init) ?? "as usual")")
        }
        if before.dailyReviewLimit != after.dailyReviewLimit {
            lines.append("Reviews a day: \(number(before.dailyReviewLimit)) → \(number(after.dailyReviewLimit))")
        }
        if before.studyDirection != after.studyDirection {
            lines.append("Direction: \(before.studyDirection.promptName) → \(after.studyDirection.promptName)")
        }
        if before.desiredRetention != after.desiredRetention {
            lines.append("Retention: \(Int((before.desiredRetention * 100).rounded()))% → \(Int((after.desiredRetention * 100).rounded()))%")
        }
        return lines
    }
}

/// What Undo needs, written down at Apply. The app keeps it (stage 16b: in
/// the chat file), so that Undo works after a restart (DECISIONS п. 146).
/// Format 1; anything added later is optional.
nonisolated struct WordyReceipt: Codable, Hashable, Sendable, Identifiable {
    var format = 1
    var id: UUID
    var profileID: UUID
    var appliedAt: Date
    var createdDeckID: UUID?
    var createdEntryIDs: [UUID]
    /// Edits and fills, as they were applied.
    var fieldChanges: [WordyFieldChange]
    var settingsBefore: StudySettings?
    var settingsAfter: StudySettings?
}

nonisolated struct WordyUndoResult: Hashable, Sendable {
    var restoredFields = 0
    /// The words taken away again, so that the store can let go of their files.
    var removedEntries: [Entry] = []
    var removedDeck = false
    var restoredSettings = false
    /// Created words that were studied since, and so stay.
    var keptStudied: [String] = []
    /// Fields and settings the learner changed after Apply, and so stay.
    var keptEdited: [String] = []

    var isComplete: Bool { keptStudied.isEmpty && keptEdited.isEmpty }
}
