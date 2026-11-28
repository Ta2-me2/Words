import Foundation

// Wordy's reading tools (F29, stage 15b): how the six tools are described to a
// model, what a request for missing fields, for a session or for a statistic
// is read as, what each answers from the history — and that none of it writes.

struct ReadWorld {
    var library = Library()
    var profile: LanguageProfile
    var travel: Deck
    var airport: Deck
    var haus: Entry
    var tisch: Entry
    var brot: Entry
    var kalt: Entry
    var flug: Entry
    var phrase: Entry
    var gate: Entry
    let now = moment(2026, 11, 10, 9)
}

func readWorld() -> ReadWorld {
    var library = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    library.upsert(profile)
    let travel = Deck(profileID: profile.id, name: "Travel")
    let airport = Deck(profileID: profile.id, name: "Airport", parentID: travel.id)
    library.upsert(travel)
    library.upsert(airport)

    let haus = Entry(profileID: profile.id, deckID: travel.id, term: "Haus", meaning: "дом",
                     example: "Das Haus ist alt.", exampleTranslation: "Дом старый.",
                     createdAt: moment(2026, 10, 1))
    let tisch = Entry(profileID: profile.id, term: "Tisch", meaning: "стол", createdAt: moment(2026, 10, 2))
    let brot = Entry(profileID: profile.id, term: "Brot", meaning: "хлеб", createdAt: moment(2026, 10, 3))
    let kalt = Entry(profileID: profile.id, term: "kalt", meaning: "холодный", createdAt: moment(2026, 10, 4))
    let flug = Entry(profileID: profile.id, deckID: airport.id, term: "Flug", meaning: "рейс",
                     transcription: "[fluːk]", createdAt: moment(2026, 10, 5))
    var phrase = Entry(profileID: profile.id, term: "Wie geht es dir?", meaning: "Как дела?", createdAt: moment(2026, 10, 6))
    phrase.kind = .phrase
    let gate = Entry(profileID: profile.id, deckID: airport.id, term: "Gate", meaning: "выход",
                     example: "Das Gate ist offen.", exampleTranslation: "Выход открыт.", createdAt: moment(2026, 10, 7))
    for entry in [haus, tisch, brot, kalt, flug, phrase, gate] { library.upsert(entry) }

    // Forgotten: Haus three times, Tisch once; kalt answered well. A minute each.
    let scheduler = FSRSScheduler()
    func answer(_ entry: Entry, _ grade: ReviewGrade, _ day: Int) {
        library.recordReview(entryID: entry.id, cardID: entry.cards[0].id, grade: grade,
                             at: moment(2026, 11, day), using: scheduler, seconds: 60)
    }
    answer(haus, .again, 5)
    answer(haus, .again, 6)
    answer(haus, .again, 7)
    answer(tisch, .again, 7)
    answer(kalt, .good, 9)
    // Practice does not count as forgetting.
    library.recordPractice(entryID: brot.id, cardID: brot.cards[0].id, grade: .again, at: moment(2026, 11, 8))
    library.recordPractice(entryID: brot.id, cardID: brot.cards[0].id, grade: .again, at: moment(2026, 11, 8, 10))

    func lapsed(_ entry: Entry, _ times: Int) {
        let index = library.entries.firstIndex { $0.id == entry.id }!
        library.entries[index].cards[0].scheduling.lapses = times
    }
    lapsed(haus, 3)
    lapsed(tisch, 1)

    return ReadWorld(
        library: library, profile: profile, travel: travel, airport: airport,
        haus: library.entry(id: haus.id)!, tisch: library.entry(id: tisch.id)!,
        brot: brot, kalt: library.entry(id: kalt.id)!, flug: flug, phrase: phrase, gate: gate
    )
}

private func snapshot(_ library: Library) -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(library)) ?? Data()
}

private func call(_ name: String, _ arguments: [String: String] = [:]) -> WordyToolCall {
    WordyToolCall(name: name, arguments: arguments)
}

