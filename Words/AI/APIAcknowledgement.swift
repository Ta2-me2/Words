import Foundation

/// Which API services the learner has been warned about and agreed to. The
/// warning is shown once per service; a server on this Mac needs none,
/// because nothing leaves it.
struct APIAcknowledgement {

    static let defaultsKey = "apiAcknowledged"

    let defaults: UserDefaults

    static var live: APIAcknowledgement { APIAcknowledgement(defaults: .standard) }

    private var accounts: Set<String> {
        Set(defaults.stringArray(forKey: Self.defaultsKey) ?? [])
    }

    func isAcknowledged(_ connection: APIConnection) -> Bool {
        connection.isOnThisMac || accounts.contains(connection.keyAccount)
    }

    func acknowledge(_ connection: APIConnection) {
        defaults.set(accounts.union([connection.keyAccount]).sorted(), forKey: Self.defaultsKey)
    }
}
