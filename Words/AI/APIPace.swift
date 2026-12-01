import Foundation

/// Keeps a free tier's requests inside its minute. One for the whole app: the
/// chat, the examples and the browser share one quota, counted per model.
final class APIPace {

    static let shared = APIPace()

    /// A "wait this long" from the service is obeyed once, and only when
    /// somebody looking at the screen would still be waiting.
    static let longestRetry: TimeInterval = 20

    private var windows: [String: RequestWindow] = [:]
    private let now: () -> Date
    private let pause: @MainActor (TimeInterval) async throws -> Void

    init(
        now: @escaping () -> Date = { Date() },
        pause: @escaping @MainActor (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.now = now
        self.pause = pause
    }

    /// Returns when the request may go. Throws only when cancelled, and then
    /// its place is free again.
    func waitForTurn(_ connection: APIConnection) async throws {
        guard connection.usesFreeTier else { return }
        let key = connection.keyAccount + "/" + connection.model
        var window = windows[key] ?? RequestWindow(limit: GeminiModel.freeRequestsPerMinute)
        let delay = window.take(now: now())
        let place = window.times.last
        windows[key] = window
        guard delay > 0 else { return }
        do {
            try await pause(delay)
        } catch {
            if let place { windows[key]?.giveBack(place) }
            throw error
        }
    }

    /// Whether to ask again after a refusal, having waited.
    func waitToRetry(_ refusal: APIRefusal, _ connection: APIConnection) async throws -> Bool {
        guard connection.usesFreeTier, refusal.failure == .rateLimited,
              let delay = refusal.retryAfter, delay <= Self.longestRetry
        else { return false }
        try await pause(delay)
        return true
    }
}

/// A refusal with what the service said about trying again.
nonisolated struct APIRefusal: Error {
    let failure: AIFailure
    let retryAfter: TimeInterval?
}