func checkWordyToolSpecs() {
    section("Wordy: the six tools as a model is told about them")

    let all = WordyTools.all
    check("there are six tools", all.count == 6)
    check("their names are the ones the parsers know",
          all.map(\.name) == ["add_words", "edit_word", "change_study_settings", "fill_missing", "start_session", "get_statistics"])
    check("no name is used twice", Set(all.map(\.name)).count == all.count)
    check("every tool says what it is for", all.allSatisfy { !$0.description.isEmpty })
    check("every parameter says what it takes", all.allSatisfy { spec in
        !spec.parameters.isEmpty && spec.parameters.allSatisfy { !$0.name.isEmpty && !$0.description.isEmpty }
    })
    check("the writing and the reading tools are all the tools",
          WordyTools.writingTools.union(WordyTools.readingTools) == Set(all.map(\.name))
            && WordyTools.writingTools.isDisjoint(with: WordyTools.readingTools))

    let expected: [String: [String]] = [
        "add_words": ["words", "topic", "count", "deck"],
        "edit_word": ["word", "field", "value"],
        "change_study_settings": ["newPerDay", "days", "reviewsPerDay", "direction", "retention"],
        "fill_missing": ["field", "deck"],
        "start_session": ["kind", "filter", "deck"],
        "get_statistics": ["question"],
    ]
    check("each tool takes the parameters its parser reads",
          all.allSatisfy { expected[$0.name] == $0.parameters.map(\.name) })
    check("a tool can be found by name", WordyTools.spec(named: "start_session")?.name == "start_session"
          && WordyTools.spec(named: "delete_word") == nil)
    check("none of them deletes or resets",
          !all.contains { spec in ["delete", "remove", "reset", "forget", "history", "schedule"].contains { spec.name.contains($0) } })
    check("the instructions say what Wordy cannot do",
          WordyToolbox.actingInstructions().contains("cannot delete words or decks")
            && WordyToolbox.actingInstructions().contains("history of answers"))

    // The values the descriptions promise are the values the parsers accept.
    let world = readWorld()
    let pid = world.profile.id
    func parsed(_ tool: String, _ arguments: [String: String]) -> Bool {
        let c = call(tool, arguments)
        switch tool {
        case "fill_missing": if case .success = WordyTools.fillRequest(from: c, profileID: pid, in: world.library) { return true }
        case "start_session": if case .success = WordyTools.launch(from: c, profileID: pid, in: world.library, asOf: world.now) { return true }
        case "get_statistics": if case .success = WordyTools.statisticsQuestion(from: c) { return true }
        default: if case .success = WordyTools.action(from: c, profileID: pid, in: world.library) { return true }
        }
        return false
    }
    check("every promised field of fill_missing is read",
          ["example", "transcription", "gender"].allSatisfy { parsed("fill_missing", ["field": $0]) })
    check("every promised kind and filter of start_session is read",
          ["review", "practice"].allSatisfy { kind in
              ["due", "difficult", "new"].contains { parsed("start_session", ["kind": kind, "filter": $0]) }
          } && parsed("start_session", ["kind": "game", "filter": "deck", "deck": "Travel"]))
    check("every promised question is read",
          ["mostForgotten", "studyTime", "progress", "dueToday"].allSatisfy { parsed("get_statistics", ["question": $0]) })
    check("every promised word of the writing tools is read",
          parsed("add_words", ["words": "a = b"])
            && ["spelling", "gender", "transcription", "example", "exampleTranslation", "note"].allSatisfy {
                parsed("edit_word", ["word": "Haus", "field": $0, "value": "x"])
            }
            && parsed("change_study_settings", ["newPerDay": "5", "days": "weekends", "reviewsPerDay": "none", "direction": "mixed", "retention": "90"]))
}

