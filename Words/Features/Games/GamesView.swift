import SwiftUI
import WortfallKit

/// The shelf of games — and the game itself, when one is being played.
///
/// A game is played where every other screen is: in the window's main area,
/// beside the sidebar. Hide the sidebar or make the window bigger and the game
/// grows with it. It is part of the app, not a second app on top of it.
struct GamesView: View {
    let profile: LanguageProfile

    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AppClock.self) private var clock

    @State private var playing: GameKind?
    /// The words Wordy picked for the game being played, if it did.
    @State private var chosen: StudySelection?

    /// Dictation's progress, one copy for the shelf and for the game: the deck
    /// chosen on the shelf is the deck on the game's own screen because it is
    /// the same setting.
    @State private var dictation = DictationStore()
    /// The collection WordFall will open on, chosen on the shelf.
    @State private var wordFallDeckID: String?
    @State private var wordFallFigures: [ShelfFigure]?

    /// What the shelf works out from the whole library, kept until the
    /// library changes: the body runs again with every tick of the clock and
    /// every choice in a picker (stage 25c).
    @State private var vocabulary = Memo<VocabularyKey, (collections: [GameCollection], tooSmall: [String])>()
    @State private var material = Memo<MaterialKey, [DictationItem]>()

    private struct VocabularyKey: Equatable {
        var revision: Int
        var profileID: UUID
    }

    private struct MaterialKey: Equatable {
        var revision: Int
        var profileID: UUID
        var settings: DictationSettings
        var sentences: [DictationSentence]
    }

    private var shelfVocabulary: (collections: [GameCollection], tooSmall: [String]) {
        vocabulary.value(for: VocabularyKey(revision: store.revision, profileID: profile.id)) {
            let shelf = GameVocabulary.shelf(for: profile, in: store.library)
            // Named by where they sit, so "A1" says which A1.
            return (shelf.collections, shelf.tooSmall.map { store.library.path(of: $0) })
        }
    }

    private var dictationItems: [DictationItem] {
        let progress = dictation.progress
        let key = MaterialKey(revision: store.revision, profileID: profile.id, settings: progress.settings, sentences: progress.sentences)
        return material.value(for: key) {
            DictationMaterial.items(for: profile, in: store.library, settings: progress.settings, sentences: progress.sentences)
        }
    }

    var body: some View {
        content
            .task(id: profile.id) { await dictation.load(for: profile.id) }
            // Read again each time the shelf comes back: playing changes both
            // the figures and, for WordFall, the collection last played.
            .task(id: ShelfKey(profile: profile.id, onShelf: playing == nil)) {
                guard playing == nil else { return }
                await readWordFall()
            }
            .onChange(of: wordFallDeckID) {
                WortfallHost.shared.selectedDeck[profile.id] = wordFallDeckID
            }
            // Wordy offered a game with words it picked: the Games section
            // opens straight on it.
            .onChange(of: router.gameLaunch, initial: true) {
                guard let launch = router.gameLaunch, launch.profileID == profile.id else { return }
                chosen = launch.selection
                playing = .wordFall
                router.gameLaunch = nil
            }
    }

    private struct ShelfKey: Hashable {
        var profile: UUID
        var onShelf: Bool
    }

    @ViewBuilder
    private var content: some View {
        if let playing {
            switch playing {
            case .wordFall:
                WortfallScreen(profile: profile, chosen: chosen) {
                    self.playing = nil
                    self.chosen = nil
                }
            case .dictation:
                DictationScreen(profile: profile, progress: dictation) { self.playing = nil }
            }
        } else {
            shelf
        }
    }

    // MARK: - The shelf

    private var shelf: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 300, maximum: 400), spacing: 16, alignment: .top)],
                alignment: .leading,
                spacing: 16
            ) {
                ForEach(GameKind.allCases) { game in
                    switch game {
                    case .wordFall: wordFallCover
                    case .dictation: dictationCover
                    }
                }
            }
            .frame(maxWidth: Metrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .pageInsets()
        }
        .navigationTitle(AppSection.games.title)
    }

    // MARK: - WordFall

    private var wordFallCover: some View {
        let (collections, tooSmall) = shelfVocabulary
        let figures = wordFallFigures
            ?? GameShelf.wordFallFigures(points: 0, levelsCleared: 0, answers: 0, correctRate: 0)

        return GameCover(
            game: .wordFall,
            figures: figures,
            missing: collections.isEmpty ? String(localized: "Needs at least \(GameVocabulary.minimumWords) words") : nil,
            note: tooSmall.isEmpty ? nil : tooSmallNote(tooSmall),
            canPlay: !collections.isEmpty,
            picker: {
                Picker("Words", selection: $wordFallDeckID) {
                    ForEach(collections) { collection in
                        Text(collection.name).tag(Optional(collection.id))
                    }
                }
            },
            play: { playing = .wordFall }
        )
    }

    private func tooSmallNote(_ names: [String]) -> String {
        let least = GameVocabulary.minimumWords
        if names.count == 1, let name = names.first {
            return String(localized: "“\(name)” isn’t offered: a deck needs at least \(least) words to be played.")
        }
        return String(localized: "\(names.count) decks aren’t offered: a deck needs at least \(least) words to be played.")
    }

    /// The collection to open on and the figures, read from where the game
    /// keeps them.
    private func readWordFall() async {
        let available = shelfVocabulary.collections.map(\.id)
        wordFallDeckID = GameShelf.wordFallDeck(
            remembered: WortfallHost.shared.selectedDeck[profile.id],
            available: available
        )

        guard let progress = try? await WortfallHost.shared.progress(for: profile.id) else {
            // The game's own screen says why; the shelf shows dashes.
            wordFallFigures = nil
            return
        }
        let snapshot = progress.snapshot
        wordFallFigures = GameShelf.wordFallFigures(
            points: snapshot.earnedPoints,
            levelsCleared: snapshot.totalCompletedLevels,
            answers: snapshot.totalAttempts,
            correctRate: snapshot.correctAnswerRate
        )
    }

    // MARK: - Dictation

    private var dictationCover: some View {
        let unreadable = dictation.failure != nil

        return GameCover(
            game: .dictation,
            figures: unreadable
                ? GameShelf.dictationUnknown()
                : GameShelf.dictationFigures(profile: profile, library: store.library, progress: dictation.progress, now: clock.now, items: dictationItems),
            note: unreadable ? String(localized: "Your progress couldn’t be read. Open Dictation to see why.") : nil,
            picker: {
                Picker("Words", selection: dictationDeck) {
                    Text("The whole language").tag(UUID?.none)
                    Divider()
                    ForEach(store.library.decks(in: profile.id)) { deck in
                        Text(store.library.path(of: deck)).tag(Optional(deck.id))
                    }
                }
                .disabled(!dictation.isLoaded)
            },
            play: { playing = .dictation }
        )
    }

    private var dictationDeck: Binding<UUID?> {
        Binding(
            get: { dictation.progress.settings.deckID },
            set: { id in dictation.update { $0.deckID = id } }
        )
    }
}
