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
        /// The history by day, for the pages of the calendar and the days of a
        /// week that is over.
        var tally: ReviewTally
        var difficult: [DifficultWord]
        /// Whether the across-languages block is worth showing, and if so what
        /// it says. Empty when it is not.
        var totals: [LanguageTotals]
        var panels: Panels
    }

    /// Which of the blocks about the past are shown. None of them before there
    /// is a past: a new person's first screen was more than half dashes, "0
    /// days" and a year of empty squares (П-002, DECISIONS 216).
    struct Panels: Equatable {
        /// This Week: from the first answer anywhere in the library, because
        /// the streak it leads with is the library's, not the language's — a
        /// second language must not start without it.
        var week: Bool
        /// Activity: from the first answer in this language, the only one its
        /// squares count. Practice is not counted there, so not here either.
        var activity: Bool

        init(tally: ReviewTally, profileID: UUID) {
            week = !tally.studiedDays.isEmpty
            activity = !(tally.days[profileID]?.isEmpty ?? true)
        }
    }

    /// The span of the activity calendar: a year, which is the span this shape
    /// is read in.
    static let activityDays = 53 * 7

    /// How many hard words the screen lists.
    static let difficultLimit = 5

    private let memo = Memo<Key, Snapshot>()

    /// The weeks stand on the history alone, not on the time it is.
    private struct StudyKey: Equatable {
        var revision: Int
        var profileID: UUID
        var calendar: Calendar
    }

    private let studyMemo = Memo<StudyKey, StudyTally>()

    func study(in library: Library, revision: Int, profileID: UUID, calendar: Calendar = .current) -> StudyTally {
        studyMemo.value(for: StudyKey(revision: revision, profileID: profileID, calendar: calendar)) {
            StudyTally(reviews: library.reviews, profileID: profileID, calendar: calendar)
        }
    }

    /// A page of the activity calendar: 0 ends today, each further one ends
    /// where the one before it began. `nil` before the first answer.
    static func activity(page: Int, tally: ReviewTally, profileID: UUID, asOf now: Date) -> [ActivityDay]? {
        let calendar = tally.calendar
        let today = calendar.startOfDay(for: now)
        guard page > 0 else {
            return Insights.activity(tally: tally, profileID: profileID, days: activityDays, asOf: now, calendar: calendar)
        }
        guard let end = calendar.date(byAdding: .day, value: -page * activityDays, to: today),
              let first = tally.days[profileID]?.keys.min(), first <= end
        else { return nil }
        return Insights.activity(tally: tally, profileID: profileID, days: activityDays, asOf: end, calendar: calendar)
    }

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
            tally: tally,
            difficult: Insights.difficult(entries: library.entries, profileID: profile.id, limit: difficultLimit),
            totals: showsLanguages
                ? Insights.totals(profiles: library.profiles, entries: library.entries, tally: tally, extras: library.extras, asOf: now, calendar: calendar)
                : [],
            panels: Panels(tally: tally, profileID: profile.id)
        )
    }
}
