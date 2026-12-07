import AppKit
import SwiftUI

/// The chat about a card, in a window of its own beside the sitting's sheet.
///
/// Wordy travels between two points: 0, its place in the card's corner, and 1,
/// beside the sheet, level with its top. Opening the chat moves it from 0 to 1
/// and opens the glass under it; closing it moves it from 1 back to 0, where
/// the button it left is waiting. Nothing else changes on the way — not its
/// size, not the window — so the motion is one smooth line.
///
/// The window has no frame and no background of its own and is given its
/// frame once, large enough for both points and the tallest chat. It takes the
/// mouse only while the pointer is over Wordy or the glass; elsewhere clicks
/// go through to the card under it (macOS does not pass them through clear
/// pixels by itself). It hangs from the sheet
/// as a child window, so it moves with it; where it stands is
/// `ChatWindowPlacement`.
@MainActor
final class WordyChatWindow {

    /// What the window shows, read by its SwiftUI content.
    @Observable
    @MainActor
    final class Stage {
        /// Where Wordy is between its two points: 0 in the card's corner, 1
        /// beside the sheet.
        var progress: CGFloat = 0
        /// Its two points, in the window's own coordinates (top left origin).
        var from: CGPoint = .zero
        var to: CGPoint = .zero
        /// Wordy shown at all. When the chat is opened without it — Wordy is
        /// hidden in the sitting — it fades in at point 1 instead of flying.
        var showsWordy = true
        var showsChat = false
        /// Wordy is on its way. It does not grow under the pointer then: the
        /// pointer is still where it was clicked.
        var isFlying = false
        /// Reduce Motion: Wordy and the glass only fade, without travelling or
        /// changing size (Д-028).
        var onlyFades = false
        var placement: ChatWindowPlacement?
        /// The window's frame, in screen coordinates.
        var window: CGRect = .zero
        var wordyContent = AnyView(EmptyView())
        var chatContent = AnyView(EmptyView())
        /// The glass's height as drawn, for where the window takes the mouse.
        @ObservationIgnored var chatHeight: CGFloat = 0
    }

    let stage = Stage()

    /// Whether the learner is typing in the chat: the card has no keys then.
    var keyChanged: (Bool) -> Void = { _ in }

    /// Wordy has left the card's corner: the button there can hide.
    var departed: () -> Void = {}

    /// Wordy is back at the card's corner and the window is gone.
    var closed: () -> Void = {}

    var isOpen: Bool { panel != nil }

    private var panel: Panel?
    private weak var sheet: NSWindow?
    private var flies = true
    private var observers: [NSObjectProtocol] = []
    private var pointerWatch: Timer?
    /// Bumped by every open and close, so a motion that finishes after the
    /// learner changed their mind does nothing.
    private var generation = 0

