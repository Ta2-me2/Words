import AppKit
import AppUpdates
import Observation
import SwiftUI

/// Words as the broker finds it: possibly started without a window, listening
/// on the bridge socket, and putting itself away when nobody asks for anything.
///
/// A Words the learner opened behaves as always and also answers the browser.
/// A Words the broker started (`--bridge-host`) has no window and no Dock
/// icon, only an item in the menu bar; it lets go of the model after
/// `BridgeIdle.unloadAfter` without a request and quits after
/// `BridgeIdle.quitAfter`, unless the learner opened the window — from then on
/// it is the learner's Words (DECISIONS п. 171). Without a window it still
/// writes `Chats/` (a chat from the browser, DECISIONS п. 176), never the
/// library or the memory.
@MainActor
@Observable
final class BridgeHost {

    static let shared = BridgeHost()

    /// Started by the broker, for a request from the browser.
    nonisolated static let launchedHeadless = CommandLine.arguments.contains("--bridge-host")

    let ai: AIHub
    /// The one store of chats: the window's and the browser's go through it.
    let chats = ChatStore()
    /// The learner's changes to Wordy's prompts (F41): read before the first
    /// model is asked, with a window or without one.
    let prompts = PromptStore()
    /// False for a Words the broker started, until the learner asks for the
    /// window: `.defaultLaunchBehavior(.suppressed)` was not enough, the window
    /// still came up (found in the measurements, 22a).
    private(set) var windowAllowed = !BridgeHost.launchedHeadless
    private(set) var windowWasOpened = false
    /// The local model that has answered since it was last let go.
    private(set) var loadedChoice: AIEngineChoice?
    private(set) var log: [String] = []
    /// Grows when the browser changes an API key: an open form reads it again.
    private(set) var keysRevision = 0

    /// The library and the memory as the open app holds them; `nil` while the
    /// app has not read them (no window yet), and then the files are read.
    @ObservationIgnored var currentLibrary: () -> Library? = { nil }
    @ObservationIgnored var currentMemory: () -> WordyMemory? = { nil }
    /// Opens the main window, once a view that can has been seen.
    @ObservationIgnored var openMainWindow: (() -> Void)?

    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var server: BridgeSocketServer?
    @ObservationIgnored private var responder: BridgeAIResponder?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?

    private init() {
        ai = AIHub.live(modelsFolder: LibraryLocation.modelsURL)
    }

    var modelLoaded: Bool {
        guard case .local = ai.engine.choice else { return true }
        return loadedChoice == ai.engine.choice
    }

    // MARK: - The window

    func allowWindow() {
        windowAllowed = true
        NSApp.setActivationPolicy(.regular)
    }

    func showWindow() {
        allowWindow()
        openMainWindow?()
        NSApp.activate()
    }

    func hideStrayWindow() {
        note("window suppressed") // not UI: log line
        DispatchQueue.main.async { NSApp.windows.forEach { $0.close() } }
    }

    func windowOpened() {
        guard !windowWasOpened else { return }
        note("window opened") // not UI: log line
        windowWasOpened = true
        NSApp.setActivationPolicy(.regular)
    }

    // MARK: - The socket

