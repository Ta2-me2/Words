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
            sections.append(WordyCardSection(title: "New deck “\(deck.name)”", rows: []))
        }
        if !proposal.newEntries.isEmpty {
            var title = "\(proposal.newEntries.count) new word\(proposal.newEntries.count == 1 ? "" : "s")"
            if proposal.newDeck == nil, let id = proposal.targetDeckID, let deck = library.deck(id: id) {
                title += " in “\(deck.name)”"
            }
            let rows = proposal.newEntries.map { entry in
                "\(profile.map { entry.displayTerm(in: $0) } ?? entry.term) — \(entry.meaning)"
            }
            sections.append(WordyCardSection(title: title, rows: rows))
        }
        let examples = proposal.fills.filter { $0.field == .example }
        if !examples.isEmpty {
            sections.append(WordyCardSection(
                title: "Examples for words you have",
                rows: examples.map { "\($0.term) — “\($0.after)”" }))
        }
        if !proposal.keptDuplicates.isEmpty {
            sections.append(WordyCardSection(title: "Already in your library", rows: proposal.keptDuplicates))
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
            sections.append(WordyCardSection(title: "Changes", rows: rows))
        }
        if let before = proposal.settingsBefore, let after = proposal.settingsAfter {
            sections.append(WordyCardSection(
                title: "Study settings",
                rows: WordyProposal.settingsLines(from: before, to: after)))
        }
        if !proposal.skipped.isEmpty {
            let rows = proposal.skipped.map { skip -> String in
                switch skip.reason {
                case .noTerm: "Skipped a line with no word"
                case .noMeaning: "Skipped “\(skip.text)”: no meaning"
                case .repeated: "Skipped “\(skip.text)”: listed twice"
                }
            }
            sections.append(WordyCardSection(title: "Skipped", rows: rows))
        }
        return sections
    }

    /// "Applied · 2 new words in “Airport” · 1 example"
    static func appliedLine(_ receipt: WordyReceipt, in library: Library) -> String {
        var parts: [String] = []
        let created = receipt.createdEntryIDs.count
        if created > 0 {
            var text = "\(created) new word\(created == 1 ? "" : "s")"
            let deckID = receipt.createdDeckID
                ?? receipt.createdEntryIDs.lazy.compactMap { library.entry(id: $0)?.deckID }.first
            if let deckID, let deck = library.deck(id: deckID) { text += " in “\(deck.name)”" }
            parts.append(text)
        }
        let examples = receipt.fieldChanges.filter { $0.field == .example }.count
        if examples > 0 { parts.append("\(examples) example\(examples == 1 ? "" : "s")") }
        let others = receipt.fieldChanges.filter { $0.field != .example && $0.field != .exampleTranslation }.count
        if others > 0 { parts.append("\(others) change\(others == 1 ? "" : "s")") }
        if receipt.settingsAfter != nil { parts.append("study settings") }
        return (["Applied"] + parts).joined(separator: " · ")
    }

    static func undoneLine(kept: [String]) -> String {
        kept.isEmpty ? "Undone" : "Undone, except: \(kept.joined(separator: ", ")) — changed or studied since"
    }
}
