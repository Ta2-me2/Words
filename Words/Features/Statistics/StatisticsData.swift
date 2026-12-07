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
        /// Every day with an answer, and every day with a card due: what the
        /// two charts take their pages from.
        var reviews: [Date: Int]
        var due: [Date: Int]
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

    /// The spans offered; the first is the one shown.
    static let reviewSpans: [ChartPage.Span] = [.days(30), .days(90), .all]
    static let forecastSpans: [ChartPage.Span] = [.days(14), .days(30), .all]

    private let memo = Memo<Key, Snapshot>()

    var computations: Int { memo.computations }

    /// What the screen offers while it has nothing to count: the next step
    /// instead of a dead end (Д-017, DECISIONS 216). `nil` once the language has
    /// an answer — from then on the page is the statistics.
    ///
    /// Words without answers do not make a page either: every chart would be
    /// zeros, and the caption "after your first reviews" is then simply true.
    enum Blank: Equatable {
        case addWords
        case startReview
        /// Words, no answers, and nothing asked of today: no button.
        case waiting

        init?(summary: ProfileSummary, counts: StudyCounts) {
            if summary.words == 0 {
                self = .addWords
            } else if summary.reviews > 0 {
                return nil
            } else {
                self = counts.isEmpty ? .waiting : .startReview
            }
        }
    }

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
            reviews: tally.answers(profileID: profileID),
            due: Insights.due(entries: library.entries, profileID: profileID, asOf: now, calendar: calendar),
            grades: Insights.grades(reviews: library.reviews, profileID: profileID),
            remembering: Remembering(
                periods: periods,
                bands: judged ? TrueRetention.bands(reviews: library.reviews, profileID: profileID) : [],
                declaredKnown: judged ? TrueRetention.declaredKnown(reviews: library.reviews, profileID: profileID) : DeclaredKnown()
            )
        )
    }
}
