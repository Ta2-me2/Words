import Foundation

/// The numbers the home and statistics screens show. Every one of them is
/// counted here rather than in a view, so every one of them can be checked.
func checkInsights() {
    let scheduler = FSRSScheduler()
    let today = moment(2026, 3, 12, 9)

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 3)
    let french = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")
    library.upsert(german)
    library.upsert(french)

    /// A card in a given state, so the counts have something with a history.
    func word(_ term: String, profile: LanguageProfile, stage: LearningStage,
              due: Date?, interval: Double = 0, lapses: Int = 0, difficulty: Double = 5,
              firstSeen: Date? = nil) -> Entry {
        var state = SchedulingState()
        state.stage = stage
        state.dueDate = due
        state.intervalDays = interval
        state.lapses = lapses
        state.difficulty = difficulty
        state.firstReviewedAt = firstSeen
        return Entry(profileID: profile.id, term: term, meaning: term, cards: [Card(scheduling: state)])
    }

    section("The day's plan")

    let longAgo = today.addingTimeInterval(-30 * 86_400)
    library.upsert(word("überfällig", profile: german, stage: .review, due: today.addingTimeInterval(-3600), interval: 5, firstSeen: longAgo))
    library.upsert(word("morgen", profile: german, stage: .review, due: today.addingTimeInterval(86_400), interval: 3, firstSeen: longAgo))
    library.upsert(word("übermorgen", profile: german, stage: .review, due: today.addingTimeInterval(3 * 86_400), interval: 9, firstSeen: longAgo))
    for index in 0..<5 {
        library.upsert(Entry(profileID: german.id, term: "neu \(index)", meaning: "new \(index)",
                             createdAt: today.addingTimeInterval(Double(index))))
    }

    let plan = Insights.today(profile: german, entries: library.entries, asOf: today)
    check("today asks for what is ready", plan.reviews == 1)
    check("and for the day's allowance of new words", plan.newWords == 3)
    check("which is what the sitting holds",
          library.queue(for: german.id, asOf: today).count == plan.total)

    let next = Insights.tomorrow(profile: german, entries: library.entries, asOf: today)
    check("tomorrow asks for what is scheduled for tomorrow", next.reviews == 1)
    check("and for what is left of the new words, capped by the day's limit",
          next.newWords == 2)
    check("a day further out is not tomorrow's problem", next.total == 3)

    section("Activity")

    // Three sittings: today, yesterday, and a fortnight ago.
    var busy = library
    let card = busy.queue(for: german.id, asOf: today)[0]
    for _ in 0..<4 {
        busy.reviews.append(ReviewRecord(profileID: german.id, entryID: card.entryID, cardID: card.cardID,
                                         reviewedAt: today, grade: .good, stageBefore: .review, stageAfter: .review,
                                         intervalBeforeDays: 5, intervalAfterDays: 12, dueAfter: today))
    }
    busy.reviews.append(ReviewRecord(profileID: german.id, entryID: card.entryID, cardID: card.cardID,
                                     reviewedAt: today.addingTimeInterval(-86_400), grade: .again,
                                     stageBefore: .review, stageAfter: .relearning,
                                     intervalBeforeDays: 10, intervalAfterDays: 5, dueAfter: today))
    busy.reviews.append(ReviewRecord(profileID: french.id, entryID: card.entryID, cardID: card.cardID,
                                     reviewedAt: today, grade: .good, stageBefore: .new, stageAfter: .learning,
                                     intervalBeforeDays: 0, intervalAfterDays: 0, dueAfter: today))

    let days = Insights.activity(reviews: busy.reviews, profileID: german.id, days: 30, asOf: today)
    check("a day is asked for every day in the window", days.count == 30)
    check("the last day is today", calendar.isDate(days.last!.date, inSameDayAs: today))
    check("today is counted", days.last?.count == 4)
    check("and it is the busiest shade", days.last?.level == 4)
    check("a quieter day is a quieter shade", days[days.count - 2].level == 1)
    check("a day with nothing on it has no shade", days[0].level == 0)
    check("another language's answers are not counted here", days.last?.count == 4)
    check("asked across all languages, they are",
          Insights.activity(reviews: busy.reviews, profileID: nil, days: 30, asOf: today).last?.count == 5)

    check("a first review is always visible", Insights.level(1, busiest: 1) == 4)
    check("nothing is nothing", Insights.level(0, busiest: 9) == 0)

    section("Where the language stands")

    var counted = library
    counted.upsert(word("alt", profile: german, stage: .review, due: today, interval: 40, lapses: 2, difficulty: 7.5, firstSeen: longAgo))
    counted.upsert(word("lernend", profile: german, stage: .learning, due: today, firstSeen: longAgo))
    counted.reviews = busy.reviews

    let summary = Insights.summary(entries: counted.entries, reviews: counted.reviews,
                                   profileID: german.id, asOf: today)
    check("every word is counted", summary.words == 10)
    check("the ones on an interval are known", summary.known == 4)
    check("the ones past three weeks are known well", summary.mature == 1)
    check("the ones part way through are learning", summary.learning == 1)
    check("the untouched ones are not started", summary.newWords == 5)
    check("answers are counted", summary.reviews == 5)
    check("today's answers are counted separately", summary.reviewsToday == 4)
    check("a lapse is counted", summary.lapses == 1)
    check("accuracy is the share that were not Again",
          summary.accuracy.map { abs($0 - 0.8) < 0.001 } == true)
    check("a language with no answers has no accuracy to report",
          Insights.summary(entries: counted.entries, reviews: [], profileID: german.id, asOf: today).accuracy == nil)
    check("the daily average counts the empty days too",
          abs(summary.averagePerDay - 5.0 / 30.0) < 0.001)

    section("Words that will not stick")

    let hard = Insights.difficult(entries: counted.entries, profileID: german.id)
    check("a word that has been forgotten is listed", hard.count == 1)
    check("with the count of times", hard.first?.lapses == 2)
    check("a word that has never been forgotten is not",
          !hard.contains { $0.entry.term == "überfällig" })

    var many = counted
    many.upsert(word("schwer", profile: german, stage: .review, due: today, interval: 2, lapses: 5, difficulty: 9.2, firstSeen: longAgo))
    many.upsert(word("mittel", profile: german, stage: .review, due: today, interval: 4, lapses: 3, difficulty: 6.0, firstSeen: longAgo))
    let ranked = Insights.difficult(entries: many.entries, profileID: german.id, limit: 2)
    check("the worst come first", ranked.map(\.entry.term) == ["schwer", "mittel"])
    check("and no more than asked for", ranked.count == 2)

    section("What is coming")

    let forecast = Insights.forecast(entries: library.entries, profileID: german.id, days: 14, asOf: today)
    check("a column for every day asked for", forecast.count == 14)
    check("what is overdue is met on the first day", forecast[0].count == 1)
    check("tomorrow's card is on tomorrow", forecast[1].count == 1)
    check("and the one after on its own day", forecast[3].count == 1)
    check("a day with nothing due is a day with nothing due", forecast[2].count == 0)
    check("new words are not a forecast: they are a choice",
          forecast.reduce(0) { $0 + $1.count } == 3)

    section("Across languages")

    let grades = Insights.grades(reviews: busy.reviews, profileID: german.id)
    check("every answer has a bar, even at nought", grades.count == 4)
    check("counted correctly", grades.first { $0.grade == .good }?.count == 4)

    let totals = Insights.totals(profiles: library.profiles, entries: library.entries,
                                 reviews: busy.reviews, asOf: today)
    check("every language is in the summary", totals.count == 2)
    check("with its words", totals.first { $0.profile.id == german.id }?.words == 8)
    check("and its week", totals.first { $0.profile.id == german.id }?.reviewsThisWeek == 5)

    check("one language studied is not a comparison",
          Insights.studiedLanguageCount(profiles: library.profiles, reviews: [busy.reviews[0]]) == 1)
    check("two are", Insights.studiedLanguageCount(profiles: library.profiles, reviews: busy.reviews) == 2)
    check("a language nobody has studied does not count",
          Insights.studiedLanguageCount(profiles: library.profiles, reviews: []) == 0)

    _ = scheduler
}

