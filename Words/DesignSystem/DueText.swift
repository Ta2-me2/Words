import Foundation

/// When a card is next wanted, in the words a person would use.
///
/// "In 3 days" is arithmetic; "Thursday" is a day you can picture. Anything
/// further out than a week gets a date, because "in 47 days" is not a fact
/// anybody can hold.
nonisolated enum DueText {

    /// The day a card is next wanted, before it is put into words.
    private enum When {
        case none, ready, laterToday, tomorrow
        case weekday(String)
        case date(String)
    }

    private static func when(_ due: Date?, now: Date, calendar: Calendar) -> When {
        guard let due else { return .none }
        if due <= now { return .ready }

        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: due)
        let days = calendar.dateComponents([.day], from: today, to: target).day ?? 0

        switch days {
        case ..<1: return .laterToday
        case 1: return .tomorrow
        case 2...6: return .weekday(due.formatted(.dateTime.weekday(.wide)))
        default: return .date(due.formatted(.dateTime.day().month(.abbreviated)))
        }
    }

    static func describe(_ due: Date?, now: Date, calendar: Calendar = .current) -> String {
        switch when(due, now: now, calendar: calendar) {
        case .none: "—"
        case .ready: String(localized: "Ready")
        case .laterToday: String(localized: "Later today")
        case .tomorrow: String(localized: "Tomorrow")
        case .weekday(let day), .date(let day): day
        }
    }

    /// The same thing said in a sentence, for the day's summary. Nil for
    /// tomorrow: after a finished day that goes without saying.
    static func sentence(nextDue: Date?, now: Date, calendar: Calendar = .current) -> String? {
        guard let nextDue else { return String(localized: "Nothing scheduled yet.") }
        switch when(nextDue, now: now, calendar: calendar) {
        case .none: return String(localized: "Nothing scheduled yet.")
        case .ready: return String(localized: "Ready to review.")
        case .laterToday: return String(localized: "Next review later today.")
        case .tomorrow: return nil
        case .weekday(let day), .date(let day): return String(localized: "Next review \(day).")
        }
    }
}
