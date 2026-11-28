import Foundation
import FoundationModels

// Wordy's tools as stage 25d2 tuned them: parameters that are not required
// and lists of values in every engine's schema, the cheap checks of the core
// (a meaning that is the word again, a deck called "all"), and a deck on a
// topic written by a request of its own.

private func call(_ name: String, _ arguments: [String: String] = [:]) -> WordyToolCall {
    WordyToolCall(name: name, arguments: arguments)
}

func checkWordyToolSchema() async {
    section("Wordy 25d2: what is required, and lists of values")

    func spec(_ name: String) -> WordyToolSpec { WordyTools.spec(named: name)! }
    func required(_ name: String) -> [String] { spec(name).parameters.filter(\.isRequired).map(\.name) }
    func choices(_ tool: String, _ parameter: String) -> [String]? {
        spec(tool).parameters.first { $0.name == parameter }?.choices
    }
    check("add_words requires nothing: words or a topic", required("add_words").isEmpty)
    check("change_study_settings requires nothing: only what was asked", required("change_study_settings").isEmpty)
    check("edit_word requires all three", required("edit_word") == ["word", "field", "value"])
    check("a deck is never required", ["add_words", "fill_missing", "start_session"].allSatisfy { tool in
        spec(tool).parameters.first { $0.name == "deck" }?.isRequired == false
    })
    check("start_session requires the kind and the filter", required("start_session") == ["kind", "filter"])
    check("the lists are the values the parsers read",
          choices("edit_word", "field") == ["spelling", "gender", "transcription", "example", "exampleTranslation", "note"]
            && choices("change_study_settings", "days") == ["all", "weekdays", "weekends"]
            && choices("change_study_settings", "direction") == ["wordToMeaning", "meaningToWord", "mixed"]
            && choices("fill_missing", "field") == ["example", "transcription", "gender"]
            && choices("start_session", "kind") == ["review", "practice", "game"]
            && choices("start_session", "filter") == ["due", "difficult", "new", "deck"]
            && choices("get_statistics", "question") == ["mostForgotten", "studyTime", "progress", "dueToday"])
    check("free text has no list", choices("add_words", "words") == nil && choices("edit_word", "value") == nil)
    check("a parameter is required unless it says otherwise",
          AITool.Parameter(name: "a", description: "b").isRequired && AITool.Parameter(name: "a", description: "b").choices == nil)

    // The API: only the required ones in "required", a list as "enum".
    let schema = APIFormat.schema(spec("start_session").parameters)
    let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
    check("API: only kind and filter are required", (schema["required"] as? [String]) == ["kind", "filter"])
    check("API: a list is an enum", (properties["filter"]?["enum"] as? [String]) == ["due", "difficult", "new", "deck"])
    check("API: free text has no enum", properties["deck"]?["enum"] == nil && properties["deck"]?["type"] as? String == "string")
    let settings = APIFormat.schema(spec("change_study_settings").parameters)
    check("API: no setting is required", (settings["required"] as? [String]) == [])

    // Foundation Models (Apple Intelligence and the models on this Mac).
    let box = Recorder()
    let aiTool = AITool(name: "start_session", description: "Starts.", parameters: spec("start_session").parameters) { arguments in
        await box.keep(arguments)
        return "ok"
    }
    guard let tool = FoundationTool(aiTool) else {
        check("Foundation Models: the schema is built", false)
        return
    }
    check("Foundation Models: the schema is built", true)
    let encoded = (try? JSONEncoder().encode(tool.parameters)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check("Foundation Models: the list is in the schema", encoded.contains("difficult") && encoded.contains("practice"))
    let object = (try? JSONSerialization.jsonObject(with: Data(encoded.utf8))) as? [String: Any]
    check("Foundation Models: only kind and filter are required", (object?["required"] as? [String]) == ["kind", "filter"])
    let without = GeneratedContent(properties: ["kind": "review", "filter": "due"])
    let answered = try? await tool.call(arguments: without)
    check("Foundation Models: a call without the deck reaches the tool", answered == "ok")
    check("Foundation Models: the deck left out is not passed on", await box.last == ["kind": "review", "filter": "due"])
    let with = GeneratedContent(properties: ["kind": "review", "filter": "deck", "deck": "Travel"])
    _ = try? await tool.call(arguments: with)
    check("Foundation Models: a deck given is passed on", await box.last?["deck"] == "Travel")
}

/// What a tool received, kept across the actor boundary.
private actor Recorder {
    var last: [String: String]?
    func keep(_ arguments: [String: String]) { last = arguments }
}

func checkWordyJunkWords() {
    section("Wordy 25d2: a meaning that is the word again")

    let world = readWorld()
    let pid = world.profile.id
    func propose(_ words: String) -> Result<WordyProposal, WordyRefusal> {
        guard case .success(let action) = WordyTools.action(from: call("add_words", ["words": words]), profileID: pid, in: world.library)
        else { return .failure(.nothingToDo) }
        return WordyChanges.propose(action, in: world.library)
    }
    guard case .success(let mixed) = propose("рейк = рейк\nLöffel = Löffel\nder Teller = Teller\nGabel = вилка") else {
        check("a list with one good word becomes a card", false)
        return
    }
    check("only the word with a meaning is new", mixed.newEntries.map(\.term) == ["Gabel"])
    check("the others are skipped: a Russian word, and the word again",
          mixed.skipped.map(\.reason) == [.wordLanguage, .sameAsWord, .sameAsWord]
            && mixed.skipped.map(\.text) == ["рейк", "Löffel", "Teller"])
    check("case and spaces do not hide it",
          (try? propose("Messer =  messer ").get()) == nil)
    check("a list of nothing but the word again proposes nothing", propose("Löffel = Löffel\nGabel = Gabel") == .failure(.nothingToDo))
    check("a meaning that only begins with the word is a meaning",
          (try? propose("Fahrrad = Fahrrad (велосипед)").get())?.newEntries.count == 1)
    if case .success(let echoed) = propose("Apfel = яблоко = Я ем яблоко = Я ем яблоко\nBirne = груша = Die Birne ist reif. = Груша спелая.") {
        check("an example that is its own translation is dropped, the word stays",
              echoed.newEntries.first?.term == "Apfel" && echoed.newEntries.first?.example == ""
                && echoed.newEntries.first?.exampleTranslation == "" && echoed.newEntries.last?.example == "Die Birne ist reif.")
    } else {
        check("an example that is its own translation is dropped, the word stays", false)
    }
    check("a word of the library gets no example that is its own translation",
          propose("Tisch = стол = На столе чай = На столе чай") == .failure(.nothingToDo))
    let addWords = WordyToolbox.tools(
        WordyToolSource(profileID: pid, library: { Library() }, now: { Date() },
                        apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() }),
        languages: ("German", "Russian"), started: { _ in }, proposed: { _ in nil }
    ).first { $0.name == "add_words" }
    let named = addWords?.parameters ?? []
    check("the chat's languages are named in add_words",
          named.first { $0.name == "words" }?.description.contains("meaning in Russian") == true
            && named.first { $0.name == "words" }?.isRequired == false && named.count == 4)
    let fill = WordyToolbox.reply(to: call("fill_missing", ["field": "example"]), profileID: pid, in: world.library, asOf: world.now).text
    check("fill_missing names the languages of the examples", fill.contains("in German") && fill.contains("translation in Russian"))
    check("the card says why", mixed.summary.contains { $0.contains("Löffel") && $0.contains("the word again") }
          && WordyCard.sections(for: mixed, in: world.library).flatMap(\.rows).contains { $0.contains("Löffel") })
}

