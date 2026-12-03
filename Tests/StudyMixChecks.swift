import Foundation

/// The bar over the card (F49): what a sitting has done, and what it still
/// has by kind — reviews, new words, words that come back.
func checkStudyMix() async {
    section("What is left, by kind")

    check("a word never answered is new", StudyMix.kind(of: .new, answered: false) == .new)
    check("a word learned before is a review", StudyMix.kind(of: .review, answered: false) == .review)
    check("a word still being learned since another day comes back",
          StudyMix.kind(of: .learning, answered: false) == .learning)
    check("so does a forgotten one", StudyMix.kind(of: .relearning, answered: false) == .learning)
    check("and anything answered in this sitting and still left",
          StudyMix.kind(of: .review, answered: true) == .learning)

    let mix = StudyMix(done: 2, left: [.review, .review, .new, .learning, .review])
    check("each kind is counted", mix.reviews == 3 && mix.new == 1 && mix.learning == 1 && mix.left == 5)
    let sevenths: [Double] = [2, 3, 1, 1].map { $0 / 7 }
    check("the bar is shared in proportion", mix.shares == sevenths)
    check("an empty sitting draws nothing", StudyMix().shares == [0, 0, 0, 0])

    section("The mix follows the sitting")

    let today = moment(2026, 5, 6, 9)
    let store = LibraryStore(persistence: MemoryPersistence())
    await store.load()
    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 10)
    for word in ["Haus", "Berg", "Fluss"] {
        store.addEntry(profileID: profile.id, term: word, meaning: word.lowercased())
    }

    let session = StudySession(profile: profile, mode: .scheduled, store: store, now: today)
    check("a first sitting is all new words", session.mix == StudyMix(new: 3))

    session.answer(.again, at: today)
    check("a new word not known yet moves to the words that come back",
          session.mix == StudyMix(new: 2, learning: 1))

    var minute = 1.0
    while !session.isFinished, minute < 60 {
        session.answer(.easy, at: today.addingTimeInterval(minute * 60))
        minute += 1
    }
    check("a finished sitting is all done", session.mix == StudyMix(done: 3))

    let practice = StudySession(profile: profile, mode: .practiceToday, store: store, now: today.addingTimeInterval(3600))
    check("practice counts what it holds", practice.mix.left == practice.plannedCount && practice.mix.done == 0)
    practice.answer(.again, at: today.addingTimeInterval(3700))
    check("in practice too, Again sends a word to the end", practice.mix.learning == 1)
}
