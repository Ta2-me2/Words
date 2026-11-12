import Foundation

/// What Wordy may never do, however it is asked (F29, §8.6 п. 6).
nonisolated enum WordyForbidden: String, Codable, Hashable, Sendable {
    case deleteWord, deleteDeck, schedule, history
}

/// Why a request was turned down. Every case can say so in words the model
/// can pass on, ending with how to do it by hand where Wordy may not.
nonisolated enum WordyRefusal: Error, Hashable, Sendable {
    case forbidden(WordyForbidden)
    case unknownTool(String)
    case unknownField(String)
    case unknownWord(String)
    case unknownDeck(String)
    case unknownLanguage
    case invalidValue(field: String, value: String)
    /// The new spelling is another word of the same language.
    case spellingTaken(String)
    /// The example has a recording; a new text would disagree with the voice.
    case exampleHasRecording(String)
    case tooManyWords(Int)
    case nothingToDo
    /// A session or a game that would have no words.
    case nothingToPractise
    /// A review of a set of words of which none is waiting today.
    case nothingDue
    /// A game needs at least this many words.
    case tooFewForGame(Int)
    /// A second list of new words in one answer that wants another deck.
    case oneDeckPerCard

    var explanation: String {
        switch self {
        case .forbidden(.deleteWord):
            "I can't delete words. To delete one, select it in Library and press Delete."
        case .forbidden(.deleteDeck):
            "I can't delete decks. Right-click the deck in the sidebar and choose Delete."
        case .forbidden(.schedule):
            "I can't change when cards come back. To start a word over, use Forget in Library."
        case .forbidden(.history):
            "I can't change your review history."
        case .unknownTool(let name):
            "I don't have a tool called “\(name)”."
        case .unknownField(let name):
            "I can't change the field “\(name)”. I can change the word, gender, pronunciation, example, its translation and the note."
        case .unknownWord(let word):
            "I can't find the word “\(word)” in this language."
        case .unknownDeck(let name):
            "I can't find a deck called “\(name)”."
        case .nothingToPractise:
            "There are no words to practise with that choice."
        case .nothingDue:
            "Nothing is waiting for review today. I can start a practice of these words instead."
        case .tooFewForGame(let minimum):
            "A game needs at least \(minimum) words, and there are fewer."
        case .unknownLanguage:
            "I can't find that language in your library."
        case .invalidValue(let field, let value):
            value.isEmpty
                ? "“\(field)” needs a value."
                : "“\(value)” is not a valid value for “\(field)”."
        case .spellingTaken(let word):
            "You already have a word spelled “\(word)”."
        case .exampleHasRecording(let word):
            "The example of “\(word)” has a recording, so I won't rewrite it. Remove the recording first."
        case .tooManyWords(let limit):
            "That is too many words at once; the most I can add is \(limit)."
        case .nothingToDo:
            "Nothing would change."
        case .oneDeckPerCard:
            "Put all the new words of one answer in one add_words call, with one deck."
        }
    }
}
