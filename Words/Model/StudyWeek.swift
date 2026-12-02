import Foundation

/// What was done on one day in one language, or in a week of them.
nonisolated struct StudyFigures: Hashable, Sendable {
    /// Each card for at most `StudyTally.longestCard`: reviews, and apart from
    /// them practice.
    var seconds: Double = 0
    var practiceSeconds: Double = 0
    /// Words out of learning for the first time ever. A word set aside as
    /// known on sight was never learned here.
    var learned = 0
    /// Learned words that came back, and those of them that were remembered:
    /// counted as Remembering on Statistics counts them.
    var recall = RecallCount()

    static func + (a: StudyFigures, b: StudyFigures) -> StudyFigures {
        StudyFigures(
            seconds: a.seconds + b.seconds,
            practiceSeconds: a.practiceSeconds + b.practiceSeconds,
            learned: a.learned + b.learned,
            recall: RecallCount(remembered: a.recall.remembered + b.recall.remembered,
                                forgotten: a.recall.forgotten + b.recall.forgotten)
        )
    }
}

/// The history of one language counted by day, for the weeks Home shows.
///
/// Walked once: the days are kept, and any week, however old, is added up from
/// seven of them.
nonisolated struct StudyTally: Sendable {

    /// A card left on screen while its reader was away is not study.
    static let longestCard: Double = 60

    let calendar: Calendar
    let days: [Date: StudyFigures]
    /// Which words `learned` counted, by day, in the order they were learned.
    let learnedWords: [Date: [UUID]]

    init(reviews: [ReviewRecord], profileID: UUID, calendar: Calendar = .current) {
        self.calendar = calendar
        var days: [Date: StudyFigures] = [:]
        var learnedWords: [Date: [UUID]] = [:]
        // Words that cannot be learned for the first time any more.
        var met: Set<UUID> = []
        var current: DateInterval?

        for record in reviews where record.profileID == profileID {
            let day: Date
            if let current, current.start <= record.reviewedAt, record.reviewedAt < current.end {
                day = current.start
            } else if let interval = calendar.dateInterval(of: .day, for: record.reviewedAt) {
                current = interval
                day = interval.start
            } else {
                day = calendar.startOfDay(for: record.reviewedAt)
            }

            var figures = days[day] ?? StudyFigures()
            let seconds = min(Self.longestCard, max(0, record.seconds ?? 0))
            if record.isPractice {
                figures.practiceSeconds += seconds
            } else {
                figures.seconds += seconds
                if record.stageAfter == .review, record.stageBefore == .new || record.stageBefore == .learning,
                   met.insert(record.entryID).inserted, record.stageBefore == .learning {
                    figures.learned += 1
                    learnedWords[day, default: []].append(record.entryID)
                }
                if TrueRetention.counts(record) { figures.recall.add(record) }
            }
            days[day] = figures
        }
        self.days = days
        self.learnedWords = learnedWords
    }

    var first: Date? { days.keys.min() }

    func total(of days: [Date]) -> StudyFigures {
        days.reduce(StudyFigures()) { $0 + (self.days[$1] ?? StudyFigures()) }
    }
}

/// How a figure stands against the same figure of the week before.
nonisolated enum StudyChange: Hashable, Sendable {
    case percent(Int)
    /// There was nothing to take a percentage of.
    case amount(Int)
    /// Percentage points, for a share.
    case points(Int)
    case same

    /// Past this a percentage says nothing: against one word, fifty are
    /// "4900% more". The difference itself is said instead.
    static let largestPercent = 200
    /// A share of fewer answers than this is not held against another: one
    /// answer is always 0% or 100%. As on Statistics.
    static let enoughForShare = 10

    /// `nil` when there is nothing on either side to compare.
    static func of(_ now: Int, before: Int) -> StudyChange? {
        if before == 0 { return now == 0 ? nil : .amount(now) }
        let percent = Int((Double(now - before) / Double(before) * 100).rounded())
        if percent > largestPercent { return .amount(now - before) }
        return percent == 0 ? .same : .percent(percent)
    }

    static func of(_ now: RecallCount, before: RecallCount) -> StudyChange? {
        guard now.total >= enoughForShare, before.total >= enoughForShare,
              let now = now.share, let before = before.share
        else { return nil }
        let points = Int((now * 100).rounded()) - Int((before * 100).rounded())
        return points == 0 ? .same : .points(points)
    }

    /// Above nought for better, below for worse.
    var sign: Int {
        switch self {
        case .percent(let value), .amount(let value), .points(let value): value.signum()
        case .same: 0
        }
    }
}