func checkWordyDeckAll() {
    section("Wordy 25d2: a deck called “all”")

    let world = readWorld()
    let pid = world.profile.id
    for name in ["all", "All", "все", "всё", "any", "all words"] {
        guard case .success(.addWords(_, let deck, _)) = WordyTools.action(
            from: call("add_words", ["words": "Apfel = яблоко", "deck": name]), profileID: pid, in: world.library)
        else { check("add_words with deck “\(name)” is read", false); continue }
        check("add_words with deck “\(name)” has no deck", deck == nil)
    }
    if case .success(let launch) = WordyTools.launch(
        from: call("start_session", ["kind": "game", "filter": "new", "deck": "all"]),
        profileID: pid, in: world.library, asOf: world.now) {
        check("start_session with deck “all” is all words", launch.deckID == nil && !launch.entryIDs.isEmpty)
    } else {
        check("start_session with deck “all” is all words", false)
    }
    if case .success(let request) = WordyTools.fillRequest(
        from: call("fill_missing", ["field": "example", "deck": "все"]), profileID: pid, in: world.library) {
        check("fill_missing with deck “все” is all words", request.deckID == nil)
    } else {
        check("fill_missing with deck “все” is all words", false)
    }
    check("filter deck with deck “all” still needs a deck",
          WordyTools.launch(from: call("start_session", ["kind": "review", "filter": "deck", "deck": "all"]),
                            profileID: pid, in: world.library, asOf: world.now) == .failure(.invalidValue(field: "deck", value: "all")))

    // A deck that really is called that is found by its name.
    var library = world.library
    let named = Deck(profileID: pid, name: "All")
    library.upsert(named)
    if case .success(.addWords(_, let deck, _)) = WordyTools.action(
        from: call("add_words", ["words": "Apfel = яблоко", "deck": "all"]), profileID: pid, in: library) {
        check("a deck really called All is that deck", deck == "all")
    } else {
        check("a deck really called All is that deck", false)
    }
    check("an unknown deck is still unknown",
          WordyTools.launch(from: call("start_session", ["kind": "review", "filter": "deck", "deck": "Space"]),
                            profileID: pid, in: world.library, asOf: world.now) == .failure(.unknownDeck("Space")))
}

