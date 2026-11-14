import Foundation
import Observation

/// Seconds since launch: small numbers for `sin`.
nonisolated enum WordyClock {
    static let origin = Date.now
    static func now() -> Double { Date.now.timeIntervalSince(origin) }
}

/// Holds a `WordyMind` and tells the view which state it is in, including the
/// moment a reaction runs out. Knows nothing of windows.
@Observable
final class WordyDriver {

    private(set) var state: WordyState

    @ObservationIgnored private var mind = WordyMind()
    @ObservationIgnored private let clock: () -> Double
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(clock: @escaping () -> Double = WordyClock.now) {
        self.clock = clock
        self.state = WordyMind().state(at: clock())
    }

    deinit { timer?.cancel() }

    func update(layer: WordyLayer) {
        mind.setLayer(layer)
        refresh()
    }

    func react(_ reaction: WordyState) {
        if mind.react(reaction, at: clock()) { refresh() }
    }

    func sleep() {
        if mind.sleep(at: clock()) { refresh() }
    }

    func wake() {
        mind.wake()
        refresh()
    }

    func refresh() {
        let now = clock()
        let new = mind.state(at: now)
        if new != state { state = new }
        timer?.cancel()
        timer = nil
        if let next = mind.nextChange(after: now) {
            timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(next - now))
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }
}

/// A reaction a screen asks of the Wordy it shows. Each one carries its own
/// number, so that the same reaction twice in a row is two reactions.
struct WordyReaction: Equatable {
    let state: WordyState
    let id: Int
}
