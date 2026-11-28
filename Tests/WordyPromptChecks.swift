import Foundation

// Wordy's own prompts (stage 25f1, DECISIONS п. 190): what the app tells a
// model, written as templates a learner may change. Unchanged, every prompt
// is the very text the app sent before the templates — the goldens in
// Fixtures/wordy-prompts.txt were taken from the code as it was.

/// Every system prompt on a spread of languages and situations, in a fixed
/// order: the name of the case, then its text.
func standardPromptMatrix() -> [(String, String)] {
    var out: [(String, String)] = []
    let profiles = [
        LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru"),
        LanguageProfile(name: "Japanese", learningCode: "ja", nativeCode: "en"),
        LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru"),
        LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en"),
    ]
    let learners = [
        LearnerBrief(learning: "German", meanings: "Russian", words: 120, knownWell: 30, streakDays: 5, isPractice: false),
        LearnerBrief(learning: "Japanese", meanings: "English", words: 1, knownWell: 0, streakDays: 1, isPractice: true),
        LearnerBrief(learning: "English", meanings: "Russian", words: 0, knownWell: 0, streakDays: 0, isPractice: false),
    ]
    for (l, learner) in learners.enumerated() {
        for hasCard in [true, false] {
            for search in [true, false] {
                let tutor = AssistantText.instructions(for: learner, canSearchLibrary: search, hasCard: hasCard)
                out.append(("tutor \(l) card=\(hasCard) search=\(search)", tutor))
                if l == 0 {
                    for (acts, offers) in [(true, true), (false, true), (false, false)] {
                        out.append(("chat \(hasCard) \(search) acts=\(acts) offers=\(offers)",
                                    WordyToolbox.chatInstructions(tutor: tutor, acts: acts, offersActions: offers)))
                    }
                }
            }
        }
        out.append(("memory extraction \(l)", MemoryText.extractionInstructions(learning: learner.learning)))
    }
    out.append(("compaction", AssistantText.compactionInstructions))
    out.append(("acting", WordyToolbox.actingInstructions()))
    out.append(("cannot act", WordyToolbox.cannotActInstructions()))

    let facts = ["Likes short answers.", "Learns German for work.", "Finds cases hard."].enumerated().map {
        MemoryFact(text: $0.element, profileID: nil, source: .chat, chatID: nil, date: Date(timeIntervalSince1970: Double($0.offset)))
    }
    let trends = [
        LearnerTrends(hardWords: ["der Löffel", "die Gabel"], minutesLastWeek: 42, daysLastWeek: 3, usualTime: .evening),
        LearnerTrends(hardWords: [], minutesLastWeek: 0, daysLastWeek: 0, usualTime: .morning),
        LearnerTrends(hardWords: ["laufen"], minutesLastWeek: 5, daysLastWeek: 1, usualTime: nil),
    ]
    for budget in [800, 512, 40, 20] {
        for (t, trend) in trends.enumerated() {
            out.append(("memory block facts budget=\(budget) trends=\(t)",
                        MemoryText.block(facts: facts, trends: trend, budgetTokens: budget) ?? "<none>"))
        }
        out.append(("memory block no facts budget=\(budget)",
                    MemoryText.block(facts: [], trends: trends[0], budgetTokens: budget) ?? "<none>"))
        out.append(("memory block facts only budget=\(budget)",
                    MemoryText.block(facts: facts, trends: nil, budgetTokens: budget) ?? "<none>"))
    }

    let wantedSets: [Set<EntryField>] = [
        [.gender, .transcription, .example], [.gender], [.transcription], [.example], [.gender, .example], [],
    ]
    for profile in profiles {
        let code = "\(profile.learningCode)-\(profile.nativeCode)"
        out.append(("word list \(code)", WordyWordList.instructions(for: profile)))
        out.append(("starter deck \(code)", StarterDeck.instructions(for: profile)))
        out.append(("sentence \(code)", SentencePrompt.instructions(for: profile)))
        for wanted in wantedSets {
            let names = wanted.map(\.rawValue).sorted().joined(separator: ",")
            out.append(("card fill \(code) [\(names)]", CardFillPrompt.instructions(for: profile, wanted: wanted)))
        }
        out.append(("dictation phrases \(code)", DictationPhrases.instructions(for: profile)))
        let learning = LanguageCatalog.englishName(for: profile.learningCode)
        let meanings = LanguageCatalog.englishName(for: profile.nativeCode)
        out.append(("dictation meaning \(code)", DictationHelp.meaningInstructions(meanings: meanings)))
        out.append(("dictation explain \(code)", DictationHelp.explainInstructions(learning: learning, meanings: meanings)))
        out.append(("dictation summary \(code)", DictationSummaryText.instructions(meanings: meanings)))
    }
    return out
}

