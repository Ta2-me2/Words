import Foundation

/// The library itself: what an edit touches, what a deletion takes with it, and
/// what survives being written to disk and read back.
func checkLibrary() {
    let scheduler = FSRSScheduler()
    let today = moment(2026, 3, 2, 9)

    let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    section("A word and its card")

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(german)

    let haus = Entry(profileID: german.id, term: "Haus", meaning: "house")
    library.upsert(haus)

    check("a new word comes with a card", haus.cards.count == 1)
    check("asked in the direction the first version studies",
          haus.recognitionCard?.direction == .recognition)
    check("and the card has never been seen", haus.cards[0].scheduling.isNew)
    check("the word is in its language", library.entries(in: german.id).count == 1)

    section("Answering")

    let queued = library.queue(for: german.id, asOf: today)[0]
    let after = library.recordReview(entryID: queued.entryID, cardID: queued.cardID,
                                     grade: .good, at: today, using: scheduler)

    check("the answer moves the card on", after?.stage == .learning)
    check("the card in the library moved with it",
          library.entry(id: haus.id)?.recognitionCard?.scheduling.stage == .learning)
    check("the answer is written down", library.reviews.count == 1)
    check("with the word it was about", library.reviews[0].entryID == haus.id)
    check("what was given", library.reviews[0].grade == .good)
    check("where the card came from", library.reviews[0].stageBefore == .new)
    check("and where it went", library.reviews[0].dueAfter == after?.dueDate)
    check("a first sighting knows it was one", library.reviews[0].wasIntroduction)

    check("answering a word that is not there changes nothing",
          library.recordReview(entryID: UUID(), cardID: UUID(), grade: .good,
                               at: today, using: scheduler) == nil)
    check("and writes nothing down", library.reviews.count == 1)

    section("Editing")

    library.editEntry(id: haus.id, term: "das Haus", meaning: "house, building",
                      gender: .neuter, example: "", exampleTranslation: "", note: "brick", at: today)
    check("the word changes", library.entry(id: haus.id)?.term == "das Haus")
    check("the meaning changes", library.entry(id: haus.id)?.meaning == "house, building")
    check("the note changes", library.entry(id: haus.id)?.note == "brick")
    check("and the gender", library.entry(id: haus.id)?.gender == .neuter)
    check("the schedule does not",
          library.entry(id: haus.id)?.recognitionCard?.scheduling.stage == .learning)
    check("and the history does not", library.reviews.count == 1)

    section("Deleting")

    var deleting = library
    deleting.removeEntries(ids: [haus.id])
    check("the word is gone", deleting.entry(id: haus.id) == nil)
    check("its card went with it", deleting.queue(for: german.id, asOf: today).isEmpty)
    check("its history stayed", deleting.reviews.count == 1)

    var closing = library
    closing.upsert(Entry(profileID: german.id, term: "Brot", meaning: "bread"))
    closing.removeProfile(id: german.id)
    check("deleting a language deletes its words", closing.entries.isEmpty)
    check("and the language itself", closing.profiles.isEmpty)
    check("the study that happened is still recorded", closing.reviews.count == 1)

    section("Written down and read back")

    var round = library
    round.upsert(Entry(profileID: german.id, term: "Brot", meaning: "bread", note: "das"))
    let restored = try! decoder.decode(Library.self, from: try! encoder.encode(round))

    check("the language survives", restored.profiles.count == 1)
    check("with its daily allowance", restored.profiles[0].dailyNewLimit == 20)
    check("the words survive", restored.entries.count == 2)
    check("the schedule survives",
          restored.entry(id: haus.id)?.recognitionCard?.scheduling.stage == .learning)
    check("to the second",
          restored.entry(id: haus.id)?.recognitionCard?.scheduling.dueDate == after?.dueDate)
    check("the history survives", restored.reviews.count == 1)
    check("and the format is stamped", restored.formatVersion == Library.currentFormatVersion)

    section("A file that has been got at")

    let orphaned = """
    {
      "formatVersion": 1,
      "libraryID": "\(UUID().uuidString)",
      "createdAt": "2026-01-01T00:00:00Z",
      "profiles": [],
      "entries": [{
        "id": "\(UUID().uuidString)",
        "profileID": "\(UUID().uuidString)",
        "term": "Ghost",
        "meaning": "ghost",
        "createdAt": "2026-01-01T00:00:00Z",
        "updatedAt": "2026-01-01T00:00:00Z",
        "cards": []
      }],
      "reviews": []
    }
    """
    let cleaned = try! decoder.decode(Library.self, from: Data(orphaned.utf8))
    check("a word whose language is gone is kept", cleaned.entries.count == 1)
    check("under a language brought back for it", cleaned.profiles.count == 1)

    let sparse = """
    {
      "profiles": [{
        "id": "\(german.id.uuidString)",
        "name": "German",
        "learningCode": "de",
        "nativeCode": "en",
        "dailyNewLimit": 20,
        "createdAt": "2026-01-01T00:00:00Z"
      }],
      "entries": [{
        "id": "\(UUID().uuidString)",
        "profileID": "\(german.id.uuidString)",
        "term": "Baum",
        "meaning": "tree"
      }]
    }
    """
    let filled = try! decoder.decode(Library.self, from: Data(sparse.utf8))
    check("a file missing its optional parts still reads", filled.entries.count == 1)
    check("a word that lost its card is given one back", filled.entries[0].cards.count == 1)
    check("and it can be studied", filled.queue(for: german.id, asOf: today).count == 1)
}

