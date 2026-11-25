import Foundation

/// One day of a calendar, as the instants it runs from and to.
///
/// "Was this card answered today?" asked of every card in a large library is
/// a calendar computation per card when put as `isDate(_:inSameDayAs:)`. Asked
/// of a day worked out once, it is two comparisons. The answers are the same:
/// a date is in the same day as another exactly when it falls between the
/// start of that day and the start of the next.
nonisolated struct CalendarDay: Sendable, Equatable {
    let start: Date
    let end: Date

    init(containing date: Date, calendar: Calendar) {
        if let interval = calendar.dateInterval(of: .day, for: date) {
            start = interval.start
            end = interval.end
        } else {
            start = calendar.startOfDay(for: date)
            end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        }
    }

    /// Half-open: midnight belongs to the day it starts.
    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }
}

nonisolated extension SchedulingState {

    /// `isDue(onDayOf:calendar:)` for a day already worked out.
    func isDue(on day: CalendarDay, at date: Date) -> Bool {
        guard let dueDate else { return true }
        return dueDate <= date || day.contains(dueDate)
    }

    /// `wasIntroduced(on:calendar:)` for a day already worked out.
    func wasIntroduced(on day: CalendarDay) -> Bool {
        guard let firstReviewedAt else { return false }
        return day.contains(firstReviewedAt)
    }

    /// Whether the learner said on this day that they already knew the word.
    func wasDeclaredKnown(on day: CalendarDay) -> Bool {
        guard let declaredKnownAt else { return false }
        return day.contains(declaredKnownAt)
    }

    /// `wasAnswered(on:calendar:)` for a day already worked out.
    func wasAnswered(on day: CalendarDay) -> Bool {
        guard let lastReviewedAt else { return false }
        return day.contains(lastReviewedAt)
    }

    /// `wasReviewed(on:calendar:)` for a day already worked out.
    func wasReviewed(on day: CalendarDay) -> Bool {
        wasAnswered(on: day) && !wasIntroduced(on: day)
    }
}
