import Foundation

/// Where API keys are kept. The app uses the Keychain; the checks use memory.
nonisolated protocol APIKeyStore: Sendable {
    func key(for account: String) -> String?
    func setKey(_ key: String, for account: String) throws
    func removeKey(for account: String) throws
}
