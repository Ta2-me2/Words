import Foundation

/// What the Library screen works out from the whole library: the rows of the
/// table, and the three figures its toolbar and subtitle quote.
///
/// Kept apart from the view so that it is the same code under the checks, and
/// so that a click on a row — which changes only the selection — cannot cost a
/// pass over every word (A-037). The view asks every time its body runs; each
/// answer is worked out when what it depends on has changed and handed back
/// otherwise.
final class LibraryTable {

    /// Everything the rows depend on. The selection is not among them.
    struct RowsKey: Equatable {
        var revision: Int
        var profileID: UUID
        var deckID: UUID?
        var search: String
        var sort: WordSort
        var now: Date
        var hasVoice: Bool
    }

    struct SummaryKey: Equatable {
        var revision: Int
        var profileID: UUID
        var deckID: UUID?
        var now: Date
    }

    /// The figures the toolbar and the subtitle quote.
    struct Summary: Equatable {
        var counts: StudyCounts
        /// Cards answered today, that practice could go over again.
        var practice: Int
        /// Words without an example sentence, which the companion could write.
        var missingExamples: Int
    }

    private let rowsMemo = Memo<RowsKey, [WordRow]>()
    private let summaryMemo = Memo<SummaryKey, Summary>()

    var rowComputations: Int { rowsMemo.computations }
    var summaryComputations: Int { summaryMemo.computations }

    func rows(
        in library: Library,
        revision: Int,
        profile: LanguageProfile,
        deckID: UUID?,
        search: String,
        sort: WordSort,
        now: Date,
        hasVoice: Bool
    ) -> [WordRow] {
        let key = RowsKey(revision: revision, profileID: profile.id, deckID: deckID, search: search, sort: sort, now: now, hasVoice: hasVoice)
        return rowsMemo.value(for: key) {
            Self.rows(in: library, profile: profile, deckID: deckID, search: search, sort: sort, now: now, hasVoice: hasVoice)
        }
    }

    func summary(
        in library: Library,
        revision: Int,
        profileID: UUID,
        deckID: UUID?,
        now: Date
    ) -> Summary {
        let key = SummaryKey(revision: revision, profileID: profileID, deckID: deckID, now: now)
        return summaryMemo.value(for: key) {
            Self.summary(in: library, profileID: profileID, deckID: deckID, now: now)
        }
    }

    /// The table, in the order it was asked to be in.
    ///
    /// The order the words are gathered in does not matter: `WordRow.sorted`
    /// settles every tie by word and then by identity, so it is a total order.
    static func rows(
        in library: Library,
        profile: LanguageProfile,
        deckID: UUID?,
        search: String,
        sort: WordSort,
        now: Date,
        hasVoice: Bool,
        calendar: Calendar = .current
    ) -> [WordRow] {
        // "Germany › A1" rather than "A1": in a table showing all of Germany,
        // which subdeck a word is in is the whole point of the column.
        let decks = Dictionary(
            library.decks(in: profile.id).map { ($0.id, library.path(of: $0)) },
            uniquingKeysWith: { first, _ in first }
        )
        let scope = library.scope(forDeck: deckID)

        let rows = library.entries
            .filter { $0.profileID == profile.id && (scope?.contains($0) ?? true) && $0.matches(search) }
            .map {
                WordRow(
                    entry: $0,
                    profile: profile,
                    now: now,
                    deckName: $0.deckID.flatMap { decks[$0] },
                    hasVoice: hasVoice,
                    calendar: calendar
                )
            }
        return WordRow.sorted(rows, by: sort)
    }

    static func summary(in library: Library, profileID: UUID, deckID: UUID?, now: Date) -> Summary {
        Summary(
            counts: library.counts(for: profileID, deckID: deckID, asOf: now),
            practice: library.practiceQueue(for: profileID, deckID: deckID, asOf: now).count,
            missingExamples: library.entriesWithoutExamples(in: profileID, deckID: deckID).count
        )
    }
}
