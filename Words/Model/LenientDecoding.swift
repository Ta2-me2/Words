import Foundation

/// A value this version has no safe stand-in for.
///
/// Thrown from a type's own `init(from:)` when what it was handed is something
/// a newer version wrote and nothing here can mean: a sitting of a kind of
/// study that does not exist yet, a card of a direction that does not exist
/// yet. A list that is allowed to lose its entries (`decodeDroppingUnknown`)
/// catches exactly this and nothing else, so a file that is simply damaged
/// still fails loudly.
nonisolated struct UnknownValue: Error {}

extension KeyedDecodingContainer {

    /// A value of a string-backed enumeration, or `nil` when it is missing,
    /// not a string, or a case this version does not have.
    ///
    /// Going through the string is what keeps one unfamiliar value from
    /// making the whole file unreadable: decoding straight into the
    /// enumeration throws, and a library is only as readable as its least
    /// familiar word.
    nonisolated func decodeKnown<T: RawRepresentable>(_ type: T.Type, forKey key: Key) -> T? where T.RawValue == String {
        guard let raw = try? decodeIfPresent(String.self, forKey: key) else { return nil }
        return T(rawValue: raw)
    }

    /// A list, minus the entries that threw `UnknownValue`.
    nonisolated func decodeDroppingUnknown<T: Decodable>(_ type: [T].Type, forKey key: Key) throws -> [T]? {
        guard let slots = try decodeIfPresent([Slot<T>].self, forKey: key) else { return nil }
        return slots.compactMap(\.value)
    }

    private nonisolated struct Slot<T: Decodable>: Decodable {
        let value: T?

        init(from decoder: any Decoder) throws {
            do {
                value = try T(from: decoder)
            } catch is UnknownValue {
                value = nil
            }
        }
    }
}