/// A file written by a newer version of the app must not be taken for ours.
func checkNewerLibrary() {
    section("A library from a newer version")

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    func file(version: Int) -> Data {
        let profile = UUID().uuidString
        return Data("""
        {
          "formatVersion": \(version),
          "libraryID": "\(UUID().uuidString)",
          "createdAt": "2026-01-01T00:00:00Z",
          "profiles": [{ "id": "\(profile)", "name": "German", "learningCode": "de", "nativeCode": "en" }],
          "entries": [{
            "id": "\(UUID().uuidString)", "profileID": "\(profile)",
            "term": "Haus", "meaning": "house", "futureField": "keep me"
          }]
        }
        """.utf8)
    }

    var refusedNewer = false
    var named = 0
    do {
        _ = try decoder.decode(Library.self, from: file(version: Library.currentFormatVersion + 5))
    } catch let error as Library.ReadError {
        refusedNewer = true
        named = error == .newerFormat(Library.currentFormatVersion + 5) ? 1 : 0
    } catch {}
    check("a file with a higher format version is refused, not read as current", refusedNewer)
    check("and the refusal names the version it found", named == 1)

    check("one version above is just as much newer",
          (try? decoder.decode(Library.self, from: file(version: Library.currentFormatVersion + 1))) == nil)
    check("the current version still reads",
          (try? decoder.decode(Library.self, from: file(version: Library.currentFormatVersion)))?.entries.count == 1)
    check("an older version still reads, and is brought up to date",
          (try? decoder.decode(Library.self, from: file(version: 2)))?.formatVersion == Library.currentFormatVersion)
}

