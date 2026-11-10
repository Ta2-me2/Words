import Foundation

/// The AI layer: which engine the learner chose, what is said when one cannot
/// answer, and everything that sits on top of an engine — checked against a
/// fake one that answers from a script.

func checkAIChoiceAndTexts() {
    section("The choice is kept as the string it always was")

    check("\"apple\" is Apple Intelligence", AIEngineChoice(stored: "apple") == .apple)
    check("anything else is a model's id", AIEngineChoice(stored: "gemma-3-4b") == .local("gemma-3-4b"))
    check("and both come back as they were stored",
          AIEngineChoice.apple.stored == "apple" && AIEngineChoice.local("gemma-3-4b").stored == "gemma-3-4b")

    section("What is said when an engine cannot answer")

    check("an engine that is ready has nothing to say", AIText.problem(.ready) == nil)
    check("Apple Intelligence turned off",
          AIText.problem(.turnedOff) == "Apple Intelligence is turned off. Turn it on in System Settings, or install a companion in Settings.")
    check("Apple Intelligence still preparing",
          AIText.problem(.preparing) == "Apple Intelligence is still getting ready on this Mac. Try again in a few minutes.")
    check("a Mac that cannot run it", AIText.problem(.unsupported) == "This Mac can’t run the companion.")
    check("a model that is not on disk",
          AIText.problem(.notInstalled("Gemma 3 4B")) == "Gemma 3 4B isn’t installed. Install it in Settings, or choose Apple Intelligence there.")

    section("Every kind of failure has its words")

    for failure in AIFailure.examples {
        check("\(failure): something to say in the chat and beside a field",
              !AIText.chatProblem(failure, engineName: "Fake", learning: "German").isEmpty
              && !AIText.sentenceProblem(failure, word: "Haus").isEmpty)
    }
    check("an unknown failure is said as the system said it",
          AIText.chatProblem(.other("Something broke."), engineName: "Fake", learning: "German") == "Something broke."
          && AIText.sentenceProblem(.other("Something broke."), word: "Haus") == "Something broke.")
    check("the old words are the old words",
          AIText.chatProblem(.rateLimited, engineName: "Fake", learning: "German") == "Too many questions at once. Wait a moment and ask again."
          && AIText.sentenceProblem(.refused, word: "Haus").contains("“Haus”"))
    check("a missing model is named in both",
          AIText.chatProblem(.modelMissing("Gemma 3 4B"), engineName: "Fake", learning: "German").contains("Gemma 3 4B")
          && AIText.sentenceProblem(.modelMissing("Gemma 3 4B"), word: "Haus").contains("Gemma 3 4B"))

    section("Network errors are told apart")

    check("offline", AIFailure(urlError: URLError(.notConnectedToInternet)) == .noNetwork)
    check("a time-out", AIFailure(urlError: URLError(.timedOut)) == .timeout)
    check("a refused key", AIFailure(urlError: URLError(.userAuthenticationRequired)) == .badKey)
    if case .other = AIFailure(urlError: URLError(.badURL)) {
        check("anything else is described", true)
    } else {
        check("anything else is described", false)
    }
}

func checkAIStream() async {
    let options = AIOptions(temperature: 0.3, maximumTokens: 100)

    section("An answer arrives in pieces")

    let pieces = ["Das", "Das Haus", "Das Haus ist groß."]
    let engine = FakeAIEngine()
    engine.scripts = [FakeScript(chunks: pieces)]
    var seen: [String] = []
    do {
        for try await text in engine.makeSession(instructions: "", tools: []).stream(AIPrompt(text: "?"), options: options) {
            seen.append(text)
        }
    } catch {}
    check("each piece is the whole answer so far", seen == pieces)

    engine.scripts = [FakeScript(chunks: pieces)]
    let whole = try? await engine.makeSession(instructions: "", tools: []).respond(AIPrompt(text: "?"), options: options)
    check("respond gives the last one", whole == "Das Haus ist groß.")

    section("A failure arrives as its kind")

    for failure in AIFailure.examples {
        let broken = FakeAIEngine()
        broken.scripts = [FakeScript(chunks: ["Das"], failure: failure)]
        var got: AIFailure?
        do {
            _ = try await broken.makeSession(instructions: "", tools: []).respond(AIPrompt(text: "?"), options: options)
        } catch let error as AIFailure {
            got = error
        } catch {}
        check("\(failure) reaches the caller as itself", got == failure)
    }

    section("Stopping reaches the engine")

    let slow = FakeAIEngine()
    slow.scripts = [FakeScript(chunks: ["Das"], hangsAfterChunks: true)]
    let session = slow.makeSession(instructions: "", tools: []) as! FakeAISession
    let reading = Task { @MainActor in
        do {
            for try await _ in session.stream(AIPrompt(text: "?"), options: options) {}
        } catch {}
    }
    await waitUntil { session.sent == 1 }
    reading.cancel()
    await waitUntil { session.wasCancelled }
    check("cancelling the reader cancels the engine's work", session.wasCancelled)
}

