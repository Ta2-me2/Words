import Foundation

/// Everything the Statistics screen says, worked out in one go.
///
/// The screen's body runs every half minute and after every answer, and used to
/// walk the history again for each figure — the summary twice, then the
/// calendar, the grades and three retention figures (A-039). Here they are
/// worked out together, the day-by-day ones from one count of the history, and
/// kept until the library or the clock moves on.
final class StatisticsData {

    struct Key: Equatable {
        var revision: Int
        var profileID: UUID
        var now: Date
        var calendar: Calendar
    }

    struct Snapshot {
        var summary: ProfileSummary
        var reviewsPerDay: [ActivityDay]
        var forecast: [ForecastDay]
        var grades: [GradeCount]
        var remembering: Remembering
    }

    /// What the "Remembering" block says. The bands and the words known on
    /// sight are only worked out when the block has a headline to show.
    struct Remembering {
        var periods: [RetentionPeriod]
        var bands: [RetentionBand]
        var declaredKnown: DeclaredKnown
        var headline: RetentionPeriod? { TrueRetention.headline(periods) }
    }

    static let reviewDays = 30
    static let forecastDays = 14

    private let memo = Memo<Key, Snapshot>()

    var computations: Int { memo.computations }

    func snapshot(in library: Library, revision: Int, profileID: UUID, now: Date, calendar: Calendar = .current) -> Snapshot {
        let key = Key(revision: revision, profileID: profileID, now: now, calendar: calendar)
        return memo.value(for: key) {
            Self.snapshot(in: library, profileID: profileID, now: now, calendar: calendar)
        }
    }

    static func snapshot(in library: Library, profileID: UUID, now: Date, calendar: Calendar = .current) -> Snapshot {
        let tally = ReviewTally(reviews: library.reviews, calendar: calendar)
        let periods = TrueRetention.periods(reviews: library.reviews, profileID: profileID, asOf: now, calendar: calendar)
        let judged = TrueRetention.headline(periods)?.all.share != nil

        return Snapshot(
            summary: Insights.summary(entries: library.entries, tally: tally, profileID: profileID, asOf: now, calendar: calendar),
            reviewsPerDay: Insights.activity(tally: tally, profileID: profileID, days: reviewDays, asOf: now, calendar: calendar),
            forecast: Insights.forecast(entries: library.entries, profileID: profileID, days: forecastDays, asOf: now, calendar: calendar),
            grades: Insights.grades(reviews: library.reviews, profileID: profileID),
            remembering: Remembering(
                periods: periods,
                bands: judged ? TrueRetention.bands(reviews: library.reviews, profileID: profileID) : [],
                declaredKnown: judged ? TrueRetention.declaredKnown(reviews: library.reviews, profileID: profileID) : DeclaredKnown()
            )
        )
    }
}