/// Values a newer build may write that this one has never heard of.
func checkUnknownValues() {
    section("Values this version does not know")

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let profile = UUID().uuidString
    let seen = UUID().uuidString
    func word(_ id: String, _ extra: String) -> String {
        """
        {"id": "\(id)", "profileID": "\(profile)", "term": "Haus", "meaning": "house",
         "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-01-01T00:00:00Z"\(extra)}
        """
    }
    func card(_ direction: String, stage: String) -> String {
        """
        {"id": "\(UUID().uuidString)", "direction": "\(direction)",
         "scheduling": {"stage": "\(stage)", "intervalDays": 12, "reviewCount": 4,
                        "dueDate": "2026-05-01T00:00:00Z", "stability": 12, "difficulty": 5}}
        """
    }
    let sittings = """
    [{"id": "\(UUID().uuidString)", "profileID": "\(profile)", "mode": {"kind": "hologram"}, "day": "2026-01-02T00:00:00Z", "remaining": [], "finished": [], "plannedCount": 0, "answerCount": 0, "updatedAt": "2026-01-02T00:00:00Z"},
     {"id": "\(UUID().uuidString)", "profileID": "\(profile)", "mode": {"kind": "scheduled"}, "day": "2026-01-02T00:00:00Z", "remaining": [], "finished": [], "plannedCount": 0, "answerCount": 0, "updatedAt": "2026-01-02T00:00:00Z"}]
    """
    let json = """
    {
      "formatVersion": \(Library.currentFormatVersion),
      "profiles": [{"id": "\(profile)", "name": "German", "learningCode": "de", "nativeCode": "en",
                    "newWordOrder": "lucky", "studyDirection": "sideways"}],
      "entries": [
        \(word(seen, ", \"gender\": \"x\", \"audio\": {\"id\": \"\(UUID().uuidString)\", \"file\": \"Media/a.m4a\", \"source\": \"cloned\", \"addedAt\": \"2026-01-01T00:00:00Z\"}, \"cards\": [\(card("recognition", stage: "frozen"))]")),
        \(word(UUID().uuidString, ", \"cards\": [\(card("spelling", stage: "review")), \(card("recognition", stage: "review"))]")),
        \(word(UUID().uuidString, ", \"cards\": [\(card("spelling", stage: "review"))]"))
      ],
      "reviews": [{"id": "\(UUID().uuidString)", "profileID": "\(profile)", "entryID": "\(seen)",
                   "cardID": "\(UUID().uuidString)", "reviewedAt": "2026-01-02T00:00:00Z",
                   "grade": "perfect", "stageBefore": "frozen", "stageAfter": "review"}],
      "sessions": \(sittings)
    }
    """

    guard let library = try? decoder.decode(Library.self, from: Data(json.utf8)) else {
        check("a library with values from the future is read", false)
        return
    }
    check("a library with values from the future is read", true)
    check("every word is still there", library.entries.count == 3)

    let first = library.entries[0]
    check("an unknown gender leaves the word without one", first.gender == nil)
    check("an unknown recording origin is filed as imported", first.audio?.source == .imported)
    check("the recording itself is kept", first.audio?.file == "Media/a.m4a")
    check("an unknown stage of a card that has been answered is review",
          first.cards[0].scheduling.stage == .review)
    check("and its due date is untouched", first.cards[0].scheduling.dueDate != nil)

    check("an unknown new-word order falls back to the default",
          library.profiles[0].newWordOrder == .added)
    check("an unknown study direction falls back to the default",
          library.profiles[0].studyDirection == .wordToMeaning)

    check("a card of a direction this version cannot ask is left out, the usable one kept",
          library.entries[1].cards.count == 1 && library.entries[1].cards[0].direction == .recognition)
    check("a word left with no usable card is given a fresh one",
          library.entries[2].cards.count == 1 && library.entries[2].cards[0].scheduling.isNew)

    check("a review record with an unknown grade is kept, as good",
          library.reviews.count == 1 && library.reviews[0].grade == .good)
    check("and its unknown stage as review", library.reviews[0].stageBefore == .review)

    check("a sitting of an unknown kind is dropped, the others kept",
          library.sessions.count == 1 && library.sessions[0].mode == .scheduled)

    let damaged = json.replacingOccurrences(of: "\"term\": \"Haus\"", with: "\"term\": 7")
    check("a file that is actually damaged still fails loudly",
          (try? decoder.decode(Library.self, from: Data(damaged.utf8))) == nil)
}

/// Starting a word over, and the promise that starting over is not deleting.
func checkForgetting() {
    let now = moment(2026, 4, 1, 9)
    var library = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(profile)

    let entry = Entry(profileID: profile.id, term: "Haus", meaning: "house")
    library.upsert(entry)
    let card = library.entry(id: entry.id)!.recognitionCard!

    library.recordReview(entryID: entry.id, cardID: card.id, grade: .good, at: now, using: FSRSScheduler())
    library.recordReview(entryID: entry.id, cardID: card.id, grade: .good, at: now.addingTimeInterval(900), using: FSRSScheduler())

    section("Starting a word over")

    let studied = library.entry(id: entry.id)!.recognitionCard!.scheduling
    check("the word has a schedule to lose", studied.stage == .review && studied.stability > 0)

    library.forget(entries: [entry.id])
    let restarted = library.entry(id: entry.id)!.recognitionCard!.scheduling

    check("it is a word never met again", restarted.isNew)
    check("with nothing known about it", restarted.stability == 0 && restarted.difficulty == 0)
    check("and no date", restarted.dueDate == nil)
    check("the word itself is untouched", library.entry(id: entry.id)?.term == "Haus")
    check("and what happened is still on the record", library.reviews.count == 2)
    check("so it is waiting today", library.counts(for: profile.id, asOf: now).new == 1)
}

