import Foundation

// Wordy's actions (F29, stage 15a): what may be proposed, what is refused,
// how a proposal is applied and taken back, and that nothing it may never
// touch — a word, a schedule, the history — can be reached.

private struct WordyWorld {
    var library = Library()
    var profile: LanguageProfile
    var haus: Entry
    var tisch: Entry
    var brot: Entry
    var kalt: Entry
    var travel: Deck
}

/// A German library with a deck, four words, and two answers to one of them.
private func wordyWorld() -> WordyWorld {
    var library = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    library.upsert(profile)
    let travel = Deck(profileID: profile.id, name: "Travel")
    library.upsert(travel)

    let haus = Entry(profileID: profile.id, deckID: travel.id, term: "Haus", meaning: "дом",
                     example: "Das Haus ist alt.", exampleTranslation: "Дом старый.")
    let tisch = Entry(profileID: profile.id, term: "Tisch", meaning: "стол")
    var brot = Entry(profileID: profile.id, term: "Brot", meaning: "хлеб",
                     example: "Ich esse Brot.", exampleTranslation: "Я ем хлеб.")
    brot.exampleAudio = AudioClip(file: "Media/brot.m4a", source: .recorded)
    let kalt = Entry(profileID: profile.id, term: "kalt", meaning: "холодный")
    for entry in [haus, tisch, brot, kalt] { library.upsert(entry) }

    let card = haus.cards[0]
    library.recordReview(entryID: haus.id, cardID: card.id, grade: .good, at: moment(2026, 11, 1), using: FSRSScheduler())
    library.recordReview(entryID: haus.id, cardID: card.id, grade: .again, at: moment(2026, 11, 3), using: FSRSScheduler())

    return WordyWorld(
        library: library, profile: profile,
        haus: library.entry(id: haus.id)!, tisch: tisch, brot: brot, kalt: kalt, travel: travel
    )
}

/// Whether two libraries are the same, leaving out when words were last touched.
func wordySame(_ a: Library, _ b: Library) -> Bool {
    func flat(_ entries: [Entry]) -> [Entry] {
        entries.map { var e = $0; e.updatedAt = Date(timeIntervalSince1970: 0); return e }
    }
    return a.profiles == b.profiles && a.decks == b.decks && flat(a.entries) == flat(b.entries)
        && a.reviews == b.reviews
}

private func wordyProposal(_ action: WordyAction, in library: Library) -> WordyProposal? {
    if case .success(let proposal) = WordyChanges.propose(action, in: library) { return proposal }
    return nil
}

private func wordyRefusal(_ action: WordyAction, in library: Library) -> WordyRefusal? {
    if case .failure(let refusal) = WordyChanges.propose(action, in: library) { return refusal }
    return nil
}

/// Proposes and applies in one go.
private func wordyDo(_ action: WordyAction, _ library: inout Library, at date: Date = moment(2026, 11, 10)) -> WordyReceipt? {
    guard let proposal = wordyProposal(action, in: library) else { return nil }
    if case .success(let receipt) = WordyChanges.apply(proposal, to: &library, at: date) { return receipt }
    return nil
}

private func wordyCall(_ name: String, _ arguments: [String: String]) -> WordyToolCall {
    WordyToolCall(name: name, arguments: arguments)
}

private func wordyParsed(_ call: WordyToolCall, _ world: WordyWorld) -> Result<WordyAction, WordyRefusal> {
    WordyTools.action(from: call, profileID: world.profile.id, in: world.library)
}

private func wordyForbidden(_ call: WordyToolCall, _ world: WordyWorld) -> WordyForbidden? {
    if case .failure(.forbidden(let kind)) = wordyParsed(call, world) { return kind }
    return nil
}

// MARK: - New words a day on weekdays and weekends

