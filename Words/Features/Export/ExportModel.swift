import Foundation
import Observation

/// The Export screen's state: what is ticked, what that comes to, and how the
/// writing went.
///
/// The plan is worked out again whenever a tick changes, which means reading
/// the size of every file the selection carries. Those sizes are asked of the
/// disk once each and kept, because a library with four hundred photographs
/// would otherwise stat four hundred files on every click.
@Observable
final class ExportModel {

    enum State: Equatable {
        case choosing
        case writing
        /// Written, with however many files turned out to be missing.
        case written(name: String, words: Int, missing: Int)
        case failed(String)
    }

    /// The two things Export is for, each with the default that suits it
    /// (Д-006, DECISIONS п. 215): handing decks to somebody — chosen ones,
    /// without the schedule — and keeping one's own library — all of it, with
    /// the schedule. One choice at the top instead of a switch further down
    /// that a move to another Mac could miss.
    enum Path: String, CaseIterable, Identifiable {
        case share
        case backUp

        var id: Self { self }

        /// Remembered between visits: whoever backs up keeps backing up.
        static let storageKey = "export.path"
    }

    var selection = ExportSelection()
    private(set) var state: State = .choosing

    /// The file the last write went to, for "Show in Finder".
    private(set) var writtenURL: URL?

    @ObservationIgnored private var sizes: [String: Int64] = [:]

    // MARK: - What the selection comes to

    private struct PlanKey: Equatable {
        var revision: Int
        var selection: ExportSelection
    }

    @ObservationIgnored private let planMemo = Memo<PlanKey, ExportPlan>()
    @ObservationIgnored private let overviewMemo = Memo<Int, Overview>()

    /// How many times the plan, and the word counts beside the rows, had to be
    /// worked out. The checks use them to show that drawing the screen again
    /// does not.
    var planComputations: Int { planMemo.computations }
    var overviewComputations: Int { overviewMemo.computations }

    /// The plan for what is ticked, kept until the tick or the library
    /// changes (A-041): the screen asks for it every time it is drawn.
    func plan(for library: Library, revision: Int, mediaURL: (String) -> URL) -> ExportPlan {
        plan(of: selection, for: library, revision: revision, mediaURL: mediaURL)
    }

    /// The plan for a path: what is ticked, or the whole library.
    func plan(_ path: Path, for library: Library, revision: Int, mediaURL: (String) -> URL) -> ExportPlan {
        switch path {
        case .share:
            plan(for: library, revision: revision, mediaURL: mediaURL)
        case .backUp:
            plan(of: .everything(in: library), for: library, revision: revision, mediaURL: mediaURL)
        }
    }

    private func plan(of selection: ExportSelection, for library: Library, revision: Int, mediaURL: (String) -> URL) -> ExportPlan {
        planMemo.value(for: PlanKey(revision: revision, selection: selection)) {
            plan(of: selection, for: library, mediaURL: mediaURL)
        }
    }

    func plan(for library: Library, mediaURL: (String) -> URL) -> ExportPlan {
        plan(of: selection, for: library, mediaURL: mediaURL)
    }

    private func plan(of selection: ExportSelection, for library: Library, mediaURL: (String) -> URL) -> ExportPlan {
        ExportPlan.make(from: library, selection: selection) { file in
            size(of: file, at: mediaURL(file))
        }
    }

    /// The words each row of the tree holds, counted in one pass.
    struct Overview: Equatable {
        /// Words in each language.
        var words: [UUID: Int] = [:]
        /// Words filed directly in each deck, not counting its subdecks.
        var inDeck: [UUID: Int] = [:]
        /// Words in no deck, by language.
        var unfiled: [UUID: Int] = [:]
    }

    static func overview(of library: Library) -> Overview {
        var overview = Overview()
        for entry in library.entries {
            overview.words[entry.profileID, default: 0] += 1
            if let deckID = entry.deckID {
                overview.inDeck[deckID, default: 0] += 1
            } else {
                overview.unfiled[entry.profileID, default: 0] += 1
            }
        }
        return overview
    }