/// The order of the vocabulary table, which is worked out in Swift rather than
/// left to a table that knew its rows' key paths.
func checkWordTableOrder() {
    section("The order of the vocabulary table")

    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    let now = moment(2026, 6, 1, 9)
    var soon = Entry(profileID: profile.id, term: "Zug", meaning: "train", gender: .masculine)
    soon.cards[0].scheduling.stage = .review
    soon.cards[0].scheduling.dueDate = now.addingTimeInterval(86_400)
    var later = Entry(profileID: profile.id, term: "Apfel", meaning: "apple", gender: .masculine)
    later.cards[0].scheduling.stage = .review
    later.cards[0].scheduling.dueDate = now.addingTimeInterval(5 * 86_400)
    let fresh = Entry(profileID: profile.id, term: "ändern", meaning: "to change")
    let alsoFresh = Entry(profileID: profile.id, term: "Brot", meaning: "bread", gender: .neuter)

    let rows = [fresh, later, alsoFresh, soon].map { WordRow(entry: $0, profile: profile) }
    func terms(_ sort: WordSort) -> [String] { WordRow.sorted(rows, by: sort).map(\.term) }

    check("by due date, the soonest first and the unstarted last",
          terms(WordSort(column: .due, ascending: true)) == ["Zug", "Apfel", "ändern", "Brot"])
    check("words that tie are in the order of the alphabet, not of the file",
          terms(WordSort(column: .stage, ascending: true)) == ["ändern", "Brot", "Apfel", "Zug"])
    check("by word, the way a dictionary sorts an umlaut",
          terms(WordSort(column: .word, ascending: true)) == ["ändern", "Apfel", "Brot", "Zug"])
    check("and backwards when asked", terms(WordSort(column: .word, ascending: false)) == ["Zug", "Brot", "Apfel", "ändern"])
    check("the mark is shown but never sorted on", rows.first { $0.term == "Zug" }?.mark == "der")

    // The Due column is said by the cell, against the clock of the moment
    // (stage 25c); it says what the row used to carry.
    check("the Due column says what it always said",
          zip([fresh, later, alsoFresh, soon], rows).allSatisfy { entry, row in
              let state = entry.cards[0].scheduling
              let expected = state.stage == .new ? "—" : DueText.describe(state.dueDate, now: now)
              return row.dueText(now: now) == expected
          })
    check("and moves with the clock without the row being built again",
          rows.first { $0.term == "Zug" }?.dueText(now: now.addingTimeInterval(2 * 86_400)) == DueText.describe(soon.cards[0].scheduling.dueDate, now: now.addingTimeInterval(2 * 86_400)))

    section("The example in the table")
    let withExample = Entry(profileID: profile.id, term: "Hafen", meaning: "harbour", example: "  Die Boote liegen im Hafen.\n")
    var recorded = Entry(profileID: profile.id, term: "Wiese", meaning: "meadow")
    recorded.exampleAudio = AudioClip(file: "Media/wiese-example.m4a", source: .imported)
    let voiced = WordRow(entry: withExample, profile: profile, hasVoice: true)
    check("an example is heard by the voice, its text trimmed for the tooltip",
          voiced.exampleAudible && !voiced.exampleHasClip && voiced.example == "Die Boote liegen im Hafen.")
    check("not without a voice", !WordRow(entry: withExample, profile: profile, hasVoice: false).exampleAudible)
    check("a recording of the example is heard without one",
          WordRow(entry: recorded, profile: profile, hasVoice: false).exampleAudible
              && WordRow(entry: recorded, profile: profile).exampleHasClip)
    check("a word with no example has nothing to hear",
          !WordRow(entry: fresh, profile: profile, hasVoice: true).exampleAudible)
}

