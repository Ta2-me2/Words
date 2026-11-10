import Foundation

/// Asking the companion for an example sentence: what it is told, and what is
/// made of what it says back.
///
/// The reading half is where the checks are, because it is the half that has
/// to survive a model going wrong — and because a wrong example sentence is
/// taught to somebody who cannot yet tell it is wrong.
func checkSentencePrompt() {
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")

    section("What the companion is told")

    let told = SentencePrompt.instructions(for: german)
    check("both languages are named", told.contains("German") && told.contains("Russian"))
    check("so is how long a sentence may be", told.contains("3") && told.contains("16"))
    check("and that nothing may come with it", told.lowercased().contains("nothing else at all"))

    check("the word is asked for with its meaning",
          SentencePrompt.ask(word: "Haus", meaning: "дом") == "Word: Haus (дом)")
    check("and on its own when there is none",
          SentencePrompt.ask(word: "Haus", meaning: "  ") == "Word: Haus")

    section("Reading an answer")

    check("two tidy lines are read as they are",
          SentencePrompt.read("Das Haus ist sehr groß.\nДом очень большой.", word: "Haus")
          .map { $0 == ("Das Haus ist sehr groß.", "Дом очень большой.") } == true)

    check("a greeting in front of it is stepped over",
          SentencePrompt.read("Sure! Here you go:\nDas Haus ist sehr groß.\nДом очень большой.", word: "Haus")?
            .sentence == "Das Haus ist sehr groß.")

    check("labels come off",
          SentencePrompt.read("Sentence: Das Haus ist groß.\nTranslation: Дом большой.", word: "Haus")
          .map { $0 == ("Das Haus ist groß.", "Дом большой.") } == true)

    check("so do bullets, stars and quotation marks",
          SentencePrompt.read("- **“Das Haus ist groß.”**\n* „Дом большой.“", word: "Haus")?
            .sentence == "Das Haus ist groß.")

    check("an inflected word still counts as the word",
          SentencePrompt.read("Ich gehe jeden Tag nach Hause.\nЯ каждый день иду домой.", word: "gehen")?
            .sentence == "Ich gehe jeden Tag nach Hause.")

    check("both halves on one line are told apart",
          SentencePrompt.read("Das Haus ist groß. — Дом большой.", word: "Haus")
          .map { $0 == ("Das Haus ist groß.", "Дом большой.") } == true)

    check("a slash between them does as well",
          SentencePrompt.read("Das Haus ist groß. / Дом большой.", word: "Haus")?
            .translation == "Дом большой.")

    check("a hyphen inside a word is not a separator",
          SentencePrompt.read("Das ist ein gut-bekanntes Haus.\nЭто известный дом.", word: "Haus")?
            .sentence == "Das ist ein gut-bekanntes Haus.")

    section("Refusing an answer")

    check("a sentence without the word is no answer",
          SentencePrompt.read("Der Hund schläft im Garten.\nСобака спит в саду.", word: "Haus") == nil)
    check("nor is one word",
          SentencePrompt.read("Haus.\nДом.", word: "Haus") == nil)
    check("nor a paragraph",
          SentencePrompt.read(
            "Das Haus ist sehr groß und es steht am Ende der Straße neben dem Park wo die Kinder immer spielen.",
            word: "Haus"
          ) == nil)
    check("nor nothing at all", SentencePrompt.read("", word: "Haus") == nil)
    check("nor an apology", SentencePrompt.read("I’m sorry, I can’t help with that.", word: "Haus") == nil)

    check("a sentence buried in an explanation is still found",
          SentencePrompt.read(
            "Here is an example for the word Haus, which means house:\nDas Haus ist groß.\nДом большой.\nI used the simple present.",
            word: "Haus"
          ).map { $0 == ("Das Haus ist groß.", "Дом большой.") } == true)

    section("The translation on its own")

    check("the sentence repeated is not a translation",
          SentencePrompt.read("Das Haus ist groß.\nDas Haus ist groß.", word: "Haus")?
            .translation == "")
    check("an essay is not a translation either",
          SentencePrompt.read(
            "Das Haus ist groß.\nThis sentence uses the nominative case because the noun is the subject of the verb sein, and the adjective after it takes no ending at all.",
            word: "Haus"
          )?.translation == "")
    check("but the sentence is kept when its translation is not",
          SentencePrompt.read("Das Haus ist groß.", word: "Haus")
          .map { $0 == ("Das Haus ist groß.", "") } == true)

    section("Whether the word was used")

    check("the word itself", SentencePrompt.uses("Haus", in: "Das Haus ist groß."))
    check("whatever the case", SentencePrompt.uses("haus", in: "Das Haus ist groß."))
    check("a form of it", SentencePrompt.uses("gehen", in: "Ich gehe nach Hause."))
    check("a plural of it", SentencePrompt.uses("Haus", in: "Die Häuser sind alt.") == false)
    check("a short word has to be itself", SentencePrompt.uses("ich", in: "Ich bin hier."))
    check("and is not found inside another",
          SentencePrompt.uses("der", in: "Die Kinder spielen.") == false)
    check("a word that is not there is not there",
          SentencePrompt.uses("Haus", in: "Der Hund schläft.") == false)
}