/// The matrix as one text: a header line per case, then the prompt.
func standardPromptGoldenText() -> String {
    standardPromptMatrix().map { "=== \($0.0) ===\n\($0.1)\n" }.joined()
}

let promptGoldenPath = "Fixtures/wordy-prompts.txt"

func checkWordyPromptGoldens() {
    section("Wordy prompts 25f1: unchanged, the text the app always sent")

    let text = standardPromptGoldenText()
    if ProcessInfo.processInfo.environment["WORDS_WRITE_PROMPT_GOLDENS"] != nil {
        try? text.write(toFile: promptGoldenPath, atomically: true, encoding: .utf8)
        print("  wrote \(promptGoldenPath)")
    }
    guard let golden = try? String(contentsOfFile: promptGoldenPath, encoding: .utf8) else {
        check("the goldens are there", false)
        return
    }
    let mine = text.components(separatedBy: "=== ").dropFirst()
    let theirs = golden.components(separatedBy: "=== ").dropFirst()
    check("as many cases as the goldens (\(theirs.count))", mine.count == theirs.count)
    var differing: [String] = []
    for (a, b) in zip(mine, theirs) where a != b {
        differing.append(String(b.prefix { $0 != "\n" }))
    }
    check("every prompt byte for byte as before" + (differing.isEmpty ? "" : ": " + differing.prefix(5).joined(separator: "; ")),
          differing.isEmpty)
}

func checkWordyPromptTemplates() {
    section("Wordy prompts 25f1: placeholders")

    check("a known placeholder is filled", WordyPrompts.fill("a {x} b", ["x": "1"]) == "a 1 b")
    check("a placeholder with no value takes its line out",
          WordyPrompts.fill("one\n- {x} days\nthree", ["x": nil]) == "one\nthree")
    check("an unknown one, a capital or an empty pair stays as typed",
          WordyPrompts.fill("{y} and {X} and {} and {x", ["x": "1"]) == "{y} and {X} and {} and {x")
    check("a value is not filled again", WordyPrompts.fill("{x}{y}", ["x": "{y}", "y": "2"]) == "{y}2")
    check("a value of several lines goes in whole", WordyPrompts.fill("A\n{x}\nB", ["x": "1\n2"]) == "A\n1\n2\nB")
    check("an empty value keeps its line", WordyPrompts.fill("A\n{x}\nB", ["x": ""]) == "A\n\nB")
    check("the names in a text, each once", WordyPrompts.names(in: "{a} {b_c} {a} {D} {}") == ["a", "b_c"])

    check("every standard template checks clean",
          PromptKey.allCases.allSatisfy { WordyPrompts.report($0.standard, for: $0).isClean })
    check("every placeholder a prompt lists is used by its standard template, and no other",
          PromptKey.allCases.allSatisfy { key in
              Set(WordyPrompts.names(in: key.standard)) == Set(key.placeholders.map(\.name))
          })
    check("the prompts whose answer the app reads say so",
          PromptKey.allCases.filter(\.answerIsRead) == [.memoryExtraction, .wordList, .sentence, .cardFill, .dictationPhrases])
    check("every prompt has a group", PromptGroup.allCases.allSatisfy { group in PromptKey.allCases.contains { $0.group == group } })

    let noFormat = WordyPrompts.report(PromptKey.wordList.standard.replacingOccurrences(of: "{format}", with: "word;meaning"), for: .wordList)
    check("a list prompt without its format is reported", noFormat.missingFormat == ["{format}"] && noFormat.unknown.isEmpty)
    let typo = WordyPrompts.report("You help with {lerning}.", for: .tutorFreeChat)
    check("a misspelt placeholder is reported", typo.unknown == ["lerning"])
    check("a free prompt has no format to lose", WordyPrompts.report("Be nice.", for: .compaction).isClean)

    check("the fingerprint is FNV-1a and steady", WordyPrompts.fingerprint("") == "cbf29ce484222325"
          && WordyPrompts.fingerprint("a") == WordyPrompts.fingerprint("a")
          && WordyPrompts.fingerprint("a") != WordyPrompts.fingerprint("b"))
}