/// Words filed under a language the file no longer lists are brought back
/// under a language of their own, not dropped.
func checkOrphanedWords() {
    section("Words whose language is missing from the file")

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601

    let german = UUID().uuidString
    let lost = UUID().uuidString
    let lostDeck = UUID().uuidString
    let today = Calendar.current.startOfDay(for: .now)
    let stamp = ISO8601DateFormatter().string(from: today)
    func word(_ profile: String, _ term: String, deck: String? = nil) -> String {
        """
        {"id": "\(UUID().uuidString)", "profileID": "\(profile)", "term": "\(term)", "meaning": "m",
         "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-01-01T00:00:00Z"\(deck.map { ", \"deckID\": \"\($0)\"" } ?? "")}
        """
    }
    let json = """
    {
      "formatVersion": \(Library.currentFormatVersion),
      "profiles": [{"id": "\(german)", "name": "German", "learningCode": "de", "nativeCode": "en"}],
      "decks": [{"id": "\(lostDeck)", "profileID": "\(lost)", "name": "Kitchen", "createdAt": "2026-01-01T00:00:00Z"}],
      "entries": [\(word(german, "Haus")), \(word(lost, "casa", deck: lostDeck)), \(word(lost, "mesa"))],
      "sessions": [{"id": "\(UUID().uuidString)", "profileID": "\(lost)", "mode": {"kind": "scheduled"},
                    "day": "\(stamp)", "remaining": [], "finished": [], "plannedCount": 0, "answerCount": 0, "updatedAt": "\(stamp)"}]
    }
    """

    guard let library = try? decoder.decode(Library.self, from: Data(json.utf8)) else {
        check("a file with words of an unlisted language is read", false)
        return
    }
    check("a file with words of an unlisted language is read", true)
    check("no word is dropped", library.entries.count == 3)
    check("nor the deck", library.decks.count == 1)
    check("the language is brought back, beside the one that was there",
          library.profiles.count == 2 && library.profile(id: UUID(uuidString: lost)) != nil)
    check("with the identity the words refer to",
          library.entries(in: UUID(uuidString: lost)!).count == 2)
    check("and a name that says what it is",
          library.profile(id: UUID(uuidString: lost))?.name == "Recovered words")
    check("the sitting that was under it is kept too", library.sessions.count == 1)
    check("the words that had a language are untouched",
          library.entries(in: UUID(uuidString: german)!).map(\.term) == ["Haus"])
    check("the deck still holds its word",
          library.entries.first { $0.term == "casa" }?.deckID == UUID(uuidString: lostDeck))

    let again = try! decoder.decode(Library.self, from: try! encoder.encode(library))
    check("after saving and reading again nothing has gone",
          again.entries.count == 3 && again.profiles.count == 2 && again.decks.count == 1)

    let two = json.replacingOccurrences(of: "\(lost)\", \"term\": \"mesa", with: "\(UUID().uuidString)\", \"term\": \"mesa")
    let separate = try! decoder.decode(Library.self, from: Data(two.utf8))
    check("two missing languages come back as two", separate.profiles.count == 3)
    check("with names that tell them apart", Set(separate.profiles.map(\.name)).count == 3)
}

/// The question before deleting words or starting them over (A-036).
func checkWordActionPrompts() {
    section("Asking before deleting words")

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(german)
    let words = (0..<120).map { Entry(profileID: german.id, term: "Wort\($0)", meaning: "word") }
    for word in words { library.upsert(word) }
    let everything = Set(words.map(\.id))

    let all = WordActionPrompt(.delete, ids: everything, in: library)
    check("deleting all 120 names the number", all?.title == "Delete 120 words?" && all?.count == 120)
    check("the button says the number too", all?.buttonTitle == "Delete 120 Words")
    check("the message says it cannot be undone", all?.message.contains("cannot be undone") == true)

    let one = WordActionPrompt(.delete, ids: [words[3].id], in: library)
    check("one word is named", one?.title == "Delete “Wort3”?" && one?.buttonTitle == "Delete Word")

    check("ids that no longer exist are not counted",
          WordActionPrompt(.delete, ids: everything.union([UUID(), UUID()]), in: library)?.count == 120)
    check("nothing to delete, nothing to ask", WordActionPrompt(.delete, ids: [UUID()], in: library) == nil)
    check("an empty selection asks nothing", WordActionPrompt(.delete, ids: [], in: library) == nil)

    let again = WordActionPrompt(.startAgain, ids: Set(words.prefix(7).map(\.id)), in: library)
    check("starting over names the number", again?.title == "Start 7 words again?" && again?.buttonTitle == "Start 7 Words Again")
    check("starting over says what is lost and what is kept",
          again?.message.contains("schedule") == true && again?.message.contains("kept") == true)
}

