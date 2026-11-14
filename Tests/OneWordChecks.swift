import Foundation

/// One Word (F4, F33): the draft of a card, the article that becomes its
/// gender, and Wordy filling in what is empty — with its mark (F30).
func checkOneWord() async {
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
    let all = CardFillPrompt.fillable

    section("One Word — an article typed with the word is its gender")

    func draft(_ term: String, meaning: String = "m", gender: Gender? = nil) -> WordDraft {
        var draft = WordDraft()
        draft.term = term
        draft.meaning = meaning
        draft.gender = gender
        return draft
    }

    let mutter = draft("die Mutter")
    check("die Mutter is Mutter", mutter.bareTerm(language: "de") == "Mutter")
    check("and feminine", mutter.resolvedGender(language: "de") == .feminine)
    check("der and das too",
          draft("der Tisch").resolvedGender(language: "de") == .masculine
            && draft("das Haus").resolvedGender(language: "de") == .neuter)
    check("le chat is chat, masculine",
          draft("le chat").bareTerm(language: "fr") == "chat" && draft("le chat").resolvedGender(language: "fr") == .masculine)
    check("an elided article comes off and decides nothing",
          draft("l'eau").bareTerm(language: "fr") == "eau" && draft("l'eau").resolvedGender(language: "fr") == nil)
    check("an indefinite article stays on the word",
          draft("ein Haus").bareTerm(language: "de") == "ein Haus" && draft("ein Haus").resolvedGender(language: "de") == nil)
    check("a phrase is not an article and a noun", draft("das ist gut").bareTerm(language: "de") == "das ist gut")
    check("a language without articles leaves the word alone",
          draft("the house").bareTerm(language: "en") == "the house" && draft("the house").resolvedGender(language: "en") == nil)
    check("a gender chosen by hand outranks the article",
          draft("die Mutter", gender: .neuter).resolvedGender(language: "de") == .neuter)
    check("no article and nothing chosen is no gender", draft("Mutter").resolvedGender(language: "de") == nil)
    check("a word and a meaning make a card", draft("Haus").isComplete)
    check("spaces do not", !draft("  ").isComplete && !draft("Haus", meaning: " \n").isComplete)

    section("One Word — what Wordy is asked for")

    check("an empty card wants an example, never a gender or a pronunciation",
          draft("Haus").wanted(language: "de") == [.example])
    check("a language with no gender is not asked for one",
          draft("house").wanted(language: "en") == [.example])
    check("a typed article changes nothing", draft("die Mutter").wanted(language: "de") == [.example])
    check("and neither does a chosen gender", draft("Mutter", gender: .feminine).wanted(language: "de") == [.example])
    var typedOver = draft("Haus")
    typedOver.transcription = "haʊs"
    typedOver.example = "Mein Haus."
    check("what is filled in is not asked for", typedOver.wanted(language: "de") .isEmpty)

    let asked = CardFillPrompt.instructions(for: german, wanted: all)
    check("the instructions name the four lines",
          ["Gender:", "Pronunciation:", "Example:", "Translation:"].allSatisfy { asked.contains($0) })
    check("the gender by the articles the language has", asked.contains("der, die or das"))
    check("a language that shows its gender is asked in words",
          CardFillPrompt.genderChoices(for: "ru")?.contains("feminine") == true)
    check("and one with none has no choices", CardFillPrompt.genderChoices(for: "en") == nil)
    let partly = CardFillPrompt.instructions(for: german, wanted: [.transcription])
    check("only what is wanted is asked for",
          partly.contains("Pronunciation:") && !partly.contains("Gender:") && !partly.contains("Example:"))
    check("English is never asked for a gender",
          !CardFillPrompt.instructions(for: english, wanted: all).contains("Gender:"))

    section("One Word — reading Wordy's answer")

    let tidy = "Gender: das\nPronunciation: /haʊs/\nExample: Das Haus ist groß.\nTranslation: The house is big."
    let read = CardFillPrompt.read(tidy, word: "Haus", language: "de", wanted: all)
    check("four lines are four fields",
          read == CardFill(gender: .neuter, transcription: "haʊs",
                           example: "Das Haus ist groß.", exampleTranslation: "The house is big."))
    let messy = "Sure!\n- **gender:** Das (neuter)\n* PRONUNCIATION: [haʊs]\n**Example:** \"Das Haus ist groß.\"\ntranslation: The house is big.\nHope that helps."
    check("labels in any case, bullets, bold and quotes are read through",
          CardFillPrompt.read(messy, word: "Haus", language: "de", wanted: all) == read)
    check("the order of the lines does not matter",
          CardFillPrompt.read("Example: Das Haus ist groß.\nPronunciation: haʊs\nTranslation: The house is big.\nGender: n",
                              word: "Haus", language: "de", wanted: all) == read)
    check("a gender in words is read", CardFillPrompt.read("Gender: feminine", word: "мама", language: "ru", wanted: all)?.gender == .feminine)
    check("a gender the language does not have is dropped",
          CardFillPrompt.read("Gender: das\nPronunciation: ʃa", word: "chat", language: "fr", wanted: all)
            == CardFill(transcription: "ʃa"))
    check("a dash is no gender", CardFillPrompt.read("Gender: -", word: "gehen", language: "de", wanted: all) == nil)
    check("what was not asked for is not read",
          CardFillPrompt.read(tidy, word: "Haus", language: "de", wanted: [.transcription]) == CardFill(transcription: "haʊs"))
    check("a pronunciation that is the word again is none",
          CardFillPrompt.read("Pronunciation: Haus", word: "Haus", language: "de", wanted: all) == nil)
    check("nor is an essay",
          CardFillPrompt.read("Pronunciation: " + String(repeating: "the sound of a house ", count: 5),
                              word: "Haus", language: "de", wanted: all) == nil)
    check("an example alone is an answer",
          CardFillPrompt.read("Example: Das Haus ist groß.\nTranslation: The house is big.", word: "Haus", language: "de", wanted: all)
            == CardFill(example: "Das Haus ist groß.", exampleTranslation: "The house is big."))
    check("a sentence without the word is not an example",
          CardFillPrompt.read("Gender: das\nExample: Der Hund ist groß.\nTranslation: The dog is big.",
                              word: "Haus", language: "de", wanted: all) == CardFill(gender: .neuter))
    check("the pronunciation line is never taken for the translation",
          CardFillPrompt.read("Example: Das Haus ist groß.\nPronunciation: the way it sounds\nGender: das",
                              word: "Haus", language: "de", wanted: all)?.exampleTranslation == "")
    check("nothing usable is nothing", CardFillPrompt.read("Sure thing.", word: "Haus", language: "de", wanted: all) == nil)

    section("One Word — Wordy fills only what is empty")

    let whole = CardFill(gender: .neuter, transcription: "haʊs", example: "Das Haus ist groß.", exampleTranslation: "The house is big.")
    var empty = draft("Haus", meaning: "house")
    let filled = empty.take(whole, language: "de")
    check("an empty card takes the example and its translation only", filled == [.example, .exampleTranslation])
    check("and holds them",
          empty.gender == nil && empty.transcription.isEmpty
            && empty.example == "Das Haus ist groß." && empty.exampleTranslation == "The house is big.")
    check("those two are Wordy's", empty.aiWritten(language: "de") == [.example, .exampleTranslation])
    check("and nothing is left to ask for", empty.wanted(language: "de").isEmpty)
    check("the word and the meaning are never Wordy's",
          empty.aiWritten(language: "de").isDisjoint(with: [.term, .meaning, .note]))

    var mine = draft("Haus", meaning: "house")
    mine.transcription = "hous"
    mine.example = "Mein Haus."
    mine.exampleTranslation = "My house."
    check("a card filled in by hand takes nothing", mine.take(whole, language: "de") .isEmpty)
    check("what was typed stays",
          mine.transcription == "hous" && mine.example == "Mein Haus." && mine.exampleTranslation == "My house.")
    check("and is not marked", mine.aiWritten(language: "de") .isEmpty)

    var halfMine = draft("Haus", meaning: "house")
    halfMine.exampleTranslation = "My own words."
    halfMine.take(whole, language: "de")
    check("a translation already there is kept, the sentence is filled",
          halfMine.example == "Das Haus ist groß." && halfMine.exampleTranslation == "My own words."
            && !halfMine.aiWritten(language: "de").contains(.exampleTranslation))

    var plain = draft("house", meaning: "дом")
    check("a language with no gender takes none",
          !plain.take(CardFill(gender: .neuter, transcription: "haʊs"), language: "en").contains(.gender) && plain.gender == nil)
    var french = draft("chat", meaning: "cat")
    check("a gender the language does not have is not taken",
          french.take(CardFill(gender: .neuter), language: "fr").isEmpty && french.gender == nil)

    section("One Word — the mark goes when a person steps in")

    var corrected = empty
    corrected.example = "Das Haus ist alt."
    check("a corrected example loses its mark, the rest keep theirs",
          corrected.aiWritten(language: "de") == [.exampleTranslation])
    corrected.exampleTranslation = " The house is big. \n"
    check("spaces around are not a correction", corrected.aiWritten(language: "de").contains(.exampleTranslation))
    corrected.exampleTranslation = ""
    check("an erased field has none", !corrected.aiWritten(language: "de").contains(.exampleTranslation))
    corrected.gender = .masculine
    check("another gender chosen is the learner's", !corrected.aiWritten(language: "de").contains(.gender))
    corrected.gender = nil
    check("and so is none", !corrected.aiWritten(language: "de").contains(.gender) && corrected.resolvedGender(language: "de") == nil)

    var articled = draft("die Mutter", meaning: "mother")
    check("with an article typed, Wordy's gender is not taken",
          !articled.take(CardFill(gender: .neuter, transcription: "ˈmʊtɐ"), language: "de").contains(.gender))
    check("the article's gender stays", articled.resolvedGender(language: "de") == .feminine)
    check("and is not marked", articled.aiWritten(language: "de").isEmpty)

    var later = draft("Mutter", meaning: "mother")
    check("a gender in Wordy's answer is not taken", later.take(CardFill(gender: .neuter), language: "de").isEmpty && later.gender == nil)
    later.term = "die Mutter"
    check("an article typed is the gender", later.resolvedGender(language: "de") == .feminine)
    check("and is not Wordy's", !later.aiWritten(language: "de").contains(.gender))

    var again = draft("Haus", meaning: "house")
    again.takeExample("Das Haus ist groß.", translation: "The house is big.")
    again.takeExample("Mein Haus ist klein.", translation: "My house is small.")
    check("an example asked for again replaces the first, and is marked",
          again.example == "Mein Haus ist klein." && again.aiWritten(language: "de") == [.example, .exampleTranslation])

    section("One Word — asking the engine")

    func fill(
        _ engine: FakeAIEngine,
        _ draft: WordDraft,
        for profile: LanguageProfile = german,
        filled: @escaping (CardFill) -> Void = { _ in }
    ) async -> SentenceWriter {
        let writer = SentenceWriter()
        let word = draft.bareTerm(language: profile.learningCode)
        writer.fill(word, word: word, meaning: draft.meaning, wanted: draft.wanted(language: profile.learningCode),
                    for: profile, engine: engine, filled: filled)
        await waitUntil { !writer.isWriting }
        return writer
    }

    let engine = FakeAIEngine()
    engine.scripts = [FakeScript(chunks: ["Das Haus ist groß.\nThe house is big."])]
    var card = draft("Haus", meaning: "house")
    var got: CardFill?
    let writer = await fill(engine, card) { got = $0 }
    check("the answer comes back read, without a pronunciation",
          got == CardFill(example: "Das Haus ist groß.", exampleTranslation: "The house is big."))
    check("and the writer is idle", writer.state == .idle && writer.lastFailure == nil)
    let session = engine.sessions.first
    check("told what to fill in for this pair", session?.instructions == SentencePrompt.instructions(for: german))
        check("with no tools", session?.tools.isEmpty == true)
    check("asked about the bare word and its meaning", session?.prompts.first?.text == "Word: Haus (house)")
    check("with a low temperature and a short answer",
          session?.options.first == AIOptions(temperature: 0.3, maximumTokens: 200))

    let root = FileManager.default.temporaryDirectory.appending(path: "words-oneword-checks-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await store.load()
    let profile = store.startFirstLanguage(IntroResult(learning: .known("de"), meaningsCode: "en"))

    func add(_ draft: WordDraft) -> Entry? {
        store.addEntry(
            profileID: profile.id,
            term: draft.bareTerm(language: "de"),
            meaning: draft.meaning,
            gender: draft.resolvedGender(language: "de"),
            transcription: draft.transcription,
            example: draft.example,
            exampleTranslation: draft.exampleTranslation,
            note: draft.note,
            aiWritten: draft.aiWritten(language: "de")
        )
    }

    if let got { card.take(got, language: "de") }
    let saved = add(card)
    check("the word is added with what Wordy wrote",
          saved?.gender == nil && saved?.transcription == "" && saved?.example == "Das Haus ist groß.")
    check("and with Wordy's mark on both",
          saved?.aiWritten == [.example, .exampleTranslation])
    await store.saveNow()
    let reopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await reopened.load()
    check("the marks are in the file",
          reopened.library.entry(id: saved?.id ?? UUID())?.aiWritten == [.example, .exampleTranslation])

    var touched = draft("Tisch", meaning: "table")
    touched.take(CardFill(gender: .masculine, transcription: "tɪʃ", example: "Der Tisch ist neu.", exampleTranslation: "The table is new."),
                 language: "de")
    touched.exampleTranslation = "The table is brand new."
    check("a field corrected before adding is saved without the mark",
          add(touched)?.aiWritten == [.example])

    var withArticle = draft("die Lampe", meaning: "lamp")
    let articleEngine = FakeAIEngine()
    articleEngine.scripts = [FakeScript(chunks: ["Die Lampe ist hell.\nThe lamp is bright."])]
    var articleFill: CardFill?
    _ = await fill(articleEngine, withArticle) { articleFill = $0 }
    check("with an article typed the gender is not asked for",
          articleEngine.sessions.first?.instructions.contains("Gender:") == false && articleFill?.gender == nil)
    if let articleFill { withArticle.take(articleFill, language: "de") }
    let lampe = add(withArticle)
    check("the article is still the gender of the saved word", lampe?.term == "Lampe" && lampe?.gender == .feminine)
    check("which is the learner's, not Wordy's", lampe?.aiWritten == [.example, .exampleTranslation])

    var onlyExample = draft("der Stuhl", meaning: "chair")
    onlyExample.transcription = "ʃtuːl"
    let sentenceEngine = FakeAIEngine()
    sentenceEngine.scripts = [FakeScript(chunks: ["Der Stuhl ist bequem.\nThe chair is comfortable."])]
    var sentenceFill: CardFill?
    _ = await fill(sentenceEngine, onlyExample) { sentenceFill = $0 }
    check("an example alone is asked for the way examples always are",
          sentenceEngine.sessions.first?.instructions == SentencePrompt.instructions(for: german)
            && sentenceEngine.sessions.first?.options.first == AIOptions(temperature: 0.3, maximumTokens: 200))
    check("and read the same way",
          sentenceFill == CardFill(example: "Der Stuhl ist bequem.", exampleTranslation: "The chair is comfortable."))

    let complete = FakeAIEngine()
    var nothingWanted = empty
    nothingWanted.term = "Haus"
    _ = await fill(complete, nothingWanted)
    check("a card with nothing empty asks nothing", complete.sessions.isEmpty)

    section("One Word — trimming a recording")

    var trim = TakeTrim(duration: 4)
    check("a recording starts whole", trim.isWhole && trim.length == 4)
    trim.moveStart(to: 1)
    trim.moveEnd(to: 3)
    check("either end pulls in", trim.start == 1 && trim.end == 3 && trim.length == 2 && !trim.isWhole)
    trim.moveStart(to: 0.4)
    trim.moveEnd(to: 3.6)
    check("and pulls back out", trim.start == 0.4 && trim.end == 3.6)
    trim.moveStart(to: -5)
    trim.moveEnd(to: 99)
    check("never past the ends of the recording", trim.isWhole)
    trim.moveStart(to: 3.9)
    check("the start stops a word short of the end", abs(trim.end - trim.start - TakeTrim.shortest) < 0.0001 && trim.end == 4)
    trim.moveEnd(to: 0)
    check("so does the end", abs(trim.end - trim.start - TakeTrim.shortest) < 0.0001)
    var tiny = TakeTrim(duration: 0.1)
    tiny.moveStart(to: 0.05)
    tiny.moveEnd(to: 0.01)
    check("a recording shorter than a word stays as it is", tiny.start == 0 && tiny.end == 0.1)

    section("One Word — when Wordy cannot")

    for failure in AIFailure.examples {
        let broken = FakeAIEngine()
        broken.scripts = [FakeScript(chunks: [], failure: failure)]
        var called = false
        let failed = await fill(broken, draft("Haus", meaning: "house")) { _ in called = true }
        check("\(failure): said in its words, nothing filled",
              failed.lastFailure == failure
                && failed.refusal(for: "Haus") == AIText.sentenceProblem(failure, word: "Haus")
                && !called)
    }

    let nonsense = FakeAIEngine()
    nonsense.scripts = [FakeScript(chunks: ["Sure thing."])]
    var nonsenseCalled = false
    let refused = await fill(nonsense, draft("Haus", meaning: "house")) { _ in nonsenseCalled = true }
    check("an answer with nothing in it is a refusal, not a failure of the engine",
          refused.lastFailure == nil && refused.refusal(for: "Haus")?.hasPrefix("What came back") == true
            && !nonsenseCalled)

    let missing = FakeAIEngine()
    missing.readiness = .notInstalled("Gemma 3 4B")
    let blocked = await fill(missing, draft("Haus", meaning: "house"))
    check("an engine that is not ready is not asked",
          blocked.lastRefusal == AIText.problem(.notInstalled("Gemma 3 4B")) && missing.sessions.isEmpty)

    // The word typed over while Wordy is writing: the view lets go of the
    // request, and what comes back afterwards reaches nothing.
    let slow = FakeAIEngine()
    let letGo = SentenceWriter()
    var late = false
    slow.scripts = [FakeScript(chunks: [tidy], beforeChunk: { _ in letGo.cancel() })]
    letGo.fill("Haus", word: "Haus", meaning: "house", wanted: all, for: german, engine: slow) { _ in late = true }
    await waitUntil { !slow.sessions.isEmpty && slow.sessions[0].sent > 0 }
    for _ in 0 ..< 200 { await Task.yield() }
    check("a request let go of fills nothing", !late && letGo.state == .idle)
}
