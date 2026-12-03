import Foundation
import Security

nonisolated struct KeychainError: Error, Equatable {
    let status: OSStatus
}

/// API keys in the login Keychain — never in a file the app writes.
///
/// The data-protection keychain is not used: it asks for an entitlement the
/// app, signed ad hoc, does not have. So macOS may ask once for access after
/// the app is rebuilt or updated.
nonisolated struct KeychainKeyStore: APIKeyStore {

    static let service = "com.words.app.api-keys"

    /// The one the app reads through: each key once a run (`RememberedKeyStore`).
    static let shared = RememberedKeyStore(KeychainKeyStore())

    private func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
        ]
    }

    func key(for account: String) -> String? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func setKey(_ key: String, for account: String) throws {
        let data = Data(key.utf8)
        let updated = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw KeychainError(status: updated) }

        var item = query(account)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        item[kSecAttrLabel as String] = "Words API key (\(account))" // not UI: the label stored with the Keychain item
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeychainError(status: added) }
    }

    func removeKey(for account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    func accounts() -> [String: Date] {
        let request: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]]
        else { return [:] }
        var out: [String: Date] = [:]
        for item in items {
            guard let account = item[kSecAttrAccount as String] as? String else { continue }
            out[account] = item[kSecAttrModificationDate as String] as? Date ?? .distantPast
        }
        return out
    }
}

extension APIConnectionStore {
    /// The store the app runs with: settings in `UserDefaults`, the key in the Keychain.
    static var live: APIConnectionStore {
        APIConnectionStore(defaults: .standard, keys: KeychainKeyStore.shared)
    }
}