/// The Library screen's rows and figures come from one pass, are the same as
/// the screen used to build, and are not built again for a click (A-037).
func checkLibraryTable() async {
    let now = moment(2026, 3, 2, 9)
    section("The table behind the Library")

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "words-table-\(UUID().uuidString)/Library.json")))
    await store.load()
    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    let germany = store.addDeck(profileID: profile.id, name: "Germany", subdecks: [(name: "A1", icon: nil), (name: "A2", icon: nil)])!
    let a1 = store.library.subdecks(of: germany.id)[0]
    let travel = store.addDeck(profileID: profile.id, name: "Travel")!
    let homes: [UUID?] = [germany.id, a1.id, travel.id, nil]
    for index in 0..<40 {
        let entry = store.addEntry(
            profileID: profile.id, deckID: homes[index % homes.count],
            term: index % 3 == 0 ? "Haus \(index)" : "Wort \(index)", meaning: index % 5 == 0 ? "house \(index)" : "word \(index)",
            example: index % 4 == 0 ? "ein Satz" : ""
        )!
        if index % 2 == 0, let card = entry.cards.first {
            _ = store.answer(QueuedCard(entryID: entry.id, cardID: card.id), grade: index % 4 == 0 ? .good : .again, at: now.addingTimeInterval(Double(index) * 60))
        }
    }

    // What the screen used to build in its body, kept here as the reference.
    func previously(deckID: UUID?, search: String, sort: WordSort) -> [WordRow] {
        let library = store.library
        let decks = Dictionary(uniqueKeysWithValues: library.decks(in: profile.id).map { ($0.id, library.path(of: $0)) })
        let rows = library.entries(in: profile.id, deckID: deckID)
            .filter { $0.matches(search) }
            .map { WordRow(entry: $0, profile: profile, deckName: $0.deckID.flatMap { decks[$0] }, hasVoice: true) }
        return WordRow.sorted(rows, by: sort)
    }

    var same = true
    for deckID in [nil, germany.id, a1.id, travel.id] as [UUID?] {
        for search in ["", "haus", "  Wort 1 ", "nothing like it"] {
            for column in WordColumn.allCases {
                for ascending in [true, false] {
                    let sort = WordSort(column: column, ascending: ascending)
                    let built = LibraryTable.rows(in: store.library, profile: profile, deckID: deckID, search: search, sort: sort, hasVoice: true)
                    let found = LibraryTable().rows(in: store.library, revision: store.revision, profile: profile, deckID: deckID, search: search, sort: sort, hasVoice: true)
                    if found != built { same = false }
                    if built != previously(deckID: deckID, search: search, sort: sort) { same = false }
                }
            }
        }
    }
    check("the rows are the ones the screen used to build, in every deck, search and order", same)

    let table = LibraryTable()
    func rows(search: String = "", sort: WordSort = WordSort()) -> [WordRow] {
        table.rows(in: store.library, revision: store.revision, profile: profile, deckID: nil, search: search, sort: sort, hasVoice: true)
    }
    let first = rows()
    check("the first ask builds the rows", table.rowComputations == 1 && first.count == 40)
    _ = rows()
    _ = rows()
    check("asking again, as a click on a row or the clock moving on does, builds nothing", table.rowComputations == 1)
    let found = rows(search: "haus")
    check("a letter in the search filters the rows already built", table.rowComputations == 1 && table.searchComputations == 1
          && found == first.filter { $0.matches("haus") })
    _ = rows(search: "haus")
    check("and the same letter again filters nothing", table.searchComputations == 1)
    _ = rows(search: "haus", sort: WordSort(column: .word, ascending: false))
    check("a new order builds them again", table.rowComputations == 2)
    _ = store.addEntry(profileID: profile.id, term: "Katze", meaning: "cat")
    _ = rows(search: "haus", sort: WordSort(column: .word, ascending: false))
    check("an edit to the library builds them again", table.rowComputations == 3)

    func hard(_ search: String = "") -> [WordRow] {
        LibraryTable().rows(in: store.library, revision: store.revision, profile: profile, deckID: nil, search: search, sort: WordSort(), hasVoice: true, hardOnly: true)
    }
    let difficultIDs = Set(Insights.difficult(entries: store.library.entries, profileID: profile.id, limit: .max).map(\.id))
    check("only the hard words: the whole of Home's list", Set(hard().map(\.id)) == difficultIDs)
    var lapsed = store.library.entries.first { $0.profileID == profile.id && !difficultIDs.contains($0.id) }!
    lapsed.cards[0].scheduling.lapses = 1
    store.update { $0.upsert(lapsed) }
    check("a word forgotten once joins them", Set(hard().map(\.id)) == difficultIDs.union([lapsed.id]))
    check("and a search looks only among them",
          hard(lapsed.term).contains { $0.id == lapsed.id } && hard("no such word").isEmpty)

    func summary() -> LibraryTable.Summary {
        table.summary(
            in: store.library, revision: store.revision, profileID: profile.id, deckID: germany.id,
            counts: store.deckCounts(for: profile.id, asOf: now).counts(forDeck: germany.id),
            practice: store.studyMenuFigures(for: profile.id, deckID: germany.id, asOf: now).practice
        )
    }
    let figures = summary()
    _ = summary()
    check("the toolbar's figures are the library's own",
          figures.counts == store.library.counts(for: profile.id, deckID: germany.id, asOf: now)
            && figures.practice == store.library.practiceQueue(for: profile.id, deckID: germany.id, asOf: now).count
            && figures.missingExamples == store.library.entriesWithoutExamples(in: profile.id, deckID: germany.id).count)

    // The Study menu's figures, kept per scope until the library or the clock moves on.
    var menuRight = true
    for deckID in [nil, germany.id, a1.id, travel.id] as [UUID?] {
        for date in [now, now.addingTimeInterval(3600), now.addingTimeInterval(86_400)] {
            let kept = store.studyMenuFigures(for: profile.id, deckID: deckID, asOf: date)
            if kept.practice != store.library.practiceQueue(for: profile.id, deckID: deckID, asOf: date).count
                || kept.canStudyMore != store.library.canStudyMore(for: profile.id, deckID: deckID, asOf: date) {
                menuRight = false
            }
        }
    }
    check("the Study menu's figures are the library's own, for every scope", menuRight)

    // Kept for the day: asked again later the same day, the counts are the
    // library's own at that later moment — a card due this evening already
    // counts this morning.
    var dayRight = true
    for minutes in [0, 1, 30, 600, 899] {
        let later = now.addingTimeInterval(Double(minutes) * 60)
        if store.deckCounts(for: profile.id, asOf: later) != store.library.deckCounts(for: profile.id, asOf: later) { dayRight = false }
    }
    let computations = store.deckCountsComputations
    _ = store.deckCounts(for: profile.id, asOf: now.addingTimeInterval(7200))
    check("the counts hold for the whole day, and are not counted again within it",
          dayRight && store.deckCountsComputations == computations)
}

