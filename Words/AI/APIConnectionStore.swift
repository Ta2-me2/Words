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

    /// Told of every key typed or removed here, so that Words EX can have it too.
    var sync: APIKeySync { APIKeySync(defaults: defaults, keys: keys) }

    /// `key` of `nil` leaves the stored key alone; an empty one removes it.
    func save(_ connection: APIConnection, key: String?) throws {
        if let key {
            if key.isEmpty {
                try removeKey(for: connection)
            } else {
                try keys.setKey(key, for: connection.keyAccount)
                sync.noteChange(of: connection, removed: false)
            }
        }
        sync.noteDetails(of: connection)
        defaults.set(try JSONEncoder().encode(connection), forKey: Self.defaultsKey)
    }

    /// Removing what is not there is not a removal: nothing for Words EX to hear.
    func removeKey(for connection: APIConnection) throws {
        let existed = keys.accounts()[connection.keyAccount] != nil
        try keys.removeKey(for: connection.keyAccount)
        if existed { sync.noteChange(of: connection, removed: true) }
    }

    func key(for connection: APIConnection) -> String? {
        keys.key(for: connection.keyAccount)
    }
}