/// The history counted by day gives what counting every answer gives, and the
/// Home screen's figures are worked out together, once (A-038).
func checkReviewTally() {
    let now = moment(2026, 3, 12, 9)
    section("The history counted by day")

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 3, dailyReviewLimit: 4)
    let french = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")
    let practised = LanguageProfile(name: "Dutch", learningCode: "nl", nativeCode: "en")
    for profile in [german, french, practised] { library.upsert(profile) }

    // A few hundred answers over ~80 days, at all hours, some in a different
    // order from the clock, some practice, with some words forgotten.
    var generator = SplitMix(seed: 7)
    var words: [Entry] = []
    for index in 0..<30 {
        var state = SchedulingState()
        if index % 3 != 0 {
            state.stage = .review
            state.dueDate = now.addingTimeInterval(Double(index % 7 - 3) * 86_400)
            state.lapses = index % 5
            state.difficulty = Double(index % 9 + 1)
            state.intervalDays = Double(index * 2)
            state.firstReviewedAt = now.addingTimeInterval(-20 * 86_400)
        }
        let profile = index % 4 == 0 ? french : german
        let entry = Entry(profileID: profile.id, term: "w\(index)", meaning: "m\(index)", cards: [Card(scheduling: state)])
        words.append(entry)
        library.upsert(entry)
    }
    var reviews: [ReviewRecord] = []
    for _ in 0..<400 {
        let entry = words[Int(generator.next() % 30)]
        let when = now.addingTimeInterval(-Double(generator.next() % (80 * 86_400)) + Double(generator.next() % 20_000))
        let practice = generator.next() % 6 == 0
        let owner = practice && generator.next() % 2 == 0 ? practised.id : entry.profileID
        reviews.append(ReviewRecord(
            profileID: owner, entryID: entry.id, cardID: entry.cards[0].id, reviewedAt: when,
            grade: ReviewGrade.allCases[Int(generator.next() % 4)], stageBefore: .review, stageAfter: .review,
            intervalBeforeDays: 5, intervalAfterDays: 9, dueAfter: nil, isPractice: practice
        ))
    }
    // Most of a history is in the order it happened; this one is shuffled, which
    // the tally must not depend on, and then sorted, which it will usually see.
    for ordered in [false, true] {
        library.reviews = ordered ? reviews.sorted { $0.reviewedAt < $1.reviewedAt } : reviews
        library.streakFreezes = [moment(2026, 3, 10, 0), moment(2026, 3, 3, 0)]

        // What was counted answer by answer before the tally.
        func oldActivity(_ profileID: UUID?, days: Int) -> [ActivityDay] {
            let today = calendar.startOfDay(for: now)
            let first = calendar.date(byAdding: .day, value: -(days - 1), to: today)!
            var counts: [Date: Int] = [:]
            for record in library.reviews where !record.isPractice && (profileID == nil || record.profileID == profileID) {
                let day = calendar.startOfDay(for: record.reviewedAt)
                guard day >= first, day <= today else { continue }
                counts[day, default: 0] += 1
            }
            let busiest = counts.values.max() ?? 0
            return (0..<days).map { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: first)!
                return ActivityDay(date: day, count: counts[day] ?? 0, level: Insights.level(counts[day] ?? 0, busiest: busiest))
            }
        }

        let tally = ReviewTally(reviews: library.reviews)
        let label = ordered ? "in the order it happened" : "in any order"

        check("the activity calendar is the one counted answer by answer (\(label))",
              [german.id, french.id, practised.id, nil].allSatisfy { id in
                  [30, 371].allSatisfy { Insights.activity(tally: tally, profileID: id, days: $0, asOf: now) == oldActivity(id, days: $0) }
              })

        var summaryMatches = true
        for profile in [german, french, practised] {
            let mine = library.reviews.filter { $0.profileID == profile.id && !$0.isPractice }
            let summary = Insights.summary(entries: library.entries, tally: tally, profileID: profile.id, asOf: now)
            let lapses = mine.count { $0.grade == .again }
            let first = calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now))!
            summaryMatches = summaryMatches
                && summary.reviews == mine.count
                && summary.reviewsToday == mine.count { calendar.isDate($0.reviewedAt, inSameDayAs: now) }
                && summary.lapses == lapses
                && summary.accuracy == (mine.isEmpty ? nil : 1 - Double(lapses) / Double(mine.count))
                && summary.averagePerDay == Double(mine.count { $0.reviewedAt >= first }) / 30
        }
        check("the summary is the one counted answer by answer (\(label))", summaryMatches)

        var totalsMatch = true
        let weekStart = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))!
        for total in Insights.totals(profiles: library.profiles, entries: library.entries, tally: tally, asOf: now) {
            let week = library.reviews.count { $0.profileID == total.profile.id && !$0.isPractice && $0.reviewedAt >= weekStart }
            totalsMatch = totalsMatch && total.reviewsThisWeek == week
        }
        check("the week of each language is the one counted answer by answer (\(label))", totalsMatch)
        check("the languages studied are those with an answer that was not practice (\(label))",
              Insights.studiedLanguageCount(profiles: library.profiles, tally: tally)
                == Set(library.reviews.filter { !$0.isPractice }.map(\.profileID)).count)

        // The streak, from the days of every answer.
        func oldStreak() -> StreakStatus {
            let today = calendar.startOfDay(for: now)
            let studied = Set(library.reviews.map { calendar.startOfDay(for: $0.reviewedAt) })
            let frozen = Set(library.streakFreezes.map { calendar.startOfDay(for: $0) })
            var length = studied.contains(today) ? 1 : 0
            if let earliest = studied.union(frozen).min() {
                var day = calendar.date(byAdding: .day, value: -1, to: today)
                while let current = day, current >= earliest {
                    if studied.contains(current) { length += 1 } else if !frozen.contains(current) { break }
                    day = calendar.date(byAdding: .day, value: -1, to: current)
                }
            }
            return StreakStatus(length: length, studiedToday: studied.contains(today), frozenToday: false, freezesLeft: 0, week: [])
        }
        let status = Streak.status(tally: tally, freezes: library.streakFreezes, asOf: now)
        check("the streak is the one counted answer by answer (\(label))",
              status.length == oldStreak().length && status.studiedToday == oldStreak().studiedToday
                && status == library.streak(asOf: now))
    }

    // The Home screen's figures, together.
    let profile = german
    let snapshot = HomeData.snapshot(in: library, profile: profile, now: now)
    check("Home's figures are those of asking for each on its own",
          snapshot.counts == library.counts(for: profile.id, asOf: now)
            && snapshot.tomorrow == Insights.tomorrow(profile: profile, entries: library.entries, asOf: now)
            && snapshot.streak == library.streak(asOf: now)
            && snapshot.activity == Insights.activity(reviews: library.reviews, profileID: profile.id, days: 53 * 7, asOf: now)
            && snapshot.difficult == Insights.difficult(entries: library.entries, profileID: profile.id, limit: 5)
            && snapshot.totals == Insights.totals(profiles: library.profiles, entries: library.entries, reviews: library.reviews, extras: library.extras, asOf: now))
    check("the hard words are at most five, the worst first",
          snapshot.difficult.count == 5 && snapshot.difficult == snapshot.difficult.sorted { $0.lapses > $1.lapses || ($0.lapses == $1.lapses && $0.difficulty >= $1.difficulty) })
    check("the languages are listed once two have been studied", snapshot.totals.count == 3)

    var alone = library
    alone.reviews = library.reviews.filter { $0.profileID == german.id }
    check("and left out while only one has",
          HomeData.snapshot(in: alone, profile: profile, now: now).totals.isEmpty)

    let data = HomeData()
    _ = data.snapshot(in: library, revision: 1, profile: profile, now: now)
    _ = data.snapshot(in: library, revision: 1, profile: profile, now: now)
    check("asking again for the same library and time works nothing out again", data.computations == 1)
    _ = data.snapshot(in: library, revision: 2, profile: profile, now: now)
    check("a change to the library does", data.computations == 2)
    _ = data.snapshot(in: library, revision: 2, profile: profile, now: now.addingTimeInterval(30))
    check("and so does the next tick of the clock", data.computations == 3)
}