/// Reading a library older than the current arithmetic: its history is
/// replayed into each card, and nothing else about the card moves.
func checkScheduleMigration() {
    section("Old libraries: the schedule is replayed from the history")

    let scheduler = FSRSScheduler()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    var replayed = Entry(profileID: profile.id, term: "Haus", meaning: "house")
    var untouched = Entry(profileID: profile.id, term: "Brot", meaning: "bread")
    let due = moment(2026, 4, 1, 9)
    replayed.cards[0].scheduling.stage = .review
    replayed.cards[0].scheduling.intervalDays = 12
    replayed.cards[0].scheduling.dueDate = due
    replayed.cards[0].scheduling.stability = 99
    replayed.cards[0].scheduling.difficulty = 9
    untouched.cards[0].scheduling.stability = 5
    untouched.cards[0].scheduling.difficulty = 6

    func answer(_ grade: ReviewGrade, _ day: Int, _ stage: LearningStage, practice: Bool = false) -> ReviewRecord {
        ReviewRecord(profileID: profile.id, entryID: replayed.id, cardID: replayed.cards[0].id,
                     reviewedAt: moment(2026, 3, day, 9), grade: grade, stageBefore: stage, stageAfter: .review,
                     intervalBeforeDays: 0, intervalAfterDays: 1, dueAfter: due, isPractice: practice)
    }
    // Out of order on purpose, and with a practice answer that must not count.
    let history = [answer(.good, 9, .review), answer(.good, 1, .new), answer(.again, 5, .review),
                   answer(.easy, 7, .relearning, practice: true)]
    let expected = scheduler.memory(replaying: [
        .init(grade: .good, at: moment(2026, 3, 1, 9), stage: .new),
        .init(grade: .again, at: moment(2026, 3, 5, 9), stage: .review),
        .init(grade: .good, at: moment(2026, 3, 9, 9), stage: .review),
    ])

    var entries = [replayed, untouched]
    ScheduleMigration.replayHistory(into: &entries, reviews: history)
    check("the history gives numbers", expected != nil)
    check("stability and difficulty come from the answers, practice left out",
          entries[0].cards[0].scheduling.stability == expected?.stability
              && entries[0].cards[0].scheduling.difficulty == expected?.difficulty)
    check("the due date, stage and interval do not move",
          entries[0].cards[0].scheduling.dueDate == due && entries[0].cards[0].scheduling.stage == .review
              && entries[0].cards[0].scheduling.intervalDays == 12)
    check("a card with no history keeps its guess",
          entries[1].cards[0].scheduling.stability == 5 && entries[1].cards[0].scheduling.difficulty == 6)

    var none = [replayed]
    ScheduleMigration.replayHistory(into: &none, reviews: [])
    check("no history at all changes nothing", none == [replayed])

    // Through the reader: a version 2 file replays, a current one is left as written.
    var library = Library()
    library.upsert(profile)
    library.upsert(replayed)
    library.reviews = history
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    func read(version: Int) -> Library? {
        guard var object = try? JSONSerialization.jsonObject(with: encoder.encode(library)) as? [String: Any] else { return nil }
        object["formatVersion"] = version
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? decoder.decode(Library.self, from: data)
    }
    let old = read(version: 2)?.entry(id: replayed.id)?.cards[0].scheduling
    check("a version 2 library is replayed as it is read",
          old?.stability == expected?.stability && old?.difficulty == expected?.difficulty)
    check("without moving the due date, stage or interval",
          old?.dueDate == due && old?.stage == .review && old?.intervalDays == 12)
    let current = read(version: Library.currentFormatVersion)?.entry(id: replayed.id)?.cards[0].scheduling
    check("a current library is not replayed", current?.stability == 99 && current?.difficulty == 9)
}

