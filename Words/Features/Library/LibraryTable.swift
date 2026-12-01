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

    /// Everything the built rows depend on. Neither the selection, nor the
    /// search, nor the clock is among them: a letter typed filters the rows
    /// already built, and the Due column is put into words by the cells on
    /// screen (stage 25c).
    struct RowsKey: Equatable {
        var revision: Int
        var profileID: UUID
        var deckID: UUID?
        var sort: WordSort
        var hasVoice: Bool
    }

    struct FoundKey: Equatable {
        var rows: RowsKey
        var search: String
        var hardOnly: Bool
    }

    struct ExamplesKey: Equatable {
        var revision: Int
        var profileID: UUID
        var deckID: UUID?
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
    private let foundMemo = Memo<FoundKey, [WordRow]>()
    private let examplesMemo = Memo<ExamplesKey, Int>()

    var rowComputations: Int { rowsMemo.computations }
    var searchComputations: Int { foundMemo.computations }

    func rows(
        in library: Library,
        revision: Int,
        profile: LanguageProfile,
        deckID: UUID?,
        search: String,
        sort: WordSort,
        hasVoice: Bool,
        hardOnly: Bool = false
    ) -> [WordRow] {
        let key = RowsKey(revision: revision, profileID: profile.id, deckID: deckID, sort: sort, hasVoice: hasVoice)
        let all = rowsMemo.value(for: key) {
            Self.rows(in: library, profile: profile, deckID: deckID, search: "", sort: sort, hasVoice: hasVoice)
        }
        guard hardOnly || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return all }
        return foundMemo.value(for: FoundKey(rows: key, search: search, hardOnly: hardOnly)) {
            all.filter { (!hardOnly || $0.isDifficult) && $0.matches(search) }
        }
    }

    /// The toolbar's figures. The counts and the practice are the ones the
    /// sidebar and the Study menu already keep (`LibraryStore.deckCounts`,
    /// `studyMenuFigures`), handed in; only the words without an example are
    /// counted here, and they do not move with the clock.
    func summary(
        in library: Library,
        revision: Int,
        profileID: UUID,
        deckID: UUID?,
        counts: StudyCounts,
        practice: Int
    ) -> Summary {
        let missing = examplesMemo.value(for: ExamplesKey(revision: revision, profileID: profileID, deckID: deckID)) {
            library.entriesWithoutExamples(in: profileID, deckID: deckID).count
        }
        return Summary(counts: counts, practice: practice, missingExamples: missing)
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
        hasVoice: Bool
    ) -> [WordRow] {
        // "Germany › A1" rather than "A1": in a table showing all of Germany,
        // which subdeck a word is in is the whole point of the column.
        let decks = Dictionary(
            library.decks(in: profile.id).map { ($0.id, library.path(of: $0)) },
            uniquingKeysWith: { first, _ in first }
        )
        let scope = library.scope(forDeck: deckID)
        // A fact about the language, asked once rather than once a row.
        let readsRightToLeft = LanguageCatalog.isRightToLeft(profile.learningCode)

        var rows: [WordRow] = []
        for entry in library.entries where entry.profileID == profile.id && (scope?.contains(entry) ?? true) {
            let row = WordRow(
                entry: entry,
                profile: profile,
                deckName: entry.deckID.flatMap { decks[$0] },
                hasVoice: hasVoice,
                readsRightToLeft: readsRightToLeft
            )
            if row.matches(search) { rows.append(row) }
        }
        return WordRow.sorted(rows, by: sort)
    }
}
