import SwiftUI

/// The window: where you are on the left, what you are looking at on the right,
/// and everything that is presented over it.
struct RootView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(AppClock.self) private var clock

    var body: some View {
        @Bindable var router = router

        ZStack {
            switch opening {
            case .deciding:
                // The library has not been read yet, so it is not known which
                // of the two this is. Showing the app's own frame here is what
                // made a first launch flash a sidebar and an empty home for a
                // few frames before the introduction arrived; showing the
                // introduction's own background instead means the first frame
                // anybody sees is already the right one either way.
                IntroBackdrop()
                    .transition(.opacity)

            case .intro:
                // The first thing anybody sees, and the thing anybody sees
                // again if they ever empty the library: there is no library
                // without a language in it, so an empty one is always either
                // a beginning or a fresh start.
                IntroView(onFinished: begin)
                    .safeAreaInset(edge: .top, spacing: 0) { notices }
                    .transition(.opacity)

            case .app:
                NavigationSplitView {
                    Sidebar()
                } detail: {
                    // On the column, not the window: an inset around the split
                    // view is not passed on to it, and the bar covered the
                    // sidebar and the top of the screen.
                    detail
                        .safeAreaInset(edge: .top, spacing: 0) { notices }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: opening)
        .onChange(of: opening, initial: true) { _, now in
            // The prelude (F50) only leads into the introduction.
            if now == .app { PreludeStage.shared.cancel() }
        }
        .task {
            await store.load()
            router.restoreSelection(in: store.library)
            // Only once the library has really been read: a library that failed
            // to open has no languages in it, and every game's progress would
            // look orphaned.
            if store.loadState == .ready {
                GameStorage.pruneOrphans(keeping: Set(store.library.profiles.map(\.id)))
            }
            clock.start()
            Speaker.warmUp()
            await StudyTimeStore.shared.load()
            store.takeStudyTime = { await StudyTimeStore.shared.take($0) }
            // Last, so that packages waiting from the browser never hold up
            // the window; they arrive while it is already up.
            await store.watchInbox()
        }
        .sheet(item: $router.sheet) { route in
            // One route replacing another while the sheet is up — Practice
            // More at the end of a sitting, Start under Wordy's answer — is a
            // new sheet with state of its own, not the old one handed new
            // arguments.
            sheet(for: route)
                .id(route.id)
        }
        // Last, so that every sheet — this one's and those the screens put
        // up — knows how tall the window is (Д-011).
        .measuresSheetRoom()
    }

    /// What has gone wrong with the files, above whatever is on screen. Opaque,
    /// so that nothing scrolled under it shows through.
    private var notices: some View {
        VStack(spacing: 0) {
            if case .failed(let problem) = store.saveState {
                SaveFailureBanner(problem: problem) {
                    Task { await store.saveNow() }
                }
            }
            if let message = store.mediaFailure {
                MediaFailureNotice(message: message) {
                    store.dismissMediaFailure()
                }
            }
            if let file = store.setAside.last {
                SetAsideNotice(file: file, count: store.setAside.count, isLibraryEmpty: isLibraryEmpty) {
                    store.dismissSetAside()
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var isLibraryEmpty: Bool {
        store.loadState == .ready && store.library.isEmpty
    }

    /// What the window is showing.
    private enum Opening {
        /// The library is still being read, so it is not yet known.
        case deciding
        case intro
        case app
    }

    /// Whether to open with the introduction rather than with the app.
    ///
    /// No flag written anywhere, because the library already answers it: a
    /// library with no language in it has either never been used or has just
    /// been emptied, and both want the same screen. It also means finishing
    /// the introduction is what dismisses it — the language it creates is the
    /// thing that makes the question false.
    ///
    /// Only once the file has really been read. A library that failed to open
    /// has no languages in it either, and inviting somebody to start again on
    /// top of their own words is the one unforgivable thing this screen could
    /// do.
    private var opening: Opening {
        switch store.loadState {
        case .loading:
            .deciding
        case .failed:
            // A library that failed to open has no languages in it either, and
            // inviting somebody to start again on top of their own words is
            // the one unforgivable thing this screen could do. The failure
            // belongs to the app, which can say what went wrong and offer to
            // try again.
            .app
        case .ready:
            store.library.profiles.isEmpty ? .intro : .app
        }
    }

    /// What the introduction decided, made real.
    private func begin(_ result: IntroResult) {
        let profile = store.startFirstLanguage(result)
        router.profileID = profile.id
        router.show(.home)
    }

    @ViewBuilder
    private var detail: some View {
        switch store.loadState {
        case .loading:
            LibraryLoadingState()

        case .failed(let message):
            LibraryFailureState(message: message) {
                Task {
                    await store.load()
                    await store.watchInbox()
                }
            }

        case .ready:
            if let profile = store.library.profile(id: router.profileID) {
                section(for: profile)
            } else {
                LibraryEmptyState(
                    title: "No Languages",
                    message: "The language you learn and the language of its meanings.",
                    symbol: "character.book.closed",
                    actionTitle: "Add Language"
                ) {
                    router.newLanguage()
                }
            }
        }
    }

    @ViewBuilder
    private func section(for profile: LanguageProfile) -> some View {
        switch router.section {
        case .home:
            HomeView(profile: profile)

        case .add:
            AddWordsView(profile: profile)
                // The screen keeps its own draft, and a draft belongs to one
                // language.
                .id(profile.id)

        case .library:
            LibraryView(profile: profile, deck: store.library.deck(id: router.deckID))

        case .chats:
            ChatsView(profile: profile)
                // A chat belongs to one language.
                .id(profile.id)

        case .statistics:
            StatisticsView(profile: profile)

        case .export:
            ExportView()

        case .games:
            GamesView(profile: profile)
                // A game and its progress belong to one language; switching
                // language must not carry a run, or its callbacks, across.
                .id(profile.id)
        }
    }

    @ViewBuilder
    private func sheet(for route: SheetRoute) -> some View {
        switch route {
        case .newLanguage:
            LanguageEditor(mode: .add)

        case .editLanguage(let id):
            if let profile = store.library.profile(id: id) {
                LanguageEditor(mode: .edit(profile))
            }

        case .editWord(let entryID):
            if let entry = store.library.entry(id: entryID),
               let profile = store.library.profile(id: entry.profileID) {
                WordEditor(entry: entry, profile: profile)
            }

        case .matchAudio(let profileID):
            if let profile = store.library.profile(id: profileID) {
                AudioMatchSheet(profile: profile)
            }

        case .newDeck(let profileID, let parentID):
            DeckEditor(mode: .add(profileID: profileID, parentID: parentID))

        case .editDeck(let deckID):
            if let deck = store.library.deck(id: deckID) {
                DeckEditor(mode: .edit(deck))
            }

        case .study(let profileID, let deckID, let mode):
            if let profile = store.library.profile(id: profileID) {
                StudySessionView(profile: profile, deck: store.library.deck(id: deckID), mode: mode)
            }

        case .studyMore(let profileID, let deckID):
            if let profile = store.library.profile(id: profileID) {
                StudyMoreSheet(profile: profile, deck: store.library.deck(id: deckID))
            }

        case .introduction(let profileID):
            if let profile = store.library.profile(id: profileID) {
                IntroductionSheet(profile: profile)
            }

        case .starterDeck(let profileID):
            if let profile = store.library.profile(id: profileID) {
                StarterDeckSheet(profile: profile)
            }
        }
    }
}
