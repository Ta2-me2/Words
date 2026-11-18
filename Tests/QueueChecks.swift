import Foundation

/// What a sitting is made of: what is asked first, how many new words a day may
/// start, and what happens when there is nothing left.
func checkQueue() {
    let scheduler = FSRSScheduler()
    let today = moment(2026, 3, 2, 9)

    func library(newWords: Int, limit: Int = 20) -> (Library, LanguageProfile) {
        var library = Library()
        let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: limit)
        library.upsert(profile)
        for index in 0..<newWords {
            library.upsert(
                Entry(
                    profileID: profile.id,
                    term: "Wort \(index)",
                    meaning: "word \(index)",
                    createdAt: today.addingTimeInterval(Double(index))
                )
            )
        }
        return (library, profile)
    }

    section("The day's allowance")

    var (small, profile) = library(newWords: 5, limit: 2)
    check("only as many new words as the day allows",
          small.queue(for: profile.id, asOf: today).count == 2)
    check("and the count agrees with the queue",
          small.counts(for: profile.id, asOf: today).new == 2)
    check("every word is still in the vocabulary",
          small.counts(for: profile.id, asOf: today).words == 5)

    let first = small.queue(for: profile.id, asOf: today)[0]
    small.recordReview(entryID: first.entryID, cardID: first.cardID, grade: .good, at: today, using: scheduler)
    check("starting one spends one of the day's allowance",
          small.counts(for: profile.id, asOf: today).new == 1)
    check("a word part-way through learning is still the day's work",
          small.counts(for: profile.id, asOf: today.addingTimeInterval(60)).due == 1)
    check("and is still there when its step comes round",
          small.counts(for: profile.id, asOf: today.addingTimeInterval(700)).due == 1)
    check("but it is not counted again the day after",
          small.counts(for: profile.id, asOf: today.addingTimeInterval(86_400)).due == 1)
    check("tomorrow the allowance is full again",
          small.counts(for: profile.id, asOf: today.addingTimeInterval(86_400)).new == 2)

    var (none, silent) = library(newWords: 3, limit: 0)
    check("a language that starts nothing new offers nothing new",
          none.counts(for: silent.id, asOf: today).new == 0)
    check("and its queue is empty", none.queue(for: silent.id, asOf: today).isEmpty)
    none.upsert(Entry(profileID: silent.id, term: "x", meaning: "y"))
    check("adding words does not change that",
          none.queue(for: silent.id, asOf: today).isEmpty)

    section("The order things are asked in")

    var mixed = Library()
    let learner = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    mixed.upsert(learner)

    func word(_ term: String, stage: LearningStage, due: Date?, interval: Double = 0) -> Entry {
        var state = SchedulingState()
        state.stage = stage
        state.dueDate = due
        state.intervalDays = interval
        state.firstReviewedAt = due.map { $0.addingTimeInterval(-86_400) }
        return Entry(
            profileID: learner.id,
            term: term,
            meaning: term,
            cards: [Card(scheduling: state)]
        )
    }

    mixed.upsert(word("new", stage: .new, due: nil))
    mixed.upsert(word("review-later", stage: .review, due: today.addingTimeInterval(-60), interval: 10))
    mixed.upsert(word("review-earlier", stage: .review, due: today.addingTimeInterval(-3600), interval: 10))
    mixed.upsert(word("learning", stage: .learning, due: today.addingTimeInterval(-30)))
    mixed.upsert(word("not-yet", stage: .review, due: today.addingTimeInterval(86_400), interval: 10))

    let queue = mixed.queue(for: learner.id, asOf: today)
    let terms = queue.compactMap { mixed.entry(id: $0.entryID)?.term }
    check("a card part-way through learning is asked first", terms.first == "learning")
    check("then reviews, oldest first",
          Array(terms.dropFirst().prefix(2)) == ["review-earlier", "review-later"])
    check("new words come last", terms.last == "new")
    check("nothing that is not due yet is in the sitting", !terms.contains("not-yet"))
    check("the counts say the same thing",
          mixed.counts(for: learner.id, asOf: today).due == 3)

    section("When there is nothing to do")

    var quiet = Library()
    let rested = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    quiet.upsert(rested)
    var state = SchedulingState()
    state.stage = .review
    state.intervalDays = 3
    state.dueDate = today.addingTimeInterval(3 * 86_400)
    state.firstReviewedAt = today
    quiet.upsert(Entry(profileID: rested.id, term: "Haus", meaning: "house", cards: [Card(scheduling: state)]))

    check("an up-to-date language has an empty queue",
          quiet.queue(for: rested.id, asOf: today).isEmpty)
    check("and says so", quiet.counts(for: rested.id, asOf: today).isEmpty)
    check("it can still say when the next word is due",
          quiet.nextDueDate(for: rested.id, after: today) == state.dueDate)
    check("a language with nothing scheduled says nothing",
          Library().nextDueDate(for: UUID(), after: today) == nil)
}

