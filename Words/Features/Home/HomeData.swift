import Foundation

/// Everything the Home screen says about the library, worked out in one go.
///
/// The screen's body runs every half minute and after every change to the
/// library, and used to ask the whole history again for each block it drew — the
/// hard words up to seven times over (A-038). Here every figure is worked out
/// together, from one count of the history by day, and kept until the library
/// or the clock moves on.
final class HomeData {

    struct Key: Equatable {
        var revision: Int
        var profileID: UUID
        var now: Date
        var calendar: Calendar
    }

    struct Snapshot {
        var counts: StudyCounts
        var tomorrow: DailyPlan
        var streak: StreakStatus
        var activity: [ActivityDay]
        var difficult: [DifficultWord]
        /// Whether the across-languages block is worth showing, and if so what
        /// it says. Empty when it is not.
        var totals: [LanguageTotals]
    }

    /// The span of the activity calendar: a year, which is the span this shape
    /// is read in.
    static let activityDays = 53 * 7

    /// How many hard words the screen lists.
    static let difficultLimit = 5

    private let memo = Memo<Key, Snapshot>()

    var computations: Int { memo.computations }

    /// - Parameter counts: the language's counts when the caller already has
    ///   them — the sidebar's `LibraryStore.deckCounts`, the same figures —
    ///   so the screen does not count the words a second time (stage 25c).
    func snapshot(in library: Library, revision: Int, profile: LanguageProfile, now: Date, counts: StudyCounts? = nil, calendar: Calendar = .current) -> Snapshot {
        let key = Key(revision: revision, profileID: profile.id, now: now, calendar: calendar)
        return memo.value(for: key) {
            Self.snapshot(in: library, profile: profile, now: now, counts: counts, calendar: calendar)
        }
    }

    static func snapshot(in library: Library, profile: LanguageProfile, now: Date, counts: StudyCounts? = nil, calendar: Calendar = .current) -> Snapshot {
        let tally = ReviewTally(reviews: library.reviews, calendar: calendar)
        let showsLanguages = Insights.studiedLanguageCount(profiles: library.profiles, tally: tally) >= 2

        return Snapshot(
            counts: counts ?? library.counts(for: profile.id, asOf: now, calendar: calendar),
            tomorrow: Insights.tomorrow(profile: profile, entries: library.entries, asOf: now, calendar: calendar),
            streak: Streak.status(tally: tally, freezes: library.streakFreezes, asOf: now, calendar: calendar),
            activity: Insights.activity(tally: tally, profileID: profile.id, days: activityDays, asOf: now, calendar: calendar),
            difficult: Insights.difficult(entries: library.entries, profileID: profile.id, limit: difficultLimit),
            totals: showsLanguages
                ? Insights.totals(profiles: library.profiles, entries: library.entries, tally: tally, extras: library.extras, asOf: now, calendar: calendar)
                : []
        )
    }
}