/// Sentences in languages written without spaces between words.
func checkUnspacedSentences() {
    section("Sentences in languages with no spaces")

    let japanese = SentencePrompt.read("私は学校に行きます。\nI go to school.", word: "学校")
    check("a Japanese sentence is accepted", japanese?.sentence == "私は学校に行きます。")
    check("with its translation", japanese?.translation == "I go to school.")

    let chinese = SentencePrompt.read("我每天早上去学校上课。\nI go to school every morning.", word: "学校")
    check("a Chinese sentence is accepted", chinese?.sentence == "我每天早上去学校上课。")

    let thai = SentencePrompt.read("ฉันไปโรงเรียนทุกวัน\nI go to school every day.", word: "โรงเรียน")
    check("a Thai sentence is accepted", thai?.sentence == "ฉันไปโรงเรียนทุกวัน")

    check("a Japanese sentence that does not use the word is still refused",
          SentencePrompt.read("私は毎日駅に行きます。\nI go to the station.", word: "学校") == nil)
    check("one that is only the word is too short",
          SentencePrompt.read("学校。\nSchool.", word: "学校") == nil)
    check("and one that runs on for a paragraph is too long",
          SentencePrompt.read(String(repeating: "私は学校に行きます", count: 6) + "。\nI go.", word: "学校") == nil)

    check("length is counted in characters there",
          SentencePrompt.length(of: "私は学校に行きます。") > 3 && SentencePrompt.length(of: "私は学校に行きます。") < 16)
    check("and in words everywhere else", SentencePrompt.length(of: "Das Haus ist sehr groß.") == 5)

    let japaneseProfile = LanguageProfile(name: "Japanese", learningCode: "ja", nativeCode: "en")
    let told = SentencePrompt.instructions(for: japaneseProfile)
    check("the companion is told a length it can count in", told.contains("6") && told.contains("32") && told.contains("characters"))
}