func checkWordyFillMissing() {
    section("Wordy: fill_missing finds the words that lack a field")

    let world = readWorld()
    let pid = world.profile.id
    func ask(_ arguments: [String: String], in library: Library? = nil) -> Result<WordyFillRequest, WordyRefusal> {
        WordyTools.fillRequest(from: call("fill_missing", arguments), profileID: pid, in: library ?? world.library)
    }

    if case .success(let request) = ask(["field": "example"]) {
        check("words without an example, the oldest first",
              request.entryIDs == [world.tisch.id, world.brot.id, world.kalt.id, world.flug.id])
        check("a phrase is not among them", !request.entryIDs.contains(world.phrase.id))
        check("a word with an example is not", !request.entryIDs.contains(world.haus.id))
    } else {
        check("example can be asked for", false)
    }

    if case .success(let request) = ask(["field": "example", "deck": "travel"]) {
        check("a deck narrows it, subdecks included", request.entryIDs == [world.flug.id] && request.deckID == world.travel.id)
    } else {
        check("a deck can be named", false)
    }

    if case .success(let request) = ask(["field": "transcription"]) {
        check("words without a pronunciation", request.entryIDs.count == 5 && !request.entryIDs.contains(world.flug.id)
              && !request.entryIDs.contains(world.phrase.id))
    } else {
        check("transcription can be asked for", false)
    }

    if case .success(let request) = ask(["field": "gender"]) {
        check("words without a gender in a language that has genders", request.entryIDs.count == 6
              && !request.entryIDs.contains(world.phrase.id))
    } else {
        check("gender can be asked for", false)
    }

    var turkish = Library()
    let tr = LanguageProfile(name: "Turkish", learningCode: "tr", nativeCode: "en")
    turkish.upsert(tr)
    turkish.upsert(Entry(profileID: tr.id, term: "ev", meaning: "house"))
    let noGenders = WordyTools.fillRequest(from: call("fill_missing", ["field": "gender"]), profileID: tr.id, in: turkish)
    check("a language without genders is not asked for them",
          { if case .failure(.invalidValue) = noGenders { return true } else { return false } }())

    check("a field nobody has is refused",
          { if case .failure(.invalidValue) = ask(["field": "meaning"]) { return true } else { return false } }())
    check("a deck that is not there is named",
          { if case .failure(.unknownDeck("Nowhere")) = ask(["field": "example", "deck": "Nowhere"]) { return true } else { return false } }())

    var complete = world.library
    for index in complete.entries.indices { complete.entries[index].example = "Satz." }
    check("when nothing lacks it there is nothing to do",
          { if case .failure(.nothingToDo) = ask(["field": "example"], in: complete) { return true } else { return false } }())

    check("an argument of the schedule is refused",
          { if case .failure(.forbidden(.schedule)) = ask(["field": "example", "due": "today"]) { return true } else { return false } }())
    check("another tool's name is not this tool",
          { if case .failure(.unknownTool) = WordyTools.fillRequest(from: call("add_words", ["field": "example"]), profileID: pid, in: world.library) { return true } else { return false } }())

    let many = Library.wordyBulk(count: 130)
    if case .success(let request) = WordyTools.fillRequest(from: call("fill_missing", ["field": "example"]), profileID: many.profiles[0].id, in: many) {
        check("no more than a hundred at once", request.entryIDs.count == WordyTools.maximumFillWords)
    } else {
        check("a long list can be asked for", false)
    }
}

private extension Library {
    static func wordyBulk(count: Int) -> Library {
        var library = Library()
        let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
        library.upsert(profile)
        for index in 0..<count { library.upsert(Entry(profileID: profile.id, term: "w\(index)", meaning: "m")) }
        return library
    }
}

func checkWordyStartSession() {
    section("Wordy: start_session picks the words")

    let world = readWorld()
    let pid = world.profile.id
    func start(_ arguments: [String: String], in library: Library? = nil) -> Result<WordyLaunch, WordyRefusal> {
        WordyTools.launch(from: call("start_session", arguments), profileID: pid, in: library ?? world.library, asOf: world.now)
    }

    if case .success(let launch) = start(["kind": "practice", "filter": "difficult"]) {
        check("difficult words, the most forgotten first", launch.entryIDs == [world.haus.id, world.tisch.id])
        check("it says what it is", launch.title == "Difficult words" && launch.kind == .practice && launch.filter == .difficult)
    } else {
        check("difficult words can be asked for", false)
    }

    if case .success(let launch) = start(["kind": "review", "filter": "due"]) {
        var seen: [UUID] = []
        for card in world.library.queue(for: pid, asOf: world.now) where !seen.contains(card.entryID) { seen.append(card.entryID) }
        check("due words are the queue's, once each", launch.entryIDs == seen && !seen.isEmpty && launch.title == "Due today")
    } else {
        check("due words can be asked for", false)
    }

    if case .success(let launch) = start(["kind": "practice", "filter": "new"]) {
        check("new words are those with a card never answered",
              Set(launch.entryIDs) == Set([world.brot.id, world.flug.id, world.phrase.id, world.gate.id]) && launch.title == "New words")
    } else {
        check("new words can be asked for", false)
    }

    if case .success(let launch) = start(["kind": "game", "filter": "deck", "deck": "TRAVEL"]) {
        check("a deck's words include its subdecks'",
              Set(launch.entryIDs) == Set([world.haus.id, world.flug.id, world.gate.id]) && launch.deckID == world.travel.id && launch.title == "Travel")
    } else {
        check("a deck can be asked for", false)
    }

    if case .success(let launch) = start(["kind": "practice", "filter": "difficult", "deck": "Travel"]) {
        check("a deck narrows another filter", launch.entryIDs == [world.haus.id] && launch.title == "Difficult words · Travel")
    } else {
        check("a deck narrows a filter", false)
    }

    check("a deck filter without a deck is refused",
          { if case .failure(.invalidValue("deck", "")) = start(["kind": "game", "filter": "deck"]) { return true } else { return false } }())
    check("a deck that is not there is named",
          { if case .failure(.unknownDeck("Nowhere")) = start(["kind": "game", "filter": "deck", "deck": "Nowhere"]) { return true } else { return false } }())
    check("a kind nobody has is refused",
          { if case .failure(.invalidValue("kind", "dance")) = start(["kind": "dance", "filter": "due"]) { return true } else { return false } }())
    check("a filter nobody has is refused",
          { if case .failure(.invalidValue("filter", "all")) = start(["kind": "review", "filter": "all"]) { return true } else { return false } }())
    check("difficult words in a library with none are nothing to practise",
          { if case .failure(.nothingToPractise) = start(["kind": "practice", "filter": "difficult", "deck": "Airport"]) { return true } else { return false } }())

    // Fewer words than a game needs: two difficult words.
    check("a game with too few words is refused",
          { if case .failure(.tooFewForGame(GameVocabulary.minimumWords)) = start(["kind": "game", "filter": "difficult"]) { return true } else { return false } }())
    check("the same words are fine for a review",
          { if case .success = start(["kind": "review", "filter": "difficult"]) { return true } else { return false } }())

    check("an argument of the history is refused",
          { if case .failure(.forbidden(.history)) = start(["kind": "review", "filter": "due", "reviews": "[]"]) { return true } else { return false } }())
}

