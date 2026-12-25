import Foundation

/// The shortcuts stage 25c took so a library of 20 000 words does not stop the
/// window, each checked against the slower way it replaced.
func checkLargeLibraryShortcuts() {
    section("Large libraries: the same answers, worked out faster")

    // A day worked out once answers "same day?" exactly as the calendar does,
    // midnight and the clock changes included.
    var sameDay = true
    for zone in ["Europe/Berlin", "America/Sao_Paulo", "Australia/Lord_Howe", "Asia/Tehran", "UTC"] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        for step in 0..<(366 * 8) {
            let date = start.addingTimeInterval(Double(step) * 3 * 3600 + 1)
            let day = CalendarDay(containing: date, calendar: calendar)
            for offset in [-86_400.0, -3600, -1, 0, 1, 1800, 3599, 3600, 7200, 86_399, 86_400] {
                let other = date.addingTimeInterval(offset)
                if day.contains(other) != calendar.isDate(other, inSameDayAs: date) { sameDay = false }
            }
            for edge in [day.start, day.start.addingTimeInterval(-0.001), day.end, day.end.addingTimeInterval(-0.001)] {
                if day.contains(edge) != calendar.isDate(edge, inSameDayAs: date) { sameDay = false }
            }
        }
    }
    check("a day worked out once agrees with the calendar, across midnights and clock changes", sameDay)

    // The card questions asked of that day agree with the ones asked of the calendar.
    var generator = SystemRandomNumberGenerator()
    let base = moment(2026, 3, 29, 1)
    var cardsAgree = true
    for _ in 0..<5_000 {
        var state = SchedulingState()
        state.stage = [.new, .learning, .review, .relearning].randomElement(using: &generator)!
        func near() -> Date? {
            Bool.random(using: &generator) ? nil : base.addingTimeInterval(Double(Int.random(in: -200_000...200_000, using: &generator)))
        }
        state.dueDate = near()
        state.firstReviewedAt = near()
        state.lastReviewedAt = near()
        let date = base.addingTimeInterval(Double(Int.random(in: -100_000...100_000, using: &generator)))
        let day = CalendarDay(containing: date, calendar: calendar)
        if state.isDue(on: day, at: date) != state.isDue(onDayOf: date, calendar: calendar)
            || state.wasIntroduced(on: day) != state.wasIntroduced(on: date, calendar: calendar)
            || state.wasAnswered(on: day) != state.wasAnswered(on: date, calendar: calendar)
            || state.wasReviewed(on: day) != state.wasReviewed(on: date, calendar: calendar) {
            cardsAgree = false
        }
    }
    check("due, introduced, answered and reviewed say the same of a day worked out once", cardsAgree)

    // With no review limit, the cards due are counted rather than planned in order.
    let counted = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    var dueWords: [Entry] = []
    for index in 0..<400 {
        var entry = Entry(profileID: counted.id, term: "W\(index)", meaning: "w")
        var state = SchedulingState()
        state.stage = [.new, .learning, .review, .relearning][index % 4]
        state.dueDate = index % 9 == 0 ? nil : base.addingTimeInterval(Double((index * 7_919) % 400_000) - 200_000)
        state.lastReviewedAt = base.addingTimeInterval(-Double((index * 104_729) % 300_000))
        entry.cards[0].scheduling = state
        dueWords.append(entry)
    }
    var dueAgree = true
    for hours in stride(from: -48, through: 48, by: 5) {
        let date = base.addingTimeInterval(Double(hours) * 3600)
        let short = StudyQueue.counts(profile: counted, entries: dueWords, scope: nil, extra: nil, reviewBudget: nil, asOf: date, calendar: calendar).due
        if short != StudyQueue.plannedReviewCount(profile: counted, entries: dueWords, scope: nil, extra: nil, budget: nil, asOf: date, calendar: calendar) {
            dueAgree = false
        }
    }
    check("with no review limit, the cards due are counted as the planned sitting would have them", dueAgree)

    // Many words at once leave the library as one at a time would.
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    var one = Library()
    one.profiles = [profile]
    one.entries = (0..<50).map { Entry(profileID: profile.id, term: "Wort\($0)", meaning: "word \($0)") }
    var many = one
    var batch = (0..<30).map { Entry(profileID: profile.id, term: "Neu\($0)", meaning: "new \($0)") }
    for index in stride(from: 0, to: 50, by: 7) {
        var changed = one.entries[index]
        changed.meaning = "changed"
        batch.append(changed)
    }
    batch.append(batch[0]) // the same new word twice: the second replaces the first
    for entry in batch { one.upsert(entry) }
    many.upsert(batch)
    check("many words at once are the words one at a time would leave, in the same order",
          many.entries.map(\.id) == one.entries.map(\.id) && many.entries.map(\.meaning) == one.entries.map(\.meaning))

    // The games' collections, worked out in one pass, are the ones worked out deck by deck.
    var shelf = Library()
    shelf.profiles = [profile]
    let top = Deck(profileID: profile.id, name: "Top")
    let inner = Deck(profileID: profile.id, name: "Inner", parentID: top.id)
    let small = Deck(profileID: profile.id, name: "Small")
    shelf.decks = [top, inner, small]
    let homes: [UUID?] = [top.id, inner.id, nil, top.id, small.id]
    // In steps with their types: as one expression, older compilers give up on it.
    shelf.entries = (0..<40).map { (index: Int) -> Entry in
        let deckID: UUID? = index < 38 ? homes[index % 4] : small.id
        let term: String = index == 5 ? " " : "Wort\(index)"
        let minutes: Int = (index * 7919) % 40
        return Entry(profileID: profile.id, deckID: deckID, term: term, meaning: "word \(index)",
                     createdAt: base.addingTimeInterval(Double(minutes) * 60))
    }
    let (collections, tooSmall) = GameVocabulary.shelf(for: profile, in: shelf)
    let decks = shelf.decks(in: profile.id)
    func playable(_ entries: [Entry]) -> [String] {
        entries.filter { !$0.displayTerm(in: profile).trimmingCharacters(in: .whitespaces).isEmpty }.map(\.id.uuidString)
    }
    let expected = [playable(shelf.entries(in: profile.id))]
        + decks.map { playable(shelf.entries(in: profile.id, deckID: $0.id)) }.filter { $0.count >= GameVocabulary.minimumWords }
    check("the games' collections are the ones worked out deck by deck, in the same order",
          collections.map { $0.words.map(\.id) } == expected)
    check("and the decks too small to play are the same ones",
          tooSmall.map(\.id) == decks.filter { playable(shelf.entries(in: profile.id, deckID: $0.id)).count < GameVocabulary.minimumWords }.map(\.id))
}
