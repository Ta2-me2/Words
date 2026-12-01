import Foundation

/// `keys.put` and `keys.get`: the requests read and the answers written, to
/// the letter of BRIDGE.md («Ключи API»). What is done with the keys is
/// `APIKeySync`'s.
nonisolated enum BridgeKeys {

    static let maxItems = 10
    static let maxKeyLength = 4096

    struct Problem: Error, Equatable {
        var code: String
        var message: String

        /// Never quotes the request: there is a key in it.
        static func badRequest(_ message: String) -> Problem { Problem(code: "bad-request", message: message) }
        static let off = Problem(code: "keys-off", message: "Words does not share API keys")
        static let keychain = Problem(code: "io", message: "The key could not be saved to the Keychain")
    }

    static func items(of request: [String: Any]) throws(Problem) -> [APIKeyItem] {
        guard let raw = request["items"] as? [Any], !raw.isEmpty, raw.count <= maxItems else {
            throw .badRequest("items must be a list of 1 to \(maxItems)")
        }
        var out: [APIKeyItem] = []
        for element in raw {
            let fields = try object(element)
            let (provider, address) = try service(fields)
            var item = APIKeyItem(provider: provider, address: address, changedAt: try time(fields))
            item.model = fields["model"] as? String
            if fields["removed"] as? Bool == true {
                guard item.changedAt != nil, fields["key"] == nil else {
                    throw .badRequest("A removal needs changedAt and no key")
                }
            } else {
                guard let key = fields["key"] as? String, !key.isEmpty, key.count <= maxKeyLength,
                      key == key.trimmingCharacters(in: .whitespacesAndNewlines),
                      !key.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
                else { throw .badRequest("key must be a non-empty string with no spaces around it") }
                item.key = key
            }
            out.append(item)
        }
        return out
    }

    static func known(of request: [String: Any]) throws(Problem) -> [APIKeyKnown] {
        guard let value = request["known"], !(value is NSNull) else { return [] }
        guard let raw = value as? [Any], raw.count <= maxItems else {
            throw .badRequest("known must be a list of at most \(maxItems)")
        }
        var out: [APIKeyKnown] = []
        for element in raw {
            let fields = try object(element)
            let (provider, address) = try service(fields)
            out.append(APIKeyKnown(provider: provider, address: address, changedAt: try time(fields) ?? 0))
        }
        return out
    }

    static func value(of items: [APIKeyItem], latest: Int64) -> [String: Any] {
        let list = items.map { item -> [String: Any] in
            var out: [String: Any] = ["provider": item.provider.rawValue, "address": item.address]
            if let model = item.model { out["model"] = model }
            if let at = item.changedAt { out["changedAt"] = at }
            if let key = item.key { out["key"] = key } else { out["removed"] = true }
            return out
        }
        return ["items": list, "keysChangedAt": latest]
    }

    // MARK: - Pieces

    private static func object(_ element: Any) throws(Problem) -> [String: Any] {
        guard let fields = element as? [String: Any] else { throw .badRequest("Every item must be an object") }
        return fields
    }

    private static func service(_ fields: [String: Any]) throws(Problem) -> (APIProvider, String) {
        guard let provider = (fields["provider"] as? String).flatMap(APIProvider.init(rawValue:)) else {
            throw .badRequest("provider must be anthropic, gemini or openai")
        }
        guard let address = fields["address"] as? String,
              APIConnection(provider: provider, address: address, model: "").baseURL != nil
        else { throw .badRequest("address must be https, or http on this Mac") }
        return (provider, address)
    }

    private static func time(_ fields: [String: Any]) throws(Problem) -> Int64? {
        guard let value = fields["changedAt"], !(value is NSNull) else { return nil }
        // A JSON `true` is an NSNumber too.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue >= 0, number.doubleValue < 9e15
        else { throw .badRequest("changedAt must be milliseconds since 1970") }
        return Int64(number.doubleValue)
    }
}
