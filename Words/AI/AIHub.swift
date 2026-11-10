import Foundation
import Observation

/// The one place that says which engine answers.
///
/// Nothing else picks one, and nothing here ever moves to another engine on
/// its own: a failure stays a failure until the learner chooses otherwise
/// (С16). Otherwise a card's words could leave for the cloud without anyone
/// having asked.
///
/// Knows nothing of Foundation Models or MLX — the engines come from `make`,
/// so the rules above are checked with fake ones.
@Observable
final class AIHub {

    private(set) var choice: AIEngineChoice
    private(set) var engine: any AIEngine

    @ObservationIgnored private let make: (AIEngineChoice) -> any AIEngine
    @ObservationIgnored private let remember: (AIEngineChoice) -> Void

    init(
        choice: AIEngineChoice,
        make: @escaping (AIEngineChoice) -> any AIEngine,
        remember: @escaping (AIEngineChoice) -> Void
    ) {
        self.choice = choice
        self.make = make
        self.remember = remember
        self.engine = make(choice)
    }

    /// Makes the engine again, with the same choice: the API's address, model
    /// or key was changed in Settings, and an engine reads them once. The
    /// engine it replaces is not unloaded — it is the same kind, and a model
    /// it shares would only have to be loaded again.
    func refresh() {
        engine = make(choice)
    }

    /// The learner's choice in Settings. The engine it replaces lets go of its
    /// memory: a model holds gigabytes while it is loaded.
    func select(_ choice: AIEngineChoice) {
        guard choice != self.choice else { return }
        let old = engine
        self.choice = choice
        engine = make(choice)
        remember(choice)
        Task { await old.unload() }
    }
}
