import Foundation

/// What counts as the same word and the same deck, in one place.
///
/// Case and width never tell two spellings apart, and neither does the way a
/// file system or a keyboard composed an accented letter (é as one scalar or
/// as e plus a combining mark). Accents do: "schon" (already) and "schön"
/// (beautiful), "año" and "ano", "Café" and "Cafe" are different words and
/// different decks. DECISIONS п. 70.
nonisolated enum Sameness {
    /// The key two spellings of one word share. Used by the text import, the
    /// package import, the browser removal, matching recordings to words and
    /// the Anki import.
    static func wordKey(_ term: String) -> String {
        term.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
    }

    static func isSameWord(_ first: String, _ second: String) -> Bool {
        wordKey(first) == wordKey(second)
    }

    /// Deck names (and whole deck paths) are compared by the same rule as words.
    static func deckKey(_ name: String) -> String {
        wordKey(name)
    }

    static func isSameDeck(_ first: String, _ second: String) -> Bool {
        deckKey(first) == deckKey(second)
    }
}