func checkWordyStatistics() {
    section("Wordy: get_statistics answers from the history")

    let world = readWorld()
    func answer(_ question: WordyStatisticsQuestion, in library: Library? = nil) -> String {
        WordyStatistics.answer(question, library: library ?? world.library, profile: world.profile, asOf: world.now)
    }

    let forgotten = answer(.mostForgotten)
    check("the most forgotten word comes first, with the times",
          forgotten.contains("Haus (3 times), Tisch (1 time)"))
    check("answers in practice are not forgetting", !forgotten.contains("Brot"))
    check("a word answered well is not on the list", !forgotten.contains("kalt"))

    let time = answer(.studyTime)
    check("the time and the days of the week come from the history", time.contains("about 5 minutes on 4 days"))

    let progress = answer(.progress)
    check("progress counts the words of the language", progress.contains("7 words in German"))
    check("and the answers", progress.contains("answers in all"))

    let counts = world.library.counts(for: world.profile.id, asOf: world.now)
    check("what is waiting is what the queue counts",
          answer(.dueToday).contains("\(counts.due) review") && answer(.dueToday).contains("\(counts.new) new word"))

    var quiet = Library()
    quiet.upsert(world.profile)
    check("with no history nothing has been forgotten", answer(.mostForgotten, in: quiet).contains("has not forgotten"))
    check("and nothing has been studied", answer(.studyTime, in: quiet).contains("has not studied"))
    check("and there are no answers", answer(.progress, in: quiet).contains("No answers yet"))
    check("and nothing is waiting", answer(.dueToday, in: quiet).contains("Nothing is waiting"))

    for question in WordyStatisticsQuestion.allCases {
        let c = call("get_statistics", ["question": question.rawValue.uppercased()])
        check("\(question.rawValue) is read whatever its case",
              { if case .success(let read) = WordyTools.statisticsQuestion(from: c) { return read == question } else { return false } }())
    }
    check("a question nobody has is refused",
          { if case .failure(.invalidValue("question", "weather")) = WordyTools.statisticsQuestion(from: call("get_statistics", ["question": "weather"])) { return true } else { return false } }())
    check("an argument of the schedule is refused",
          { if case .failure(.forbidden(.schedule)) = WordyTools.statisticsQuestion(from: call("get_statistics", ["question": "progress", "interval": "9"])) { return true } else { return false } }())
}

func checkWordyReadingChangesNothing() {
    section("Wordy: reading changes nothing")

    let world = readWorld()
    let pid = world.profile.id
    let before = snapshot(world.library)

    for field in ["example", "transcription", "gender"] {
        _ = WordyTools.fillRequest(from: call("fill_missing", ["field": field]), profileID: pid, in: world.library)
    }
    for filter in ["due", "difficult", "new"] {
        for kind in ["review", "practice", "game"] {
            _ = WordyTools.launch(from: call("start_session", ["kind": kind, "filter": filter]), profileID: pid, in: world.library, asOf: world.now)
        }
    }
    for question in WordyStatisticsQuestion.allCases {
        _ = WordyStatistics.answer(question, library: world.library, profile: world.profile, asOf: world.now)
    }
    check("the library is the same bytes after every read", snapshot(world.library) == before)
}