/// The rules of a run over many words: when it gives up, what stopping leaves
/// behind, and whether it outlives the window that started it (A-056, A-057).
@MainActor
func checkSentenceRun() async {
    struct Refused: Error {}

    func words(_ count: Int) -> [Entry] {
        let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
        return (0..<count).map { Entry(profileID: profile.id, term: "w\($0)", meaning: "m") }
    }
    let reason: SentenceMaker.Reason = { _, word in "no sentence for \(word)" }

    func settle(_ maker: SentenceMaker) async {
        var turns = 0
        while maker.isRunning, turns < 10_000 { await Task.yield(); turns += 1 }
    }

    func refusals(_ maker: SentenceMaker) -> Int {
        maker.lines.count { if case .refused = $0.state { true } else { false } }
    }

    section("A run gives up on a model that stopped, not on a bad word")

    // Four bad answers in twenty, with good ones between them.
    let scattered = SentenceMaker()
    scattered.prepare(words(20))
    let badScattered: Set<String> = ["w2", "w6", "w11", "w17"]
    scattered.run(
        writer: { word, _ in
            if badScattered.contains(word) { throw Refused() }
            return ("Satz \(word).", "sentence")
        },
        reason: reason
    )
    await settle(scattered)
    check("four refusals with good answers between them do not stop the run",
          scattered.failure == nil && scattered.finished == 16 && refusals(scattered) == 4)
    check("no word is left waiting", !scattered.lines.contains { $0.state == .waiting })
    check("the run is over", !scattered.isRunning && !scattered.canContinue)

    // Four in a row, then a model that is back.
    let streak = SentenceMaker()
    streak.prepare(words(10))
    final class Flag: @unchecked Sendable { var isOn = false }
    let modelIsBack = Flag()
    var asked = 0
    let askStreak: SentenceMaker.Writer = { word, _ in
        asked += 1
        if !modelIsBack.isOn && ["w1", "w2", "w3", "w4"].contains(word) { throw Refused() }
        return ("Satz \(word).", "sentence")
    }
    streak.run(writer: askStreak, reason: reason)
    await settle(streak)
    check("four refusals in a row stop the run", streak.failure != nil && asked == 5)
    check("the words after it stay waiting", streak.lines.count { $0.state == .waiting } == 5)
    check("and it can be continued", streak.canContinue)

    modelIsBack.isOn = true
    streak.run(writer: askStreak, reason: reason)
    await settle(streak)
    check("Continue takes the rest and forgets the failure", streak.failure == nil && streak.finished == 6)
    check("the refused words stay refused for their own Try Again", refusals(streak) == 4)
    check("nothing is left waiting", !streak.lines.contains { $0.state == .waiting } && !streak.canContinue)

    // The count of a streak does not carry over a good answer or a new run.
    let almost = SentenceMaker()
    almost.prepare(words(8))
    almost.run(
        writer: { word, _ in
            if ["w0", "w1", "w2", "w4", "w5", "w6"].contains(word) { throw Refused() }
            return ("Satz.", "s")
        },
        reason: reason
    )
    await settle(almost)
    check("three, a good one, three more: the model was there all along", almost.failure == nil && refusals(almost) == 6)

    section("Closing the window ends the run")

    let stopped = SentenceMaker()
    stopped.prepare(words(30))
    var calls = 0
    var held: [CheckedContinuation<Void, Never>] = []
    stopped.run(
        writer: { word, _ in
            calls += 1
            await withCheckedContinuation { held.append($0) }
            return ("Satz.", "s")
        },
        reason: reason
    )
    while held.isEmpty { await Task.yield() }
    check("one word is being written", stopped.lines.filter { $0.state == .writing }.count == 1 && calls == 1)

    stopped.stop()
    check("stopping ends the run", !stopped.isRunning)
    check("the word in the air goes back to waiting", stopped.lines.filter { $0.state == .writing }.isEmpty
          && stopped.lines.filter { $0.state == .waiting }.count == 30)

    // The model answers after the window is gone: nobody wants it.
    held.forEach { $0.resume() }
    for _ in 0..<200 { await Task.yield() }
    check("a late answer is thrown away", stopped.finished == 0 && calls == 1)

    // A run started after a stop is not undone by the one before it.
    var fresh: [CheckedContinuation<Void, Never>] = []
    stopped.run(
        writer: { _, _ in
            await withCheckedContinuation { fresh.append($0) }
            return ("Satz.", "s")
        },
        reason: reason
    )
    while fresh.isEmpty { await Task.yield() }
    check("the new run is writing", stopped.isRunning && stopped.lines.filter { $0.state == .writing }.count == 1)
    stopped.stop()
    fresh.forEach { $0.resume() }

    // The maker itself going away ends the loop: the task does not keep it.
    var survivors = 0
    var gate: [CheckedContinuation<Void, Never>] = []
    weak var gone: SentenceMaker?
    do {
        let temporary = SentenceMaker()
        gone = temporary
        temporary.prepare(words(30))
        temporary.run(
            writer: { _, _ in
                survivors += 1
                await withCheckedContinuation { gate.append($0) }
                return ("Satz.", "s")
            },
            reason: reason
        )
        while gate.isEmpty { await Task.yield() }
    }
    check("a maker nobody holds is let go while its run is waiting on the model", gone == nil)
    gate.forEach { $0.resume() }
    for _ in 0..<200 { await Task.yield() }
    check("and its run writes no further word", survivors == 1)

    section("Trying one word again")

    let single = SentenceMaker()
    single.prepare(words(3))
    single.run(writer: { _, _ in throw Refused() }, reason: reason)
    await settle(single)
    check("a model that refuses everything stops the run at the fourth, or the end", refusals(single) == 3)
    single.retry(single.lines[1].id, writer: { _, _ in ("Satz.", "s") }, reason: reason)
    await settle(single)
    check("a retry fixes only its own word", single.lines[1].state == .done && refusals(single) == 2)
}
