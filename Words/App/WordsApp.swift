import AppKit
import AppUpdates
import SwiftUI

@main
struct WordsApp: App {

    @State private var store = LibraryStore()
    @State private var chats = BridgeHost.shared.chats
    @State private var memory = MemoryStore()
    @State private var router = Router()
    @State private var settings = AppSettings()
    @State private var clock = AppClock()
    @State private var installer = CompanionInstaller(folder: LibraryLocation.modelsURL, transport: .live)
    @State private var ai = BridgeHost.shared.ai
    @State private var updates = AppUpdater(repository: "Ta2-me2/Words")

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup(id: "main") {
            WindowContent()
                .environment(store)
                .environment(chats)
                .environment(memory)
                .environment(router)
                .environment(settings)
                .environment(clock)
                .environment(installer)
                .environment(ai)
                .environment(updates)
                .frame(
                    minWidth: Metrics.windowMinWidth,
                    minHeight: Metrics.windowMinHeight
                )
                .task {
                    // A browser connected before Words was moved still points
                    // at the old place.
                    BrowserConnection.refresh(bridge: BrowserConnection.bridgeURL())
                    // Quitting has to write the library, and only the delegate
                    // is told that the app is about to go.
                    delegate.store = store
                    delegate.chats = chats
                    delegate.memory = memory
                    BridgeHost.shared.currentLibrary = { [store] in store.loadState == .ready ? store.library : nil }
                    BridgeHost.shared.currentMemory = { [memory] in memory.isLoaded ? memory.memory : nil }
                    BridgeHost.shared.prompts.load()
                    await memory.load()
                }
        }
        .defaultLaunchBehavior(BridgeHost.launchedHeadless ? .suppressed : .automatic)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1040, height: 680)
        .commands {
            WordsCommands(store: store, router: router, updates: updates)
        }

        // The item of a Words the broker started: no window, no Dock icon.
        MenuBarExtra("Words", systemImage: "text.book.closed", isInserted: .constant(BridgeHost.launchedHeadless)) {
            BridgeMenu()
        }

        Settings {
            SettingsView()
                .environment(store)
                .environment(settings)
                .environment(memory)
                .environment(installer)
                .environment(ai)
                .environment(BridgeHost.shared.prompts)
                .environment(updates)
        }

        // Wordy's prompts, to read, change and restore (F41).
        Window("Wordy’s Prompts", id: PromptEditor.windowID) {
            PromptEditor()
                .environment(BridgeHost.shared.prompts)
        }
        .defaultSize(width: 900, height: 620)
        .windowResizability(.contentMinSize)

        #if DEBUG
        Window("Wordy Gallery", id: "wordy-gallery") { WordyGallery() }
            .defaultSize(width: 1100, height: 640)
        #endif
    }
}

/// The one thing AppKit still has to be asked: hold the quit until the library
/// is on disk. Everything else the app does goes through SwiftUI.
final class AppDelegate: NSObject, NSApplicationDelegate {

    var store: LibraryStore?
    var chats: ChatStore?
    var memory: MemoryStore?