/// Every template changed: each begins with its own mark.
private func markedPrompts() -> WordyPrompts {
    var prompts = WordyPrompts()
    for key in PromptKey.allCases { prompts.overrides[key] = "MARK-\(key.rawValue) " + key.standard }
    return prompts
}

func checkWordyPromptsReachModels() async {
    section("Wordy prompts 25f1: a change reaches the model")

    let marked = markedPrompts()
    WordyPrompts.register(marked)

    func has(_ text: String, _ keys: PromptKey...) -> Bool {
        keys.allSatisfy { text.contains("MARK-\($0.rawValue) ") }
    }
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    let learner = LearnerBrief(learning: "German", meanings: "Russian", words: 3, knownWell: 1, streakDays: 4, isPractice: true)

    let card = AssistantText.instructions(for: learner, canSearchLibrary: true, hasCard: true)
    check("the tutor, with its parts beside a card", has(card, .tutor, .tutorPractice, .tutorCard, .tutorSearch))
    let free = AssistantText.instructions(for: LearnerBrief(learning: "German", meanings: "Russian", words: 3, knownWell: 1, streakDays: 0, isPractice: false),
                                          canSearchLibrary: false, hasCard: false)
    check("the tutor, with its parts in a free chat", has(free, .tutor, .tutorReview, .tutorFreeChat, .tutorNoSearch))
    check("acting, with what is done by hand", has(WordyToolbox.chatInstructions(tutor: "", acts: true, offersActions: true), .acting, .byHand))
    check("cannot act, with what is done by hand", has(WordyToolbox.chatInstructions(tutor: "", acts: false, offersActions: true), .cannotAct, .byHand))
    check("summarising", has(AssistantText.compactionInstructions, .compaction))
    check("picking a fact to remember", has(MemoryText.extractionInstructions(learning: "German"), .memoryExtraction))
    let trends = LearnerTrends(hardWords: ["der Löffel"], minutesLastWeek: 10, daysLastWeek: 2, usualTime: .evening)
    let fact = MemoryFact(text: "Likes short answers.", profileID: nil, source: .chat, chatID: nil)
    check("the memory block", has(MemoryText.block(facts: [fact], trends: trends, budgetTokens: 800) ?? "", .memoryFacts, .memoryHistory))
    check("the first deck and a deck on a topic", has(StarterDeck.instructions(for: german), .wordList)
          && has(WordyWordList.instructions(for: german), .wordList))
    check("A List's own prompt stays the standard one", !ListPrompt.standard(for: german).contains("MARK-")
          && ListPrompt.current(for: german) == ListPrompt.standard(for: german))
    check("an example sentence", has(SentencePrompt.instructions(for: german), .sentence))
    check("filling a card", has(CardFillPrompt.instructions(for: german, wanted: [.gender]), .cardFill))
    check("the dictation's phrases, meaning, explanation and closing remark",
          has(DictationPhrases.instructions(for: german), .dictationPhrases)
            && has(DictationHelp.meaningInstructions(meanings: "Russian"), .dictationMeaning)
            && has(DictationHelp.explainInstructions(learning: "German", meanings: "Russian"), .dictationExplain)
            && has(DictationSummaryText.instructions(meanings: "Russian"), .dictationSummary))

    // Where the app opens the sessions itself.
    let engine = FakeAIEngine("p", capabilities: [])
    let chat = CardAssistant(entryID: nil, learner: learner, card: nil, picture: nil, library: [], engine: engine)
    chat.ask("Hallo?")
    await waitUntil { !chat.isResponding }
    check("a chat's session is told the changed tutor", engine.sessions.first.map { has($0.instructions, .tutor, .tutorFreeChat) } == true)

    let writer = FakeAIEngine("w", capabilities: [])
    writer.scripts = [FakeScript(chunks: ["Der Hund schläft im Garten.\nСобака спит в саду."])]
    _ = try? await SentenceWriter.fill(word: "Hund", meaning: "собака", wanted: [.example], for: german, engine: writer)
    writer.scripts = [FakeScript(chunks: ["Gender: der"])]
    _ = try? await SentenceWriter.fill(word: "Hund", meaning: "собака", wanted: [.gender], for: german, engine: writer)
    check("One Word's example and card sessions are told the changed prompts",
          writer.sessions.count == 2 && has(writer.sessions[0].instructions, .sentence) && has(writer.sessions[1].instructions, .cardFill))

    var library = Library()
    library.profiles = [german]
    let request = BridgeChat.Request(chatID: nil, turns: [], learningCode: "de", nativeCode: "ru")
    let bridged = BridgeChat.instructions(
        for: request, library: library,
        memory: WordyMemory(isOn: true, facts: [fact]),
        window: ChatContext.window(for: .apple, memoryBytes: 16_000_000_000), now: Date())
    check("a chat from Words EX is told the changed tutor and memory", has(bridged, .tutor, .tutorFreeChat, .memoryFacts))

    // A learner's own text, without the app's facts.
    var own = WordyPrompts()
    own.overrides[.tutor] = "Answer like a pirate."
    check("a template without placeholders goes as written",
          AssistantText.instructions(for: learner, canSearchLibrary: false, hasCard: false, prompts: own) == "Answer like a pirate.")
    own.overrides[.tutorReview] = "  \n"
    own.overrides[.tutor] = "A\n{study_mode}\nB"
    check("an emptied part takes its line out",
          AssistantText.instructions(for: LearnerBrief(learning: "German", meanings: "Russian", words: 1, knownWell: 0, streakDays: 0, isPractice: false),
                                     canSearchLibrary: false, hasCard: false, prompts: own) == "A\nB")

    WordyPrompts.register(.standard)
    check("back to the standard set, the goldens hold", standardPromptGoldenText() == ((try? String(contentsOfFile: promptGoldenPath, encoding: .utf8)) ?? ""))
}

