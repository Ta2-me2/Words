import Foundation

/// What `settings.get` says about the AI the learner chose in Words, read from
/// the app's own settings. The key of an API connection is in the Keychain and
/// is never read here.
nonisolated enum BridgeSettings {

    static let appDomain = "com.words.app"
    /// `AIEngines.storageKey` (the checks keep the two equal).
    static let choiceKey = "companion"
    /// `APIConnectionStore.defaultsKey` (the checks keep the two equal).
    static let connectionKey = "apiConnection"
    /// Names of the local models by stored id: the catalogue and the old Gemma 3 (checked).
    static let localNames: [String: String] = [
        "qwen35-2b": "Qwen3.5-2B", "gemma4-e4b": "Gemma 4 E4B",
        "qwen35-4b": "Qwen3.5-4B", "qwen35-9b": "Qwen3.5-9B", "gemma-3-4b": "Gemma 3 4B",
    ]

    /// The app's settings as the broker reads them: through cfprefsd, which
    /// works from a process that is not the app.
    static func live(_ key: String) -> Any? {
        CFPreferencesAppSynchronize(appDomain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, appDomain as CFString)
    }

    /// When a key was last changed in Words, or `nil` while keys are not shared
    /// with the browser. Never a key: they are in the Keychain.
    static func keysChangedAt(read: (String) -> Any?) -> Int64? {
        guard read(APIKeyLedger.sharingKey) as? Bool == true else { return nil }
        return APIKeyLedger.read(read(APIKeyLedger.defaultsKey) as? Data).latestChange
    }

    /// The `engine` of `settings.get`.
    static func engine(read: (String) -> Any?) -> [String: Any] {
        let stored = read(choiceKey) as? String ?? "apple"
        switch stored {
        case "apple":
            return ["choice": "apple", "name": "Apple Intelligence", "isCloud": false]
        case "api":
            let connection = (read(connectionKey) as? Data).flatMap { try? JSONDecoder().decode(APIConnection.self, from: $0) }
            let model = connection?.model.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var out: [String: Any] = [
                "choice": "api", "name": model.isEmpty ? "API" : model,
                "isCloud": !(connection?.isOnThisMac ?? false),
            ]
            if let connection { out["provider"] = connection.provider.title }
            return out
        default:
            return ["choice": "local", "name": localNames[stored] ?? stored, "isCloud": false]
        }
    }
}
