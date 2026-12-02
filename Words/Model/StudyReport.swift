import Foundation

/// What a learner sends a teacher: the last seven days one by one, the last
/// thirty in sum and week by week, where the vocabulary stands, and which
/// words were learned and which kept slipping.
///
/// Every figure is counted by the rules Home and Statistics count it by
/// (`StudyTally`, `StudyTime`, `ReviewTally`), so the page and the screen
/// never disagree.
nonisolated struct StudyReport: Sendable {

    static let weekDays = 7
    static let monthDays = 30
    /// Past this the hard words stop being a list a teacher reads.
    static let hardWordLimit = 12

    nonisolated struct Day: Identifiable, Hashable, Sendable {
        var date: Date
        /// Everything that counts as study: reviews, practice, Dictation,
        /// WordFall, Words EX.
        var seconds: Double
        /// Answers that were not practice.
        var answers: Int
        var learned: Int
        var recall: RecallCount

        var id: Date { date }
        /// Anything at all done in this language.
        var isStudied: Bool { seconds > 0 || answers > 0 }
    }

    /// A run of days, and what they come to.
    nonisolated struct Period: Hashable, Sendable {
        var days: [Day]
        var spent: StudyTime.Spent

        var first: Date? { days.first?.date }
        var last: Date? { days.last?.date }
        var studiedDays: Int { days.count(where: \.isStudied) }
        var seconds: Double { days.reduce(0) { $0 + $1.seconds } }
        var answers: Int { days.reduce(0) { $0 + $1.answers } }
        var learned: Int { days.reduce(0) { $0 + $1.learned } }
        var recall: RecallCount {
            days.reduce(RecallCount()) {
                RecallCount(remembered: $0.remembered + $1.recall.remembered, forgotten: $0.forgotten + $1.recall.forgotten)
            }
        }
        /// On the days something was done: a teacher asks how long a sitting
        /// is, not how the minutes spread over days off.
        var secondsPerStudiedDay: Double { studiedDays == 0 ? 0 : seconds / Double(studiedDays) }

        /// What each source took, largest first, the empty ones left out.
        var sources: [(source: StudySource, seconds: Double)] {
            StudySource.allCases
                .compactMap { source in spent[source].flatMap { $0 > 0 ? (source, $0) : nil } }
                .sorted { $0.1 > $1.1 }
        }
    }

    nonisolated struct Word: Identifiable, Hashable, Sendable {
        var id: UUID
        var term: String
        var meaning: String
        /// The day it was learned, or for a hard word, how often it was forgotten.
        var date: Date?
        var forgotten = 0
    }

    var profile: LanguageProfile
    var madeAt: Date
    /// The last seven days, ending with today once anything is done today
    /// and with yesterday before that: an untouched morning is not a lost day.
    var week: Period
    var month: Period
    /// The thirty days cut along the calendar's weeks, the first and last
    /// perhaps short.
    var monthWeeks: [Period]
    var vocabulary: ProfileSummary
    /// Learned in the thirty days, the latest first. Words since deleted are
    /// counted above but cannot be named.
    var learnedWords: [Word]
    /// Forgotten in the thirty days, the most often first.
    var hardWords: [Word]
    var rememberedAllTime: RecallCount

    var learnedThisWeek: [Word] {
        guard let first = week.first else { return [] }
        return learnedWords.filter { ($0.date ?? .distantPast) >= first }
    }

    static func make(
        profile: LanguageProfile,
        library: Library,
        time: StudyTime,
        asOf now: Date,
        calendar: Calendar = .current
    ) -> StudyReport {
        let tally = StudyTally(reviews: library.reviews, profileID: profile.id, calendar: calendar)
        let answers = ReviewTally(reviews: library.reviews, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let todayCounts = time.seconds(on: today) > 0 || (answers.days[profile.id]?[today]?.answers ?? 0) > 0
        let last = todayCounts ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)

        func dates(_ count: Int) -> [Date] {
            (0 ..< count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: last) }
        }
        func period(_ dates: [Date]) -> Period {
            let days = dates.map { date in
                let figures = tally.days[date] ?? StudyFigures()
                return Day(date: date, seconds: time.seconds(on: date),
                           answers: answers.days[profile.id]?[date]?.answers ?? 0,
                           learned: figures.learned, recall: figures.recall)
            }
            return Period(days: days, spent: time.spent(from: dates.first, to: dates.last))
        }

        let monthDates = dates(monthDays)
        var weeks: [[Date]] = []
        var weekStart: Date?
        for date in monthDates {
            let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start
            if weeks.isEmpty || start != weekStart { weeks.append([]) }
            weekStart = start
            weeks[weeks.count - 1].append(date)
        }

        var learned: [Word] = []
        for date in monthDates.reversed() {
            for id in (tally.learnedWords[date] ?? []).reversed() {
                guard let entry = library.entry(id: id) else { continue }
                learned.append(Word(id: id, term: entry.displayTerm(in: profile), meaning: entry.meaning, date: date))
            }
        }

        var forgotten: [UUID: Int] = [:]
        if let from = monthDates.first {
            for record in library.reviews
            where record.profileID == profile.id && !record.isPractice && record.grade == .again && record.reviewedAt >= from {
                forgotten[record.entryID, default: 0] += 1
            }
        }
        let hard = forgotten
            .compactMap { id, count -> Word? in
                library.entry(id: id).map { Word(id: id, term: $0.displayTerm(in: profile), meaning: $0.meaning, forgotten: count) }
            }
            .sorted {
                if $0.forgotten != $1.forgotten { return $0.forgotten > $1.forgotten }
                return $0.term.localizedStandardCompare($1.term) == .orderedAscending
            }
            .prefix(hardWordLimit)

        return StudyReport(
            profile: profile,
            madeAt: now,
            week: period(dates(weekDays)),
            month: period(monthDates),
            monthWeeks: weeks.map(period),
            vocabulary: Insights.summary(entries: library.entries, tally: answers, profileID: profile.id, asOf: now, calendar: calendar),
            learnedWords: learned,
            hardWords: Array(hard),
            rememberedAllTime: tally.days.values.reduce(RecallCount()) {
                RecallCount(remembered: $0.remembered + $1.recall.remembered, forgotten: $0.forgotten + $1.recall.forgotten)
            }
        )
    }
}
