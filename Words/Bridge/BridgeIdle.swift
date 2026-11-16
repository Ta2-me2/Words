import Foundation

/// When a Words that the broker started puts itself away.
///
/// Decided from the wall clock and the last time anybody asked for anything,
/// not from counting timer ticks: a hidden app without a window can have its
/// timers delayed (App Nap, spike 22a), and a tick that comes late must still
/// take the right step. Only a Words started for the broker and never given a
/// window is ever unloaded or quit; a Words the learner opened keeps its model.
nonisolated enum BridgeIdle {

    /// N: the model is let go after this long without a request (DECISIONS п. 170).
    static let unloadAfter: TimeInterval = 5 * 60
    /// M: Words quits after this long, when its window was never opened.
    static let quitAfter: TimeInterval = 30 * 60

    struct State: Equatable {
        var headless: Bool
        var windowOpened: Bool
        var busy: Bool
        var modelLoaded: Bool
        var lastActivity: Date
    }

    enum Step: Equatable {
        case unload
        case quit
    }

    static func steps(_ state: State, now: Date) -> [Step] {
        guard state.headless, !state.windowOpened, !state.busy else { return [] }
        let idle = now.timeIntervalSince(state.lastActivity)
        // The clock went back: nothing can be said about how long it was quiet.
        guard idle >= 0 else { return [] }
        if idle >= quitAfter { return [.quit] }
        if state.modelLoaded, idle >= unloadAfter { return [.unload] }
        return []
    }
}