    func overview(of library: Library, revision: Int) -> Overview {
        overviewMemo.value(for: revision) { Self.overview(of: library) }
    }

    private func size(of file: String, at url: URL) -> Int64 {
        if let known = sizes[file] { return known }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        let bytes = Int64(values?.fileSize ?? 0)
        sizes[file] = bytes
        return bytes
    }

    // MARK: - The tree

    /// Everything that can be ticked for one language: its decks in the order
    /// the sidebar shows them, and the words that are in no deck.
    static func nodes(for profileID: UUID, in library: Library) -> [ExportNode] {
        var nodes: [ExportNode] = []
        for deck in library.topLevelDecks(in: profileID) {
            nodes.append(.deck(deck.id))
            nodes.append(contentsOf: library.subdecks(of: deck.id).map { .deck($0.id) })
        }
        if library.entries.contains(where: { $0.profileID == profileID && $0.deckID == nil }) {
            nodes.append(.unfiled(profileID))
        }
        return nodes
    }

    /// How a language's own tick should be drawn: none of it, some of it, all.
    enum Tick { case none, some, all }

    func tick(of nodes: [ExportNode]) -> Tick {
        guard !nodes.isEmpty else { return .none }
        let chosen = nodes.count { selection.contains($0) }
        if chosen == 0 { return .none }
        return chosen == nodes.count ? .all : .some
    }

    /// Ticking a deck ticks the decks inside it, which is what a learner means
    /// by ticking "Germany"; unticking it lets them go again.
    func set(_ node: ExportNode, to wanted: Bool, in library: Library) {
        selection.set(node, to: wanted)
        if case .deck(let id) = node {
            selection.set(library.subdecks(of: id).map { .deck($0.id) }, to: wanted)
        }
    }

    // MARK: - Writing

    /// Back to choosing, once a result has been seen or the selection changes.
    /// Never while a package is being written: the write is still going, and
    /// pretending it is not would let a second one start on the same file.
    func reset() {
        switch state {
        case .choosing, .writing: return
        case .written, .failed: state = .choosing
        }
    }

    /// The name to offer in the save panel: the one thing that was ticked, or
    /// the language, or just the app's name.
    func suggestedName(for plan: ExportPlan, in library: Library) -> String {
        guard plan.profiles.count == 1, let profile = plan.profiles.first else { return String(localized: "Words Library") }

        // One deck and nothing else is a deck being handed over, and it should
        // arrive under its own name. A deck plus the odd words that were in no
        // deck is the language, whatever it happens to contain.
        let tops = plan.decks.filter { $0.parentID == nil }
        let loose = plan.entries.contains { $0.deckID == nil }
        if tops.count == 1, !loose { return tops[0].displayName }
        return profile.name
    }

    /// A backup is named for the day it was made: the next one should sit
    /// beside it, not offer to replace it.
    static func backupName(on day: Date) -> String {
        let date = day.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash))
        return String(localized: "Words Backup \(date)")
    }

    @MainActor
    func write(_ plan: ExportPlan, to url: URL, using store: LibraryStore, appVersion: String) async {
        let started = await perform(words: plan.wordCount, name: url.lastPathComponent) {
            try await store.writePackage(plan, to: url, appVersion: appVersion)
        }
        if started { writtenURL = url }
    }

    /// Runs one write and records how it went. A second one asked for while
    /// the first is still going is turned away, so two writes never meet in the
    /// same file. Returns whether this one was started.
    @MainActor
    @discardableResult
    func perform(words: Int, name: String, _ work: () async throws -> [String]) async -> Bool {
        guard state != .writing else { return false }
        state = .writing
        do {
            let missing = try await work()
            state = .written(name: name, words: words, missing: missing.count)
        } catch {
            state = .failed(error.localizedDescription)
        }
        return true
    }
}
