import Foundation

// The week on Home, and the pages of the charts on Statistics.

private let profile = UUID()

private func record(
    _ date: Date, _ before: LearningStage, _ after: LearningStage, grade: ReviewGrade = .good,
    entry: UUID = UUID(), seconds: Double? = 10, practice: Bool = false, profileID: UUID = profile
) -> ReviewRecord {
    ReviewRecord(profileID: profileID, entryID: entry, cardID: entry, reviewedAt: date, grade: grade,
                 stageBefore: before, stageAfter: after, intervalBeforeDays: 1, intervalAfterDays: 1,
                 dueAfter: nil, seconds: seconds, isPractice: practice)
}

private func shift(_ date: Date, _ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: date)! }

func checkStudyWeek() async {
    section("A day of study")

    let noon = moment(2026, 12, 2, 12)
    let start = calendar.dateInterval(of: .weekOfYear, for: noon)!.start
    let today = shift(start, 2)
    let now = today.addingTimeInterval(12 * 3600)
    func at(_ offset: Int, _ hour: Double = 10) -> Date { shift(start, offset).addingTimeInterval(hour * 3600) }

    do {
        let word = UUID(), known = UUID(), again = UUID()
        let tally = StudyTally(reviews: [
            record(at(0), .new, .learning, entry: word),
            record(at(0, 11), .learning, .review, entry: word, seconds: 1588),
            record(at(0, 12), .new, .review, grade: .easy, entry: known),
            record(at(0, 13), .learning, .review, entry: known),
            record(at(1), .review, .review, entry: word),
            record(at(1), .review, .relearning, grade: .again, entry: again, seconds: nil),
            record(at(1), .relearning, .review, entry: again),
            record(at(1), .learning, .review, entry: word),
            record(at(1), .review, .review, entry: word, seconds: 20, practice: true),
            record(at(1), .learning, .review, seconds: 5, practice: true),
            record(at(1), .new, .learning, seconds: 50, profileID: UUID()),
        ], profileID: profile)
        let monday = tally.days[shift(start, 0)], tuesday = tally.days[shift(start, 1)]
        check("a card left open counts for a minute", monday?.seconds == 10 + 60 + 10 + 10 && monday?.practiceSeconds == 0)
        check("a word out of learning is learned; one known on sight is not", monday?.learned == 1)
        check("nor is one learned a second time, or won back", tuesday?.learned == 0)
        check("only scheduled reviews say what was remembered",
              tuesday?.recall == RecallCount(remembered: 1, forgotten: 1) && monday?.recall.total == 0)
        check("practice takes time of its own, another language none", tuesday?.seconds == 10 + 0 + 10 + 10 && tuesday?.practiceSeconds == 20 + 5)
        check("the first day is the first answer's", tally.first == start)
        check("and a history of nothing has none", StudyTally(reviews: [], profileID: profile).first == nil)
    }

    section("How a figure stands against the week before")
    check("better and worse, in percent", StudyChange.of(120, before: 100) == .percent(20) && StudyChange.of(80, before: 100) == .percent(-20))
    check("from nothing, the amount", StudyChange.of(24, before: 0) == .amount(24))
    check("to nothing, all of it", StudyChange.of(0, before: 5) == .percent(-100))
    check("nothing and nothing is not compared", StudyChange.of(0, before: 0) == nil)
    check("less than half a percent is the same", StudyChange.of(1001, before: 1000) == .same)
    check("past 200 percent, the difference", StudyChange.of(300, before: 100) == .percent(200) && StudyChange.of(301, before: 100) == .amount(201))
    func recall(_ remembered: Int, _ forgotten: Int) -> RecallCount { RecallCount(remembered: remembered, forgotten: forgotten) }
    check("a share moves in points", StudyChange.of(recall(41, 9), before: recall(42, 8)) == .points(-2)
        && StudyChange.of(recall(8, 2), before: recall(80, 20)) == .same)
    check("and is not compared with one of too few answers",
          StudyChange.of(recall(41, 9), before: recall(9, 0)) == nil && StudyChange.of(recall(9, 0), before: recall(41, 9)) == nil
              && StudyChange.of(recall(41, 9), before: recall(0, 0)) == nil)

    section("The week")
    do {
        // Last week: a minute every day. This one: two minutes on its three days.
        var reviews: [ReviewRecord] = []
        for day in -7 ..< 0 { reviews.append(record(at(day), .learning, .review, seconds: 60)) }
        for day in 0 ..< 3 {
            reviews.append(record(at(day, 8), .learning, .review, seconds: 60))
            reviews.append(record(at(day, 9), .review, .review, seconds: 60))
        }
        let tally = StudyTally(reviews: reviews, profileID: profile)
        let streak = ReviewTally(reviews: reviews)
        func week(_ offset: Int, freezes: [Date] = [], dictation: [String: DictationDay] = [:]) -> StudyWeek {
            StudyWeek.make(offset: offset, tally: tally, streak: streak, freezes: freezes,
                           time: StudyTime(tally: tally, dictation: dictation), asOf: now)
        }
        let current = week(0)
        check("this week is held against the same days of the last one",
              current.comparedDays == [-7, -6, -5].map { shift(start, $0) } && current.secondsBefore == 180
                  && current.seconds == 360 && current.timeChange == .percent(100))
        check("seven days, the first of the week first", current.days.map(\.date) == (0 ..< 7).map { shift(start, $0) })
        check("and what each was for the streak",
              current.days.map(\.state) == [.studied, .studied, .studied, .ahead, .ahead, .ahead, .ahead])
        check("the streak's own week says the same",
              current.days.map(\.state) == Streak.status(tally: streak, freezes: [], asOf: now).week.map(\.state))
        let last = week(1)
        check("a week that is over is held against the whole of the one before",
              last.comparedDays.count == 7 && last.secondsBefore == 0 && last.timeChange == .amount(7) && last.figures.learned == 7)
        let morning = StudyWeek.make(
            offset: 0, tally: StudyTally(reviews: reviews.filter { $0.reviewedAt < today }, profileID: profile),
            streak: streak, freezes: [],
            time: StudyTime(tally: StudyTally(reviews: reviews.filter { $0.reviewedAt < today }, profileID: profile)), asOf: now)
        check("a day with nothing done yet is not compared", morning.comparedDays == [-7, -6].map { shift(start, $0) } && morning.secondsBefore == 120)
        let monday = StudyWeek.make(
            offset: 0, tally: StudyTally(reviews: reviews.filter { $0.reviewedAt < start }, profileID: profile),
            streak: streak, freezes: [],
            time: StudyTime(tally: StudyTally(reviews: reviews.filter { $0.reviewedAt < start }, profileID: profile)), asOf: start.addingTimeInterval(60))
        check("at the start of a week there is nothing to compare", monday.comparedDays.isEmpty
            && monday.timeChange == nil && monday.learnedChange == nil && monday.rememberedChange == nil)
        check("a day that was frozen then is still frozen",
              week(2, freezes: [shift(start, -10)]).days[4].state == .frozen)

        let played = DictationProgress.day(shift(start, 1))
        let before = DictationProgress.day(shift(start, -6))
        let withGame = week(0, dictation: [played: DictationDay(seconds: 120), before: DictationDay(seconds: 60)])
        check("Dictation is study time, on both sides",
              withGame.seconds == 480 && withGame.days[1].seconds == 240 && withGame.secondsBefore == 240)
        check("and nothing else of the week", withGame.figures.learned == current.figures.learned && withGame.figures.recall == current.figures.recall)

        check("as far back as there is anything", StudyWeek.oldest(tally: tally, time: StudyTime(tally: tally, dictation: [:]), asOf: now) == 1)
        check("Dictation counts for that too",
              StudyWeek.oldest(tally: tally, time: StudyTime(tally: tally, dictation: [DictationProgress.day(shift(start, -20)): DictationDay(seconds: 5)]), asOf: now) == 3)
        check("a day of it with no time in it does not",
              StudyWeek.oldest(tally: tally, time: StudyTime(tally: tally, dictation: [DictationProgress.day(shift(start, -20)): DictationDay()]), asOf: now) == 1)
        check("with nothing at all there is only this week",
              StudyWeek.oldest(tally: StudyTally(reviews: [], profileID: profile), time: StudyTime(), asOf: now) == 0)
    }
    do {
        // A week with the clocks put forward or back has 167 or 169 hours.
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        berlin.firstWeekday = 2
        let late = berlin.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 12))!
        let early = berlin.date(from: DateComponents(year: 2026, month: 3, day: 25, hour: 12))!
        let tally = StudyTally(reviews: [record(early, .new, .learning)], profileID: profile, calendar: berlin)
        let back = StudyWeek.oldest(tally: tally, time: StudyTime(tally: tally, dictation: [:]), asOf: late)
        let week = StudyWeek.make(offset: back, tally: tally, streak: ReviewTally(reviews: [record(early, .new, .learning)], calendar: berlin),
                                  freezes: [], time: StudyTime(tally: tally), asOf: late)
        check("the oldest week is the first answer's, across changes of the clock", week.days.contains { $0.seconds > 0 } && week.days.count == 7)
        check("and every day of it starts at midnight", week.days.allSatisfy { berlin.startOfDay(for: $0.date) == $0.date })
    }

    section("A chart's pages")
    do {
        let counts = [shift(today, -70): 5, shift(today, -35): 7, shift(today, -29): 2, today: 3]
        let first = ChartPage.past(counts, span: .days(30), page: 0, asOf: now)
        check("the first page ends today", first.bars.count == 30 && first.bars.last?.start == today && first.total == 5 && first.hasMore)
        let second = ChartPage.past(counts, span: .days(30), page: 1, asOf: now)
        check("the next ends where it began, with nothing between",
              second.last == shift(first.first, -1) && second.total == 7 && second.hasMore)
        let third = ChartPage.past(counts, span: .days(30), page: 2, asOf: now)
        check("the last has the first day in it", third.total == 5 && !third.hasMore)
        check("past the end it is still the last", ChartPage.past(counts, span: .days(30), page: 9, asOf: now) == third)
        let all = ChartPage.past(counts, span: .all, page: 0, asOf: now)
        check("all of it is all of it", all.total == 17 && all.first == shift(today, -70) && all.last == today && !all.hasMore && all.unit == .day)
        check("no answers: a chart of today", ChartPage.past([:], span: .all, page: 0, asOf: now).bars.count == 1
            && ChartPage.past([:], span: .days(30), page: 0, asOf: now).hasMore == false)
    }
    do {
        let counts = [today: 4, shift(today, 13): 1, shift(today, 14): 2, shift(today, 42): 6]
        let first = ChartPage.ahead(counts, span: .days(14), page: 0, asOf: now)
        check("what is coming starts today", first.first == today && first.bars.count == 14 && first.total == 5 && first.hasMore)
        let second = ChartPage.ahead(counts, span: .days(14), page: 1, asOf: now)
        check("the next page starts after it", second.first == shift(today, 14) && second.total == 2)
        let last = ChartPage.ahead(counts, span: .days(14), page: 3, asOf: now)
        check("the last page has the last card in it", last.total == 6 && !last.hasMore)
        check("all of it", ChartPage.ahead(counts, span: .all, page: 0, asOf: now).total == 13)
    }
    do {
        var long: [Date: Int] = [:]
        for back in 0 ..< 3000 { long[shift(today, -back)] = 1 }
        func all(_ days: Int) -> ChartPage { ChartPage.past(long.filter { $0.key > shift(today, -days) }, span: .all, page: 0, asOf: now) }
        check("a long history is drawn by day, week, month or year",
              all(100).unit == .day && all(101).unit == .week && all(732).unit == .week && all(733).unit == .month
                  && ChartPage.Unit.fitting(days: 4000) == .year)
        check("and nothing of it is lost", [100, 101, 500, 733, 3000].allSatisfy { all($0).total == $0 })
        let weeks = all(500)
        check("its bars follow each other without a gap",
              zip(weeks.bars, weeks.bars.dropFirst()).allSatisfy { shift($0.end, 1) == $1.start }
                  && weeks.bars.first?.start == weeks.first && weeks.bars.last?.end == today)
        check("whole weeks but for the ends", weeks.bars.dropFirst().dropLast().allSatisfy { $0.count == 7 })
    }

    section("A chart's scale")
    do {
        func scale(_ top: Int) -> [Int] { ChartPage.past([today: top], span: .days(30), page: 0, asOf: now).scale }
        check("whole, round and up to the tallest bar",
              scale(96) == [0, 50, 100] && scale(29) == [0, 10, 20, 30] && scale(4) == [0, 1, 2, 3, 4] && scale(7) == [0, 2, 4, 6, 8])
        check("a chart of nothing has one too", ChartPage.past([:], span: .days(30), page: 0, asOf: now).scale == [0, 1])
        check("never more than four steps, never short of the top",
              (1 ... 3000).allSatisfy { let s = scale($0); return s.count <= 5 && s.last! >= $0 && s.count >= 2 })
    }

    section("The years of the activity calendar")
    do {
        let old = [record(shift(today, -400).addingTimeInterval(3600), .new, .learning), record(now, .new, .learning)]
        let tally = ReviewTally(reviews: old)
        let page = HomeData.activity(page: 1, tally: tally, profileID: profile, asOf: now)
        check("the page before ends where this one begins",
              page?.last?.date == shift(today, -HomeData.activityDays) && page?.count == HomeData.activityDays && page?.contains { $0.count == 1 } == true)
        check("and there is none before the first answer", HomeData.activity(page: 2, tally: tally, profileID: profile, asOf: now) == nil)
        check("this year's is the one Home shows",
              HomeData.activity(page: 0, tally: tally, profileID: profile, asOf: now)
                == Insights.activity(tally: tally, profileID: profile, days: HomeData.activityDays, asOf: now))
    }

    section("Dictation's days, read")
    do {
        let root = FileManager.default.temporaryDirectory.appending(path: "week-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let none = await DictationStore.peekDays(for: profile, root: root)
        check("none yet, and no folder made for it", none.isEmpty && !FileManager.default.fileExists(atPath: root.path))
        let url = GameStorage.progressURL(game: DictationStore.gameName, profileID: profile, root: root)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var progress = DictationProgress()
        progress.days["2026-12-01"] = DictationDay(exercises: 2, seconds: 30)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(progress).write(to: url)
        let read = await DictationStore.peekDays(for: profile, root: root)
        check("the days as they were written", read["2026-12-01"]?.seconds == 30 && read.count == 1)
        try? Data("{ nope".utf8).write(to: url)
        let broken = await DictationStore.peekDays(for: profile, root: root)
        check("a file that cannot be read: none, and it stays", broken.isEmpty && (try? Data(contentsOf: url)) == Data("{ nope".utf8))
    }
}