func checkAIHub() async {
    section("Nothing moves to another engine on its own")

    let a = FakeAIEngine("a", name: "A")
    let b = FakeAIEngine("b", name: "B")
    a.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    var remembered: [AIEngineChoice] = []
    let hub = AIHub(
        choice: .local("a"),
        make: { $0 == .local("a") ? a : b },
        remember: { remembered.append($0) }
    )
    check("the chosen engine answers", hub.engine === a)

    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")

    let writer = SentenceWriter()
    var filled = 0
    writer.write("Haus", word: "Haus", meaning: "house", for: profile, engine: hub.engine) { _, _ in filled += 1 }
    await waitUntil { !writer.isWriting }
    check("an example fails with the engine's own kind", writer.lastFailure == .noNetwork && filled == 0)
    check("and the choice stays", hub.choice == .local("a") && hub.engine === a && b.sessions.isEmpty)

    let maker = SentenceMaker()
    maker.prepare((0..<6).map { Entry(profileID: profile.id, term: "w\($0)", meaning: "m") })
    maker.start(for: profile, engine: hub.engine)
    await waitUntil { !maker.isRunning }
    check("a run gives up after four, still on the same engine",
          maker.failure != nil && b.sessions.isEmpty && hub.choice == .local("a"))

    section("Choosing another lets go of the first")

    hub.select(.local("b"))
    check("the new engine is the one asked", hub.engine === b && hub.choice == .local("b"))
    check("the choice is kept", remembered == [.local("b")])
    await waitUntil { a.unloads == 1 }
    check("the first lets go of its memory", a.unloads == 1)
    hub.select(.local("b"))
    check("choosing the same again changes nothing", remembered.count == 1 && a.unloads == 1 && b.unloads == 0)
}

func checkSentencesOnEngine() async {
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")

    func write(_ engine: FakeAIEngine, filled: @escaping (String, String) -> Void = { _, _ in }) async -> SentenceWriter {
        let writer = SentenceWriter()
        writer.write("Haus", word: "Haus", meaning: "дом", for: profile, engine: engine, filled: filled)
        await waitUntil { !writer.isWriting }
        return writer
    }

    section("An example from an engine")

    let engine = FakeAIEngine()
    engine.scripts = [FakeScript(chunks: ["Das Haus ist groß.\nДом большой."])]
    var got: (String, String)?
    let writer = await write(engine) { got = ($0, $1) }
    check("both halves are filled in", got?.0 == "Das Haus ist groß." && got?.1 == "Дом большой.")
    check("and the writer is idle", writer.state == .idle && writer.lastFailure == nil)
    let session = engine.sessions.first
    check("told how to write for this pair", session?.instructions == SentencePrompt.instructions(for: profile))
    check("asked about the word, without a picture",
          session?.prompts.first?.text == SentencePrompt.ask(word: "Haus", meaning: "дом") && session?.prompts.first?.image == nil)
    check("with a low temperature and a short answer",
          session?.options.first == AIOptions(temperature: 0.3, maximumTokens: 200))

    section("Every failure beside the field, by kind")

    for failure in AIFailure.examples {
        let broken = FakeAIEngine()
        broken.scripts = [FakeScript(chunks: [], failure: failure)]
        var called = false
        let failed = await write(broken) { _, _ in called = true }
        check("\(failure): kept and said in its words",
              failed.lastFailure == failure
              && failed.refusal(for: "Haus") == AIText.sentenceProblem(failure, word: "Haus")
              && failed.lastRefusal == AIText.sentenceProblem(failure, word: "Haus")
              && !called)
    }

    section("An answer that is no sentence")

    let nonsense = FakeAIEngine()
    nonsense.scripts = [FakeScript(chunks: ["Sure thing."])]
    let refused = await write(nonsense)
    check("is a refusal without a failure of the engine",
          refused.lastFailure == nil && refused.lastRefusal?.hasPrefix("What came back wasn’t a sentence") == true)

    section("An engine that cannot answer is not asked")

    let missing = FakeAIEngine()
    missing.readiness = .notInstalled("Gemma 3 4B")
    let blocked = await write(missing)
    check("the reason is said at once", blocked.lastRefusal == AIText.problem(.notInstalled("Gemma 3 4B")))
    check("and no session is made", missing.sessions.isEmpty)

    let maker = SentenceMaker()
    maker.prepare([Entry(profileID: profile.id, term: "Haus", meaning: "дом")])
    maker.start(for: profile, engine: missing)
    check("a run says the same and makes none",
          maker.failure == AIText.problem(.notInstalled("Gemma 3 4B")) && missing.sessions.isEmpty && !maker.isRunning)

    section("Letting go of a request")

    let hanging = FakeAIEngine()
    hanging.scripts = [FakeScript(chunks: [], hangsAfterChunks: true)]
    let waiting = SentenceWriter()
    var late = false
    waiting.write("Haus", word: "Haus", meaning: "дом", for: profile, engine: hanging) { _, _ in late = true }
    await waitUntil { hanging.sessions.count == 1 }
    waiting.cancel()
    await waitUntil { hanging.sessions.first?.wasCancelled == true }
    check("the engine is told", hanging.sessions.first?.wasCancelled == true)
    check("the writer is idle and nothing reaches the field", waiting.state == .idle && !late)
}