func checkHardWordsFilter() {
    section("The Library with only the hard words")

    let router = Router()
    router.show(.home)
    router.searchText = "haus"
    router.showHardWords()
    check("See All opens the Library on them", router.section == .library && router.deckID == nil && router.showsHardWords)
    check("with no search left over", router.searchText.isEmpty)
    router.sidebar = .section(.library)
    check("a selection written back as it was keeps them", router.showsHardWords)

    router.show(.statistics)
    router.show(.library)
    check("going elsewhere and back shows every word", !router.showsHardWords)

    router.showHardWords()
    router.show(deck: UUID())
    check("so does choosing a deck", !router.showsHardWords)

    router.showHardWords()
    router.profileID = UUID()
    check("and another language", !router.showsHardWords)

    router.showHardWords()
    router.showAllWords()
    check("Show All Words stays in the Library", router.section == .library && !router.showsHardWords)
}

/// The menu bar's commands for a screen's own buttons (Д-031): the screen is
/// opened and the command left for it.
func checkScreenCommands() {
    section("Menu commands for a screen's buttons")

    let router = Router()
    router.profileID = nil
    router.show(.home)
    router.perform(.newChat)
    check("nothing without a language", router.section == .home && router.command == nil)

    router.profileID = UUID()
    router.perform(.newChat)
    check("New Chat opens Chats and leaves the command", router.section == .chats && router.command == .newChat)

    router.command = nil
    router.perform(.export)
    check("Export… opens Export", router.section == .export && router.command == .export)

    router.perform(.saveStatistics(.teacher))
    check("Save PDF… opens Export too", router.section == .export && router.command == .saveStatistics(.teacher))

    let deck = UUID()
    router.show(deck: deck)
    router.perform(.writeExamples)
    check("Write Examples… keeps the deck on screen", router.deckID == deck && router.command == .writeExamples)

    router.show(.home)
    router.perform(.writeExamples)
    check("and opens the Library from elsewhere", router.section == .library && router.deckID == nil)
}
