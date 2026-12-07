import AppKit
import SwiftUI

/// The prelude to a first launch (F50), from the app's side: it hides the
/// window the moment it exists, plays Wordy's arrival over the whole screen
/// in a clear panel of its own, and hands over to the window at the end —
/// the window fading in exactly where its outline was drawn, its Wordy
/// exactly where the prelude's one landed.
///
/// Only for a real first launch: no library file in the data folder, a
/// window wanted, and motion not reduced. Everything else opens as before.
@MainActor @Observable
final class PreludeStage {

    static let shared = PreludeStage()

    enum State: Equatable {
        /// Not a first launch, or motion is reduced: nothing is played.
        case unused
        /// Waiting for the window.
        case waiting
        case playing
        case finished
    }

    private(set) var state: State

    /// When the prelude began, for the scene's clock; moved back by a skip.
    private(set) var began = Date()

    /// Where the window's Wordy stands, in the window's content, top-left
    /// origin; told by the introduction once it is laid out.
    @ObservationIgnored var wordyInWindow: CGPoint?

    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var panel: PreludePanel?
    @ObservationIgnored private var cues: Task<Void, Never>?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    private init() {
        state = Self.isWanted ? .waiting : .unused
    }

    /// A first launch on a Mac that wants motion. `WORDS_INTRO_PRELUDE=1`
    /// plays it on any launch that shows the introduction, `0` never.
    nonisolated static var isWanted: Bool {
        if BridgeHost.launchedHeadless { return false }
        switch ProcessInfo.processInfo.environment["WORDS_INTRO_PRELUDE"] {
        case "0": return false
        case "1": return true
        default: break
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        return !FileManager.default.fileExists(atPath: LibraryLocation.libraryURL.path)
    }

    /// The prelude is on, or about to be: the introduction waits for it.
    var isActive: Bool { state == .waiting || state == .playing }

    // MARK: - The window

    /// The main window has just come into being: hide it before it is seen.
    func adopt(_ window: NSWindow) {
        guard state == .waiting, self.window == nil else { return }
        self.window = window
        window.alphaValue = 0
        // The drawn window has no title bar buttons; the real one's come in
        // after it has taken over, rather than popping up as it does.
        Self.buttons(of: window, alpha: 0)
        // Whatever happens, the window is never left invisible.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(PreludeTimeline.total + 4))
            self?.cancel()
        }
        // Let SwiftUI finish sizing it, then put it in the middle and begin.
        Task { [weak self] in
            // A frame for SwiftUI to size it, then up to a second for the
            // introduction to say where its Wordy stands.
            try? await Task.sleep(for: .milliseconds(30))
            guard let self, self.state == .waiting else { return }
            window.center()
            for _ in 0 ..< 60 where self.wordyInWindow == nil {
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard self.state == .waiting else { return }
            self.play()
        }
    }

    /// The library turned out not to be empty after all: show the window as is.
    func cancel() {
        guard isActive else { return }
        cues?.cancel()
        panel?.orderOut(nil)
        panel = nil
        if let window {
            window.alphaValue = 1
            Self.buttons(of: window, alpha: 1)
        }
        finish()
    }

    private static func buttons(of window: NSWindow, alpha: CGFloat, animated: Bool = false) {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(kind) else { continue }
            if animated { button.animator().alphaValue = alpha } else { button.alphaValue = alpha }
        }
    }

