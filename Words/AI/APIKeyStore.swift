import Foundation
import Synchronization

/// Where API keys are kept. The app uses the Keychain; the checks use memory.
nonisolated protocol APIKeyStore: Sendable {
    func key(for account: String) -> String?
    func setKey(_ key: String, for account: String) throws
    func removeKey(for account: String) throws
    /// Every account that has a key and when the key was last written. Never
    /// reads a key, so macOS asks the learner nothing.
    func accounts() -> [String: Date]
}

/// Reads each key from the store under it once while the app runs, and keeps
/// what it wrote. A Keychain read may make macOS ask the learner for their
/// password — every read, after the app was rebuilt or updated — and the
/// chats look at the key while they draw: that asked again and again
/// (DECISIONS п. 202). A key that could not be read is not asked for again
/// until it is written.
nonisolated final class RememberedKeyStore: APIKeyStore {
    private let base: any APIKeyStore
    /// By account; `.some(nil)` is a key known to be missing.
    private let remembered = Mutex<[String: String?]>([:])

    init(_ base: any APIKeyStore) {
        self.base = base
    }

    func key(for account: String) -> String? {
        if let known = remembered.withLock({ $0[account] }) { return known }
        let read = base.key(for: account)
        remembered.withLock { $0[account] = .some(read) }
        return read
    }

    func setKey(_ key: String, for account: String) throws {
        try base.setKey(key, for: account)
        remembered.withLock { $0[account] = .some(key) }
    }

    func removeKey(for account: String) throws {
        try base.removeKey(for: account)
        remembered.withLock { $0[account] = .some(nil) }
    }

    func accounts() -> [String: Date] { base.accounts() }
}