func checkWeekdayLimits() {
    section("New words on weekdays and weekends")

    var gregorian = Calendar(identifier: .gregorian)
    gregorian.locale = Locale(identifier: "en_US")
    let monday = gregorian.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 9))!
    let saturday = gregorian.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 9))!

    var profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru", dailyNewLimit: 20)
    check("with no override every day follows the daily limit",
          profile.newLimit(on: monday, calendar: gregorian) == 20 && profile.newLimit(on: saturday, calendar: gregorian) == 20)

    profile.weekdayNewLimit = 5
    check("a weekday limit applies on Monday", profile.newLimit(on: monday, calendar: gregorian) == 5)
    check("and not on Saturday", profile.newLimit(on: saturday, calendar: gregorian) == 20)
    profile.weekendNewLimit = 40
    check("a weekend limit applies on Saturday", profile.newLimit(on: saturday, calendar: gregorian) == 40)
    check("a limit of nothing is a limit", LanguageProfile(
        name: "x", learningCode: "de", nativeCode: "ru", weekdayNewLimit: -3
    ).weekdayNewLimit == 0)

    // The queue works to it.
    var library = Library()
    library.upsert(profile)
    let entries = (0..<30).map { Entry(profileID: profile.id, term: "w\($0)", meaning: "m") }
    entries.forEach { library.upsert($0) }
    check("the queue offers five new words on a weekday",
          library.counts(for: profile.id, asOf: monday, calendar: gregorian).new == 5)
    check("and every word there is on the weekend, forty being the limit",
          library.counts(for: profile.id, asOf: saturday, calendar: gregorian).new == 30)

    let shelf = Deck(profileID: profile.id, name: "Shelf", dailyNewLimit: 3)
    library.upsert(shelf)
    library.move(entries: Set(entries.map(\.id)), toDeck: shelf.id)
    check("a deck's own limit is still the stronger one",
          library.counts(for: profile.id, deckID: shelf.id, asOf: monday, calendar: gregorian).new == 3)

    // Tomorrow's promise uses tomorrow's limit.
    let friday = gregorian.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 9))!
    var plain = Library()
    plain.upsert(profile)
    entries.forEach { plain.upsert(Entry(profileID: profile.id, term: $0.term, meaning: "m")) }
    let tomorrow = Insights.tomorrow(profile: profile, entries: plain.entries, asOf: friday, calendar: gregorian)
    check("on Friday, tomorrow (Saturday) is promised the weekend limit, less what Friday starts",
          tomorrow.newWords == 25)

    // Reading and writing.
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let round = try? JSONDecoder.words.decode(LanguageProfile.self, from: encoder.encode(profile))
    check("both limits survive the file", round?.weekdayNewLimit == 5 && round?.weekendNewLimit == 40)
    let bare = try? JSONDecoder.words.decode(
        LanguageProfile.self,
        from: Data(#"{"id":"\#(UUID().uuidString)","name":"G","learningCode":"de","nativeCode":"en"}"#.utf8)
    )
    check("a profile without them follows the daily limit", bare != nil && bare?.weekdayNewLimit == nil && bare?.weekendNewLimit == nil)

    let old = try? JSONDecoder.words.decode(
        Library.self, from: Data(#"{"formatVersion": 5, "profiles": []}"#.utf8)
    )
    check("a library of format 5 reads and is stamped current", old?.formatVersion == Library.currentFormatVersion && Library.currentFormatVersion >= 6)
}

// MARK: - New words and decks

func checkWordyAddWords() {
    section("Wordy: new words and decks")

    let world = wordyWorld()
    let pid = world.profile.id

    let words = [
        WordyNewWord(term: "der Flughafen", meaning: "аэропорт"),
        WordyNewWord(term: "Gepäck", meaning: "багаж", example: "Mein Gepäck ist schwer.", exampleTranslation: "Мой багаж тяжёлый."),
        WordyNewWord(term: "Ticket", meaning: "билет"),
    ]
    let action = WordyAction.addWords(profileID: pid, deckName: "Airport", words: words)
    let proposal = wordyProposal(action, in: world.library)
    check("a deck and three words are proposed", proposal?.newDeck?.name == "Airport" && proposal?.newEntries.count == 3)
    check("the words are headed for the new deck", proposal?.newEntries.allSatisfy { $0.deckID == proposal?.newDeck?.id } == true)
    check("the proposal names what it does", proposal?.summary.first == "New deck “Airport”" && proposal?.summary.contains("3 new words") == true)
    check("proposing writes nothing", world.library.entries.count == 4 && world.library.decks.count == 1)

    var library = world.library
    let receipt = wordyDo(action, &library)
    check("applying adds the deck and the words", library.entries.count == 7 && library.decks.count == 2)
    let airport = library.decks.first { $0.name == "Airport" }
    check("the receipt names what was made", receipt?.createdDeckID == airport?.id && receipt?.createdEntryIDs.count == 3)
    let flughafen = library.entries.first { $0.term == "Flughafen" }
    check("an article is lifted into a gender", flughafen != nil && flughafen?.gender == .masculine)
    check("the word is filed in the deck", flughafen?.deckID == airport?.id)
    check("a new word's cards are new", library.entries.filter { receipt?.createdEntryIDs.contains($0.id) == true }
        .allSatisfy { $0.cards.allSatisfy { $0.scheduling.stage == .new } })
    check("what Wordy wrote is marked", flughafen?.aiWritten.contains(.term) == true && flughafen?.aiWritten.contains(.meaning) == true)
    check("a sentence it wrote is marked too",
          library.entries.first { $0.term == "Gepäck" }?.aiWritten.isSuperset(of: [.example, .exampleTranslation]) == true)
    check("the history is the one it was", library.reviews == world.library.reviews)

    // Lists that are not clean.
    let messy = WordyAction.addWords(profileID: pid, deckName: nil, words: [
        WordyNewWord(term: "Zug", meaning: "поезд"),
        WordyNewWord(term: "zug", meaning: "поезд"),
        WordyNewWord(term: "Bahn", meaning: ""),
        WordyNewWord(term: "  ", meaning: "ничего"),
    ])
    let messyProposal = wordyProposal(messy, in: world.library)
    check("one word survives a messy list", messyProposal?.newEntries.map(\.term) == ["Zug"])
    check("a repeat is named", messyProposal?.skipped.contains { $0.reason == .repeated } == true)
    check("a word without a meaning is named", messyProposal?.skipped.contains { $0.reason == .noMeaning && $0.text == "Bahn" } == true)
    check("a line with no word is named", messyProposal?.skipped.contains { $0.reason == .noTerm } == true)
    check("without a deck name the words are unfiled", messyProposal?.newDeck == nil && messyProposal?.newEntries.first?.deckID == nil)

    let tooMany = WordyAction.addWords(profileID: pid, deckName: nil, words: (0...WordyChanges.maximumNewWords).map {
        WordyNewWord(term: "w\($0)", meaning: "m")
    })
    check("more than a hundred words are refused", wordyRefusal(tooMany, in: world.library) == .tooManyWords(100))
    check("a language that is not there is refused",
          wordyRefusal(.addWords(profileID: UUID(), deckName: nil, words: words), in: world.library) == .unknownLanguage)

    let existing = WordyAction.addWords(profileID: pid, deckName: "travel", words: [WordyNewWord(term: "Reise", meaning: "поездка")])
    let reused = wordyProposal(existing, in: world.library)
    check("a deck that is already there is the deck", reused?.newDeck == nil && reused?.targetDeckID == world.travel.id)

    check("a list of nothing is nothing to do",
          wordyRefusal(.addWords(profileID: pid, deckName: "Empty", words: []), in: world.library) == .nothingToDo)
}

func checkWordyDuplicates() {
    section("Wordy: a word that is already here is completed")

    let world = wordyWorld()
    let pid = world.profile.id

    let action = WordyAction.addWords(profileID: pid, deckName: "Airport", words: [
        WordyNewWord(term: "Tisch", meaning: "стол", example: "Der Tisch ist neu.", exampleTranslation: "Стол новый."),
        WordyNewWord(term: "Haus", meaning: "дом", example: "Ein anderes Haus.", exampleTranslation: "Другой дом."),
        WordyNewWord(term: "Flug", meaning: "рейс"),
    ])
    let proposal = wordyProposal(action, in: world.library)
    check("the word without an example is given one", proposal?.fills.map(\.field) == [.example, .exampleTranslation])
    check("the word with one is left alone", proposal?.keptDuplicates == ["Haus"])
    check("only the new word is new", proposal?.newEntries.map(\.term) == ["Flug"])

    var library = world.library
    _ = wordyDo(action, &library)
    let tisch = library.entry(id: world.tisch.id)
    check("the example arrives, marked", tisch?.example == "Der Tisch ist neu." && tisch?.aiWritten.contains(.example) == true)
    check("the meaning is still the learner's", tisch?.meaning == "стол" && tisch?.aiWritten.contains(.meaning) == false)
    check("the word stays where it was", tisch?.deckID == world.tisch.deckID)
    check("its card is untouched", tisch?.cards == world.tisch.cards)
    check("a word with an example keeps it", library.entry(id: world.haus.id)?.example == "Das Haus ist alt.")
    check("and its schedule", library.entry(id: world.haus.id)?.cards == world.haus.cards)

    let nothing = WordyAction.addWords(profileID: pid, deckName: "Airport", words: [
        WordyNewWord(term: "Haus", meaning: "дом", example: "Noch eins.", exampleTranslation: "Ещё."),
        WordyNewWord(term: "Brot", meaning: "хлеб", example: "Brot.", exampleTranslation: "Хлеб."),
    ])
    check("duplicates with nothing to add are nothing to do", wordyRefusal(nothing, in: world.library) == .nothingToDo)

    // One rule for packages and for Wordy.
    let offered = Entry(profileID: pid, term: "Tisch", meaning: "стол", example: "Hallo.", exampleTranslation: "Привет.",
                        aiWritten: [.example, .exampleTranslation, .term])
    let fill = DuplicateFill.example(for: world.tisch, offered: offered)
    check("the shared rule fills an empty example with its translation and its marks",
          fill?.example == "Hallo." && fill?.exampleTranslation == "Привет." && fill?.aiWritten == [.example, .exampleTranslation])
    check("and fills nothing that is written", DuplicateFill.example(for: world.haus, offered: offered) == nil)
}

// MARK: - Editing words

func checkWordyEdits() {
    section("Wordy: changing the fields of a word")

    let world = wordyWorld()
    let pid = world.profile.id

    func edit(_ entry: Entry, _ field: WordyField, _ value: String) -> WordyAction {
        .editWords(profileID: pid, edits: [WordyEdit(entryID: entry.id, field: field, value: value)])
    }

    let values: [WordyField: String] = [
        .spelling: "Tische", .gender: "m", .transcription: "[tɪʃ]",
        .example: "Der Tisch ist neu.", .exampleTranslation: "Стол новый.", .note: "der Tisch",
    ]
    for field in WordyField.allCases {
        var library = world.library
        let receipt = wordyDo(edit(world.tisch, field, values[field]!), &library)
        let after = library.entry(id: world.tisch.id)
        check("\(field.rawValue): it is written and marked",
              receipt != nil && after?.text(of: field.entryField) == (field == .gender ? "m" : values[field]!)
                && after?.aiWritten.contains(field.entryField) == true)
        let undone = receipt.map { WordyChanges.undo($0, in: &library) }
        check("\(field.rawValue): Undo gives the word back", undone?.isComplete == true && wordySame(library, world.library))
    }

    check("a spelling that is another word is refused",
          wordyRefusal(edit(world.tisch, .spelling, "haus"), in: world.library) == .spellingTaken("haus"))
    check("a gender that is not one is refused",
          wordyRefusal(edit(world.tisch, .gender, "xyz"), in: world.library) == .invalidValue(field: "gender", value: "xyz"))
    check("a blank is refused: Wordy does not clear fields",
          wordyRefusal(edit(world.tisch, .note, "  "), in: world.library) == .invalidValue(field: "note", value: ""))
    check("an example with a recording is refused",
          wordyRefusal(edit(world.brot, .example, "Ich esse Käse."), in: world.library) == .exampleHasRecording("Brot"))
    let stranger = WordyEdit(entryID: UUID(), field: .note, value: "x")
    check("a word that is not there is refused",
          wordyRefusal(.editWords(profileID: pid, edits: [stranger]), in: world.library) == .unknownWord(stranger.entryID.uuidString))
    check("the same text is nothing to do", wordyRefusal(edit(world.haus, .example, "Das Haus ist alt."), in: world.library) == .nothingToDo)

    // The learner got there first.
    guard let proposal = wordyProposal(edit(world.tisch, .note, "Möbel"), in: world.library) else {
        check("a proposal for the stale case exists", false)
        return
    }
    var library = world.library
    library.editEntry(id: world.tisch.id, term: "Tisch", meaning: "стол", gender: nil, example: "", exampleTranslation: "", note: "my own")
    let result = WordyChanges.apply(proposal, to: &library)
    check("a field changed since the proposal is skipped", { if case .failure(.nothingToDo) = result { return true } else { return false } }())
    check("and the learner's text stays", library.entry(id: world.tisch.id)?.note == "my own")
}

// MARK: - Study settings

func checkWordySettings() {
    section("Wordy: study settings")

    let world = wordyWorld()
    let pid = world.profile.id

    func change(_ value: WordySettingsChange) -> WordyAction { .changeSettings(profileID: pid, change: value) }

    var library = world.library
    let receipt = wordyDo(change(WordySettingsChange(newPerDay: 5, days: .weekdays)), &library)
    let profile = library.profile(id: pid)
    check("fewer new words on weekdays only", profile?.weekdayNewLimit == 5 && profile?.dailyNewLimit == 20 && profile?.weekendNewLimit == nil)
    check("the rest of the profile is as it was", profile?.name == "German" && profile?.desiredRetention == world.profile.desiredRetention)

    let proposal = wordyProposal(change(WordySettingsChange(newPerDay: 5, days: .weekdays)), in: world.library)
    check("the proposal says before and after",
          proposal?.summary.contains("New words a day on weekdays: as usual → 5") == true)

    if let receipt {
        let undone = WordyChanges.undo(receipt, in: &library)
        check("Undo puts the settings back", undone.restoredSettings && wordySame(library, world.library))
    }

    var every = world.library
    let all = wordyDo(change(WordySettingsChange(
        newPerDay: 10, days: .all, reviewsPerDay: .limit(50), direction: .mixed, retention: 0.95
    )), &every)
    let after = every.profile(id: pid)
    check("all days, review limit, direction and retention are written",
          after?.dailyNewLimit == 10 && after?.dailyReviewLimit == 50 && after?.studyDirection == .mixed && after?.desiredRetention == 0.95)
    if let all {
        _ = WordyChanges.undo(all, in: &every)
        check("and all of them come back", wordySame(every, world.library) && every.profile(id: pid)?.studySettings == world.profile.studySettings)
    }

    var limited = world.library
    var edited = limited.profile(id: pid)!
    edited.dailyReviewLimit = 50
    limited.upsert(edited)
    let none = wordyDo(change(WordySettingsChange(reviewsPerDay: WordyReviewLimit.none)), &limited)
    check("no review limit clears it", none != nil && limited.profile(id: pid)?.dailyReviewLimit == nil)

    check("a limit out of range is refused",
          wordyRefusal(change(WordySettingsChange(newPerDay: 5000)), in: world.library) == .invalidValue(field: "newPerDay", value: "5000"))
    check("a retention out of range is refused",
          wordyRefusal(change(WordySettingsChange(retention: 0.5)), in: world.library) == .invalidValue(field: "retention", value: "0.5"))
    check("days without a number are refused",
          wordyRefusal(change(WordySettingsChange(days: .weekdays)), in: world.library) == .invalidValue(field: "days", value: "weekdays"))
    check("the same settings are nothing to do",
          wordyRefusal(change(WordySettingsChange(newPerDay: 20)), in: world.library) == .nothingToDo)

    // The learner changed one of them since.
    guard let receipt2 = wordyDo(change(WordySettingsChange(newPerDay: 8, retention: 0.92)), &library) else {
        check("settings can be applied twice", false)
        return
    }
    var mine = library.profile(id: pid)!
    mine.dailyNewLimit = 12
    library.upsert(mine)
    let undone = WordyChanges.undo(receipt2, in: &library)
    check("a setting the learner changed since stays", library.profile(id: pid)?.dailyNewLimit == 12
        && undone.keptEdited == ["New words a day"])
    check("and the one they did not change goes back", library.profile(id: pid)?.desiredRetention == world.profile.desiredRetention)
}

// MARK: - What Wordy may never do

func checkWordyForbidden() {
    section("Wordy: what it may never do")

    let world = wordyWorld()

    check("delete_word is refused", wordyForbidden(wordyCall("delete_word", ["word": "Haus"]), world) == .deleteWord)
    check("remove_words is refused", wordyForbidden(wordyCall("remove_words", ["words": "Haus"]), world) == .deleteWord)
    check("delete_deck is refused", wordyForbidden(wordyCall("delete_deck", ["name": "Travel"]), world) == .deleteDeck)
    check("a removal that names a deck is a deck", wordyForbidden(wordyCall("remove", ["deck": "Travel"]), world) == .deleteDeck)
    check("reset_schedule is refused", wordyForbidden(wordyCall("reset_schedule", [:]), world) == .schedule)
    check("forget_cards is refused", wordyForbidden(wordyCall("forget_cards", [:]), world) == .schedule)
    check("clear_history is refused", wordyForbidden(wordyCall("clear_history", [:]), world) == .history)
    check("a tool nobody has is unknown, not allowed",
          { if case .failure(.unknownTool) = wordyParsed(wordyCall("send_email", [:]), world) { return true } else { return false } }())

    check("edit_word cannot edit the schedule",
          wordyForbidden(wordyCall("edit_word", ["word": "Haus", "field": "schedule", "value": "tomorrow"]), world) == .schedule)
    check("nor the due date",
          wordyForbidden(wordyCall("edit_word", ["word": "Haus", "field": "due", "value": "tomorrow"]), world) == .schedule)
    check("nor the meaning",
          { if case .failure(.unknownField) = wordyParsed(wordyCall("edit_word", ["word": "Haus", "field": "meaning", "value": "x"]), world) { return true } else { return false } }())
    check("an argument of the schedule is refused in any tool",
          wordyForbidden(wordyCall("edit_word", ["word": "Haus", "field": "note", "value": "x", "dueDate": "2027-01-01"]), world) == .schedule
            && wordyForbidden(wordyCall("add_words", ["words": "a = b", "stability": "9"]), world) == .schedule
            && wordyForbidden(wordyCall("change_study_settings", ["newPerDay": "5", "interval": "3"]), world) == .schedule)
    check("so is an argument of the history",
          wordyForbidden(wordyCall("change_study_settings", ["newPerDay": "5", "reviews": "[]"]), world) == .history)
    check("each refusal says how to do it by hand",
          WordyRefusal.forbidden(.deleteWord).explanation.contains("Library")
            && WordyRefusal.forbidden(.schedule).explanation.contains("Forget"))

    // A proposal made by hand to slip something through is caught at Apply.
    var forged = WordyProposal(profileID: world.profile.id)
    var impostor = world.haus
    impostor.cards = [Card()]
    forged.newEntries = [impostor]
    var library = world.library
    let schedule = WordyChanges.apply(forged, to: &library)
    check("a new word that carries the schedule of an old one is stopped",
          { if case .failure(.forbidden(.schedule)) = schedule { return true } else { return false } }())
    check("and the library is exactly as it was", wordySame(library, world.library))

    var seasoned = WordyProposal(profileID: world.profile.id)
    var veteran = Entry(profileID: world.profile.id, term: "Neu", meaning: "new")
    veteran.cards[0].scheduling = world.haus.cards[0].scheduling
    seasoned.newEntries = [veteran]
    let faked = WordyChanges.apply(seasoned, to: &library)
    check("a new word that arrives already studied is stopped",
          { if case .failure(.forbidden(.schedule)) = faked { return true } else { return false } }())

    var renamed = WordyProposal(profileID: world.profile.id)
    renamed.newDeck = Deck(id: world.travel.id, profileID: world.profile.id, name: "Elsewhere")
    renamed.newEntries = [Entry(profileID: world.profile.id, term: "Neu", meaning: "new")]
    let deck = WordyChanges.apply(renamed, to: &library)
    check("a deck that is overwritten is stopped",
          { if case .failure(.forbidden(.deleteDeck)) = deck { return true } else { return false } }())
    check("and nothing was written", wordySame(library, world.library))

    // After everything Wordy can do, the promise holds.
    var used = world.library
    _ = wordyDo(.addWords(profileID: world.profile.id, deckName: "Airport", words: [WordyNewWord(term: "Flug", meaning: "рейс")]), &used)
    _ = wordyDo(.editWords(profileID: world.profile.id, edits: [WordyEdit(entryID: world.tisch.id, field: .note, value: "x")]), &used)
    _ = wordyDo(.changeSettings(profileID: world.profile.id, change: WordySettingsChange(newPerDay: 3)), &used)
    check("the history is untouched", used.reviews == world.library.reviews)
    check("every old word is still there with its schedule",
          world.library.entries.allSatisfy { old in used.entry(id: old.id)?.cards == old.cards })
    check("every old deck is still there", world.library.decks.allSatisfy { used.deck(id: $0.id) == $0 })
}

// MARK: - Undo

func checkWordyUndo() {
    section("Wordy: Undo")

    let world = wordyWorld()
    let pid = world.profile.id

    var library = world.library
    let receipt = wordyDo(.addWords(profileID: pid, deckName: "Airport", words: [
        WordyNewWord(term: "Flug", meaning: "рейс"),
        WordyNewWord(term: "Tisch", meaning: "стол", example: "Der Tisch ist neu.", exampleTranslation: "Стол новый."),
    ]), &library)!
    check("a list that adds and fills is one receipt", receipt.createdEntryIDs.count == 1 && receipt.fieldChanges.count == 2)

    var undone = library
    let result = WordyChanges.undo(receipt, in: &undone)
    check("Undo takes the words, the deck and the example away",
          result.isComplete && result.removedEntries.count == 1 && result.removedDeck && result.restoredFields == 2)
    check("and leaves the library as it was", wordySame(undone, world.library))
    let again = WordyChanges.undo(receipt, in: &undone)
    check("a second Undo changes nothing", wordySame(undone, world.library) && again.restoredFields == 0 && again.removedEntries.isEmpty)

    // The marks come back as they were.
    var marked = world.library
    marked.editEntry(id: world.kalt.id, term: "kalt", meaning: "холодный", gender: nil, example: "", exampleTranslation: "", note: "mine")
    var withMark = marked
    withMark.entries[withMark.entries.firstIndex { $0.id == world.kalt.id }!].aiWritten = [.note]
    let note = wordyDo(.editWords(profileID: pid, edits: [WordyEdit(entryID: world.kalt.id, field: .note, value: "wordy")]), &withMark)!
    check("a field that was Wordy's is marked after a new edit", note.fieldChanges.first?.wasMarked == true)
    WordyChanges.undo(note, in: &withMark)
    check("and is still Wordy's after Undo",
          withMark.entry(id: world.kalt.id)?.note == "mine" && withMark.entry(id: world.kalt.id)?.aiWritten.contains(.note) == true)

    // The learner studied the new word.
    var studied = world.library
    let made = wordyDo(.addWords(profileID: pid, deckName: "Airport", words: [WordyNewWord(term: "Flug", meaning: "рейс")]), &studied)!
    let flug = studied.entries.first { $0.term == "Flug" }!
    studied.recordReview(entryID: flug.id, cardID: flug.cards[0].id, grade: .good, at: moment(2026, 11, 11), using: FSRSScheduler())
    let kept = WordyChanges.undo(made, in: &studied)
    check("a word that has been studied stays", studied.entry(id: flug.id) != nil && kept.keptStudied == ["Flug"])
    check("and so does the deck it is in", studied.decks.contains { $0.name == "Airport" } && !kept.removedDeck)
    check("and the answer to it", studied.reviews.count == world.library.reviews.count + 1)

    // The learner edited the new word.
    var changed = world.library
    let second = wordyDo(.addWords(profileID: pid, deckName: nil, words: [WordyNewWord(term: "Flug", meaning: "рейс")]), &changed,
                         at: Date.now.addingTimeInterval(-3600))!
    changed.editEntry(id: second.createdEntryIDs[0], term: "Flug", meaning: "полёт", gender: nil, example: "", exampleTranslation: "", note: "")
    let edited = WordyChanges.undo(second, in: &changed)
    check("a new word the learner has edited stays", changed.entry(id: second.createdEntryIDs[0])?.meaning == "полёт" && edited.keptEdited == ["Flug"])

    // The learner edited a field.
    var fielded = world.library
    let third = wordyDo(.editWords(profileID: pid, edits: [WordyEdit(entryID: world.tisch.id, field: .note, value: "wordy")]), &fielded)!
    fielded.editEntry(id: world.tisch.id, term: "Tisch", meaning: "стол", gender: nil, example: "", exampleTranslation: "", note: "my own")
    let fieldResult = WordyChanges.undo(third, in: &fielded)
    check("a field the learner changed since stays, and is named",
          fielded.entry(id: world.tisch.id)?.note == "my own" && fieldResult.keptEdited == ["Tisch — note"])
}

func checkWordyUndoAfterRestart() {
    section("Wordy: Undo after a restart")

    let world = wordyWorld()
    let pid = world.profile.id

    var library = world.library
    let receipt = wordyDo(.addWords(profileID: pid, deckName: "Airport", words: [
        WordyNewWord(term: "Flug", meaning: "рейс"),
        WordyNewWord(term: "Tisch", meaning: "стол", example: "Der Tisch ist neu.", exampleTranslation: "Стол новый."),
    ]), &library)!
    let changed = wordyDo(.changeSettings(profileID: pid, change: WordySettingsChange(newPerDay: 4, days: .weekdays)), &library)!

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    guard let libraryFile = try? encoder.encode(library),
          let receiptFile = try? encoder.encode([receipt, changed]) else {
        check("the library and the receipts can be written", false)
        return
    }
    var reopened = try! JSONDecoder.words.decode(Library.self, from: libraryFile)
    let receipts = try! JSONDecoder.words.decode([WordyReceipt].self, from: receiptFile)
    check("the receipts come back as they were", receipts == [receipt, changed])

    for receipt in receipts.reversed() { WordyChanges.undo(receipt, in: &reopened) }
    // The file keeps whole seconds; the original is read from a file too.
    let baseline = try! JSONDecoder.words.decode(Library.self, from: encoder.encode(world.library))
    check("Undo from the files gives the library back", wordySame(reopened, baseline))

    let withExtra = Data(#"{"format":1,"id":"\#(UUID().uuidString)","profileID":"\#(UUID().uuidString)","appliedAt":"2026-11-10T09:00:00Z","createdEntryIDs":[],"fieldChanges":[],"future":"key"}"#.utf8)
    check("a receipt with a key from the future still reads",
          (try? JSONDecoder.words.decode(WordyReceipt.self, from: withExtra)) != nil)
}

func checkWordyTools() {
    section("Wordy: reading a tool call")

    let world = wordyWorld()

    switch wordyParsed(wordyCall("add_words", [
        "deck": "Airport",
        "words": "der Flughafen = аэропорт\nGepäck = багаж = Mein Gepäck. = Мой багаж.; Ticket = билет\n\n",
    ]), world) {
    case .success(.addWords(_, let deck, let words)):
        check("add_words reads the deck and every line",
              deck == "Airport" && words.count == 3 && words[1].exampleTranslation == "Мой багаж." && words[2].term == "Ticket")
    default:
        check("add_words reads", false)
    }
    check("add_words without words is refused",
          { if case .failure(.invalidValue) = wordyParsed(wordyCall("add_words", [:]), world) { return true } else { return false } }())

    switch wordyParsed(wordyCall("EDIT_WORD", ["word": "tisch", "field": "Translation", "value": "x"]), world) {
    case .success(.editWords(_, let edits)):
        check("edit_word finds the word by its spelling and the field by its name",
              edits.first?.entryID == world.tisch.id && edits.first?.field == .exampleTranslation)
    default:
        check("edit_word reads", false)
    }
    check("edit_word on a word that is not there is refused",
          { if case .failure(.unknownWord("Kuh")) = wordyParsed(wordyCall("edit_word", ["word": "Kuh", "field": "note", "value": "x"]), world) { return true } else { return false } }())

    switch wordyParsed(wordyCall("change_study_settings", [
        "newPerDay": "5", "days": "weekdays", "reviewsPerDay": "no limit", "direction": "mixed", "retention": "90",
    ]), world) {
    case .success(.changeSettings(_, let change)):
        check("change_study_settings reads every argument",
              change.newPerDay == 5 && change.days == .weekdays && change.reviewsPerDay == WordyReviewLimit.none
                && change.direction == .mixed && change.retention == 0.9)
    default:
        check("change_study_settings reads", false)
    }
    check("a retention of 0.5 is read, and refused by the proposal", {
        if case .success(let action) = wordyParsed(wordyCall("change_study_settings", ["retention": "0.5"]), world) {
            return wordyRefusal(action, in: world.library) == .invalidValue(field: "retention", value: "0.5")
        }
        return false
    }())
    check("a number that is not one is refused",
          { if case .failure(.invalidValue) = wordyParsed(wordyCall("change_study_settings", ["newPerDay": "many"]), world) { return true } else { return false } }())
    check("a call with nothing in it is nothing to do",
          { if case .failure(.nothingToDo) = wordyParsed(wordyCall("change_study_settings", [:]), world) { return true } else { return false } }())
}
