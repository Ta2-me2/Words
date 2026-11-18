import Foundation

/// What Wordy may change, and nothing else (F29).
///
/// Three steps, each a plain function of the library so that all of it is
/// checked without a window: `propose` works out what a request would do and
/// refuses what Wordy may not do; `apply` writes it, and checks afterwards
/// that nothing it must never touch has moved; `undo` takes it back from the
/// receipt `apply` gave.
///
/// There is no way in from here to a deleted word, a changed schedule or a
/// rewritten history. The refusals in `WordyTools` are the first line; the
/// comparison at the end of `apply` is the one that does not depend on anybody
/// having thought of every way to ask.
nonisolated enum WordyChanges {

    /// The most words one request may add.
    static let maximumNewWords = 100

    // MARK: - Proposing

    static func propose(
        _ action: WordyAction,
        in library: Library,
        newID: () -> UUID = UUID.init
    ) -> Result<WordyProposal, WordyRefusal> {
        switch action {
        case .addWords(let profileID, let deckName, let words):
            return proposeAdding(words, deckName: deckName, profileID: profileID, in: library, newID: newID)
        case .editWords(let profileID, let edits):
            return proposeEdits(edits, profileID: profileID, in: library)
        case .changeSettings(let profileID, let change):
            return proposeSettings(change, profileID: profileID, in: library)
        }
    }

    private static func proposeAdding(
        _ words: [WordyNewWord],
        deckName: String?,
        profileID: UUID,
        in library: Library,
        newID: () -> UUID
    ) -> Result<WordyProposal, WordyRefusal> {
        guard let profile = library.profile(id: profileID) else { return .failure(.unknownLanguage) }
        guard words.count <= maximumNewWords else { return .failure(.tooManyWords(maximumNewWords)) }

        var proposal = WordyProposal(profileID: profileID)

        // A deck of that name already there is that deck.
        let name = deckName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty {
            if let existing = library.decks(in: profileID).first(where: { Sameness.isSameDeck($0.name, name) }) {
                proposal.targetDeckID = existing.id
            } else {
                let deck = Deck(id: newID(), profileID: profileID, name: name)
                proposal.newDeck = deck
                proposal.targetDeckID = deck.id
            }
        }

        // The first word of a language that has a spelling is the one filled in.
        var here: [String: Entry] = [:]
        for entry in library.entries(in: profileID) where here[Sameness.wordKey(entry.term)] == nil {
            here[Sameness.wordKey(entry.term)] = entry
        }

        let meaningScripts = MeaningScript.expected(for: profile, in: library)
        var seen: Set<String> = []
        for word in words {
            let typed = word.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = word.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            var example = word.example.trimmingCharacters(in: .whitespacesAndNewlines)
            var translation = word.exampleTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
            // An example that is its own translation is in neither language
            // for sure — small models wrote it in the learner's own (stage 25d2).
            if !example.isEmpty, Sameness.wordKey(example) == Sameness.wordKey(translation)
                || MeaningScript.isInOwnLanguageOnly(example: example, profile: profile) {
                example = ""
                translation = ""
            }
            let transcription = word.transcription.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = word.note.trimmingCharacters(in: .whitespacesAndNewlines)

            // "der Flughafen" is a word and a gender, as it is everywhere else.
            let (term, gender) = LanguageGenders.split(term: typed, language: profile.learningCode)
            let key = Sameness.wordKey(term)
            guard !key.isEmpty else {
                proposal.skipped.append(WordySkipped(text: typed, reason: .noTerm))
                continue
            }
            guard seen.insert(key).inserted else {
                proposal.skipped.append(WordySkipped(text: term, reason: .repeated))
                continue
            }
            guard !MeaningScript.isInOwnLanguageOnly(example: term, profile: profile) else {
                proposal.skipped.append(WordySkipped(text: term, reason: .wordLanguage))
                continue
            }

            if let mine = here[key] {
                // The word stays where it is; what the list may do is give it
                // an example it has none of (DECISIONS п. 9, 148).
                let offered = Entry(
                    profileID: profileID, term: term, meaning: meaning,
                    example: example, exampleTranslation: translation,
                    aiWritten: [.example, .exampleTranslation]
                )
                if mine.exampleAudio == nil, let fill = DuplicateFill.example(for: mine, offered: offered) {
                    proposal.fills += fieldChanges(of: mine, filling: fill)
                } else {
                    proposal.keptDuplicates.append(mine.term)
                }
                continue
            }

            guard !meaning.isEmpty else {
                proposal.skipped.append(WordySkipped(text: term, reason: .noMeaning))
                continue
            }
            // "Löffel = Löffel", "der Koffer = Koffer": not a meaning.
            let bareMeaning = LanguageGenders.split(term: meaning, language: profile.learningCode).term
            guard Sameness.wordKey(bareMeaning) != key else {
                proposal.skipped.append(WordySkipped(text: term, reason: .sameAsWord))
                continue
            }
            if let meaningScripts, !MeaningScript.fits(meaning, meaningScripts) {
                proposal.skipped.append(WordySkipped(text: term, reason: .meaningLanguage))
                continue
            }

            proposal.newEntries.append(Entry(
                id: newID(),
                profileID: profileID,
                deckID: proposal.targetDeckID,
                term: term,
                meaning: meaning,
                gender: gender ?? word.gender,
                transcription: transcription,
                example: example,
                exampleTranslation: translation,
                note: note,
                aiWritten: Set(EntryField.allCases)
            ))
        }

        guard !proposal.newEntries.isEmpty || !proposal.fills.isEmpty else {
            // Every word was in the wrong language: say which one is wanted,
            // so that the model can call again.
            if proposal.skipped.contains(where: { $0.reason == .meaningLanguage }) {
                return .failure(.meaningsInLanguage(LanguageCatalog.englishName(for: profile.nativeCode)))
            }
            return .failure(.nothingToDo)
        }
        // A deck with nothing to put in it is not made.
        if proposal.newEntries.isEmpty {
            proposal.newDeck = nil
            proposal.targetDeckID = nil
        }
        return .success(proposal)
    }

    /// The example and, where there is one, its translation, as two changes.
    private static func fieldChanges(of mine: Entry, filling fill: DuplicateFill.ExampleFill) -> [WordyFieldChange] {
        var changes = [
            WordyFieldChange(
                entryID: mine.id, term: mine.term, field: .example,
                before: mine.example, after: fill.example,
                wasMarked: mine.aiWritten.contains(.example)
            )
        ]
        if fill.exampleTranslation != mine.exampleTranslation {
            changes.append(WordyFieldChange(
                entryID: mine.id, term: mine.term, field: .exampleTranslation,
                before: mine.exampleTranslation, after: fill.exampleTranslation,
                wasMarked: mine.aiWritten.contains(.exampleTranslation)
            ))
        }
        return changes
    }

    private static func proposeEdits(
        _ edits: [WordyEdit],
        profileID: UUID,
        in library: Library
    ) -> Result<WordyProposal, WordyRefusal> {
        guard let profile = library.profile(id: profileID) else { return .failure(.unknownLanguage) }

        // One change per field of a word; the last request for it wins.
        var changes: [WordyFieldChange] = []
        var skipped: [WordyFieldChange] = []

        for edit in edits {
            guard let entry = library.entry(id: edit.entryID), entry.profileID == profileID else {
                return .failure(.unknownWord(edit.entryID.uuidString))
            }
            let field = edit.field.entryField
            let value = edit.value.trimmingCharacters(in: .whitespacesAndNewlines)
            // Wordy writes; it does not blank a field.
            guard !value.isEmpty else { return .failure(.invalidValue(field: edit.field.rawValue, value: "")) }

            var after = value
            switch edit.field {
            case .spelling:
                let key = Sameness.wordKey(value)
                let taken = library.entries(in: profileID).contains {
                    $0.id != entry.id && Sameness.wordKey($0.term) == key
                }
                if taken { return .failure(.spellingTaken(value)) }
            case .gender:
                guard let gender = Gender.parse(value, language: profile.learningCode) else {
                    return .failure(.invalidValue(field: edit.field.rawValue, value: value))
                }
                after = gender.rawValue
            case .example:
                if entry.exampleAudio != nil, value != entry.example {
                    return .failure(.exampleHasRecording(entry.term))
                }
                if MeaningScript.isInOwnLanguageOnly(example: value, profile: profile) {
                    return .failure(.exampleInLanguage(LanguageCatalog.englishName(for: profile.learningCode)))
                }
            case .transcription, .exampleTranslation, .note:
                break
            }

            let change = WordyFieldChange(
                entryID: entry.id, term: entry.term, field: field,
                before: entry.text(of: field), after: after,
                wasMarked: entry.aiWritten.contains(field)
            )
            changes.removeAll { $0.entryID == change.entryID && $0.field == change.field }
            skipped.removeAll { $0.entryID == change.entryID && $0.field == change.field }
            if change.after == change.before { skipped.append(change) } else { changes.append(change) }
        }

        guard !changes.isEmpty else { return .failure(.nothingToDo) }
        var proposal = WordyProposal(profileID: profileID)
        proposal.edits = changes
        return .success(proposal)
    }

    private static func proposeSettings(
        _ change: WordySettingsChange,
        profileID: UUID,
        in library: Library
    ) -> Result<WordyProposal, WordyRefusal> {
        guard let profile = library.profile(id: profileID) else { return .failure(.unknownLanguage) }

        if let n = change.newPerDay, !LanguageProfile.Defaults.newLimitRange.contains(n) {
            return .failure(.invalidValue(field: "newPerDay", value: String(n)))
        }
        if case .limit(let n)? = change.reviewsPerDay, !LanguageProfile.Defaults.reviewLimitRange.contains(n) {
            return .failure(.invalidValue(field: "reviewsPerDay", value: String(n)))
        }
        if let retention = change.retention, !Retention.range.contains(retention) {
            return .failure(.invalidValue(field: "retention", value: String(retention)))
        }
        if change.days != .all, change.newPerDay == nil {
            return .failure(.invalidValue(field: "days", value: change.days.rawValue))
        }

        let before = profile.studySettings
        var after = before
        if let n = change.newPerDay {
            switch change.days {
            case .all:
                after.dailyNewLimit = n
                after.weekdayNewLimit = nil
                after.weekendNewLimit = nil
            case .weekdays: after.weekdayNewLimit = n
            case .weekends: after.weekendNewLimit = n
            }
        }
        switch change.reviewsPerDay {
        case .none?: after.dailyReviewLimit = nil
        case .limit(let n)?: after.dailyReviewLimit = n
        case nil: break
        }
        if let direction = change.direction { after.studyDirection = direction }
        if let retention = change.retention { after.desiredRetention = retention }

        guard after != before else { return .failure(.nothingToDo) }
        var proposal = WordyProposal(profileID: profileID)
        proposal.settingsBefore = before
        proposal.settingsAfter = after
        return .success(proposal)
    }

    // MARK: - Combining

    /// One card per answer (DECISIONS п. 154): what a later call of the same
    /// answer proposes, added to what the earlier ones did.
    static func combine(_ a: WordyProposal, _ b: WordyProposal) -> Result<WordyProposal, WordyRefusal> {
        guard a.profileID == b.profileID else { return .failure(.unknownLanguage) }
        var result = a

        // Decks: new words of one answer go to one place.
        if !a.newEntries.isEmpty, !b.newEntries.isEmpty {
            let same: Bool
            switch (a.newDeck, b.newDeck) {
            case (let x?, let y?): same = Sameness.isSameDeck(x.name, y.name)
            case (nil, nil): same = a.targetDeckID == b.targetDeckID
            default: same = false
            }
            guard same else { return .failure(.oneDeckPerCard) }
        } else if a.newEntries.isEmpty, !b.newEntries.isEmpty {
            result.newDeck = b.newDeck
            result.targetDeckID = b.targetDeckID
        }

        var seen = Set(result.newEntries.map { Sameness.wordKey($0.term) })
        for var entry in b.newEntries {
            let key = Sameness.wordKey(entry.term)
            if seen.insert(key).inserted {
                entry.deckID = result.targetDeckID
                result.newEntries.append(entry)
            } else {
                result.skipped.append(WordySkipped(text: entry.term, reason: .repeated))
            }
        }

        func merge(_ changes: [WordyFieldChange], into list: WritableKeyPath<WordyProposal, [WordyFieldChange]>) {
            for change in changes {
                func matches(_ c: WordyFieldChange) -> Bool { c.entryID == change.entryID && c.field == change.field }
                if let i = result.fills.firstIndex(where: matches) {
                    result.fills[i].after = change.after
                    if result.fills[i].after == result.fills[i].before { result.fills.remove(at: i) }
                } else if let i = result.edits.firstIndex(where: matches) {
                    result.edits[i].after = change.after
                    if result.edits[i].after == result.edits[i].before { result.edits.remove(at: i) }
                } else {
                    result[keyPath: list].append(change)
                }
            }
        }
        merge(b.fills, into: \.fills)
        merge(b.edits, into: \.edits)

        var known = Set(result.keptDuplicates.map { Sameness.wordKey($0) })
        for word in b.keptDuplicates where known.insert(Sameness.wordKey(word)).inserted {
            result.keptDuplicates.append(word)
        }
        result.skipped += b.skipped

        if let wasB = b.settingsBefore, let nowB = b.settingsAfter {
            let before = a.settingsBefore ?? wasB
            var after = a.settingsAfter ?? before
            if wasB.dailyNewLimit != nowB.dailyNewLimit { after.dailyNewLimit = nowB.dailyNewLimit }
            if wasB.weekdayNewLimit != nowB.weekdayNewLimit { after.weekdayNewLimit = nowB.weekdayNewLimit }
            if wasB.weekendNewLimit != nowB.weekendNewLimit { after.weekendNewLimit = nowB.weekendNewLimit }
            if wasB.dailyReviewLimit != nowB.dailyReviewLimit { after.dailyReviewLimit = nowB.dailyReviewLimit }
            if wasB.studyDirection != nowB.studyDirection { after.studyDirection = nowB.studyDirection }
            if wasB.desiredRetention != nowB.desiredRetention { after.desiredRetention = nowB.desiredRetention }
            if after == before {
                result.settingsBefore = nil
                result.settingsAfter = nil
            } else {
                result.settingsBefore = before
                result.settingsAfter = after
            }
        }

        guard !result.isEmpty else { return .failure(.nothingToDo) }
        return .success(result)
    }

    // MARK: - Applying

    /// Writes a proposal, or changes nothing and says why.
    ///
    /// Worked out on a copy that replaces the library only at the end, so a
    /// refusal half-way leaves nothing half-done.
    static func apply(
        _ proposal: WordyProposal,
        to library: inout Library,
        at date: Date = .now,
        newID: () -> UUID = UUID.init
    ) -> Result<WordyReceipt, WordyRefusal> {
        let profileID = proposal.profileID
        guard library.profile(id: profileID) != nil else { return .failure(.unknownLanguage) }

        var next = library
        var createdDeckID: UUID?
        var targetDeckID = proposal.targetDeckID

        if let deck = proposal.newDeck, !proposal.newEntries.isEmpty {
            // Made by somebody else since the proposal: that deck is the deck.
            if let existing = next.decks(in: profileID).first(where: { Sameness.isSameDeck($0.name, deck.name) }) {
                targetDeckID = existing.id
            } else {
                next.upsert(deck)
                createdDeckID = deck.id
            }
        }

        var here: [String: Entry] = [:]
        for entry in next.entries(in: profileID) where here[Sameness.wordKey(entry.term)] == nil {
            here[Sameness.wordKey(entry.term)] = entry
        }

        var createdEntryIDs: [UUID] = []
        var changes = proposal.fills + proposal.edits
        for var entry in proposal.newEntries {
            entry.deckID = targetDeckID
            entry.createdAt = date
            entry.updatedAt = date
            // Spelled the same by somebody since the proposal: it stays, and
            // may be given the example, as in the proposal.
            if next.entry(id: entry.id) == nil, let mine = here[Sameness.wordKey(entry.term)] {
                if mine.exampleAudio == nil, let fill = DuplicateFill.example(for: mine, offered: entry) {
                    changes += fieldChanges(of: mine, filling: fill)
                }
                continue
            }
            next.upsert(entry)
            here[Sameness.wordKey(entry.term)] = entry
            createdEntryIDs.append(entry.id)
        }

        var applied: [WordyFieldChange] = []
        for change in changes {
            guard let index = next.entries.firstIndex(where: { $0.id == change.entryID }) else { continue }
            var entry = next.entries[index]
            // The learner has changed it since the proposal: theirs wins.
            guard entry.text(of: change.field) == change.before else { continue }
            if change.field == .term {
                let key = Sameness.wordKey(change.after)
                let taken = next.entries.contains {
                    $0.id != entry.id && $0.profileID == entry.profileID && Sameness.wordKey($0.term) == key
                }
                if taken { continue }
            }
            let wasMarked = entry.aiWritten.contains(change.field)
            setText(change.after, of: change.field, on: &entry)
            var marks = entry.aiWritten
            marks.insert(change.field)
            entry.aiWritten = marks
            entry.updatedAt = date
            next.entries[index] = entry

            var done = change
            done.wasMarked = wasMarked
            applied.append(done)
        }

        var settingsBefore: StudySettings?
        var settingsAfter: StudySettings?
        if let wasBefore = proposal.settingsBefore, let wasAfter = proposal.settingsAfter,
           let index = next.profiles.firstIndex(where: { $0.id == profileID }) {
            let current = next.profiles[index].studySettings
            var merged = current
            // Only what the proposal changes, over what is there now.
            if wasBefore.dailyNewLimit != wasAfter.dailyNewLimit { merged.dailyNewLimit = max(0, wasAfter.dailyNewLimit) }
            if wasBefore.weekdayNewLimit != wasAfter.weekdayNewLimit { merged.weekdayNewLimit = wasAfter.weekdayNewLimit.map { max(0, $0) } }
            if wasBefore.weekendNewLimit != wasAfter.weekendNewLimit { merged.weekendNewLimit = wasAfter.weekendNewLimit.map { max(0, $0) } }
            if wasBefore.dailyReviewLimit != wasAfter.dailyReviewLimit { merged.dailyReviewLimit = wasAfter.dailyReviewLimit.map { max(0, $0) } }
            if wasBefore.studyDirection != wasAfter.studyDirection { merged.studyDirection = wasAfter.studyDirection }
            if wasBefore.desiredRetention != wasAfter.desiredRetention { merged.desiredRetention = Retention.clamped(wasAfter.desiredRetention) }
            if merged != current {
                settingsBefore = current
                settingsAfter = merged
                next.profiles[index].studySettings = merged
            }
        }

        if let kind = violation(before: library, after: next, removable: []) {
            return .failure(.forbidden(kind))
        }
        guard createdDeckID != nil || !createdEntryIDs.isEmpty || !applied.isEmpty || settingsAfter != nil else {
            return .failure(.nothingToDo)
        }

        library = next
        return .success(WordyReceipt(
            id: newID(),
            profileID: profileID,
            appliedAt: date,
            createdDeckID: createdDeckID,
            createdEntryIDs: createdEntryIDs,
            fieldChanges: applied,
            settingsBefore: settingsBefore,
            settingsAfter: settingsAfter
        ))
    }

    // MARK: - Undoing

    /// Takes back what a receipt wrote, as far as it can without undoing the
    /// learner. What they changed since, and the words they have studied since,
    /// stay and are named in the result.
    @discardableResult
    static func undo(
        _ receipt: WordyReceipt,
        in library: inout Library,
        at date: Date = .now
    ) -> WordyUndoResult {
        var next = library
        var result = WordyUndoResult()

        for change in receipt.fieldChanges.reversed() {
            guard let index = next.entries.firstIndex(where: { $0.id == change.entryID }) else { continue }
            var entry = next.entries[index]
            guard entry.text(of: change.field) == change.after else {
                result.keptEdited.append("\(change.term) — \(change.field.title)")
                continue
            }
            if change.field == .term {
                let key = Sameness.wordKey(change.before)
                let taken = next.entries.contains {
                    $0.id != entry.id && $0.profileID == entry.profileID && Sameness.wordKey($0.term) == key
                }
                if taken {
                    result.keptEdited.append("\(change.term) — \(change.field.title)")
                    continue
                }
            }
            setText(change.before, of: change.field, on: &entry)
            var marks = entry.aiWritten
            if change.wasMarked { marks.insert(change.field) } else { marks.remove(change.field) }
            entry.aiWritten = marks
            entry.updatedAt = date
            next.entries[index] = entry
            result.restoredFields += 1
        }

        var removedIDs: Set<UUID> = []
        for id in receipt.createdEntryIDs {
            guard let entry = next.entry(id: id) else { continue }
            let answered = next.reviews.contains { $0.entryID == id }
                || entry.cards.contains { $0.scheduling.stage != .new }
            if answered {
                result.keptStudied.append(entry.term)
            } else if entry.updatedAt > receipt.appliedAt {
                result.keptEdited.append(entry.term)
            } else {
                result.removedEntries.append(entry)
                removedIDs.insert(id)
            }
        }
        next.removeEntries(ids: removedIDs)

        var removable = removedIDs
        if let deckID = receipt.createdDeckID, next.deck(id: deckID) != nil,
           next.wordCount(inDeck: deckID) == 0, next.subdecks(of: deckID).isEmpty {
            next.removeDeck(id: deckID)
            removable.insert(deckID)
            result.removedDeck = true
        }

        if let wasBefore = receipt.settingsBefore, let wasAfter = receipt.settingsAfter,
           let index = next.profiles.firstIndex(where: { $0.id == receipt.profileID }) {
            var current = next.profiles[index].studySettings
            var restored = false

            func put<Value: Equatable>(_ path: WritableKeyPath<StudySettings, Value>, _ name: String) {
                guard wasBefore[keyPath: path] != wasAfter[keyPath: path] else { return }
                if current[keyPath: path] == wasAfter[keyPath: path] {
                    current[keyPath: path] = wasBefore[keyPath: path]
                    restored = true
                } else if current[keyPath: path] != wasBefore[keyPath: path] {
                    result.keptEdited.append(name)
                }
            }
            put(\.dailyNewLimit, String(localized: "New words a day"))
            put(\.weekdayNewLimit, String(localized: "New words on weekdays"))
            put(\.weekendNewLimit, String(localized: "New words on weekends"))
            put(\.dailyReviewLimit, String(localized: "Reviews a day"))
            put(\.studyDirection, String(localized: "Direction"))
            put(\.desiredRetention, String(localized: "Retention"))

            if restored {
                next.profiles[index].studySettings = current
                result.restoredSettings = true
            }
        }

        // Taking back must be as unable to hurt as writing was.
        if violation(before: library, after: next, removable: removable) != nil {
            return WordyUndoResult()
        }
        library = next
        return result
    }

    // MARK: - Keeping the promise

    /// What a change must never have done: lost a word or a deck, touched a
    /// card's schedule or the history of answers. `removable` is what the
    /// change was meant to take away (words and decks Undo removes).
    private static func violation(before: Library, after: Library, removable: Set<UUID>) -> WordyForbidden? {
        if after.reviews != before.reviews { return .history }
        let expectedSessions = before.sessions.filter { $0.deckID.map(removable.contains) != true }
        if after.sessions != expectedSessions
            || after.extras != before.extras
            || after.streakFreezes != before.streakFreezes {
            return .history
        }

        let nowByID = Dictionary(after.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let wasByID = Dictionary(before.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for old in before.entries where !removable.contains(old.id) {
            guard let now = nowByID[old.id] else { return .deleteWord }
            if now.cards != old.cards { return .schedule }
        }
        for entry in after.entries where wasByID[entry.id] == nil {
            if entry.cards.contains(where: { $0.scheduling.stage != .new }) { return .schedule }
        }

        let decksNow = Dictionary(after.decks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for old in before.decks where !removable.contains(old.id) {
            if decksNow[old.id] != old { return .deleteDeck }
        }

        let profilesNow = Dictionary(after.profiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for old in before.profiles {
            guard var now = profilesNow[old.id] else { return .schedule }
            // The six settings are the part Wordy may change.
            now.studySettings = old.studySettings
            if now != old { return .schedule }
        }
        return nil
    }

    /// Puts text into a field the way the editor would, leaving marks to the
    /// caller.
    private static func setText(_ value: String, of field: EntryField, on entry: inout Entry) {
        switch field {
        case .term: entry.term = value
        case .meaning: entry.meaning = value
        case .gender: entry.gender = Gender(rawValue: value)
        case .transcription: entry.transcription = value
        case .example: entry.example = value
        case .exampleTranslation: entry.exampleTranslation = value
        case .note: entry.note = value
        }
    }
}