/// The Statistics screen's figures are worked out together, once (A-039).
func checkStatisticsData() {
    let now = moment(2026, 3, 12, 9)
    section("The numbers behind Statistics")

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(german)
    var generator = SplitMix(seed: 11)
    var words: [Entry] = []
    for index in 0..<25 {
        var state = SchedulingState()
        if index % 4 != 0 {
            state.stage = index % 5 == 0 ? .learning : .review
            state.dueDate = now.addingTimeInterval(Double(index % 9 - 2) * 86_400)
            state.intervalDays = Double(index * 3)
        }
        let entry = Entry(profileID: german.id, term: "w\(index)", meaning: "m", cards: [Card(scheduling: state)])
        words.append(entry)
        library.upsert(entry)
    }
    for _ in 0..<300 {
        let entry = words[Int(generator.next() % 25)]
        let when = now.addingTimeInterval(-Double(generator.next() % (90 * 86_400)))
        library.reviews.append(ReviewRecord(
            profileID: german.id, entryID: entry.id, cardID: entry.cards[0].id, reviewedAt: when,
            grade: ReviewGrade.allCases[Int(generator.next() % 4)],
            stageBefore: generator.next() % 3 == 0 ? .learning : .review, stageAfter: .review,
            intervalBeforeDays: Double(generator.next() % 40), intervalAfterDays: 9, dueAfter: nil,
            isPractice: generator.next() % 8 == 0
        ))
    }

    let snapshot = StatisticsData.snapshot(in: library, profileID: german.id, now: now)
    check("the summary is the one asked for on its own",
          snapshot.summary == Insights.summary(entries: library.entries, reviews: library.reviews, profileID: german.id, asOf: now))
    check("the chart of the month is the calendar asked for on its own",
          ChartPage.past(snapshot.reviews, span: .days(30), page: 0, asOf: now).bars.map(\.count)
            == Insights.activity(reviews: library.reviews, profileID: german.id, days: 30, asOf: now).map(\.count))
    check("the chart of what is coming is the forecast asked for on its own",
          ChartPage.ahead(snapshot.due, span: .days(14), page: 0, asOf: now).bars.map(\.count)
            == Insights.forecast(entries: library.entries, profileID: german.id, days: 14, asOf: now).map(\.count))
    check("the answers by grade are the ones asked for on their own",
          snapshot.grades == Insights.grades(reviews: library.reviews, profileID: german.id))
    check("remembering is what the retention figures give on their own",
          snapshot.remembering.periods == TrueRetention.periods(reviews: library.reviews, profileID: german.id, asOf: now)
            && snapshot.remembering.bands == TrueRetention.bands(reviews: library.reviews, profileID: german.id)
            && snapshot.remembering.declaredKnown == TrueRetention.declaredKnown(reviews: library.reviews, profileID: german.id))
    check("the headline has something to say with this much history", snapshot.remembering.headline?.all.share != nil)

    var young = library
    young.reviews = []
    let bare = StatisticsData.snapshot(in: young, profileID: german.id, now: now)
    check("with no answers there is no headline and nothing more is worked out",
          bare.remembering.headline?.all.share == nil && bare.remembering.bands.isEmpty
            && bare.remembering.declaredKnown == DeclaredKnown() && bare.summary.reviews == 0)

    let data = StatisticsData()
    _ = data.snapshot(in: library, revision: 1, profileID: german.id, now: now)
    _ = data.snapshot(in: library, revision: 1, profileID: german.id, now: now)
    _ = data.snapshot(in: library, revision: 1, profileID: german.id, now: now)
    check("drawing the screen again for the same library and time works nothing out again", data.computations == 1)
    _ = data.snapshot(in: library, revision: 2, profileID: german.id, now: now)
    check("an answer given does", data.computations == 2)
}

/// A small generator with a seed, so a check that draws numbers draws the same
/// ones every time it is run.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The line between "in review" and "known well" is drawn once.
func checkMatureLine() {
    section("The known-well line")
    func state(_ days: Double) -> SchedulingState {
        var s = SchedulingState()
        s.stage = .review
        s.intervalDays = days
        return s
    }
    check("the line is three weeks", SchedulingState.matureDays == 21)
    check("a day short is still young", state(20.9).isMature == false)
    check("exactly three weeks is known", state(21).isMature)
    check("and so is more", state(60).isMature)
    check("the assistant's wording agrees on both sides",
          AssistantText.status(of: WordFact(term: "a", word: "a", meaning: "b", stage: .review, intervalDays: 20.9)) == "in review"
          && AssistantText.status(of: WordFact(term: "a", word: "a", meaning: "b", stage: .review, intervalDays: 21)) == "known well")
}