func checkTopicDeck() async {
    section("Wordy 25d2: a deck on a topic")

    let world = readWorld()
    let pid = world.profile.id
    let library = world.library

    // Reading the call.
    let plain = TopicDeck.request(from: call("add_words", ["topic": "airport"]), profileID: pid, in: library)
    check("a topic alone: twenty words in a deck named after it",
          plain == TopicDeck.Request(topic: "airport", count: 20, deckName: "Airport"))
    check("the number asked for", TopicDeck.request(from: call("add_words", ["topic": "Küche", "count": "10"]), profileID: pid, in: library)?.count == 10)
    check("too many is the most there may be",
          TopicDeck.request(from: call("add_words", ["topic": "x", "count": "100"]), profileID: pid, in: library)?.count == TopicDeck.maximumCount)
    check("too few is the least", TopicDeck.request(from: call("add_words", ["topic": "x", "count": "1"]), profileID: pid, in: library)?.count == TopicDeck.minimumCount)
    check("“20 words” is twenty", TopicDeck.request(from: call("add_words", ["topic": "x", "count": "20 words"]), profileID: pid, in: library)?.count == 20)
    check("a deck named in the call is that deck",
          TopicDeck.request(from: call("add_words", ["topic": "airport", "deck": "Flughafen"]), profileID: pid, in: library)?.deckName == "Flughafen")
    check("a deck called “all” is the topic's own",
          TopicDeck.request(from: call("add_words", ["topic": "airport", "deck": "all"]), profileID: pid, in: library)?.deckName == "Airport")
    check("words given win over a topic", TopicDeck.request(from: call("add_words", ["topic": "x", "words": "Apfel = яблоко"]), profileID: pid, in: library) == nil)
    check("no topic, no request", TopicDeck.request(from: call("add_words", ["words": "Apfel = яблоко"]), profileID: pid, in: library) == nil)

    let request = TopicDeck.request(TopicDeck.Request(topic: "airport", count: 3, deckName: "Airport"),
                                    profile: world.profile, existing: library.entries(in: pid))
    check("the request names the language, the topic and the number",
          request.contains("Write 3 German words about this topic: airport."))
    check("and the words the learner has", request.contains("Haus") && request.contains("already has them"))
    check("with a line of theirs to show the languages", request.contains("A line of theirs, to show the languages: Gate;выход"))

    // Through the tool, with a list written by the same (fake) engine.
    let engine = FakeAIEngine()
    engine.scripts = [FakeScript(chunks: ["""
        Flughafen;аэропорт;m;Der Flughafen ist groß.;Аэропорт большой.
        Koffer;Koffer;m
        Haus;дом;n
        Gepäck;багаж;n;Mein Gepäck ist schwer.;Мой багаж тяжёлый.
        Bordkarte;посадочный талон;f
        Abflug;вылет;m
        Zoll;таможня;m
        Pass;паспорт;m
        """])]
    var proposals: [WordyProposal] = []
    let source = WordyToolSource(
        profileID: pid,
        library: { library },
        now: { world.now },
        apply: { _ in .failure(.nothingToDo) },
        undo: { _ in WordyUndoResult() },
        writeList: { instructions, request, tokens in
            let session = engine.makeSession(instructions: instructions, tools: [])
            return try await session.respond(AIPrompt(text: request), options: AIOptions(temperature: 0.6, maximumTokens: tokens))
        }
    )
    let tools = WordyToolbox.tools(source, started: { _ in }, proposed: { proposals.append($0); return nil })
    let addWords = tools.first { $0.name == "add_words" }!
    let reply = (try? await addWords.call(["topic": "flights", "count": "5"])) ?? ""
    check("the list is asked of the same AI, without tools", engine.sessions.count == 1 && engine.sessions[0].tools.isEmpty)
    check("in the format A List reads", engine.sessions.first?.instructions == ListPrompt.standard(for: world.profile))
    check("with room for the list", engine.sessions.first?.options.first?.maximumTokens == WordyWordList.answerTokens(for: 5))
    check("a card is proposed", proposals.count == 1)
    let proposal = proposals.first
    check("no more words than asked, the word again and the library's words left out",
          proposal?.newEntries.map(\.term) == ["Flughafen", "Gepäck", "Bordkarte", "Abflug", "Zoll"])
    check("in a new deck named after the topic", proposal?.newDeck?.name == "Flights")
    check("the model hears what was proposed", reply.hasPrefix("Proposed (nothing has changed yet)"))

    // A list in the wrong language: asked once more, with a writer of its own.
    func writer(_ answers: [String]) -> (FakeAIEngine, AITool) {
        let fake = FakeAIEngine()
        fake.scripts = answers.map { FakeScript(chunks: [$0]) }
        let fresh = WordyToolSource(
            profileID: pid, library: { library }, now: { world.now },
            apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() },
            writeList: { instructions, request, tokens in
                try await fake.makeSession(instructions: instructions, tools: [])
                    .respond(AIPrompt(text: request), options: AIOptions(temperature: 0.6, maximumTokens: tokens))
            })
        let tool = WordyToolbox.tools(fresh, started: { _ in }, proposed: { proposals.append($0); return nil }).first { $0.name == "add_words" }!
        return (fake, tool)
    }
    proposals = []
    let (twice, retrying) = writer(["Zoll;customs\nPass;passport", "Zoll;таможня\nPass;паспорт"])
    _ = try? await retrying.call(["topic": "border"])
    check("meanings in English: asked once more, in so many words",
          twice.sessions.count == 2
            && twice.prompts.last?.text.hasPrefix("The meanings must be in Russian, not in English.") == true
            && proposals.first?.newEntries.map(\.term) == ["Zoll", "Pass"])
    proposals = []
    let (_, stubbornTool) = writer(["Zoll;customs", "Zoll;customs"])
    let stubborn = (try? await stubbornTool.call(["topic": "customs"])) ?? ""
    check("and only once: then the model is told", proposals.isEmpty && stubborn == WordyRefusal.meaningsInLanguage("Russian").explanation)

    engine.scripts = [FakeScript(chunks: ["Sure! Here are some words about airports."])]
    proposals = []
    let unreadable = (try? await addWords.call(["topic": "airport"])) ?? ""
    check("an answer that is not a list: nothing proposed, and the model is told",
          proposals.isEmpty && unreadable == WordyWordList.Problem.unreadable.explanation)

    engine.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    let failed = (try? await addWords.call(["topic": "station"])) ?? ""
    check("a failed request: nothing proposed, and the model is told", proposals.isEmpty && failed == WordyWordList.Problem.unreadable.explanation)

    let bare = WordyToolSource(profileID: pid, library: { library }, now: { world.now },
                               apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() })
    let noWriter = WordyToolbox.tools(bare, started: { _ in }, proposed: { _ in nil }).first { $0.name == "add_words" }!
    check("where no list can be written, the model is told to give the words",
          (try? await noWriter.call(["topic": "airport"])) == WordyRefusal.listUnavailable.explanation)
    check("replayed without a writer, a topic says the same",
          WordyToolbox.reply(to: call("add_words", ["topic": "airport"]), profileID: pid, in: library, asOf: world.now).text
            == WordyRefusal.listUnavailable.explanation)
    check("neither words nor a topic needs a value",
          WordyToolbox.reply(to: call("add_words"), profileID: pid, in: library, asOf: world.now).text
            == WordyRefusal.invalidValue(field: "words", value: "").explanation)

    check("the first deck still reads its list the same way",
          StarterDeck.request(level: .a1, goal: nil, profile: world.profile, existing: []).contains(
              "The most common and useful words first. One word per line, each with a short example sentence."))
}

