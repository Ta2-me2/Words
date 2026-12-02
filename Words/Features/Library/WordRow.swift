import Foundation

/// One line of the vocabulary table.
///
/// A flattened copy rather than the word itself, so the table can sort on plain
/// comparable values and does not have to reach into a card's schedule to draw
/// a row.
nonisolated struct WordRow: Identifiable, Hashable {
    let id: UUID
    let term: String
    let meaning: String
    let note: String

    /// Empty when the word is not filed under a deck, so the column sorts the
    /// unfiled words together instead of scattering them.
    let deckName: String

    /// What the word's language shows for its gender, where it shows
    /// anything: an article for German, a short label for Russian. Drawn
    /// beside the term and never sorted on.
    let mark: String

    /// The term with its mark in front, for the tooltip. Built here because
    /// an elided article joins its word with no space between them.
    let markedTerm: String

    /// Whether the mark runs straight into the word — *l'eau* — so the row
    /// can close the gap it leaves between the two labels.
    let markJoins: Bool

    /// Whether this word's language is read right to left, so the row puts the
    /// word at the right-hand edge with its mark after it.
    let readsRightToLeft: Bool

    /// How the word can be heard.
    let audio: AudioAvailability

    /// The example sentence, trimmed; empty when there is none.
    let example: String

    /// Whether the example can be heard: its own recording, or the voice
    /// reading its text.
    let exampleAudible: Bool

    /// Whether it is heard from a recording rather than the voice.
    let exampleHasClip: Bool

    /// Nothing, then the system voice, then a recording of its own — so sorting
    /// on the column gathers the words still waiting to be recorded.
    let audioOrder: Int

    /// Whether the learner drew something for it.
    let hasAssociation: Bool

    /// Whether it carries a photograph instead.
    let hasPicture: Bool

    /// Nothing, then a drawing, then a photo — so sorting on the column gathers
    /// the words that already have a picture of either kind.
    let associationOrder: Int

    let stageTitle: String
    let stageSymbol: String

    /// New first, then the stages in the order a word passes through them.
    let stageOrder: Int

    /// Words with no schedule sort to the end: they are not waiting for
    /// anything, they have simply not started.
    let dueSort: Date

    /// When the word is next wanted; `nil` for a word not started. Put into
    /// words by the cell, for the rows on screen and at the time on the clock
    /// (`dueText(now:)`): said for every row here, it was most of what
    /// building a table of 20 000 words cost, and had to be said again every
    /// half minute (stage 25c).
    let dueDate: Date?

    /// Whether it is one of the words Home calls hard to remember.
    let isDifficult: Bool

    /// What a search looks through (`Entry.searchableText`), so a letter typed
    /// filters the rows already built instead of building them again.
    let searchText: String

    init(
        entry: Entry,
        profile: LanguageProfile,
        deckName: String? = nil,
        hasVoice: Bool = false,
        readsRightToLeft: Bool? = nil
    ) {
        id = entry.id
        term = entry.term
        let genderMark = entry.genderMark(in: profile)
        mark = genderMark?.text ?? ""
        markedTerm = genderMark?.phrase(with: entry.term) ?? entry.term
        markJoins = genderMark?.spacer.isEmpty == true
        self.readsRightToLeft = readsRightToLeft ?? LanguageCatalog.isRightToLeft(profile.learningCode)
        meaning = entry.meaning
        note = entry.note
        self.deckName = deckName ?? ""

        audio = entry.audioAvailability(hasVoice: hasVoice)
        switch audio {
        case .none: audioOrder = 0
        case .voice: audioOrder = 1
        case .clip: audioOrder = 2
        }

        example = entry.example.trimmingCharacters(in: .whitespacesAndNewlines)
        exampleHasClip = entry.exampleAudio != nil
        exampleAudible = exampleHasClip || (hasVoice && !example.isEmpty)

        hasAssociation = entry.hasAssociation
        hasPicture = entry.picture != nil
        associationOrder = hasPicture ? 2 : (hasAssociation ? 1 : 0)

        let state = entry.recognitionCard?.scheduling ?? SchedulingState()
        stageTitle = state.stage.title
        stageSymbol = state.stage.symbol

        switch state.stage {
        case .new: stageOrder = 0
        case .learning: stageOrder = 1
        case .relearning: stageOrder = 2
        case .review: stageOrder = 3
        }

        if state.stage == .new {
            dueSort = .distantFuture
            dueDate = nil
        } else {
            // A started card with no date is ready whenever now is: it sorts
            // first, before every date, and its column shows a dash as before.
            dueSort = state.dueDate ?? .distantPast
            dueDate = state.dueDate
        }
        isDifficult = Insights.isDifficult(entry)
        searchText = entry.searchableText
    }

    /// The Due column: "Ready", "Tomorrow", "Thursday", or a dash for a word
    /// not started.
    func dueText(now: Date, calendar: Calendar = .current) -> String {
        guard let dueDate else { return "—" }
        return DueText.describe(dueDate, now: now, calendar: calendar)
    }

    /// Whether a search finds this row: the same test as `Entry.matches`.
    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return searchText.localizedCaseInsensitiveContains(trimmed)
    }
}

/// The columns of the vocabulary table, each of which can order it.
nonisolated enum WordColumn: String, CaseIterable, Identifiable, Sendable {
    case word
    case meaning
    case deck
    case audio
    case drawing
    case stage
    case due

    var id: String { rawValue }

    var title: String {
        switch self {
        case .word: String(localized: "Word")
        case .meaning: String(localized: "Meaning")
        case .deck: String(localized: "Deck")
        case .audio: String(localized: "Audio")
        case .drawing: String(localized: "Drawing")
        case .stage: String(localized: "Stage")
        case .due: String(localized: "Due")
        }
    }
}

/// How the table is ordered: by one column, one way.
nonisolated struct WordSort: Hashable, Sendable {
    var column: WordColumn = .due
    var ascending = true
}

extension WordRow {

    /// Rows in a table's order. Rows that tie on the column keep a fixed order
    /// among themselves — by word, then by identity — so that a table sorted
    /// by stage does not shuffle its rows every time a word is edited.
    nonisolated static func sorted(_ rows: [WordRow], by sort: WordSort) -> [WordRow] {
        rows.sorted { first, second in
            let order = compare(first, second, on: sort.column)
            if order != .orderedSame {
                return sort.ascending ? order == .orderedAscending : order == .orderedDescending
            }
            let byWord = first.term.localizedStandardCompare(second.term)
            if byWord != .orderedSame { return byWord == .orderedAscending }
            return first.id.uuidString < second.id.uuidString
        }
    }

    nonisolated private static func compare(_ first: WordRow, _ second: WordRow, on column: WordColumn) -> ComparisonResult {
        switch column {
        case .word: first.term.localizedStandardCompare(second.term)
        case .meaning: first.meaning.localizedStandardCompare(second.meaning)
        case .deck: first.deckName.localizedStandardCompare(second.deckName)
        case .audio: order(first.audioOrder, second.audioOrder)
        case .drawing: order(first.associationOrder, second.associationOrder)
        case .stage: order(first.stageOrder, second.stageOrder)
        case .due: order(first.dueSort, second.dueSort)
        }
    }

    nonisolated private static func order<Value: Comparable>(_ first: Value, _ second: Value) -> ComparisonResult {
        first < second ? .orderedAscending : (first > second ? .orderedDescending : .orderedSame)
    }
}