func checkPromptStore() {
    section("Wordy prompts 25f1: Wordy/Prompts.json")

    let root = FileManager.default.temporaryDirectory.appending(path: "prompt-store-\(UUID().uuidString)")
    defer {
        try? FileManager.default.removeItem(at: root)
        WordyPrompts.register(.standard)
    }
    let url = PromptStore.url(root: root)
    func exists() -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
    func onDisk() -> PromptStore.File? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(PromptStore.File.self, from: $0) }
    }

    WordyPrompts.register(markedPrompts())
    let store = PromptStore(root: root)
    store.set(.tutor, to: "too early")
    check("nothing is changed before the file is read", store.prompts == .standard && !exists())
    store.load()
    check("no file: the standard set, registered", store.prompts == .standard && WordyPrompts.current == .standard && store.setAside == nil)
    check("next to the memory", url.path().hasSuffix("/Wordy/Prompts.json"))

    store.set(.compaction, to: "Summarise in {lines} lines.")
    check("a change is in use at once", WordyPrompts.current.template(.compaction) == "Summarise in {lines} lines."
          && AssistantText.compactionInstructions == "Summarise in {lines} lines.")
    check("and on disk with the standard's fingerprint",
          onDisk()?.prompts["compaction"] == PromptStore.Edit(text: "Summarise in {lines} lines.", standard: PromptKey.compaction.standardFingerprint)
            && onDisk()?.format == 1)
    check("peek reads it", PromptStore.peek(root: root)?.template(.compaction) == "Summarise in {lines} lines.")
    check("nothing is outdated", store.outdated.isEmpty)

    store.set(.sentence, to: PromptKey.sentence.standard)
    check("the standard text is not kept", onDisk()?.prompts["sentence"] == nil && !store.prompts.isChanged(.sentence))
    store.set(.sentence, to: "Write one sentence in {learning}.")
    store.restore(.compaction)
    check("restoring one leaves the others", onDisk()?.prompts.keys.sorted() == ["sentence"]
          && WordyPrompts.current.template(.compaction) == PromptKey.compaction.standard)
    store.restoreAll()
    check("restoring all leaves no file", !exists() && WordyPrompts.current == .standard)

    // A file from a newer version, with a standard that has moved on.
    let later = PromptStore.File(format: 1, prompts: [
        "tutor": PromptStore.Edit(text: "Old tutor.", standard: "0"),
        "someFutureKey": PromptStore.Edit(text: "Kept.", standard: "1"),
    ])
    try? FileManager.default.createDirectory(at: MemoryStore.folder(root: root), withIntermediateDirectories: true)
    try? JSONEncoder().encode(later).write(to: url)
    let again = PromptStore(root: root)
    again.load()
    check("a change made from an older standard is marked", again.outdated == [.tutor] && again.prompts.template(.tutor) == "Old tutor.")
    again.keepMine(.tutor)
    check("keeping one's own change stops marking it, the text stays",
          again.outdated.isEmpty && again.prompts.template(.tutor) == "Old tutor."
            && onDisk()?.prompts["tutor"]?.standard == PromptKey.tutor.standardFingerprint)
    again.restoreAll()
    check("a key of a newer version survives restoring all", onDisk()?.prompts.keys.sorted() == ["someFutureKey"])

    try? Data("{ not json".utf8).write(to: url)
    check("peek leaves an unreadable file alone", PromptStore.peek(root: root) == nil && exists())
    WordyPrompts.register(markedPrompts())
    let broken = PromptStore(root: root)
    broken.load()
    let aside = broken.setAside.map { MemoryStore.folder(root: root).appending(path: $0) }
    check("an unreadable file is set aside and the standard set used",
          !exists() && aside.map { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } == true
            && broken.prompts == .standard && WordyPrompts.current == .standard)
}

