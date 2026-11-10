import Foundation

/// The review history counted by day, once.
///
/// The streak, the activity calendar and the figures on the statistics screen
/// all ask the same question of the history — how many answers on which day —
/// and each used to walk every answer and ask the calendar for its day. Here
/// the walk is done once and they read the counts: a few hundred days instead
/// of a hundred thousand answers.
///
/// Built from `reviews` alone and never changed afterwards; a changed history
/// is a new tally. The numbers it gives are exactly those of counting the
/// answers one by one, which is what the checks hold it to.
nonisolated struct ReviewTally: Sendable {

    /// What was answered on one day in one language: practice excluded.
    struct Day: Hashable, Sendable {
        var answers = 0
        var again = 0
    }

    let calendar: Calendar

    /// Every day with an answer of any kind, in any language. A streak is about
    /// coming back, so practice counts here.
    let studiedDays: Set<Date>

    /// The answers that were not practice, by language and day.
    let days: [UUID: [Date: Day]]

    init(reviews: [ReviewRecord], calendar: Calendar = .current) {
        self.calendar = calendar

        var studied: Set<Date> = []
        var days: [UUID: [Date: Day]] = [:]

        // The history is kept in the order it happened, so most answers fall in
        // the same day as the one before; the day is asked of the calendar only
        // when one does not.
        var current: DateInterval?
        for record in reviews {
            let day: Date
            if let current, current.start <= record.reviewedAt, record.reviewedAt < current.end {
                day = current.start
            } else if let interval = calendar.dateInterval(of: .day, for: record.reviewedAt) {
                current = interval
                day = interval.start
            } else {
                day = calendar.startOfDay(for: record.reviewedAt)
            }

            studied.insert(day)
            guard !record.isPractice else { continue }
            days[record.profileID, default: [:]][day, default: Day()].answers += 1
            if record.grade == .again { days[record.profileID]![day]!.again += 1 }
        }

        studiedDays = studied
        self.days = days
    }

    /// Whether a language has any answer that was not practice.
    func hasAnswers(profileID: UUID) -> Bool {
        days[profileID] != nil
    }

    /// The answers of one language, or of all of them for `nil`, by day.
    func answers(profileID: UUID?) -> [Date: Int] {
        var counts: [Date: Int] = [:]
        for (id, perDay) in days where profileID == nil || id == profileID {
            for (day, value) in perDay { counts[day, default: 0] += value.answers }
        }
        return counts
    }

    /// Answers and "Again" answers of a language from a day on (`nil`: all).
    func totals(profileID: UUID, from first: Date? = nil) -> Day {
        var total = Day()
        for (day, value) in days[profileID] ?? [:] where first == nil || day >= first! {
            total.answers += value.answers
            total.again += value.again
        }
        return total
    }
}
