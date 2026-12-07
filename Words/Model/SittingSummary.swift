import Foundation

/// What one finished sitting came to: the end screen's figures (F52, stage
/// 25i5, DECISIONS 218).
///
/// Read from the answers written down rather than from the sitting's memory,
/// so a sitting stopped and picked up again later in the day is counted whole.
nonisolated struct SittingSummary: Equatable, Sendable {

    /// Cards that had been met before this sitting, answered in it. In
    /// practice every card is one of these.
    var reviewed: Int

    /// Of those, how many were remembered the first time they came up in the
    /// sitting. Hard is remembered, with effort; a card sent back and answered
    /// again later does not change the count.
    var remembered: Int

    /// Words met for the first time in this sitting. Again on a new word is
    /// meeting it, not forgetting it, so these stay out of `remembered`.
    var newWords: Int

    /// The streak as it stands now — the figure Home shows.
    var streak: Int

    /// This sitting gave the day its first answer: the streak grew with it.
    var opensDay: Bool

    /// No answer in the library came before this sitting.
    var isFirstEver: Bool

    /// Days from the last day with an answer before today to today; `nil`
    /// when nothing was answered before today.
    var daysSinceLastStudied: Int?

    var isPractice: Bool

    var answered: Int { reviewed + newWords }

    /// Every card that had been met before was remembered.
    var rememberedAll: Bool { reviewed > 0 && remembered == reviewed }

    /// - Parameters:
    ///   - cards: the cards of the sitting.
    ///   - since: when the sitting began; for one picked up again, the start
    ///     of its day.
    static func make(
        library: Library,
        cards: Set<UUID>,
        since: Date,
        isPractice: Bool,
        asOf date: Date,
        calendar: Calendar = .current
    ) -> SittingSummary {
        let today = calendar.startOfDay(for: date)

        var first: [UUID: ReviewRecord] = [:]
        var firstOfToday: ReviewRecord?
        var earliest: Date?
        var lastDayBefore: Date?

        for record in library.reviews {
            let at = record.reviewedAt
            if earliest.map({ at < $0 }) ?? true { earliest = at }
            if at >= today {
                if firstOfToday.map({ at < $0.reviewedAt }) ?? true { firstOfToday = record }
            } else {
                let day = calendar.startOfDay(for: at)
                if lastDayBefore.map({ day > $0 }) ?? true { lastDayBefore = day }
            }

            guard cards.contains(record.cardID), record.isPractice == isPractice, at >= since else { continue }
            if let kept = first[record.cardID], kept.reviewedAt <= at { continue }
            first[record.cardID] = record
        }

        var reviewed = 0
        var remembered = 0
        var newWords = 0
        for record in first.values {
            if !isPractice, record.wasIntroduction {
                newWords += 1
            } else {
                reviewed += 1
                if record.grade != .again { remembered += 1 }
            }
        }

        let sittingStart = first.values.map(\.reviewedAt).min()
        let opensDay = firstOfToday.map { first[$0.cardID]?.id == $0.id } ?? false
        let isFirstEver = sittingStart.map { start in earliest.map { $0 >= start } ?? true } ?? false
        let gap = lastDayBefore.flatMap { calendar.dateComponents([.day], from: $0, to: today).day }

        return SittingSummary(
            reviewed: reviewed,
            remembered: remembered,
            newWords: newWords,
            streak: library.streak(asOf: date, calendar: calendar).length,
            opensDay: opensDay,
            isFirstEver: isFirstEver,
            daysSinceLastStudied: gap,
            isPractice: isPractice
        )
    }
}

