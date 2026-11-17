import Foundation

/// A `.wordsremove` file from the browser: words the extension added and the
/// learner then took back before they ever met them.
///
/// The contract is `docs/BRIDGE.md` in Words EX, section `remove`. The rule it
/// asks for is narrow on purpose: this takes away what the browser brought and
/// the learner never studied, and nothing else. A word that was in Words before
/// the extension, a word that has been answered even once, and every phrase
/// stay, and so does a deck left empty.
nonisolated struct BrowserRemoval: Equatable, Sendable {

    nonisolated struct Item: Equatable, Sendable {
        var learningCode: String
        var nativeCode: String
        /// The deck as the package named it: names from the top one down,
        /// joined by " › ".
        var deck: String
        var term: String
    }

    var items: [Item]

    nonisolated enum Failure: Error, LocalizedError, Equatable {
        case notJSON
        case unknownVersion
        case badItems

        var errorDescription: String? {
            switch self {
            case .notJSON: String(localized: "It is not a list of words to remove.")
            case .unknownVersion: String(localized: "It was written by a newer version of the bridge.")
            case .badItems: String(localized: "Its list of words is not in the shape Words expects.")
            }
        }
    }

    static let fileExtension = "wordsremove"

    init(items: [Item]) {
        self.items = items
    }

    init(reading url: URL) throws {
        try self.init(parsing: Data(contentsOf: url))
    }

    init(parsing data: Data) throws {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let body = object as? [String: Any]
        else { throw Failure.notJSON }
        guard let v = body["v"] as? NSNumber, v.intValue == 1, v.doubleValue == 1 else {
            throw Failure.unknownVersion
        }
        guard let raw = body["items"] as? [Any], !raw.isEmpty else { throw Failure.badItems }
        var items: [Item] = []
        for element in raw {
            guard let fields = element as? [String: Any],
                  let learning = fields["learningCode"] as? String, !learning.isEmpty,
                  let native = fields["nativeCode"] as? String, !native.isEmpty,
                  let deck = fields["deck"] as? String, !deck.isEmpty,
                  let term = fields["term"] as? String, !term.isEmpty
            else { throw Failure.badItems }
            items.append(Item(learningCode: learning, nativeCode: native, deck: deck, term: term))
        }
        self.items = items
    }

    /// Takes the words out of the library, and says how many went.
    ///
    /// Asked twice it does nothing the second time: a word that is gone is a
    /// word that is not there to find.
    @discardableResult
    func apply(to library: inout Library) -> Int {
        var doomed: Set<UUID> = []
        for item in items {
            let wanted = Self.key(item.term)
            for profile in library.profiles
            where profile.learningCode == item.learningCode && profile.nativeCode == item.nativeCode {
                for deck in library.decks(in: profile.id) where Sameness.isSameDeck(library.path(of: deck), item.deck) {
                    for entry in library.entries
                    where entry.profileID == profile.id && entry.deckID == deck.id
                        && Self.key(entry.term) == wanted
                        && Self.isUntouched(entry, in: library) {
                        doomed.insert(entry.id)
                    }
                }
            }
        }
        guard !doomed.isEmpty else { return 0 }
        library.removeEntries(ids: doomed)
        return doomed.count
    }

    /// Not a phrase, never answered. A card back at New by "forget" still has
    /// its answers in the history, and the history says it was studied.
    private static func isUntouched(_ entry: Entry, in library: Library) -> Bool {
        entry.kind != .phrase
            && entry.cards.allSatisfy { $0.scheduling.stage == .new }
            && !library.reviews.contains { $0.entryID == entry.id }
    }

    /// The same sameness as the duplicate check of a package (`Sameness`).
    private static func key(_ term: String) -> String {
        Sameness.wordKey(term)
    }
}