/// One calendar week of study, beside the one before it.
///
/// The week going on is held against the same days of the last one: on a
/// Tuesday, against Monday and Tuesday. Against the whole of it every week
/// would look worse until it was over. Today joins in once something has been
/// done on it: an untouched morning is not a worse one.
nonisolated struct StudyWeek: Hashable, Sendable {

    nonisolated struct Day: Identifiable, Hashable, Sendable {
        var date: Date
        var seconds: Double
        var state: StreakDay.State
        var id: Date { date }
    }

    /// 0 is the week going on, 1 the one before it.
    var offset: Int
    var days: [Day]
    /// Everything that counts as study, games and the browser included.
    var seconds: Double
    var secondsBefore: Double
    var figures: StudyFigures
    var before: StudyFigures
    /// The days of the week before that were compared; all seven for a week
    /// that is over.
    var comparedDays: [Date]

    var isCurrent: Bool { offset == 0 }
    var minutes: Int { Self.minutes(seconds) }

    var timeChange: StudyChange? { .of(minutes, before: Self.minutes(secondsBefore)) }
    var learnedChange: StudyChange? { .of(figures.learned, before: before.learned) }
    var reviewedChange: StudyChange? { .of(figures.recall.total, before: before.recall.total) }
    var rememberedChange: StudyChange? { .of(figures.recall, before: before.recall) }

    private static func minutes(_ seconds: Double) -> Int { Int((seconds / 60).rounded()) }

    /// How many weeks back there is anything: 0 when there is only this one.
    static func oldest(tally: StudyTally, time: StudyTime, asOf now: Date) -> Int {
        let calendar = tally.calendar
        guard let first = [tally.first, time.first].compactMap({ $0 }).min(),
              let from = calendar.dateInterval(of: .weekOfYear, for: first)?.start,
              let this = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        else { return 0 }
        return max(0, Int((this.timeIntervalSince(from) / (7 * 86_400)).rounded()))
    }

    static func make(
        offset: Int,
        tally: StudyTally,
        streak: ReviewTally,
        freezes: [Date],
        time: StudyTime,
        asOf now: Date
    ) -> StudyWeek {
        let calendar = tally.calendar
        let today = calendar.startOfDay(for: now)
        let anchor = calendar.date(byAdding: .weekOfYear, value: -offset, to: today) ?? today
        let dates = Streak.days(ofWeekContaining: anchor, calendar: calendar)
        let earlier = dates.compactMap { calendar.date(byAdding: .day, value: -7, to: $0) }

        func seconds(_ days: [Date]) -> Double { days.reduce(0) { $0 + time.seconds(on: $1) } }
        let compared = offset > 0 ? earlier : zip(dates, earlier)
            .filter { $0.0 < today || ($0.0 == today && time.seconds(on: today) > 0) }.map(\.1)

        return StudyWeek(
            offset: offset,
            days: Streak.week(dates, tally: streak, freezes: freezes, asOf: now).map {
                Day(date: $0.date, seconds: time.seconds(on: $0.date), state: $0.state)
            },
            seconds: seconds(dates),
            secondsBefore: seconds(compared),
            figures: tally.total(of: dates),
            before: tally.total(of: compared),
            comparedDays: compared
        )
    }
}
