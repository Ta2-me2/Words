import Foundation

/// The engines the app really has.
enum AIEngines {
    /// The key the choice has always been kept under, so a choice made before
    /// the AI layer existed is still the choice.
    static let storageKey = "companion"

    static func make(_ choice: AIEngineChoice, modelsFolder: URL) -> any AIEngine {
        switch choice {
        case .apple: AppleEngine()
        case .api:
            APIEngine(
                connection: APIConnectionStore.live.load(),
                keys: KeychainKeyStore.shared,
                transport: URLSessionTransport()
            )
        case .local(let id): LocalModelEngine(modelID: id, folder: modelsFolder)
        }
    }
}

extension AIHub {
    /// The hub the app runs with: the choice kept in `UserDefaults`, real engines.
    static func live(modelsFolder: URL) -> AIHub {
        let stored = UserDefaults.standard.string(forKey: AIEngines.storageKey) ?? "apple"
        return AIHub(
            choice: AIEngineChoice(stored: stored),
            make: { AIEngines.make($0, modelsFolder: modelsFolder) },
            remember: { UserDefaults.standard.set($0.stored, forKey: AIEngines.storageKey) }
        )
    }
}