func checkWordyMeaningLanguage() {
    section("Wordy 25d2: meanings in the library's language")

    check("the alphabet of a text", MeaningScript.of("ложка") == .cyrillic && MeaningScript.of("spoon") == .latin
          && MeaningScript.of("12 стол") == .cyrillic && MeaningScript.of("123") == nil && MeaningScript.of("勺子") == .han)
    check("Russian meanings are Cyrillic, English ones are not judged",
          MeaningScript.expected(forLanguage: "ru") == [.cyrillic] && MeaningScript.expected(forLanguage: "en") == nil)
    let world = readWorld()
    let pid = world.profile.id
    check("a German library with Russian meanings expects Cyrillic",
          MeaningScript.expected(for: world.profile, in: world.library) == [.cyrillic])

    func propose(_ words: String, in library: Library? = nil) -> Result<WordyProposal, WordyRefusal> {
        let library = library ?? world.library
        guard case .success(let action) = WordyTools.action(from: call("add_words", ["words": words]), profileID: pid, in: library)
        else { return .failure(.nothingToDo) }
        return WordyChanges.propose(action, in: library)
    }
    check("English meanings only: nothing proposed, and the model is told the language",
          propose("Löffel = spoon\nGabel = fork") == .failure(.meaningsInLanguage("Russian")))
    check("and told to call again", WordyRefusal.meaningsInLanguage("Russian").explanation.contains("Call add_words again with Russian meanings"))
    if case .success(let mixed) = propose("Löffel = spoon\nGabel = вилка") {
        check("one English meaning among Russian ones is skipped",
              mixed.newEntries.map(\.term) == ["Gabel"] && mixed.skipped.map(\.reason) == [.meaningLanguage])
    } else {
        check("one English meaning among Russian ones is skipped", false)
    }
    check("a meaning of digits is not judged", (try? propose("Elf = 11").get())?.newEntries.count == 1)
    if case .success(let russianWord) = propose("терминал = терминал аэропорта\nBordkarte = посадочный талон") {
        check("a word in the learner's own alphabet is skipped",
              russianWord.newEntries.map(\.term) == ["Bordkarte"] && russianWord.skipped.map(\.reason) == [.wordLanguage])
    } else {
        check("a word in the learner's own alphabet is skipped", false)
    }
    if case .success(let russianExample) = propose("Apfel = яблоко = Я ем яблоко. = Я ем яблоко сейчас.") {
        check("an example in the learner's own language is dropped, the word stays",
              russianExample.newEntries.first?.example == "" && russianExample.newEntries.first?.exampleTranslation == "")
    } else {
        check("an example in the learner's own language is dropped, the word stays", false)
    }
    let tomorrow = WordyTools.action(from: call("edit_word", ["word": "Haus", "field": "example", "value": "завтра"]), profileID: pid, in: world.library)
    if case .success(let action) = tomorrow {
        check("an example of “Haus” in Russian is turned down",
              WordyChanges.propose(action, in: world.library) == .failure(.exampleInLanguage("German")))
    } else {
        check("an example of “Haus” in Russian is turned down", false)
    }
    check("an example with German in it is an example",
          !MeaningScript.isInOwnLanguageOnly(example: "Das Haus — дом.", profile: world.profile)
            && MeaningScript.isInOwnLanguageOnly(example: "Завтра повторение.", profile: world.profile))

    // A profile whose library keeps English meanings is not corrected.
    var english = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    english.upsert(profile)
    for (term, meaning) in [("Haus", "house"), ("Baum", "tree"), ("Brot", "bread"), ("Tisch", "table"), ("Hund", "dog")] {
        english.upsert(Entry(profileID: profile.id, term: term, meaning: meaning))
    }
    check("a Russian profile kept in English expects nothing", MeaningScript.expected(for: profile, in: english) == nil)

    check("a list all in the wrong language says so, not “you have them all”",
          WordyWordList.proposal(from: "Löffel;spoon\nTeller;plate", limit: 20, deckName: nil, profile: world.profile, in: world.library)
            == .failure(.refused(.meaningsInLanguage("Russian"))))
    let list = "Löffel;spoon\nGabel;вилка\nMesser;нож"
    if case .success(let written) = WordyWordList.proposal(from: list, limit: 20, deckName: "Küche", profile: world.profile, in: world.library) {
        check("a written list leaves out the line in another language", written.newEntries.map(\.term) == ["Gabel", "Messer"])
    } else {
        check("a written list leaves out the line in another language", false)
    }
}

