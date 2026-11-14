import Foundation

/// A folder of its own, for the checks that write.
@MainActor
private func shelfFolder() -> URL {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-shelf-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

/// What the Games shelf says on each cover, and that the deck chosen there is
/// the deck the game is played with.
func checkGameShelf() async {
    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    library.upsert(german)
    let travel = Deck(profileID: german.id, name: "Travel", dailyNewLimit: nil)
    let tiny = Deck(profileID: german.id, name: "Tiny", dailyNewLimit: nil)
    library.upsert(travel)
    library.upsert(tiny)

    @discardableResult
    func add(_ written: String, _ meaning: String, to deck: Deck? = nil) -> Entry {
        let (bare, gender) = LanguageGenders.split(term: written, language: german.learningCode)
        let entry = Entry(profileID: german.id, deckID: deck?.id, term: bare, meaning: meaning, gender: gender)
        library.upsert(entry)
        return entry
    }

    let travelWords = [
        add("das Fenster", "окно", to: travel),
        add("der Zug", "поезд", to: travel),
        add("das Hotel", "отель", to: travel),
        add("die Reise", "путешествие", to: travel),
    ]
    add("gehen", "идти", to: tiny)
    add("sehen", "видеть", to: tiny)
    add("gut", "хороший")

    section("Games shelf: WordFall")

    let empty = GameShelf.wordFallFigures(points: 0, levelsCleared: 0, answers: 0, correctRate: 0)
    check("before the first answer, three dashes", empty.map(\.value) == ["—", "—", "—"])
    check("under their own names", empty.map(\.label) == ["Points", "Levels Cleared", "Accurate"])

    let played = GameShelf.wordFallFigures(points: 1240, levelsCleared: 12, answers: 50, correctRate: 0.856)
    check("after play, the points, the levels and the share right", played.map(\.value) == ["1240", "12", "86%"])

    let travelID = travel.id.uuidString
    check("the deck chosen on the shelf is the one the game opens on",
          GameShelf.wordFallDeck(remembered: travelID, available: ["all", travelID]) == travelID)
    check("one that has gone falls back to the first offered",
          GameShelf.wordFallDeck(remembered: "gone", available: ["all", travelID]) == "all")
    check("nothing offered, nothing to open on", GameShelf.wordFallDeck(remembered: "all", available: []) == nil)
    check("nothing remembered opens on the first", GameShelf.wordFallDeck(remembered: nil, available: ["all"]) == "all")

    let offered = GameVocabulary.collections(for: german, in: library).map(\.id)
    check("a real deck is opened on", GameShelf.wordFallDeck(remembered: travelID, available: offered) == travelID)
    check("a deck too small to be offered is not",
          GameShelf.wordFallDeck(remembered: tiny.id.uuidString, available: offered) == GameVocabulary.allWordsID)

    section("Games shelf: Dictation")

    let fresh = DictationProgress()
    let now = moment(2026, 3, 2, 9)
    let start = GameShelf.dictationFigures(profile: german, library: library, progress: fresh, now: now)
    let items = DictationMaterial.items(for: german, in: library, settings: fresh.settings, sentences: fresh.sentences)
    let queue = DictationQueue(items: items, records: [:],
                               allowance: DictationMaterial.allowance(fresh.settings, done: fresh.day(on: now)), now: now)
    check("what is left today is what the game's own queue holds", start[0].value == "\(queue.total)" && queue.total > 0)
    check("nothing done and no streak: dashes", start[1].value == "—" && start[2].value == "—")
    check("under their own names", start.map(\.label) == ["Left Today", "Done Today", "Day Streak"])
    check("a progress that could not be read says nothing", GameShelf.dictationUnknown().map(\.value) == ["—", "—", "—"])

    let fileManager = FileManager.default
    let root = shelfFolder()
    defer { try? fileManager.removeItem(at: root) }

    let store = DictationStore(root: root)
    await store.load(for: german.id)
    store.update { $0.deckID = travel.id }
    _ = await store.flush()

    let again = DictationStore(root: root)
    await again.load(for: german.id)
    check("the deck chosen on the shelf is kept in the game's own file", again.progress.settings.deckID == travel.id)

    let chosen = DictationMaterial.items(for: german, in: library, settings: again.progress.settings,
                                         sentences: again.progress.sentences)
    check("and the game plays that deck's words, and no others",
          Set(chosen.compactMap(\.entryID)) == Set(travelWords.map(\.id)))

    let narrowed = GameShelf.dictationFigures(profile: german, library: library, progress: again.progress, now: now)
    check("the cover counts what the game would play", narrowed[0].value == "4")

    let item = chosen[0]
    again.record(item, result: DictationCheck.mark(item.text, against: item.text), grade: .good,
                 seconds: 5, countsTowardsTheDay: true, retention: 0.9, at: now)
    let after = GameShelf.dictationFigures(profile: german, library: library, progress: again.progress, now: now)
    check("an answer is done today and starts a streak", after[1].value == "1" && after[2].value == "1")
    check("and leaves one fewer to go", after[0].value == "3")

    check("percent rounds", GameShelf.percent(0.5) == "50%" && GameShelf.percent(0.004) == "0%")
}