    /// One curve, no bounce: an overshoot past point 0 would show as a jolt
    /// where the waiting button takes over.
    static let flight = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.45)
    static let glass = Animation.smooth(duration: 0.3)
    /// With Reduce Motion: a fade, shorter than a journey.
    static let fade = Animation.easeInOut(duration: 0.25)

    private var motion: Animation { stage.onlyFades ? Self.fade : Self.flight }

    /// Opens the chat. `anchor` is the button the chat is opened from: Wordy
    /// in the card's corner, which then flies (`flies`), or the chat button in
    /// the sheet's header when Wordy is hidden, which only gives the sheet.
    func open(from anchor: NSView, flies: Bool, wordy: AnyView, chat: AnyView) {
        guard panel == nil,
              let sheet = anchor.window,
              let screen = sheet.screen
        else { return }

        generation += 1
        let run = generation
        self.sheet = sheet
        // With Reduce Motion Wordy leaves the corner and fades in beside the
        // sheet, as it does when it was hidden; the corner is told it left all
        // the same (`departed`).
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let flies = flies && !reduceMotion
        self.flies = flies
        stage.onlyFades = reduceMotion

        let placement = ChatWindowPlacement(sheet: sheet.frame, screen: screen.visibleFrame)
        let start = flies
            ? sheet.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            : placement.wordy
        // Fixed for as long as the chat is open: both points and the tallest
        // chat. Nothing is ever placed against a frame that is changing.
        let frame = placement.flightWindow(from: start, chatHeight: placement.maxChatHeight)

        stage.placement = placement
        stage.window = frame
        stage.from = local(CGPoint(x: start.midX, y: start.midY), in: frame)
        stage.to = local(CGPoint(x: placement.wordy.midX, y: placement.wordy.midY), in: frame)
        stage.progress = flies ? 0 : 1
        stage.showsWordy = flies
        stage.showsChat = false
        stage.isFlying = true
        stage.wordyContent = wordy
        stage.chatContent = chat

        let panel = Panel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // While Wordy moves, the pointer must not catch it or the window.
        panel.ignoresMouseEvents = true
        panel.onCancel = { [weak self] in self?.returnKeys() }
        // The window keeps the frame it is given: the content is held in a
        // plain view, so its own fitting size never resizes the window.
        let host = NSHostingView(rootView: WordyChatScene(stage: stage))
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        host.frame = container.bounds
        container.addSubview(host)
        panel.contentView = container
        self.panel = panel
        watchKey(of: panel)

        sheet.addChildWindow(panel, ordered: .above)

        // A turn of the run loop first: the window is on screen with Wordy
        // exactly over the button, the button hides under it, and only then
        // does Wordy move.
        DispatchQueue.main.async { [self] in
            guard run == generation else { return }
            departed()
            withAnimation(motion) {
                stage.progress = 1
                stage.showsWordy = true
            } completion: { [self] in
                guard run == generation, let panel = self.panel else { return }
                stage.isFlying = false
                withAnimation(Self.glass) { stage.showsChat = true }
                watchPointer()
                panel.makeKey()
            }
        }
    }

    /// The content changed — another AI took over the conversation.
    func update(wordy: AnyView, chat: AnyView) {
        stage.wordyContent = wordy
        stage.chatContent = chat
    }

    /// Gives the keyboard back to the card, leaving the chat open.
    func returnKeys() {
        sheet?.makeKey()
    }

    /// Moves Wordy back to point 0 and takes the window away.
    func close(animated: Bool) {
        guard let panel else { return }
        generation += 1
        let run = generation

        guard animated else {
            tearDown()
            return
        }

        stopWatchingPointer()
        panel.ignoresMouseEvents = true
        stage.isFlying = true
        // The keys go back to the card at once, not after the flight.
        returnKeys()
        withAnimation(.smooth(duration: 0.2)) { stage.showsChat = false }
        withAnimation(motion) {
            if flies {
                stage.progress = 0
            } else {
                stage.showsWordy = false
            }
        } completion: { [self] in
            guard run == generation else { return }
            tearDown()
        }
    }

    // MARK: -

    private func tearDown() {
        stopWatchingPointer()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        // The button in the card's corner comes back first, under Wordy, and
        // the window goes a moment later: never a frame with neither.
        keyChanged(false)
        closed()
        if let panel {
            let sheet = self.sheet
            panel.ignoresMouseEvents = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                sheet?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
        }
        panel = nil
        stage.isFlying = false
    }

    /// Where the window takes the mouse: Wordy and the glass, in screen
    /// coordinates.
    private var solid: [CGRect] {
        guard let placement = stage.placement else { return [] }
        var parts = [placement.wordy]
        if stage.showsChat {
            parts.append(placement.chat(height: stage.chatHeight))
        }
        return parts.map { $0.insetBy(dx: -2, dy: -2) }
    }

    /// Thirty times a second, while the chat is open: the window takes the
    /// mouse over Wordy and the glass and lets it through everywhere else.
    /// Polling, because a window that ignores the mouse gets no events to say
    /// the pointer has come back.
    private func watchPointer() {
        stopWatchingPointer()
        updateMouse()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerWatch = timer
    }

    private func stopWatchingPointer() {
        pointerWatch?.invalidate()
        pointerWatch = nil
    }

    private func updateMouse() {
        guard let panel, !stage.isFlying else { return }
        let pointer = NSEvent.mouseLocation
        let over = solid.contains { $0.contains(pointer) }
        if panel.ignoresMouseEvents == over {
            panel.ignoresMouseEvents = !over
        }
    }

    private func local(_ point: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
    }

    private func watchKey(of panel: NSWindow) {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(center.addObserver(forName: name, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let panel = self.panel else { return }
                    self.keyChanged(panel.isKeyWindow)
                }
            })
        }
    }

    /// A window with no frame that can still be typed into.
    private final class Panel: NSPanel {
        /// Esc anywhere in the chat, field or not.
        var onCancel: () -> Void = {}

        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }

        override func cancelOperation(_ sender: Any?) {
            onCancel()
        }
    }
}

/// What the chat's window draws: Wordy, and the glass under it.
private struct WordyChatScene: View {
    let stage: WordyChatWindow.Stage

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear

            if let placement = stage.placement {
                if stage.showsChat {
                    let chat = placement.chat(height: 0)
                    stage.chatContent
                        .frame(width: ChatWindowPlacement.chatWidth)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                            stage.chatHeight = height
                        }
                        .offset(
                            x: chat.minX - stage.window.minX,
                            y: stage.window.maxY - chat.maxY
                        )
                        .transition(
                            stage.onlyFades ? .opacity : .opacity.combined(with: .scale(
                                scale: 0.9,
                                anchor: placement.side == .right ? .topLeading : .topTrailing
                            ))
                        )
                }

                stage.wordyContent
                    .environment(\.wordyHovers, !stage.isFlying)
                    .fixedSize()
                    .opacity(stage.showsWordy ? 1 : 0)
                    .scaleEffect(stage.showsWordy || stage.onlyFades ? 1 : 0.6)
                    .position(
                        x: stage.from.x + (stage.to.x - stage.from.x) * stage.progress,
                        y: stage.from.y + (stage.to.y - stage.from.y) * stage.progress
                    )
            }
        }
        .frame(width: stage.window.width, height: stage.window.height, alignment: .topLeading)
    }
}