/// The sidebar's figures: every deck counted together must say what asking deck
/// by deck says, and asking again without a change must not count again (A-030).
func checkDeckCounts() async {
    let today = moment(2026, 3, 2, 9)
    section("Counting every deck together")

    var library = Library()
    // A review limit that cuts, so the language-wide allowance matters to decks.
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 4, dailyReviewLimit: 5)
    library.upsert(profile)
    let germany = Deck(profileID: profile.id, name: "Germany")
    let a1 = Deck(profileID: profile.id, name: "A1", parentID: germany.id, dailyNewLimit: 1)
    let a2 = Deck(profileID: profile.id, name: "A2", parentID: germany.id)
    let travel = Deck(profileID: profile.id, name: "Travel", dailyNewLimit: 2)
    let empty = Deck(profileID: profile.id, name: "Empty")
    for deck in [germany, a1, a2, travel, empty] { library.upsert(deck) }

    let other = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")
    library.upsert(other)
    let frenchDeck = Deck(profileID: other.id, name: "Paris")
    library.upsert(frenchDeck)

    let homes: [UUID?] = [germany.id, a1.id, a2.id, travel.id, nil]
    for index in 0..<60 {
        var card = Card()
        switch index % 4 {
        case 0: break // new
        case 1:
            card.scheduling.stage = .review
            card.scheduling.dueDate = today.addingTimeInterval(Double(-index) * 3_600)
            card.scheduling.firstReviewedAt = today.addingTimeInterval(-10 * 86_400)
            card.scheduling.lastReviewedAt = card.scheduling.firstReviewedAt
        case 2:
            card.scheduling.stage = .learning
            card.scheduling.dueDate = today.addingTimeInterval(600)
            card.scheduling.firstReviewedAt = today.addingTimeInterval(-3_600)
            card.scheduling.lastReviewedAt = today.addingTimeInterval(-1_800)
        default:
            card.scheduling.stage = .review
            card.scheduling.dueDate = today.addingTimeInterval(5 * 86_400)
            card.scheduling.firstReviewedAt = today.addingTimeInterval(-20 * 86_400)
            card.scheduling.lastReviewedAt = today.addingTimeInterval(-2 * 3_600)
        }
        library.upsert(Entry(profileID: profile.id, deckID: homes[index % homes.count], term: "Wort \(index)", meaning: "word \(index)", cards: [card]))
    }
    library.upsert(Entry(profileID: other.id, deckID: frenchDeck.id, term: "mot", meaning: "word"))
    library.addExtra(profileID: profile.id, newWords: 3, reviews: [], asOf: today)

    func agrees(_ library: Library, asOf date: Date) -> Bool {
        let together = library.deckCounts(for: profile.id, asOf: date)
        guard together.language == library.counts(for: profile.id, asOf: date) else { return false }
        for deck in library.decks(in: profile.id) {
            guard together.decks[deck.id] == library.counts(for: profile.id, deckID: deck.id, asOf: date) else { return false }
        }
        return together.decks.count == library.decks(in: profile.id).count
    }

    check("the language and every deck match counting them one at a time", agrees(library, asOf: today))
    check("also later in the day, when learning steps have come round", agrees(library, asOf: today.addingTimeInterval(1_200)))
    check("and the next day", agrees(library, asOf: today.addingTimeInterval(86_400)))
    let together = library.deckCounts(for: profile.id, asOf: today)
    check("the language's own figures are asked for with no deck",
          together.counts(forDeck: nil) == together.language && together.language.due > 0)
    check("a deck with nothing in it counts nothing", together.counts(forDeck: empty.id) == StudyCounts())
    check("another language's decks are not counted", together.decks[frenchDeck.id] == nil)
    check("a language that is not there counts nothing", library.deckCounts(for: UUID(), asOf: today) == DeckCounts())

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "words-deckcounts-\(UUID().uuidString)/Library.json")))
    await store.load()
    let added = store.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    let deck = store.addDeck(profileID: added.id, name: "Germany")
    _ = store.addEntry(profileID: added.id, deckID: deck?.id, term: "Haus", meaning: "house")

    let before = store.deckCountsComputations
    let first = store.deckCounts(for: added.id, asOf: today)
    let again = store.deckCounts(for: added.id, asOf: today)
    check("asking again for the same library and time does not count again",
          store.deckCountsComputations == before + 1 && first == again)
    check("the figures are the library's own",
          first.language.words == 1 && deck.map { first.decks[$0.id]?.words } == 1)

    _ = store.addEntry(profileID: added.id, deckID: deck?.id, term: "Maus", meaning: "mouse")
    let changed = store.deckCounts(for: added.id, asOf: today)
    check("a change to the library counts again", store.deckCountsComputations == before + 2 && changed.language.words == 2)

    _ = store.deckCounts(for: added.id, asOf: today.addingTimeInterval(30))
    check("a later moment of the same day does not: the counts depend on the day (stage 25c)", store.deckCountsComputations == before + 2)
    _ = store.deckCounts(for: added.id, asOf: today.addingTimeInterval(86_400))
    check("the next day does", store.deckCountsComputations == before + 3)
}
