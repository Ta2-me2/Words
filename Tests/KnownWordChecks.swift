import Foundation

/// "Replace words I know": a new word answered "I know this word" leaves its
/// place in the day's allowance to another, so a day of twenty new words is
/// twenty words learned however many turn out to be known.
func checkKnownWordReplacement() async {
    let today = moment(2026, 6, 1, 9)
    let scheduler = FSRSScheduler()

    section("Words I know: the card remembers")

    var fresh = SchedulingState()
    fresh.spread = 7
    let known = scheduler.nextState(for: fresh, grade: .easy, at: today)
    check("Easy as the first answer marks the word declared known", known.declaredKnownAt == today)
    check("any other first answer does not",
          [ReviewGrade.again, .hard, .good].allSatisfy { scheduler.nextState(for: fresh, grade: $0, at: today).declaredKnownAt == nil })
    let learning = scheduler.nextState(for: fresh, grade: .good, at: today)
    check("nor Easy on a word already met",
          scheduler.nextState(for: learning, grade: .easy, at: today.addingTimeInterval(180)).declaredKnownAt == nil)
    let later = scheduler.nextState(for: known, grade: .good, at: today.addingTimeInterval(30 * 86_400))
    check("and the mark stays with the card after later answers", later.declaredKnownAt == today)

    let encoded = String(decoding: try! JSONEncoder().encode(fresh), as: UTF8.self)
    check("an ordinary card writes nothing for it", !encoded.contains("declaredKnownAt"))
    let decoded = try? JSONDecoder().decode(SchedulingState.self, from: JSONEncoder().encode(known))
    check("a declared one keeps it through the file", decoded?.declaredKnownAt == today)

    section("Words I know: the setting")

    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    check("a new language replaces known words", profile.replacesKnownWords)
    let old = try? JSONDecoder().decode(
        LanguageProfile.self,
        from: Data(#"{"id": "\#(UUID().uuidString)", "name": "German", "learningCode": "de", "nativeCode": "en"}"#.utf8)
    )
    check("and so does one written before the setting", old?.replacesKnownWords == true)
    var off = profile
    off.replacesKnownWords = false
    let round = try? JSONDecoder().decode(LanguageProfile.self, from: JSONEncoder().encode(off))
    check("switched off, it stays off", round?.replacesKnownWords == false)
    check("the library format says so", Library.currentFormatVersion == 7)

    section("Words I know: the daily allowance")

    func library(words: Int, limit: Int, replaces: Bool) -> (Library, LanguageProfile) {
        var library = Library()
        var profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: limit)
        profile.replacesKnownWords = replaces
        library.upsert(profile)
        for index in 0..<words {
            library.upsert(Entry(
                profileID: profile.id, term: "Wort \(index)", meaning: "word \(index)",
                createdAt: today.addingTimeInterval(Double(index))
            ))
        }
        return (library, profile)
    }

    var (replacing, replacingProfile) = library(words: 30, limit: 5, replaces: true)
    let first = replacing.queue(for: replacingProfile.id, asOf: today)
    for card in first.prefix(3) {
        replacing.recordReview(entryID: card.entryID, cardID: card.cardID, grade: .easy, at: today, using: scheduler)
    }
    replacing.recordReview(entryID: first[3].entryID, cardID: first[3].cardID, grade: .good, at: today, using: scheduler)
    check("three known words leave the allowance as it was, less the one learned",
          StudyQueue.newAllowance(profile: replacingProfile, entries: replacing.entries, asOf: today) == 4)
    check("the count on Home agrees", replacing.counts(for: replacingProfile.id, asOf: today).new == 4)
    check("and the next words are the ones after them",
          replacing.newQueue(for: replacingProfile.id, asOf: today).compactMap { replacing.entry(id: $0.entryID)?.term }
              == ["Wort 4", "Wort 5", "Wort 6", "Wort 7"])
    check("the next day, known words are nothing special",
          StudyQueue.newAllowance(profile: replacingProfile, entries: replacing.entries, asOf: today.addingTimeInterval(86_400)) == 5)

    var (counting, countingProfile) = library(words: 30, limit: 5, replaces: false)
    for card in counting.queue(for: countingProfile.id, asOf: today).prefix(3) {
        counting.recordReview(entryID: card.entryID, cardID: card.cardID, grade: .easy, at: today, using: scheduler)
    }
    check("switched off, a known word spends the allowance as before",
          StudyQueue.newAllowance(profile: countingProfile, entries: counting.entries, asOf: today) == 2)

    section("Words I know: the sitting")

    let store = LibraryStore(persistence: MemoryPersistence())
    await store.load()
    let german = store.addProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 3)
    for index in 0..<10 {
        store.addEntry(profileID: german.id, term: "Wort \(index)", meaning: "word \(index)")
    }
    let session = StudySession(profile: german, mode: .scheduled, store: store, now: today)
    check("a sitting starts with the day's three", session.plannedCount == 3 && session.remaining.count == 3)

    session.answer(.easy, at: today)
    check("a known word brings in another", session.remaining.count == 3 && session.plannedCount == 4)
    session.answer(.easy, at: today.addingTimeInterval(5))
    session.answer(.easy, at: today.addingTimeInterval(10))
    check("however many are known", session.remaining.count == 3 && session.plannedCount == 6)
    check("each one a word not already in the sitting",
          Set(session.remaining.map(\.cardID)).count == 3 && session.finished.isDisjoint(with: session.remaining.map(\.cardID)))

    while let card = session.current, store.library.entry(id: card.entryID)?.card(id: card.cardID)?.scheduling.stage == .new {
        session.answer(.good, at: today.addingTimeInterval(20))
    }
    let learnedToday = store.library.entries(in: german.id).flatMap(\.cards).count {
        $0.scheduling.firstReviewedAt != nil && $0.scheduling.declaredKnownAt == nil
    }
    check("and the day ends with three words learned, as the limit says", learnedToday == 3)
    check("with nothing more brought in for a word that was learned", session.plannedCount == 6)

    let other = LibraryStore(persistence: MemoryPersistence())
    await other.load()
    var french = other.addProfile(name: "French", learningCode: "fr", nativeCode: "en", dailyNewLimit: 3)
    french.replacesKnownWords = false
    other.save(french)
    for index in 0..<10 {
        other.addEntry(profileID: french.id, term: "mot \(index)", meaning: "word \(index)")
    }
    let plain = StudySession(profile: french, mode: .scheduled, store: other, now: today)
    plain.answer(.easy, at: today)
    check("switched off, a known word brings in nothing", plain.plannedCount == 3 && plain.remaining.count == 2)
}