    func applicationWillFinishLaunching(_ notification: Notification) {
        if BridgeHost.launchedHeadless { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        BridgeHost.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        BridgeHost.shared.stop()
    }

    /// The learner opens Words again while it runs for the browser, without a window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard BridgeHost.launchedHeadless, !BridgeHost.shared.windowAllowed else { return true }
        BridgeHost.shared.showWindow()
        // With no way to open the window ourselves, let the system do it.
        return BridgeHost.shared.openMainWindow == nil
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else {
            // No window was ever opened: only a chat from the browser may be waiting.
            let chats = BridgeHost.shared.chats
            Task {
                _ = await chats.flush()
                NSApplication.shared.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
        Task {
            while true {
                var problems: [String] = []
                if await !store.saveForQuit(), case .failed(let problem) = store.saveState {
                    problems.append(problem.advice)
                }
                // A game's last answers are queued, not written; the game asks
                // to be flushed before the process goes.
                problems += await WortfallHost.shared.flushAll()
                problems += await DictationStore.flushAll()
                if await !StudyTimeStore.shared.flush() {
                    problems.append(StudyTimeStore.shared.writeFailure ?? String(localized: "The time you spent could not be saved."))
                }
                if let chats, await !chats.flush() {
                    problems.append(chats.writeFailure ?? String(localized: "A conversation with Wordy could not be saved."))
                }
                if let memory, await !memory.flush() {
                    problems.append(memory.writeFailure ?? String(localized: "What Wordy remembers could not be saved."))
                }

                if problems.isEmpty {
                    NSApplication.shared.reply(toApplicationShouldTerminate: true)
                    return
                }
                switch Self.askWhatToDo(about: problems) {
                case .tryAgain:
                    continue
                case .stay:
                    NSApplication.shared.reply(toApplicationShouldTerminate: false)
                    return
                case .quitAnyway:
                    NSApplication.shared.reply(toApplicationShouldTerminate: true)
                    return
                }
            }
        }
        return .terminateLater
    }

    private enum Answer { case tryAgain, stay, quitAnyway }

    /// Quitting now would lose work: say so, and leave the choice to the
    /// learner. The default button is the one that loses nothing.
    private static func askWhatToDo(about problems: [String]) -> Answer {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = String(localized: "Your latest changes couldn’t be saved")
        alert.informativeText = problems.joined(separator: "\n")
            + "\n\n" + String(localized: "If you quit now, what you did since the last save is lost.")
        alert.addButton(withTitle: String(localized: "Try Again"))
        alert.addButton(withTitle: String(localized: "Don’t Quit"))
        alert.addButton(withTitle: String(localized: "Quit Without Saving"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .tryAgain
        case .alertSecondButtonReturn: return .stay
        default: return .quitAnyway
        }
    }

    /// One window, one library: closing it means the work is done.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !BridgeHost.launchedHeadless || BridgeHost.shared.windowWasOpened
    }
}

/// The menu bar.
///
/// Almost everything a learner sets belongs to a language and is set with it.
/// What the Settings window behind ⌘, holds is the app's own: how it looks, and
/// which model answers questions about a card.
struct WordsCommands: Commands {
    let store: LibraryStore
    let router: Router
    let updates: AppUpdater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            CheckForUpdatesCommand(updates: updates)
        }

        CommandGroup(replacing: .newItem) {
            Button("New Word") { router.newWord() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(router.profileID == nil)

            Button("New Deck…") { router.newDeck() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(router.profileID == nil)

            // Every button on a screen is in the menu bar too, so that it can
            // be found and given a key (Д-031). These open their screen first.
            Button("New Chat") { router.perform(.newChat) }
                .keyboardShortcut("n", modifiers: [.command, .control])
                .disabled(router.profileID == nil)

            Button("Import Words…") {
                router.newWord()
                router.importWords()
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(router.profileID == nil)

            Button("Add Recordings…") { router.matchAudio() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(router.profileID == nil)

            Button("Write Examples…") { router.perform(.writeExamples) }
                .disabled(router.profileID == nil)

            Button("New Language…") { router.newLanguage() }
                .keyboardShortcut("n", modifiers: [.command, .shift])

            // The switcher is a small control in a corner; everything it can do
            // has to be reachable from the menu bar as well.
            Button("Edit Language…") {
                if let id = router.profileID { router.editLanguage(id) }
            }
            .disabled(router.profileID == nil)
        }

        CommandGroup(replacing: .importExport) {
            Button("Export…") { router.perform(.export) }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(store.library.entries.isEmpty)

            // As on the Export screen: a section named Statistics, and the
            // buttons by the names they have there.
            Section("Statistics") {
                Button("Save PDF…") { router.perform(.saveStatistics(.teacher)) }
                    .disabled(!hasHistory)
                Button("Save JSON…") { router.perform(.saveStatistics(.ai)) }
                    .disabled(!hasHistory)
            }
        }

        // The sections, in the order they are in the sidebar, on the numbers
        // every Mac application puts them on.
        CommandGroup(after: .sidebar) {
            Divider()
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                Button { router.show(section) } label: { Text(section.title) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(router.profileID == nil)
            }
        }

        CommandMenu("Study") {
            Button("Start Review") { router.startStudy() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(router.profileID == nil)

            // Beside Start Review rather than with the practice below: it is
            // real study, and it moves real schedules. One name with the sheet
            // it opens (Д-032).
            Button("Study More Today…") { router.studyMore() }
                .disabled(router.profileID.map { !store.library.canStudyMore(for: $0, asOf: .now) } ?? true)

            Divider()

            // Practice changes nothing, which is why it is worth having its own
            // shortcuts: a learner who has finished today should be able to
            // keep going without wondering what it will cost them tomorrow.
            Button("Practice Today's Cards") { router.startStudy(mode: .practiceToday) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(router.profileID == nil)

            // A section with a heading, as in the menu beside Start Review,
            // rather than "Endless Practice · Words I've Seen" (25h4).
            Section("Endless Practice") {
                ForEach(StudyQueue.PracticePool.allCases) { pool in
                    Button(pool.title) { router.startStudy(mode: .endless(pool)) }
                        .keyboardShortcut(pool == .everything ? KeyboardShortcut("r", modifiers: [.command, .option]) : nil)
                        .disabled(router.profileID == nil)
                }
            }

            Divider()

            Button("Save Now") {
                Task { await store.saveNow() }
            }
            .keyboardShortcut("s", modifiers: .command)
        }
    }

    /// Whether the language on screen has anything to put in a report: the
    /// Export screen's own rule.
    private var hasHistory: Bool {
        guard let id = router.profileID else { return false }
        return store.library.entries.contains { $0.profileID == id }
    }
}
