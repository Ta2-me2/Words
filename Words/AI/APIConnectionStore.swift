import Foundation

/// The API connection the learner set up: the address and model in the app's
/// settings, the key in the key store.
struct APIConnectionStore {

    static let defaultsKey = "apiConnection"

    let defaults: UserDefaults
    let keys: any APIKeyStore

    /// `nil` when there is none, or what is stored cannot be read.
    func load() -> APIConnection? {
        guard let data = defaults.data(forKey: Self.defaultsKey) else { return nil }
        return try? JSONDecoder().decode(APIConnection.self, from: data)
    }

    /// `key` of `nil` leaves the stored key alone; an empty one removes it.
    func save(_ connection: APIConnection, key: String?) throws {
        if let key {
            if key.isEmpty {
                try keys.removeKey(for: connection.keyAccount)
            } else {
                try keys.setKey(key, for: connection.keyAccount)
            }
        }
        defaults.set(try JSONEncoder().encode(connection), forKey: Self.defaultsKey)
    }

    func key(for connection: APIConnection) -> String? {
        keys.key(for: connection.keyAccount)
    }
}
