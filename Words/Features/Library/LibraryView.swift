import AppKit
import SwiftUI

/// Every word in the language, or in one deck of it.
///
/// A table rather than a list of cards: a vocabulary is columns of comparable
/// facts, and sorting by when a word is next due is the fastest way to see what
/// the week looks like.
struct LibraryView: View {
    let profile: LanguageProfile
    let deck: Deck?

    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AppClock.self) private var clock
    @Environment(AIHub.self) private var ai
    private let speaker = Speaker.shared

    @State private var selection: Set<UUID> = []

    /// The word whose board is open. A sheet of the Library's own rather than
    /// a route through the window: drawing is a thing you do to a row.
    @State private var drawingFor: Entry?

    @State private var sort = WordSort()

    /// The rows and figures drawn from the whole library. Worked out when the
    /// library, the search, the sort or the clock changes — not when a row is
    /// merely selected (A-037).
    @State private var table = LibraryTable()

    /// A deletion or a restart waiting for the learner's yes (A-036).
    @State private var asking: WordActionRequest?

    /// The words the companion has been asked to write examples for, while it
    /// is being asked. A sheet, like drawing: a run with an end, over the list
    /// it is filling in.
    @State private var writingFor: SentenceScope?
    /// Why Write Examples from the menu bar cannot run here, while it is said.
    @State private var examplesRefusal: String?

    /// Which words a run is over: everything in view, or what was selected.
    private struct SentenceScope: Identifiable {
        let id = UUID()
        let only: Set<UUID>?
    }

    var body: some View {
        @Bindable var router = router

        content
            .navigationTitle(deck.map { Text($0.displayName) } ?? Text(AppSection.library.title))
            .navigationSubtitle(subtitle)
            .searchable(text: $router.searchText, placement: .toolbar, prompt: "Search words")
            .toolbar {
                ToolbarItem(id: "library.study") {
                    Menu {
                        StudyMenuContent(profile: profile, deck: deck, store: store, router: router, clock: clock)
                    } label: {
                        // Words beside the symbol: ▶ by the Audio column reads
                        // as "play" (Д-016).
                        Label("Study", systemImage: "play.fill")
                            .labelStyle(.titleAndIcon)
                    } primaryAction: {
                        router.startStudy(deckID: deck?.id)
                    }
                    .help(deck == nil ? "Review this language" : "Review this deck")
                    .disabled(counts.total == 0 && practiceCount == 0)
                }

                ToolbarItem(id: "library.examples") {
                    Button {
                        writingFor = SentenceScope(only: hardWithoutExamples)
                    } label: {
                        Label("Write Examples", systemImage: "sparkles")
                            .labelStyle(.titleAndIcon)
                    }
                    .help(examplesHelp)
                    .disabled(!canWriteExamples)
                }

                ToolbarItem(id: "library.deck") {
                    Button("New Deck", systemImage: "rectangle.stack.badge.plus") { router.newDeck() }
                        .help("Make a deck in this language")
                }

                ToolbarItem(id: "library.add") {
                    Button("Add Words", systemImage: "plus") { router.newWord() }
                        .help("Add words")
                }
            }
            .onChange(of: profile.id) { reset() }
            .onChange(of: deck?.id) { reset() }
            .onChange(of: router.showsHardWords) { selection = [] }
            .sheet(item: $writingFor) { scope in
                MakeSentencesView(profile: profile, deckID: deck?.id, only: scope.only)
            }
            // File → Write Examples… (Д-031). The menu cannot see the
            // companion, so a run that cannot happen says why here, in the
            // words of the button's tooltip.
            .onChange(of: router.command, initial: true) {
                guard router.command == .writeExamples else { return }
                router.command = nil
                if canWriteExamples {
                    writingFor = SentenceScope(only: hardWithoutExamples)
                } else {
                    examplesRefusal = examplesHelp
                }
            }
            .alert(
                "Can’t Write Examples",
                isPresented: .init(get: { examplesRefusal != nil }, set: { if !$0 { examplesRefusal = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(examplesRefusal ?? "")
            }
            .wordActionDialog($asking)
    }

    // MARK: - Examples

    /// How many words in view have no example sentence yet — the count the
    /// companion would be asked to fill in.
    private var missingExamples: Int {
        hardWithoutExamples?.count ?? summary.missingExamples
    }

    /// The hard words without an example while only those are shown, so that a
    /// run over "everything in view" stays within it; `nil` otherwise.
    private var hardWithoutExamples: Set<UUID>? {
        guard router.showsHardWords else { return nil }
        return Set(store.library.entriesWithoutExamples(in: profile.id, deckID: deck?.id)
            .filter(Insights.isDifficult)
            .map(\.id))
    }

    private var canWriteExamples: Bool {
        missingExamples > 0 && companionProblem == nil
    }

    private var companionProblem: String? {
        AIText.problem(ai.engine.readiness)
    }

    private var examplesHelp: String {
        if let problem = companionProblem { return problem }
        let missing = missingExamples
        guard missing > 0 else {
            return deck == nil
                ? String(localized: "Every word in this language already has an example.")
                : String(localized: "Every word in this deck already has an example.")
        }
        let name = ai.engine.name
        return String(localized: "\(name) writes an example and its translation for the \(missing) words here that have none")
    }

    private func reset() {
        router.searchText = ""
        selection = []
    }

    private var summary: LibraryTable.Summary {
        table.summary(
            in: store.library,
            revision: store.revision,
            profileID: profile.id,
            deckID: deck?.id,
            counts: store.deckCounts(for: profile.id, asOf: clock.now).counts(forDeck: deck?.id),
            practice: store.studyMenuFigures(for: profile.id, deckID: deck?.id, asOf: clock.now).practice
        )
    }

    private var counts: StudyCounts {
        summary.counts
    }

    /// Whether there is anything to go over again, which is the other reason
    /// the Study button might be worth pressing.
    private var practiceCount: Int {
        summary.practice
    }

    /// The line under the title carries the two facts a word list owes its
    /// owner: how much there is, and how much of it is waiting.
    private var subtitle: String {
        // Only the hard words are listed, so only they are counted.
        if router.showsHardWords { return String(localized: "\(rows.count) words") }
        let counts = counts
        var parts = [String(localized: "\(counts.words) words")]
        if counts.total > 0 { parts.append(String(localized: "\(counts.total) ready")) }
        // A subdeck's title is only its own name; the deck it sits in is said
        // underneath, so "A1" is never read without knowing which.
        if let parent = store.library.deck(id: deck?.parentID) {
            parts.insert(String(localized: "in \(parent.displayName)"), at: 0)
        }
        return parts.joined(separator: " · ")
    }

    /// Whether this language has a voice at all, which decides what the Audio
    /// column can promise.
    private var hasVoice: Bool {
        Speaker.voice(for: profile) != nil
    }

    private var rows: [WordRow] {
        table.rows(
            in: store.library,
            revision: store.revision,
            profile: profile,
            deckID: deck?.id,
            search: router.searchText,
            sort: sort,
            // Asked once for the whole table: whether the language has a voice
            // is a fact about the language, not about the word.
            hasVoice: hasVoice,
            hardOnly: router.showsHardWords
        )
    }

    private var content: some View {
        VStack(spacing: 0) {
            if router.showsHardWords { hardWordsBar }
            list
        }
    }

    /// Says that this is not the whole Library, and is the way back to it.
    private var hardWordsBar: some View {
        HStack(spacing: 8) {
            Text("Hard to Remember")
                .font(.callout.weight(.semibold))
            Text("Words you have forgotten at least once")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Show All Words") { router.showAllWords() }
                .controlSize(.small)
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var list: some View {
        let rows = rows

        if rows.isEmpty {
            if router.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if router.showsHardWords {
                    // The last of them was deleted or started again.
                    LibraryEmptyState(
                        title: "Nothing Hard to Remember",
                        message: "Words you forget in a review are listed here.",
                        symbol: "checkmark.circle",
                        actionTitle: "Show All Words"
                    ) {
                        router.showAllWords()
                    }
                } else {
                    LibraryEmptyState(
                        title: deck == nil ? "No Words Yet" : "Nothing in This Deck",
                        message: deck == nil
                            ? "Add a word in \(LanguageCatalog.name(for: profile.learningCode)) and what it means in \(LanguageCatalog.name(for: profile.nativeCode))."
                            : "Add words here, or move some in from the rest of the language.",
                        symbol: deck == nil ? "text.append" : "rectangle.stack",
                        actionTitle: "Add Words"
                    ) {
                        router.newWord()
                    }
                }
            } else {
                // It does not stretch on its own, and without this whatever
                // sits above it is dragged into the middle of the window.
                ContentUnavailableView.search(text: router.searchText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            table(rows)
        }
    }

    private func table(_ rows: [WordRow]) -> some View {
        WordTable(
            rows: rows,
            selection: $selection,
            sort: $sort,
            now: clock.now,
            speakingID: speaker.speakingEntryID,
            speakingExample: speaker.speakingExample,
            play: { speak($0) },
            playExample: { speakExample($0) },
            // Double click, as in a list of files.
            open: { router.editWord($0) },
            delete: { delete($0) },
            menu: { menuItems(for: $0) }
        )
        .sheet(item: $drawingFor) { entry in
            AssociationSheet(
                term: entry.displayTerm(in: profile),
                meaning: entry.meaning,
                existing: entry.association.flatMap { store.associationData(for: $0) }
            ) { data, strokes in
                if strokes == 0 {
                    store.removeAssociation(from: entry.id)
                } else {
                    Task { await store.attachAssociation(data, strokeCount: strokes, to: entry.id) }
                }
            }
        }
    }

    /// What a right click offers, for the words it is about.
    private func menuItems(for ids: Set<UUID>) -> [NSMenuItem] {
        guard !ids.isEmpty else {
            return [
                NSMenuItem.running("Add Words…") { router.newWord() },
                NSMenuItem.running("New Deck…") { router.newDeck() },
            ]
        }

        var items: [NSMenuItem] = []

        if ids.count == 1, let id = ids.first {
            items.append(NSMenuItem.running("Edit Word…") { router.editWord(id) })
            items.append(.separator())

            if let entry = store.library.entry(id: id) {
                if entry.audio != nil {
                    items.append(NSMenuItem.running("Play Recording") { speaker.speak(entry, in: profile, store: store) })
                    items.append(NSMenuItem.running("Remove Recording") { store.removeAudio(from: id) })
                } else if hasVoice {
                    items.append(NSMenuItem.running("Hear It") { speaker.speak(entry, in: profile, store: store) })
                }
                if entry.exampleAudio != nil || (hasVoice && !entry.example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    items.append(NSMenuItem.running("Hear the Example") { speaker.speakExample(entry, in: profile, store: store) })
                }

                if entry.picture != nil {
                    // A word with a photograph has its picture already; the
                    // editor is where it is changed.
                    items.append(NSMenuItem.running("Remove Photo") { store.removePicture(from: id) })
                } else {
                    items.append(NSMenuItem.running(entry.hasAssociation ? "Edit Association…" : "Draw an Association…") {
                        drawingFor = entry
                    })
                    if entry.hasAssociation {
                        items.append(NSMenuItem.running("Remove Association") { store.removeAssociation(from: id) })
                    }
                }

                items.append(.separator())
            }
        }

        let decks = NSMenu()
        decks.addItem(NSMenuItem.running("None") { store.move(entries: ids, toDeck: nil) })
        let shelves = store.library.decks(in: profile.id)
        if !shelves.isEmpty { decks.addItem(.separator()) }
        for deck in shelves {
            decks.addItem(NSMenuItem.running(verbatim: store.library.path(of: deck)) { store.move(entries: ids, toDeck: deck.id) })
        }
        decks.addItem(.separator())
        decks.addItem(NSMenuItem.running("New Deck…") { router.newDeck() })
        let move = NSMenuItem(title: String(localized: "Move to Deck"), action: nil, keyEquivalent: "")
        move.submenu = decks
        items.append(move)

        // The same question the toolbar asks, of these words only.
        let waiting = Set(store.library.entriesWithoutExamples(in: profile.id, deckID: deck?.id).map(\.id))
        let withoutExamples = ids.intersection(waiting)
        if !withoutExamples.isEmpty, companionProblem == nil {
            items.append(.separator())
            items.append(NSMenuItem.running("Write Examples for \(withoutExamples.count) Words…") {
                writingFor = SentenceScope(only: withoutExamples)
            })
        }

        items.append(.separator())

        // A word whose record is misleading — an afternoon of testing the app,
        // or a card so badly written that no schedule saves it — can be met
        // again as if for the first time.
        items.append(NSMenuItem.running("Start \(ids.count) Words Again") {
            asking = WordActionRequest(.startAgain, ids: ids, store: store) {
                store.forgetSchedule(ids: ids)
            }
        })
        items.append(NSMenuItem.running("Delete \(ids.count) Words") {
            delete(ids)
        })

        return items
    }

    private func speak(_ id: UUID) {
        guard let entry = store.library.entry(id: id) else { return }
        speaker.speak(entry, in: profile, store: store)
    }

    private func speakExample(_ id: UUID) {
        guard let entry = store.library.entry(id: id) else { return }
        speaker.speakExample(entry, in: profile, store: store)
    }

    private func delete(_ ids: Set<UUID>) {
        asking = WordActionRequest(.delete, ids: ids, store: store) {
            store.deleteEntries(ids: ids)
            selection.subtract(ids)
        }
    }
}

/// Menu items that run a closure, for menus built in Swift rather than in a
/// storyboard.
extension NSMenuItem {
    static func running(_ title: LocalizedStringResource, _ run: @escaping () -> Void) -> NSMenuItem {
        running(verbatim: String(localized: title), run)
    }

    /// A title that is the owner's own text, such as a deck's name.
    static func running(verbatim title: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(ClosureRunner.runClosure(_:)), keyEquivalent: "")
        item.target = ClosureRunner.shared
        item.representedObject = ClosureRunner.Closure(run)
        return item
    }
}

private final class ClosureRunner: NSObject {
    static let shared = ClosureRunner()

    final class Closure {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    @objc func runClosure(_ sender: NSMenuItem) {
        (sender.representedObject as? Closure)?.run()
    }
}