    /// Waits until the window is the window, then returns at once ever after.
    func untilFinished() async {
        guard isActive else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// A click or Escape: straight to the window.
    func skip() {
        guard state == .playing else { return }
        let now = Date().timeIntervalSince(began)
        let to = PreludeTimeline.skipped(from: now)
        guard to > now else { return }
        began = Date().addingTimeInterval(-to)
        cues?.cancel()
        IntroSound.shared.play(.settle)
        scheduleEnd()
    }

    // MARK: - Playing

    private func play() {
        guard let window, let screen = window.screen ?? NSScreen.main else { cancel(); return }

        let frame = screen.frame
        // The panel's own points: SwiftUI's, y downwards from the top of the screen.
        func local(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        let windowRect = local(window.frame)
        // Where the window's Wordy stands, on the screen: from the window's
        // own content view, whatever its title bar does.
        var landing = CGPoint(x: windowRect.midX, y: windowRect.minY + windowRect.height * IntroLayout.restingHeight)
        if let view = window.contentView {
            let inView = wordyInWindow
                ?? CGPoint(x: view.bounds.midX, y: view.bounds.height * IntroLayout.restingHeight)
            let flipped = view.isFlipped ? inView : CGPoint(x: inView.x, y: view.bounds.height - inView.y)
            let onScreen = window.convertPoint(toScreen: view.convert(flipped, to: nil))
            landing = CGPoint(x: onScreen.x - frame.minX, y: frame.maxY - onScreen.y)
        }

        let moves = PreludeMoves(screen: PlaneRect(local(screen.visibleFrame)), to: PlanePoint(landing), size: IntroLayout.wordySize)
        let scene = PreludeScene(
            stage: self,
            moves: moves,
            outline: PreludeOutline(rect: PlaneRect(windowRect), radius: IntroLayout.windowCorner)
        )
        let panel = PreludePanel(frame: frame, content: scene) { [weak self] in self?.skip() }
        self.panel = panel

        state = .playing
        began = Date()
        NSApp.activate()
        panel.orderFrontRegardless()
        panel.makeKey()
        IntroSound.shared.begin()

        cues = Task { [weak self] in
            for (time, cue) in PreludeTimeline.cues {
                guard let self else { return }
                let wait = time - Date().timeIntervalSince(self.began)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                IntroSound.shared.play(cue)
            }
        }
        scheduleEnd()
    }

    private func scheduleEnd() {
        ending?.cancel()
        ending = Task { [weak self] in
            guard let self else { return }
            let wait = PreludeTimeline.start(of: .handingOff) - Date().timeIntervalSince(self.began)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self.handOff()
        }
    }

    /// The drawn window becomes the real one.
    ///
    /// Not a cross-fade: two half-transparent layers let the desktop show
    /// through in the middle, and that dip is what made the hand-over seen.
    /// The window comes up whole under the panel, which looks exactly like it,
    /// is given a moment to draw itself (its Wordy was paused while it could
    /// not be seen), and only then does the panel fade away off the top of it.
    private func handOff() {
        guard state == .playing, let window else { cancel(); return }
        window.alphaValue = 1
        window.makeKeyAndOrderFront(nil)
        let panel = self.panel
        finish()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.5
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel?.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    panel?.orderOut(nil)
                    self?.panel = nil
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.45
                        Self.buttons(of: window, alpha: 1, animated: true)
                    }
                }
            }
        }
    }

    private func finish() {
        state = .finished
        let waiting = waiters
        waiters = []
        waiting.forEach { $0.resume() }
    }
}

/// The numbers the prelude and the introduction share, so that the hand-over
/// is seamless.
enum IntroLayout {
    /// Wordy's size in the middle of the introduction.
    static let wordySize: CGFloat = 170
    /// Where it stands before the first question, as a part of the content's height.
    static let restingHeight = 0.47
    /// The corner of a window with a title bar and no toolbar.
    static let windowCorner: CGFloat = 16
}

/// A clear panel over the whole screen, above everything, that takes a click
/// or Escape as "skip".
final class PreludePanel: NSPanel {

    private let onSkip: () -> Void

    init(frame: CGRect, content: some View, onSkip: @escaping () -> Void) {
        self.onSkip = onSkip
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        contentView = host
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    override func mouseDown(with event: NSEvent) { onSkip() }

    override func keyDown(with event: NSEvent) {
        // Escape, Return or Space.
        if [53, 36, 49].contains(event.keyCode) { onSkip() } else { super.keyDown(with: event) }
    }
}

/// Hides the main window the moment it exists, on a first launch.
struct PreludeWindowCatcher: NSViewRepresentable {

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) {}

    final class Catcher: NSView {
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            // As early as AppKit allows: before the window is drawn on screen.
            if let newWindow, PreludeStage.shared.state == .waiting { newWindow.alphaValue = 0 }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { PreludeStage.shared.adopt(window) }
        }
    }
}
