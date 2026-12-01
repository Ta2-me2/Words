import Foundation

/// When each API key was last changed, and for which service. Never the key
/// itself: this is stored as plain settings, and the broker reads it to say
/// whether anything is new without starting Words (BRIDGE.md, «Ключи API»).
nonisolated struct APIKeyRecord: Codable, Equatable, Sendable {
    var provider: APIProvider
    var address: String
    /// The model this service was last used with: a hint for the form.
    var model: String?
    /// Milliseconds since 1970: when the key was typed, replaced or removed.
    var changedAt: Int64
    /// The key was removed; kept so that the removal can win over an older key.
    var isRemoved = false

    var connection: APIConnection {
        APIConnection(provider: provider, address: address, model: model ?? "")
    }
}

nonisolated struct APIKeyLedger: Codable, Equatable, Sendable {

    static let defaultsKey = "apiKeyLedger"
    /// The learner's switch: whether `keys.get` gives anything.
    static let sharingKey = "sharesAPIKeys"

    /// By `APIConnection.keyAccount`.
    var records: [String: APIKeyRecord] = [:]

    var latestChange: Int64 { records.values.map(\.changedAt).max() ?? 0 }

    static func read(_ data: Data?) -> APIKeyLedger {
        data.flatMap { try? JSONDecoder().decode(APIKeyLedger.self, from: $0) } ?? APIKeyLedger()
    }
}

/// One key on its way over the bridge, or the news that it was removed.
nonisolated struct APIKeyItem: Equatable, Sendable {
    var provider: APIProvider
    var address: String
    var model: String?
    /// `nil` when the key was removed.
    var key: String?
    /// `nil` when the browser does not know when the key was typed.
    var changedAt: Int64?

    var connection: APIConnection {
        APIConnection(provider: provider, address: address, model: model ?? "")
    }
}

/// What the browser already has in one of its places, without the key.
nonisolated struct APIKeyKnown: Equatable, Sendable {
    var provider: APIProvider
    var address: String
    var changedAt: Int64

    var connection: APIConnection {
        APIConnection(provider: provider, address: address, model: "")
    }
}