    func start() {
        guard server == nil else { return }
        let responder = BridgeAIResponder(
            engine: { [ai] in ai.engine },
            chatInstructions: { [weak self] request, engine in
                self?.chatInstructions(request, engine: engine) ?? ""
            },
            provider: { ($0 as? APIEngine)?.connection?.provider.title }
        )
        responder.modelLoaded = { [weak self] in self?.modelLoaded ?? false }
        responder.onStart = { [weak self] in self?.lastActivity = Date() }
        responder.onFinish = { [weak self] answered, engine in
            guard let self else { return }
            lastActivity = Date()
            if answered, case .local = engine.choice { loadedChoice = engine.choice }
        }
        responder.onChatAnswer = { [weak self] request, question, answer, engine in
            guard let self else { return }
            await chats.recordBridgeAnswer(
                request, question: question, answer: answer,
                engine: ChatModel(choice: engine.choice.stored, name: engine.name),
                library: currentLibrary() ?? FileLibraryPersistence().peek(), now: Date())
        }
        responder.onKeys = { [weak self] op, request in
            let store = APIConnectionStore.live
            let current = store.load()
            return store.sync.answer(op, request, current: current) { accounts in
                guard let self else { return }
                self.keysRevision += 1
                // The engine read its key when it was made.
                if self.ai.choice == .api, let current, accounts.contains(current.keyAccount) { self.ai.refresh() }
            }
        }
        self.responder = responder

        let server = BridgeSocketServer(path: BridgeSocket.path(in: LibraryLocation.folder)) { body, reply in
            Task { @MainActor in responder.handle(body, reply: reply) }
        }
        do {
            try FileManager.default.createDirectory(at: LibraryLocation.folder, withIntermediateDirectories: true)
            try server.start()
            self.server = server
            note("listening on \(server.path)") // not UI: log line
        } catch BridgeSocketError.alreadyListening {
            // Another Words answers the browser. One started for the broker has
            // nothing to do; the learner's own goes on without the socket.
            note("another Words listens") // not UI: log line
            if Self.launchedHeadless { NSApp.terminate(nil) }
            return
        } catch {
            note("socket failed: \(error)") // not UI: log line
        }

        // Keys from before the ledger: the broker tells the browser by it
        // whether there is anything new.
        APIConnectionStore.live.sync.adoptOldKeys(current: APIConnectionStore.live.load())

        lastActivity = Date()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await self?.tick()
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        server?.stop()
        server = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    // MARK: - Silence

    func tick() async {
        let state = BridgeIdle.State(
            headless: Self.launchedHeadless, windowOpened: windowWasOpened,
            busy: (responder?.busy ?? 0) > 0, modelLoaded: loadedChoice != nil,
            lastActivity: lastActivity)
        for step in BridgeIdle.steps(state, now: Date()) {
            switch step {
            case .unload:
                await ai.engine.unload()
                loadedChoice = nil
                note("unloaded") // not UI: log line
            case .quit:
                // The socket goes before the app does, so the next request
                // starts a Words of its own instead of finding a dying one.
                note("quitting") // not UI: log line
                server?.stop()
                server = nil
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - A chat from the browser

    private func chatInstructions(_ request: BridgeChat.Request, engine: any AIEngine) -> String {
        prompts.load()
        return BridgeChat.instructions(
            for: request,
            library: currentLibrary() ?? FileLibraryPersistence().peek(),
            memory: currentMemory() ?? MemoryStore.peek(root: LibraryLocation.folder),
            window: ChatContext.window(for: engine.choice, memoryBytes: ProcessInfo.processInfo.physicalMemory),
            now: Date())
    }

    private func note(_ line: String) {
        let stamped = "bridge: \(line) \(ISO8601DateFormatter().string(from: Date()))"
        FileHandle.standardError.write(Data((stamped + "\n").utf8))
        log = Array((log + [stamped]).suffix(20))
    }
}

/// The menu bar item of a Words that has no window.
struct BridgeMenu: View {
    @Environment(\.openWindow) private var openWindow
    let host = BridgeHost.shared

    var body: some View {
        Text("Model: \(host.ai.engine.name) · \(host.modelLoaded ? "loaded" : "unloaded")")
        Divider()
        Button("Open Words") {
            host.openMainWindow = { openWindow(id: "main") }
            host.showWindow()
        }
        Button("Quit Words") { NSApp.terminate(nil) }
    }
}

/// The window's content: the app, or nothing while Words runs for the broker.
struct WindowContent: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(AppUpdater.self) private var updates
    private let host = BridgeHost.shared

    var body: some View {
        Group {
            if host.windowAllowed {
                RootView()
                    .onAppear {
                        host.windowOpened()
                        // Here rather than at launch: a Words started for the
                        // browser has no button to show an update on.
                        updates.start()
                    }
                    // A first launch: the window waits, hidden, for Wordy to draw it (F50).
                    .background(PreludeWindowCatcher())
            } else {
                Color.clear.onAppear { host.hideStrayWindow() }
            }
        }
        .onAppear { host.openMainWindow = { openWindow(id: "main") } }
    }
}
