import Foundation

/// A block of the card of changes: a heading and the lines under it.
nonisolated struct WordyCardSection: Hashable, Sendable {
    var title: String
    var rows: [String]
}

/// The words on the card of changes a chat shows under Wordy's answer
/// (DECISIONS п. 154). Plain functions, so that they are checked without a
/// window.
nonisolated enum WordyCard {

    /// Rows shown before "Show all N".
    static let shortRows = 5

    static func sections(for proposal: WordyProposal, in library: Library) -> [WordyCardSection] {
        let profile = library.profile(id: proposal.profileID)
        var sections: [WordyCardSection] = []

        if let deck = proposal.newDeck {
            sections.append(WordyCardSection(title: String(localized: "New deck “\(deck.name)”"), rows: []))
        }
        if !proposal.newEntries.isEmpty {
            let count = proposal.newEntries.count
            var title = String(localized: "\(count) new words")
            if proposal.newDeck == nil, let id = proposal.targetDeckID, let deck = library.deck(id: id) {
                title = String(localized: "\(count) new words in “\(deck.name)”")
            }
            let rows = proposal.newEntries.map { entry in
                "\(profile.map { entry.displayTerm(in: $0) } ?? entry.term) — \(entry.meaning)"
            }
            sections.append(WordyCardSection(title: title, rows: rows))
        }
        let examples = proposal.fills.filter { $0.field == .example }
        if !examples.isEmpty {
            sections.append(WordyCardSection(
                title: String(localized: "Examples for words you have"),
                rows: examples.map { "\($0.term) — “\($0.after)”" }))
        }
        if !proposal.keptDuplicates.isEmpty {
            sections.append(WordyCardSection(title: String(localized: "Already in your library"), rows: proposal.keptDuplicates))
        }
        if !proposal.edits.isEmpty {
            let code = profile?.learningCode ?? ""
            func shown(_ change: WordyFieldChange, _ value: String) -> String {
                guard change.field == .gender, let gender = Gender(rawValue: value) else { return value }
                return LanguageGenders.mark(gender, language: code)?.text ?? gender.short
            }
            let rows = proposal.edits.map { change -> String in
                let after = shown(change, change.after)
                if change.before.isEmpty { return "\(change.term) — \(change.field.title): “\(after)”" }
                return "\(change.term) — \(change.field.title): “\(shown(change, change.before))” → “\(after)”"
            }
            sections.append(WordyCardSection(title: String(localized: "Changes"), rows: rows))
        }
        if let before = proposal.settingsBefore, let after = proposal.settingsAfter {
            sections.append(WordyCardSection(
                title: String(localized: "Study settings"),
                rows: settingsRows(from: before, to: after)))
        }
        if !proposal.skipped.isEmpty {
            let rows = proposal.skipped.map { skip -> String in
                switch skip.reason {
                case .noTerm: String(localized: "Skipped a line with no word")
                case .noMeaning: String(localized: "Skipped “\(skip.text)”: no meaning")
                case .repeated: String(localized: "Skipped “\(skip.text)”: listed twice")
                case .sameAsWord: String(localized: "Skipped “\(skip.text)”: no translation")
                case .meaningLanguage: String(localized: "Skipped “\(skip.text)”: meaning in another language")
                case .wordLanguage: String(localized: "Skipped “\(skip.text)”: word in another language")
                }
            }
            sections.append(WordyCardSection(title: String(localized: "Skipped"), rows: rows))
        }
        return sections
    }

    /// The settings that change, for the card. `WordyProposal.settingsLines`
    /// says the same in English for the model.
    static func settingsRows(from before: StudySettings, to after: StudySettings) -> [String] {
        func number(_ value: Int?) -> String { value.map(String.init) ?? String(localized: "no limit") }
        func usual(_ value: Int?) -> String { value.map(String.init) ?? String(localized: "as usual") }
        func percent(_ value: Double) -> Int { Int((value * 100).rounded()) }
        var rows: [String] = []
        if before.dailyNewLimit != after.dailyNewLimit {
            rows.append(String(localized: "New words a day: \(String(before.dailyNewLimit)) → \(String(after.dailyNewLimit))"))
        }
        if before.weekdayNewLimit != after.weekdayNewLimit {
            rows.append(String(localized: "New words a day on weekdays: \(usual(before.weekdayNewLimit)) → \(usual(after.weekdayNewLimit))"))
        }
        if before.weekendNewLimit != after.weekendNewLimit {
            rows.append(String(localized: "New words a day on weekends: \(usual(before.weekendNewLimit)) → \(usual(after.weekendNewLimit))"))
        }
        if before.dailyReviewLimit != after.dailyReviewLimit {
            rows.append(String(localized: "Reviews a day: \(number(before.dailyReviewLimit)) → \(number(after.dailyReviewLimit))"))
        }
        if before.studyDirection != after.studyDirection {
            rows.append(String(localized: "Direction: \(before.studyDirection.title) → \(after.studyDirection.title)"))
        }
        if before.desiredRetention != after.desiredRetention {
            rows.append(String(localized: "Retention: \(percent(before.desiredRetention))% → \(percent(after.desiredRetention))%"))
        }
        return rows
    }

    /// "Applied · 2 new words in “Airport” · 1 example"
    static func appliedLine(_ receipt: WordyReceipt, in library: Library) -> String {
        var parts: [String] = []
        let created = receipt.createdEntryIDs.count
        if created > 0 {
            var text = String(localized: "\(created) new words")
            let deckID = receipt.createdDeckID
                ?? receipt.createdEntryIDs.lazy.compactMap { library.entry(id: $0)?.deckID }.first
            if let deckID, let deck = library.deck(id: deckID) { text = String(localized: "\(created) new words in “\(deck.name)”") }
            parts.append(text)
        }
        let examples = receipt.fieldChanges.filter { $0.field == .example }.count
        if examples > 0 { parts.append(String(localized: "\(examples) examples")) }
        let others = receipt.fieldChanges.filter { $0.field != .example && $0.field != .exampleTranslation }.count
        if others > 0 { parts.append(String(localized: "\(others) changes")) }
        if receipt.settingsAfter != nil { parts.append(String(localized: "study settings")) }
        return ([String(localized: "Applied")] + parts).joined(separator: " · ")
    }

    static func undoneLine(kept: [String]) -> String {
        kept.isEmpty ? String(localized: "Undone") : String(localized: "Undone, except: \(kept.joined(separator: ", ")) — changed or studied since")
    }
}
