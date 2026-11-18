import Foundation

/// A set of words a game can be played with: the whole language, or one of its
/// decks.
nonisolated struct GameCollection: Identifiable, Hashable, Sendable {

    /// Stable across launches, because a game keeps its levels by it.
    var id: String
    var name: String

    /// The deck it came from, or `nil` for the whole language.
    var deckID: UUID?

    var words: [GameWord]
}

nonisolated struct GameWord: Identifiable, Hashable, Sendable {

    /// The word's own identifier, so that what a game learns about a word
    /// survives the word being edited, moved to another deck, or appearing in
    /// two collections at once.
    var id: String

    /// As it is read — with its article, where the language has one.
    var word: String

    var translation: String
}

/// Which of a language's words a game may use.
///
/// Nothing a game does touches the schedule: a game is practice, and practice
/// changes nothing. What is decided here is only which words go in.
///
/// A choice of three needs one right answer and two wrong ones, so a collection
/// of fewer than three words cannot be played at all. It is left out rather
/// than offered and then refused.
nonisolated enum GameVocabulary {

    static let minimumWords = 3

    /// The whole language. The app never names it — it is simply what the
    /// Library shows before a deck is chosen — but a game's picker has to call
    /// it something.
    static let allWordsID = "all"
    static let allWordsName = String(localized: "All Words")

    /// Every collection that can actually be played, the whole language first
    /// and then the decks, each followed by the decks inside it. A deck plays
    /// with its subdecks' words as well as its own.
    static func collections(for profile: LanguageProfile, in library: Library) -> [GameCollection] {
        shelf(for: profile, in: library).collections
    }

    /// The collections that can be played and the decks too small to be,
    /// worked out together: the language's words are put in order and made
    /// playable once, and each deck takes its own from that list, rather than
    /// every deck sorting the language again (stage 25c).
    ///
    /// The order inside a deck is the order of `Library.entries(in:deckID:)`:
    /// newest first, and filtering a list sorted by a stable sort keeps the
    /// order sorting the filtered list would give.
    static func shelf(for profile: LanguageProfile, in library: Library) -> (collections: [GameCollection], tooSmall: [Deck]) {
        let everything = library.entries(in: profile.id).compactMap { entry in
            word(entry, profile: profile).map { (deckID: entry.deckID, word: $0) }
        }

        var collections: [GameCollection] = []
        var tooSmall: [Deck] = []

        if everything.count >= minimumWords {
            collections.append(GameCollection(id: allWordsID, name: allWordsName, deckID: nil, words: everything.map(\.word)))
        }

        for deck in library.decks(in: profile.id) {
            let within = library.deckIDs(within: deck.id)
            let inDeck = everything.filter { $0.deckID.map(within.contains) == true }.map(\.word)
            guard inDeck.count >= minimumWords else {
                tooSmall.append(deck)
                continue
            }
            // A subdeck is named by where it sits: two decks called "A1" in two
            // different decks are two different things to play.
            collections.append(GameCollection(id: deck.id.uuidString, name: library.path(of: deck), deckID: deck.id, words: inDeck))
        }

        return (collections, tooSmall)
    }

    /// The id of the collection made of the words Wordy picked.
    static let wordyCollectionID = "wordy"

    /// The words Wordy chose, in its order, as a collection; nil when fewer
    /// than three of them can be played.
    static func chosen(_ selection: StudySelection, profile: LanguageProfile, in library: Library) -> GameCollection? {
        let entries = selection.entryIDs.compactMap { library.entry(id: $0) }.filter { $0.profileID == profile.id }
        let playable = words(entries, profile: profile)
        guard playable.count >= minimumWords else { return nil }
        return GameCollection(id: wordyCollectionID, name: "Wordy · \(selection.title)", deckID: nil, words: playable)
    }

    /// The decks left out, so the screen can say why they are missing.
    static func tooSmall(for profile: LanguageProfile, in library: Library) -> [Deck] {
        shelf(for: profile, in: library).tooSmall
    }

    private static func words(_ entries: [Entry], profile: LanguageProfile) -> [GameWord] {
        entries.compactMap { word($0, profile: profile) }
    }

    private static func word(_ entry: Entry, profile: LanguageProfile) -> GameWord? {
        // A whole line of dialogue among three answers to choose from
        // answers itself: it is the long one. Phrases are studied in
        // reviews and in dictation, not guessed at here.
        guard entry.kind != .phrase else { return nil }
        let word = entry.displayTerm(in: profile).trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = entry.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        // A blank on either side would make the game refuse the whole
        // collection, so one bad word is dropped instead.
        guard !word.isEmpty, !translation.isEmpty else { return nil }
        return GameWord(id: entry.id.uuidString, word: word, translation: translation)
    }
}