func checkWordyRepeatedCall() async {
    section("Wordy 25d2: the same call again")

    let world = readWorld()
    let library = world.library
    let source = WordyToolSource(profileID: world.profile.id, library: { library }, now: { world.now },
                                 apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() })
    var proposals = 0
    let tools = WordyToolbox.tools(source, started: { _ in }, proposed: { _ in proposals += 1; return nil })
    func tool(_ name: String) -> AITool { tools.first { $0.name == name }! }
    let first = (try? await tool("fill_missing").call(["field": "example"])) ?? ""
    let again = (try? await tool("fill_missing").call(["field": "example"])) ?? ""
    check("the second time, the same answer with a word to stop", again == first + " " + WordyToolbox.repeatedNote)
    var stopped = false
    _ = try? await tool("fill_missing").call(["field": "example"])
    do { _ = try await tool("fill_missing").call(["field": "example"]) } catch is WordyToolLoop { stopped = true } catch {}
    check("made again and again, the answer is stopped", stopped)
    check("with words for the learner", WordyToolLoop().errorDescription?.contains("Ask again") == true)
    let other = (try? await tool("fill_missing").call(["field": "transcription"])) ?? ""
    check("another call is answered as usual", !other.contains(WordyToolbox.repeatedNote))
    _ = try? await tool("add_words").call(["words": "Apfel = яблоко"])
    _ = try? await tool("fill_missing").call(["field": "example"])
    _ = try? await tool("add_words").call(["words": "Apfel = яблоко"])
    check("a loop of two calls taking turns is caught, and nothing is proposed twice", proposals == 1)
    let memory = WordyCallMemory()
    let chatTools = WordyToolbox.tools(source, memory: memory, started: { _ in }, proposed: { _ in proposals += 1; return nil })
    let addWords = chatTools.first { $0.name == "add_words" }!
    proposals = 0
    _ = try? await addWords.call(["words": "Apfel = яблоко"])
    memory.forget()
    _ = try? await addWords.call(["words": "Apfel = яблоко"])
    check("asked again in a new question, the same change is proposed again", proposals == 2)
}
