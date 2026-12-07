import Foundation

/// The end of a sitting (F52, stage 25i5): what is counted as remembered and
/// new, whether the sitting grew the streak, and when Wordy says something.
func checkSitting() async {
    let today = moment(2026, 5, 6, 9)

    func makeStore(words: Int = 5) async -> (LibraryStore, LanguageProfile) {
        let store = LibraryStore(persistence: MemoryPersistence())
        await store.load()
        let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 30)
        for index in 0..<words {
            store.addEntry(profileID: profile.id, term: "Wort\(index)", meaning: "word \(index)")
        }
        return (store, profile)
    }

    /// Answers every card of a sitting, one minute apart, with the grade the
    /// card's entry is given — and Good once it comes back.
    func finish(_ session: StudySession, from start: Date, grades: [UUID: ReviewGrade] = [:]) -> Date {
        var at = start
        var seen: Set<UUID> = []
        while let card = session.current, at < start.addingTimeInterval(3 * 3600) {
            let grade = seen.contains(card.cardID) ? .easy : (grades[card.entryID] ?? .easy)
            seen.insert(card.cardID)
            session.answer(grade, at: at)
            at = at.addingTimeInterval(60)
        }
        return at
    }

    section("Sitting — new words are met, not remembered")

    var (store, profile) = await makeStore()
    var session = StudySession(profile: profile, mode: .scheduled, store: store, now: today)
    let againEntry = store.library.entries[0].id
    var end = finish(session, from: today, grades: [againEntry: .again])
    check("the sitting is over", session.isFinished)
    var summary = session.summary(asOf: end)
    check("five new words met", summary.newWords == 5)
    check("none of them counts as remembered or not", summary.reviewed == 0 && summary.remembered == 0)
    check("so nothing is 'remembered all'", !summary.rememberedAll)
    check("the first sitting ever", summary.isFirstEver)
    check("it opened the day", summary.opensDay)
    check("and the streak is one day", summary.streak == 1)
    check("Wordy says this is the first one", SittingCheer.occasion(for: summary) == .firstSitting)

    section("Sitting — remembered is the first answer")

    // Two days on, every word is due again.
    let later = today.addingTimeInterval(40 * 86_400)
    session = StudySession(profile: profile, mode: .scheduled, store: store, now: later)
    check("the five come back as reviews", session.plannedCount == 5)
    let words = store.library.entries.map(\.id)
    end = finish(session, from: later, grades: [words[0]: .again, words[1]: .hard, words[2]: .good])
    summary = session.summary(asOf: end)
    check("five reviewed", summary.reviewed == 5)
    check("Again the first time is not remembered, even answered again later", summary.remembered == 4)
    check("Hard is remembered", summary.remembered == 4 && summary.newWords == 0)
    check("not the first sitting any more", !summary.isFirstEver)
    check("a gap of forty days", summary.daysSinceLastStudied == 40)
    check("and a streak that starts again", summary.streak == 1 && summary.opensDay)
    check("so Wordy welcomes the learner back", SittingCheer.occasion(for: summary) == .comeback)

    section("Sitting — a second sitting the same day")

    let second = StudySession(profile: profile, mode: .practiceToday, store: store, now: end)
    let practiceEnd = finish(second, from: end.addingTimeInterval(60), grades: [words[3]: .again])
    summary = second.summary(asOf: practiceEnd)
    check("practice counts every card as reviewed", summary.reviewed == 5 && summary.newWords == 0)
    check("its own first answers only", summary.remembered == 4)
    check("it did not open the day", !summary.opensDay)
    check("practice on an ordinary day says nothing", SittingCheer.occasion(for: summary) == nil)

    section("Sitting — picked up again")

    (store, profile) = await makeStore(words: 4)
    session = StudySession(profile: profile, mode: .scheduled, store: store, now: today)
    session.answer(.again, at: today)
    session.answer(.easy, at: today.addingTimeInterval(60))
    let resumed = StudySession(profile: profile, mode: .scheduled, store: store, now: today.addingTimeInterval(3600))
    check("the sitting is picked up", resumed.isResumed)
    end = finish(resumed, from: today.addingTimeInterval(3600))
    summary = resumed.summary(asOf: end)
    check("it is counted whole, the answers before the break too", summary.newWords == 4)

    section("Sitting — nothing answered")

    (store, profile) = await makeStore(words: 0)
    session = StudySession(profile: profile, mode: .scheduled, store: store, now: today)
    summary = session.summary(asOf: today)
    check("an empty sitting is finished with nothing in it", session.isFinished && summary.answered == 0)
    check("Wordy has nothing to say", SittingCheer.occasion(for: summary) == nil)
    check("and the streak did not grow", !summary.opensDay && summary.streak == 0)

    section("Cheer — the occasions")

    func facts(
        reviewed: Int = 10, remembered: Int? = nil, newWords: Int = 0, streak: Int = 5, opensDay: Bool = true,
        first: Bool = false, gap: Int? = 1, practice: Bool = false
    ) -> SittingSummary {
        SittingSummary(
            reviewed: reviewed, remembered: remembered ?? reviewed, newWords: newWords, streak: streak,
            opensDay: opensDay, isFirstEver: first, daysSinceLastStudied: gap, isPractice: practice
        )
    }

    check("an ordinary day says nothing", SittingCheer.occasion(for: facts(remembered: 8)) == nil)
    check("a week in a row", SittingCheer.occasion(for: facts(streak: 7)) == .streak(7))
    check("but only from the sitting that grew it", SittingCheer.occasion(for: facts(remembered: 8, streak: 7, opensDay: false)) == nil)
    check("the milestones", [3, 7, 14, 30, 50, 100, 150, 200, 250, 300, 365].allSatisfy(SittingCheer.isMilestone))
    check("then every hundred", SittingCheer.isMilestone(500) && !SittingCheer.isMilestone(450) && !SittingCheer.isMilestone(8))
    check("a break of three empty days is a comeback", SittingCheer.occasion(for: facts(remembered: 8, streak: 1, gap: 4)) == .comeback)
    check("two are not", SittingCheer.occasion(for: facts(remembered: 8, streak: 1, gap: 3)) == nil)
    check("all of twenty remembered", SittingCheer.occasion(for: facts(reviewed: 20, opensDay: false)) == .rememberedAll(20))
    check("all of nineteen is an ordinary good day", SittingCheer.occasion(for: facts(reviewed: 19)) == nil)
    check("new words do not stand in for reviews", SittingCheer.occasion(for: facts(reviewed: 0, newWords: 25)) == nil)
    check("the first sitting outranks everything", SittingCheer.occasion(for: facts(reviewed: 20, streak: 1, first: true, gap: nil)) == .firstSitting)
    check("a milestone outranks all remembered", SittingCheer.occasion(for: facts(reviewed: 20, streak: 30)) == .streak(30))
    check("practice speaks of the streak", SittingCheer.occasion(for: facts(streak: 14, practice: true)) == .streak(14))
    check("and of nothing else", SittingCheer.occasion(for: facts(reviewed: 30, streak: 1, gap: 9, practice: true)) == nil)

    section("Cheer — the measure")

    var memory = SittingCheer.Memory()
    let day1 = moment(2026, 5, 6, 9)
    let week = facts(streak: 7)
    let said = SittingCheer.line(for: week, memory: memory, asOf: day1)
    check("a line is said on an occasion", said != nil && !(said?.line.isEmpty ?? true))
    memory = said?.memory ?? memory
    check("at most one a day", SittingCheer.line(for: facts(reviewed: 25, opensDay: false), memory: memory, asOf: day1.addingTimeInterval(3600)) == nil)

    let all = facts(reviewed: 25, opensDay: false)
    let day2 = moment(2026, 5, 7, 9)
    let first = SittingCheer.line(for: all, memory: memory, asOf: day2)
    check("the next day it may speak again", first != nil)
    memory = first?.memory ?? memory
    check("'all remembered' not again within the week",
          SittingCheer.line(for: all, memory: memory, asOf: moment(2026, 5, 13, 9)) == nil)
    let again = SittingCheer.line(for: all, memory: memory, asOf: moment(2026, 5, 14, 9))
    check("a week on it may", again != nil)
    check("in other words than last time", again?.line != first?.line)
    check("a milestone is not held back by the week's rule",
          SittingCheer.line(for: facts(streak: 14), memory: memory, asOf: day2.addingTimeInterval(86_400)) != nil)

    var rotating = SittingCheer.Memory()
    var lines: [String] = []
    for offset in 0..<4 {
        let date = moment(2026, 6, 1 + offset * 10, 9)
        guard let next = SittingCheer.line(for: facts(remembered: 8, streak: 1, gap: 5), memory: rotating, asOf: date) else { continue }
        lines.append(next.line)
        rotating = next.memory
    }
    check("comebacks are said each time", lines.count == 4)
    check("never twice running in the same words", zip(lines, lines.dropFirst()).allSatisfy { $0 != $1 })
    check("and go round all of them", Set(lines).count == SittingCheer.comeback.lines.count)
    check("a milestone's line names the days", SittingCheer.streak(50).lines.allSatisfy { $0.contains("50") })
    check("'all remembered' names the count", SittingCheer.rememberedAll(24).lines.allSatisfy { $0.contains("24") })

    section("Cheer — kept per library")

    let suite = "words-cheer-checks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let cheers = CheerMemoryStore(defaults: defaults)
    let library = UUID()
    check("nothing said yet", cheers.memory(for: library) == SittingCheer.Memory())
    cheers.save(memory, for: library)
    check("what was said is remembered", cheers.memory(for: library) == memory)
    check("another library begins afresh", cheers.memory(for: UUID()) == SittingCheer.Memory())
    defaults.set(Data("nonsense".utf8), forKey: CheerMemoryStore.key(for: library))
    check("an unreadable memory is no memory", cheers.memory(for: library) == SittingCheer.Memory())
}