// MARK: - 25f2: the tools and what goes with a question

/// The tools as a model is told about them, and every piece the app adds to
/// a question, on a spread of cards — in a fixed order.
func questionAndToolMatrix() -> [(String, String)] {
    var out: [(String, String)] = []
    let source = WordyToolSource(
        profileID: UUID(), library: { Library() }, now: { Date(timeIntervalSince1970: 0) },
        apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() })
    func describe(_ tool: AITool) -> String {
        var lines = ["name: \(tool.name)", "description: \(tool.description)"]
        for parameter in tool.parameters {
            lines.append("- \(parameter.name) required=\(parameter.isRequired) choices=\(parameter.choices ?? [])")
            lines.append("  \(parameter.description)")
        }
        let schema = APIFormat.schema(tool.parameters)
        let json = (try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) } ?? "?"
        lines.append("schema: \(json)")
        return lines.joined(separator: "\n")
    }
    for (label, languages) in [("German-Russian", ("German", "Russian")), ("Japanese-English", ("Japanese", "English"))] {
        for tool in WordyToolbox.tools(source, languages: languages, started: { _ in }, proposed: { _ in nil }) {
            out.append(("tool \(label) \(tool.name)", describe(tool)))
        }
    }
    out.append(("library search tool", describe(CardAssistant.librarySearch(in: [], current: ""))))

    let base = CardBrief(
        word: "der Hund", gender: nil, meaning: "собака", example: "Der Hund schläft.", exampleTranslation: "Собака спит.",
        note: "pl. Hunde", deck: "Tiere", stage: .review, lapses: 2, isStruggling: true, shows: .word,
        isRevealed: false, hasPicture: true)
    var cards: [(String, CardBrief)] = [("full hidden", base)]
    var revealed = base
    revealed.isRevealed = true
    cards.append(("full revealed", revealed))
    var bare = base
    bare.example = ""; bare.exampleTranslation = ""; bare.note = ""; bare.deck = nil
    bare.stage = .new; bare.lapses = 0; bare.isStruggling = false; bare.hasPicture = false
    cards.append(("bare", bare))
    var reverse = bare
    reverse.shows = .meaning
    reverse.stage = .learning
    reverse.lapses = 1
    cards.append(("meaning shown", reverse))
    var reverseOpen = reverse
    reverseOpen.isRevealed = true
    reverseOpen.stage = .relearning
    cards.append(("meaning shown revealed", reverseOpen))
    var gendered = bare
    gendered.word = "кот"
    gendered.gender = "masculine"
    cards.append(("gender in words", gendered))
    let dictation = CardBrief(
        word: "Ich gehe nach Hause.", gender: nil, meaning: "Я иду домой.", example: "", exampleTranslation: "",
        note: "", deck: nil, stage: .new, lapses: 0, isStruggling: false, shows: .word,
        isRevealed: false, hasPicture: false, isDictation: true)
    cards.append(("dictation hidden", dictation))
    var dictationOpen = dictation
    dictationOpen.isRevealed = true
    dictationOpen.meaning = ""
    cards.append(("dictation revealed, no translation", dictationOpen))
    for (label, card) in cards {
        out.append(("card \(label)", AssistantText.card(card)))
        out.append(("reveal \(label)", AssistantText.revealState(card)))
        out.append(("withheld \(label)", AssistantText.withheld(card) ?? "<none>"))
    }

    let facts = [
        WordFact(term: "Wasser", word: "das Wasser", meaning: "вода", stage: .review, intervalDays: 40),
        WordFact(term: "laufen", word: "laufen", meaning: "бегать", stage: .learning, intervalDays: 1),
    ]
    out.append(("library facts", AssistantText.libraryFacts(facts) ?? "<none>"))
    out.append(("question", AssistantText.question("Was heißt das?")))
    out.append(("reply language", AssistantText.replyLanguage("Russian")))
    out.append(("summary", AssistantText.summary("They asked about cases.\nThey like short answers.")))
    out.append(("left out", AssistantText.leftOut(7)))
    out.append(("applied", WordyToolbox.appliedNote))
    out.append(("dismissed", WordyToolbox.dismissedNote))
    out.append(("undone", WordyToolbox.undoneNote))
    return out
}

