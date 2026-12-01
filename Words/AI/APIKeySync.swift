import Foundation

/// The same API keys in Words and in Words EX: the last change wins.
///
/// A key the browser sent goes to the Keychain and nowhere else. It never
/// changes which AI answers or which connection is set up (DECISIONS п. 193).
/// Keys go the other way only while the learner's switch is on, and only those
/// the browser has a place for.
struct APIKeySync {

    let defaults: UserDefaults
    let keys: any APIKeyStore
    var now: () -> Date = { Date() }

    var isSharing: Bool { defaults.bool(forKey: APIKeyLedger.sharingKey) }

    private var milliseconds: Int64 { Int64(now().timeIntervalSince1970 * 1000) }

    // MARK: - The ledger

    var ledger: APIKeyLedger { APIKeyLedger.read(defaults.data(forKey: APIKeyLedger.defaultsKey)) }

    private func write(_ ledger: APIKeyLedger) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        defaults.set(data, forKey: APIKeyLedger.defaultsKey)
    }

    /// The key of `connection` was typed, replaced or removed here. Later than
    /// anything known about it, even if the clock was set back.
    func noteChange(of connection: APIConnection, removed: Bool) {
        var ledger = ledger
        let before = ledger.records[connection.keyAccount]
        ledger.records[connection.keyAccount] = APIKeyRecord(
            provider: connection.provider, address: connection.trimmedAddress,
            model: Self.hint(connection.model) ?? before?.model,
            changedAt: max(milliseconds, (before?.changedAt ?? 0) + 1), isRemoved: removed)
        write(ledger)
    }

    /// The address or the model changed and the key did not: that is not a
    /// change of the key.
    func noteDetails(of connection: APIConnection) {
        var ledger = ledger
        guard var record = ledger.records[connection.keyAccount] else { return }
        record.address = connection.trimmedAddress
        record.model = Self.hint(connection.model) ?? record.model
        guard record != ledger.records[connection.keyAccount] else { return }
        ledger.records[connection.keyAccount] = record
        write(ledger)
    }

    /// The model to put into the form when the learner picks this service.
    func modelHint(for connection: APIConnection) -> String? {
        ledger.records[connection.keyAccount]?.model
    }

    /// Keys saved before the ledger existed enter it with the date the
    /// Keychain keeps. A service whose address is not known stays out.
    func adoptOldKeys(current: APIConnection?) {
        var ledger = ledger
        for (account, date) in keys.accounts() where ledger.records[account] == nil {
            let known: APIConnection?
            if let current, current.keyAccount == account {
                known = current
            } else {
                known = APIPreset.all.lazy
                    .map { APIConnection(provider: $0.provider, address: $0.address, model: "") }
                    .first { $0.keyAccount == account }
            }
            guard let known else { continue }
            ledger.records[account] = APIKeyRecord(
                provider: known.provider, address: known.trimmedAddress, model: Self.hint(known.model),
                changedAt: min(Int64(date.timeIntervalSince1970 * 1000), milliseconds))
        }
        if ledger != self.ledger { write(ledger) }
    }

    private static func hint(_ model: String?) -> String? {
        let text = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    // MARK: - From the browser

    struct Taken: Equatable {
        /// The services whose key changed.
        var accounts: Set<String> = []
        var saved = 0
        /// The Keychain refused one; those before it are in.
        var failed = false
    }

    /// Takes what is newer than what is here.
    func take(_ items: [APIKeyItem], current: APIConnection?) -> Taken {
        adoptOldKeys(current: current)
        var taken = Taken()
        for item in items {
            let account = item.connection.keyAccount
            // Read again for each item: an earlier one may be the same service.
            var ledger = ledger
            let own = ledger.records[account]
            let hasKey = keys.accounts()[account] != nil

            let at: Int64
            if let given = item.changedAt, given > 0 {
                at = min(given, milliseconds)
                if let own, own.changedAt >= at { continue }
            } else {
                // Typed nobody knows when: it must not replace anything.
                guard item.key != nil, !hasKey, own?.isRemoved != true else { continue }
                at = milliseconds
            }

            do {
                if let key = item.key {
                    try keys.setKey(key, for: account)
                } else {
                    guard isSharing, hasKey else { continue }
                    try keys.removeKey(for: account)
                }
            } catch {
                taken.failed = true
                return taken
            }
            // After the Keychain: the ledger never speaks of what is not there.
            ledger.records[account] = APIKeyRecord(
                provider: item.provider, address: item.connection.trimmedAddress,
                model: Self.hint(item.model) ?? own?.model, changedAt: at, isRemoved: item.key == nil)
            write(ledger)
            taken.accounts.insert(account)
            taken.saved += 1
        }
        return taken
    }

    // MARK: - To the browser

    /// What is newer here than what the browser has, for the places it has:
    /// Claude, Gemini and one service that speaks OpenAI's language. A key is
    /// read from the Keychain only when it is about to be sent.
    func give(known: [APIKeyKnown], current: APIConnection?) -> [APIKeyItem] {
        guard isSharing else { return [] }
        adoptOldKeys(current: current)
        let ledger = ledger
        let theirs = Dictionary(known.map { ($0.connection.keyAccount, $0.changedAt) }, uniquingKeysWith: max)

        var accounts = [APIProvider.anthropic, .gemini].map {
            APIConnection(provider: $0, address: $0.defaultAddress, model: "").keyAccount
        }
        if let place = known.first(where: { $0.provider == .openAICompatible }) {
            accounts.append(place.connection.keyAccount)
        } else if let last = ledger.records
            .filter({ $0.value.provider == .openAICompatible && !$0.value.isRemoved && $0.value.connection.needsKey })
            .max(by: { ($0.value.changedAt, $0.key) < ($1.value.changedAt, $1.key) }) {
            accounts.append(last.key)
        }

        return accounts.compactMap { account in
            guard let record = ledger.records[account] else { return nil }
            var item = APIKeyItem(
                provider: record.provider, address: record.address, model: record.model,
                key: nil, changedAt: record.changedAt)
            if let at = theirs[account] {
                guard record.changedAt > at else { return nil }
            } else if record.isRemoved {
                return nil
            }
            if record.isRemoved { return item }
            guard let key = keys.key(for: account), !key.isEmpty else { return nil }
            item.key = key
            return item
        }
    }

    // MARK: - The bridge

    /// The answer to `keys.put` or `keys.get`, and the accounts whose key changed.
    func answer(
        _ op: String, _ request: [String: Any], current: APIConnection?, changed: (Set<String>) -> Void
    ) -> Result<[String: Any], BridgeKeys.Problem> {
        do throws(BridgeKeys.Problem) {
            guard op == "keys.put" else {
                let known = try BridgeKeys.known(of: request)
                guard isSharing else { throw .off }
                let items = give(known: known, current: current)
                return .success(BridgeKeys.value(of: items, latest: ledger.latestChange))
            }
            let items = try BridgeKeys.items(of: request)
            let touched = take(items, current: current)
            if !touched.accounts.isEmpty { changed(touched.accounts) }
            if touched.failed { throw .keychain }
            return .success(["saved": touched.saved])
        } catch {
            return .failure(error)
        }
    }
}