func checkCardAssistantOnEngine() async {
    let learner = LearnerBrief(learning: "German", meanings: "English", words: 2, knownWell: 0, streakDays: 1, isPractice: false)
    let card = CardBrief(
        word: "das Haus", gender: nil, meaning: "house", example: "", exampleTranslation: "", note: "",
        deck: nil, stage: .review, lapses: 0, isStruggling: false, shows: .word, isRevealed: false, hasPicture: true
    )
    let library = [
        WordFact(term: "Wasser", word: "das Wasser", meaning: "water", stage: .review, intervalDays: 10),
        WordFact(term: "Haus", word: "das Haus", meaning: "house", stage: .review, intervalDays: 3),
    ]
    let picture = Data([1, 2, 3])

    func assistant(on engine: any AIEngine) -> CardAssistant {
        CardAssistant(entryID: UUID(), learner: learner, card: card, picture: picture, library: library, engine: engine)
    }
    func ask(_ assistant: CardAssistant, _ question: String = "What does it mean?") async {
        assistant.ask(question)
        await waitUntil { !assistant.isResponding }
    }

    section("The card assistant on an engine: pieces")

    let pieces = ["Das", "Das Haus", "Das Haus ist groß."]
    let streaming = FakeAIEngine()
    var seen: [String] = []
    var current: CardAssistant?
    streaming.scripts = [FakeScript(chunks: pieces, beforeChunk: { index in
        guard index > 0 else { return }
        await waitUntil { current?.messages.last?.text == pieces[index - 1] }
        seen.append(current?.messages.last?.text ?? "")
    })]
    let talker = assistant(on: streaming)
    current = talker
    await ask(talker)
    check("the answer is on screen between the pieces", seen == ["Das", "Das Haus"])
    check("and ends whole, without a problem",
          talker.messages.last?.text == "Das Haus ist groß." && talker.messages.last?.isProblem == false && talker.failure == nil)

    section("Stopping")

    let hanging = FakeAIEngine()
    hanging.scripts = [FakeScript(chunks: ["Das"], hangsAfterChunks: true)]
    let stopped = assistant(on: hanging)
    stopped.ask("What does it mean?")
    await waitUntil { stopped.messages.last?.text == "Das" }
    stopped.stop()
    await waitUntil { !stopped.isResponding && hanging.sessions.first?.wasCancelled == true }
    check("the engine is told", hanging.sessions.first?.wasCancelled == true)
    check("what had arrived stays, and it is not a failure",
          stopped.messages.last?.text == "Das" && stopped.failure == nil)

    section("An engine that cannot see")

    let blind = FakeAIEngine(capabilities: [])
    await ask(assistant(on: blind))
    check("gets no picture", blind.prompts.first?.image == nil)
    check("and is not told there is one", blind.prompts.first?.text.contains("picture") == false)

    section("An engine that can")

    let seeing = FakeAIEngine(capabilities: [.seesPictures])
    let looker = assistant(on: seeing)
    await ask(looker)
    await ask(looker, "And in a sentence?")
    check("gets the picture with the first question, and says it is attached",
          seeing.prompts.first?.image == picture && seeing.prompts.first?.text.contains("The card has a picture, attached.") == true)
    check("but not again, nor the card",
          seeing.prompts.count == 2 && seeing.prompts[1].image == nil && seeing.prompts[1].text.contains("The card on screen:") == false)

    section("Every failure, by kind")

    for failure in AIFailure.examples where failure != .contextFull {
        let broken = FakeAIEngine(name: "Fake")
        broken.scripts = [FakeScript(chunks: [], failure: failure)]
        let victim = assistant(on: broken)
        await ask(victim)
        check("\(failure): kept as its kind and said in its words",
              victim.failure == failure
              && victim.messages.last?.isProblem == true
              && victim.messages.last?.text == AIText.chatProblem(failure, engineName: "Fake", learning: "German"))
    }

    let bitten = FakeAIEngine()
    bitten.scripts = [FakeScript(chunks: [], failure: .timeout)]
    let recovering = assistant(on: bitten)
    await ask(recovering)
    recovering.startOver()
    check("Start Over forgets the failure", recovering.failure == nil && recovering.messages.isEmpty)

    section("A conversation that outgrew the model")

    let full = FakeAIEngine()
    full.scripts = [FakeScript(chunks: [], failure: .contextFull), FakeScript(chunks: ["Kurz."])]
    let overflowing = assistant(on: full)
    await ask(overflowing)
    check("is begun again once, with the card told afresh",
          full.sessions.count == 2 && overflowing.messages.last?.text == "Kurz." && overflowing.failure == nil
          && full.sessions[1].prompts.first?.text.contains("The card on screen:") == true)

    let hopeless = FakeAIEngine()
    hopeless.scripts = [FakeScript(chunks: [], failure: .contextFull)]
    let giveUp = assistant(on: hopeless)
    await ask(giveUp)
    check("but only once", hopeless.sessions.count == 2 && giveUp.failure == .contextFull && giveUp.messages.last?.isProblem == true)

    section("No other engine takes over")

    let down = FakeAIEngine("a", name: "A")
    down.scripts = [FakeScript(chunks: [], failure: .noNetwork)]
    let spare = FakeAIEngine("b", name: "B")
    let hub = AIHub(choice: .local("a"), make: { $0 == .local("a") ? down : spare }, remember: { _ in })
    let stuck = assistant(on: hub.engine)
    await ask(stuck)
    await ask(stuck, "Once more?")
    check("a failed answer stays a failure", stuck.failure == .noNetwork && spare.sessions.isEmpty)
    check("and the next question goes to the same engine", down.prompts.count == 2 && hub.choice == .local("a"))

    section("The library search")

    let cloud = FakeAIEngine(capabilities: [.toolCalling])
    cloud.isCloud = true
    let searching = assistant(on: cloud)
    searching.prewarm()
    let session = cloud.sessions.first
    check("only an engine in the cloud with tools is given it", session?.tools.count == 1 && session?.tools.first?.name == AssistantText.searchToolName)
    check("and told so", session?.instructions.contains(AssistantText.searchToolName) == true)
    let found = try? await session?.tools.first?.call(["keyword": "Wasser"])
    check("the tool finds the learner's word", found?.contains("das Wasser") == true)
    let empty = try? await session?.tools.first?.call(["keyword": ""])
    check("and asks for a keyword when given none", empty == "Give a word or a meaning to look for.")

    let local = FakeAIEngine(capabilities: [.toolCalling])
    let plain = assistant(on: local)
    plain.prewarm()
    check("a model on the Mac is given none", local.sessions.first?.tools.isEmpty == true)

    section("Warming up")

    let absent = FakeAIEngine()
    absent.readiness = .notInstalled("Gemma 3 4B")
    let cold = assistant(on: absent)
    cold.prewarm()
    check("an engine that cannot answer is not warmed", absent.sessions.isEmpty)
    let ready = FakeAIEngine()
    let warm = assistant(on: ready)
    warm.prewarm()
    check("one that can is, once", ready.sessions.count == 1 && ready.sessions.first?.prewarmed == true)
}