func questionAndToolGoldenText() -> String {
    questionAndToolMatrix().map { "=== \($0.0) ===\n\($0.1)\n" }.joined()
}

let questionGoldenPath = "Fixtures/wordy-question-tools.txt"

func checkWordyQuestionGoldens() {
    section("Wordy prompts 25f2: tools and questions unchanged, as the app always sent them")

    let text = questionAndToolGoldenText()
    if ProcessInfo.processInfo.environment["WORDS_WRITE_PROMPT_GOLDENS"] != nil {
        try? text.write(toFile: questionGoldenPath, atomically: true, encoding: .utf8)
        print("  wrote \(questionGoldenPath)")
    }
    guard let golden = try? String(contentsOfFile: questionGoldenPath, encoding: .utf8) else {
        check("the goldens are there", false)
        return
    }
    let mine = text.components(separatedBy: "\n=== ")
    let theirs = golden.components(separatedBy: "\n=== ")
    check("as many cases as the goldens (\(theirs.count))", mine.count == theirs.count)
    var differing: [String] = []
    for (a, b) in zip(mine, theirs) where a != b {
        differing.append(String(b.prefix { $0 != "\n" }))
    }
    check("every tool and piece byte for byte as before" + (differing.isEmpty ? "" : ": " + differing.prefix(5).joined(separator: "; ")),
          differing.isEmpty)
}

