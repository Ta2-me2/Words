import SwiftUI

/// The ways into a sitting, gathered in one menu so that Home and the Library
/// offer exactly the same ones.
///
/// The main button always does the ordinary thing — today's cards, in the scope
/// you are looking at. Everything else is behind the arrow: another deck, or
/// practice that changes nothing.
struct StudyMenuContent: View {
    let profile: LanguageProfile
    let deck: Deck?

    /// Passed in rather than read from the environment: menu content is built
    /// in a hosting context of its own, and an environment object that does not
    /// reach it would be a crash instead of a missing menu.
    let store: LibraryStore
    let router: Router
    let clock: AppClock

    /// "Review a Deck" — left out at the end of a sitting, where the menu is
    /// about going on with what was just done.
    var offersDecks = true

    var body: some View {
        // Always in the menu, so it is where the learner remembers it being;
        // only usable once the day's cards are done. Before that, "more" would
        // be a way of skipping the words that are actually due.
        Section {
            Button("Study More Today…", systemImage: "plus.circle") {
                router.studyMore(deckID: deck?.id)
            }
            .disabled(!canAskForMore)
        }

        if offersDecks, deck == nil, !decks.isEmpty {
            Section("Review a Deck") {
                ForEach(decks) { deck in
                    Button(label(for: deck)) { router.startStudy(deckID: deck.id) }
                }
            }
        }

        // Flat, not nested. Every way of practising is one press away: a menu
        // inside a menu makes the learner hunt for something they already know
        // the name of.
        Section(deck.map { "Practice \(store.library.path(of: $0))" } ?? "Practice") {
            Button("Today's Cards Again", systemImage: "arrow.counterclockwise") {
                router.startStudy(deckID: deck?.id, mode: .practiceToday)
            }
            .disabled(practiceCount == 0)
        }

        Section("Endless Practice") {
            ForEach(StudyQueue.PracticePool.allCases) { pool in
                Button(pool.title, systemImage: pool.symbol) {
                    router.startStudy(deckID: deck?.id, mode: .endless(pool))
                }
            }
        }
    }

    // The menu is built again with the screen around it — on every letter
    // typed into the Library's search — so what it quotes comes from figures
    // the store keeps per revision and minute, not from passes over the words
    // (stage 25c).

    private var canAskForMore: Bool {
        figures.canStudyMore
    }

    private var practiceCount: Int {
        figures.practice
    }

    private var figures: LibraryStore.StudyMenuFigures {
        store.studyMenuFigures(for: profile.id, deckID: deck?.id, asOf: clock.now)
    }

    private var decks: [Deck] {
        store.library.decks(in: profile.id)
    }

    /// "Serials · 12 ready", or just the name when there is nothing waiting —
    /// and "Germany › A1" for a subdeck, listed straight after its deck.
    /// Every deck's figure comes from the one count the sidebar also shows.
    private func label(for deck: Deck) -> String {
        let name = store.library.path(of: deck)
        let counts = store.deckCounts(for: profile.id, asOf: clock.now).counts(forDeck: deck.id)
        guard counts.total > 0 else { return name }
        return "\(name) · \(counts.total) ready"
    }
}

/// Which way round the language's cards are asked, remembered on the language.
///
/// Written straight to the language rather than through a binding to a copy
/// of it: the profile handed in may be a moment old, and a copy saved back
/// would undo whatever changed in that moment.
struct DirectionPicker: View {
    let profile: LanguageProfile
    let store: LibraryStore

    var body: some View {
        Picker("Cards", selection: Binding(
            get: { store.library.profile(id: profile.id)?.studyDirection ?? profile.studyDirection },
            set: { choice in
                guard var current = store.library.profile(id: profile.id), current.studyDirection != choice else { return }
                current.studyDirection = choice
                store.save(current)
            }
        )) {
            ForEach(StudyDirection.allCases) { direction in
                Text(direction.title).tag(direction)
            }
        }
    }
}
