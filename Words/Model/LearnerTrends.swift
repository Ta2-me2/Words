import Foundation

nonisolated enum DayPart: String, Sendable, CaseIterable {
    case morning, afternoon, evening, night

    init(hour: Int) {
        switch hour {
        case 5...11: self = .morning
        case 12...16: self = .afternoon
        case 17...21: self = .evening
        default: self = .night
        }
    }
}

/// What the study history says about the learner, worked out when a chat is
/// opened and never kept (DECISIONS п. 144).
nonisolated struct LearnerTrends: Hashable, Sendable {
    /// As the learner reads them.
    var hardWords: [String]
    var minutesLastWeek: Int
    var daysLastWeek: Int
    var usualTime: DayPart?

    static let empty = LearnerTrends(hardWords: [], minutesLastWeek: 0, daysLastWeek: 0, usualTime: nil)

    var isEmpty: Bool { self == .empty }

    static let hardWordLimit = 5
    static let minimumForgets = 2
    static let minimumForUsualTime = 10
}

nonisolated extension LearnerTrends {
    static func make(
        library: Library,
        profile: LanguageProfile,
        asOf now: Date,
        calendar: Calendar = .current
    ) -> LearnerTrends {
        let reviews = library.reviews.filter { $0.profileID == profile.id && !$0.isPractice }
        let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        let month = reviews.filter { $0.reviewedAt > monthAgo && $0.reviewedAt <= now }

        var forgotten: [UUID: Int] = [:]
        for review in month where review.grade == .again {
            forgotten[review.entryID, default: 0] += 1
        }
        let hard = forgotten
            .filter { $0.value >= minimumForgets }
            .compactMap { id, count -> (Entry, Int)? in
                library.entry(id: id).map { ($0, count) }
            }
            .sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.term.localizedStandardCompare($1.0.term) == .orderedAscending
            }
            .prefix(hardWordLimit)
            .map { $0.0.displayTerm(in: profile) }

        let weekStart = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        let week = reviews.filter { $0.reviewedAt >= weekStart && $0.reviewedAt <= now }
        let seconds = week.reduce(0.0) { $0 + ($1.seconds ?? 0) }
        let days = Set(week.map { calendar.startOfDay(for: $0.reviewedAt) }).count

        var usual: DayPart?
        if month.count >= minimumForUsualTime {
            var counts: [DayPart: Int] = [:]
            for review in month {
                counts[DayPart(hour: calendar.component(.hour, from: review.reviewedAt)), default: 0] += 1
            }
            // `allCases` is in the order ties are broken in.
            usual = DayPart.allCases.reduce(nil as DayPart?) { best, part in
                guard let best else { return counts[part] != nil ? part : nil }
                return (counts[part] ?? 0) > (counts[best] ?? 0) ? part : best
            }
        }

        return LearnerTrends(
            hardWords: Array(hard),
            minutesLastWeek: Int(seconds / 60),
            daysLastWeek: days,
            usualTime: usual
        )
    }
}