func checkWordyPromptsTwoReachModels() async {
    section("Wordy prompts 25f2: a changed tool or question piece reaches the model")

    let source = WordyToolSource(
        profileID: UUID(), library: { Library() }, now: { Date(timeIntervalSince1970: 0) },
        apply: { _ in .failure(.nothingToDo) }, undo: { _ in WordyUndoResult() })
    func tools(_ prompts: WordyPrompts = .current) -> [AITool] {
        WordyToolbox.tools(source, languages: ("German", "Russian"), started: { _ in }, proposed: { _ in nil }, prompts: prompts)
    }

    // The standard texts of the catalogue are the ones WordyTools.all keeps
    // for its own checks (the words of add_words name the languages there).
    let standard = tools(.standard)
    check("each standard tool text is the one WordyTools.all has",
          WordyTools.all.allSatisfy { spec in
              guard let tool = standard.first(where: { $0.name == spec.name }) else { return false }
              return tool.description == spec.description && zip(tool.parameters, spec.parameters).allSatisfy {
                  $0.name == $1.name && $0.isRequired == $1.isRequired && $0.choices == $1.choices
                      && ($0.description == $1.description || ($0.name == "words" && spec.name == "add_words"))
              } && tool.parameters.count == spec.parameters.count
          })
    check("every tool has a prompt", WordyTools.all.allSatisfy { PromptKey.tool(named: $0.name) != nil }
          && PromptKey.tool(named: AssistantText.searchToolName) == .toolFindWords)

    var changed = WordyPrompts()
    changed.overrides[.toolStartSession] = """
        Starts something. Only when asked.
        kind: KIND TEXT
        filter: FILTER TEXT
        on two lines
        """
    changed.overrides[.toolAddWords] = PromptKey.toolAddWords.standard.replacingOccurrences(of: "Adds new words", with: "MARK adds words")
    let mine = tools(changed)
    let start = mine.first { $0.name == "start_session" }!
    check("a changed tool description reaches the tool", start.description == "Starts something. Only when asked.")
    check("a parameter's lines, the following ones too",
          start.parameters.map(\.description) == ["KIND TEXT", "FILTER TEXT\non two lines", ""])
    check("names, what is required and the lists of values stay the app's",
          start.parameters.map(\.name) == ["kind", "filter", "deck"]
            && start.parameters.map(\.isRequired) == [true, true, false]
            && start.parameters[1].choices == ["due", "difficult", "new", "deck"])
    check("a parameter left out is reported",
          WordyPrompts.report(changed.overrides[.toolStartSession]!, for: .toolStartSession).missingFormat == ["deck: "])
    let add = mine.first { $0.name == "add_words" }!
    check("the placeholders of a tool are filled",
          add.description.hasPrefix("MARK adds words") && add.parameters[0].description.contains("the German word, then its meaning in Russian")
            && add.parameters[2].description.contains("from \(TopicDeck.minimumCount) to \(TopicDeck.maximumCount)"))
    let schema = APIFormat.schema(start.parameters)
    let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
    check("and they reach the API's schema", properties["filter"]?["description"] as? String == "FILTER TEXT\non two lines"
          && (schema["required"] as? [String]) == ["kind", "filter"])

    // Registered, then through a chat on a card.
    var marked = WordyPrompts()
    for key in PromptKey.allCases where key.group == .question || key.group == .tools {
        marked.overrides[key] = "MARK-\(key.rawValue) " + key.standard
    }
    WordyPrompts.register(marked)
    check("the library search tool is described from the prompts",
          CardAssistant.librarySearch(in: [], current: "").description.hasPrefix("MARK-toolFindWords "))
    check("the notes after Apply, Not now and Undo",
          WordyToolbox.appliedNote.hasPrefix("MARK-appliedNote ") && WordyToolbox.dismissedNote.hasPrefix("MARK-dismissedNote ")
            && WordyToolbox.undoneNote.hasPrefix("MARK-undoneNote "))
    check("the summary and what is left out",
          AssistantText.summary("x").hasPrefix("MARK-earlierSummary ") && AssistantText.leftOut(3).hasPrefix("MARK-leftOut "))

    let card = CardBrief(
        word: "der Hund", gender: nil, meaning: "собака", example: "", exampleTranslation: "", note: "", deck: nil,
        stage: .new, lapses: 0, isStruggling: false, shows: .word, isRevealed: false, hasPicture: false)
    let learner = LearnerBrief(learning: "German", meanings: "Russian", words: 2, knownWell: 0, streakDays: 0, isPractice: false)
    let engine = FakeAIEngine("q", capabilities: [])
    let chat = CardAssistant(
        entryID: nil, learner: learner, card: card, picture: nil,
        library: [WordFact(term: "Katze", word: "die Katze", meaning: "кошка", stage: .review, intervalDays: 30)],
        engine: engine)
    chat.ask("Kenne ich Katze schon?")
    await waitUntil { !chat.isResponding }
    let sent = engine.prompts.first?.text ?? ""
    check("a question is sent with the changed card, state, secret, facts, question and language",
          ["cardOnScreen", "cardHidden", "withheldCard", "libraryFact", "question", "replyLanguage"].allSatisfy {
              sent.contains("MARK-\($0) ")
          })
    check("the secret is still named", sent.contains("(“собака”)"))
    check("the guards of a face-down card are marked", PromptKey.allCases.filter(\.keepsAnswerHidden) == [.withheldCard, .withheldDictation])

    var emptied = WordyPrompts()
    emptied.overrides[.withheldCard] = ""
    check("an emptied secret says nothing", AssistantText.withheld(card, prompts: emptied) == nil)
    var noPicture = WordyPrompts()
    noPicture.overrides[.cardOnScreen] = "Card: {word}\n{when_picture}Has a picture."
    check("a condition placeholder keeps or drops its line",
          AssistantText.card(card, prompts: noPicture) == "Card: der Hund"
            && AssistantText.card({ var c = card; c.hasPicture = true; return c }(), prompts: noPicture) == "Card: der Hund\nHas a picture.")

    WordyPrompts.register(.standard)
    check("back to the standard set, the goldens hold",
          questionAndToolGoldenText() == ((try? String(contentsOfFile: questionGoldenPath, encoding: .utf8)) ?? ""))
}