/// The one short thing Wordy says at the end of a sitting — on an occasion,
/// not every time (DECISIONS 218). Wordy's face is happy whenever something
/// was answered; words are kept for what is worth saying, so that they still
/// mean something on the three-hundredth day.
nonisolated enum SittingCheer: Equatable, Sendable {

    /// The first sitting in the library.
    case firstSitting
    /// The streak reached a round number today.
    case streak(Int)
    /// Back after three days or more without an answer.
    case comeback
    /// Every card met before was remembered, in a sitting of at least
    /// `rememberedAllAtLeast` of them.
    case rememberedAll(Int)

    static let milestones = [3, 7, 14, 30, 50, 100, 150, 200, 250, 300, 365]

    /// A streak worth a word: one of `milestones`, then every hundred.
    static func isMilestone(_ days: Int) -> Bool {
        milestones.contains(days) || (days > 365 && days % 100 == 0)
    }

    /// Fewer cards, all remembered, is an ordinary good day.
    static let rememberedAllAtLeast = 20

    /// At least this many days between two "all remembered" lines.
    static let rememberedAllEvery = 7

    /// Three empty days between the last answer and today.
    static let comebackAfter = 4

    /// The occasion a sitting gives, the weightiest first; `nil` on an
    /// ordinary day. Practice speaks only of the streak.
    static func occasion(for summary: SittingSummary) -> SittingCheer? {
        guard summary.answered > 0 else { return nil }
        let milestone = summary.opensDay && isMilestone(summary.streak) ? SittingCheer.streak(summary.streak) : nil
        if summary.isPractice { return milestone }
        if summary.isFirstEver { return .firstSitting }
        if let milestone { return milestone }
        if summary.opensDay, let gap = summary.daysSinceLastStudied, gap >= comebackAfter { return .comeback }
        if summary.rememberedAll, summary.reviewed >= rememberedAllAtLeast { return .rememberedAll(summary.reviewed) }
        return nil
    }

    /// What was said, and when, so the measure holds across sittings: one line
    /// a day, "all remembered" at most once a week, and never the same words
    /// twice in a row.
    struct Memory: Codable, Equatable, Sendable {
        var lastDay: Date?
        var lastRememberedAll: Date?
        var lastVariant: [String: Int] = [:]
    }

    /// The line for a finished sitting, if the measure allows one, and the
    /// memory as it is after saying it.
    static func line(
        for summary: SittingSummary,
        memory: Memory,
        asOf date: Date,
        calendar: Calendar = .current
    ) -> (line: String, memory: Memory)? {
        guard let occasion = occasion(for: summary) else { return nil }
        if let last = memory.lastDay, calendar.isDate(last, inSameDayAs: date) { return nil }
        if case .rememberedAll = occasion, let last = memory.lastRememberedAll,
           let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: date)).day,
           days < rememberedAllEvery {
            return nil
        }

        let lines = occasion.lines
        let variant = ((memory.lastVariant[occasion.kind] ?? -1) + 1) % lines.count
        var next = memory
        next.lastDay = date
        next.lastVariant[occasion.kind] = variant
        if case .rememberedAll = occasion { next.lastRememberedAll = date }
        return (lines[variant], next)
    }

    /// The name the memory keeps a variant under.
    var kind: String {
        switch self {
        case .firstSitting: "first"
        case .streak: "streak"
        case .comeback: "comeback"
        case .rememberedAll: "rememberedAll"
        }
    }

    /// Short and plain: a fact said warmly, never "Great job!".
    var lines: [String] {
        switch self {
        case .firstSitting:
            return [String(localized: "Your first session. See you tomorrow.")]
        case .streak(let days):
            switch days {
            case 3: return [String(localized: "Three days in a row."), String(localized: "Three days running.")]
            case 7: return [String(localized: "A whole week in a row."), String(localized: "Seven days running.")]
            case 14: return [String(localized: "Two weeks in a row."), String(localized: "Fourteen days running.")]
            case 365: return [String(localized: "A whole year in a row."), String(localized: "365 days running.")]
            default: return [String(localized: "\(days) days in a row."), String(localized: "\(days) days running.")]
            }
        case .comeback:
            return [
                String(localized: "Good to see you back."),
                String(localized: "Welcome back."),
                String(localized: "Back again. Nice."),
            ]
        case .rememberedAll(let count):
            return [
                String(localized: "All \(count) remembered."),
                String(localized: "\(count) of \(count). Not one slip."),
                String(localized: "Every one of the \(count)."),
            ]
        }
    }
}
