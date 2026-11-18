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
    /// A deck on a topic, where no list can be written (`TopicDeck`).
    case listUnavailable
    /// Every new word's meaning was in another language than the library's.
    case meaningsInLanguage(String)
    /// An example not in the language learned.
    case exampleInLanguage(String)
    /// A session or a game that would have no words.
    case nothingToPractise
    /// A review of a set of words of which none is waiting today.
    case nothingDue
    /// A game needs at least this many words.
    case tooFewForGame(Int)
    /// A second list of new words in one answer that wants another deck.
    case oneDeckPerCard

    /// In English, for the model: a tool call that fails answers with this
    /// (DECISIONS 177). The window shows `message`.
    var explanation: String {
        switch self {
        case .forbidden(.deleteWord):
            "I can't delete words. To delete one, select it in Library and press Delete." // not UI: English for the model
        case .forbidden(.deleteDeck):
            "I can't delete decks. Right-click the deck in the sidebar and choose Delete." // not UI: English for the model
        case .forbidden(.schedule):
            "I can't change when cards come back. To start a word over, use Forget in Library." // not UI: English for the model
        case .forbidden(.history):
            "I can't change your review history." // not UI: English for the model
        case .unknownTool(let name):
            "I don't have a tool called “\(name)”." // not UI: English for the model
        case .unknownField(let name):
            "I can't change the field “\(name)”. I can change the word, gender, pronunciation, example, its translation and the note." // not UI: English for the model
        case .unknownWord(let word):
            "I can't find the word “\(word)” in this language." // not UI: English for the model
        case .unknownDeck(let name):
            "I can't find a deck called “\(name)”." // not UI: English for the model
        case .nothingToPractise:
            "There are no words to practise with that choice." // not UI: English for the model
        case .nothingDue:
            "Nothing is waiting for review today. I can start a practice of these words instead." // not UI: English for the model
        case .tooFewForGame(let minimum):
            "A game needs at least \(minimum) words, and there are fewer." // not UI: English for the model
        case .unknownLanguage:
            "I can't find that language in your library." // not UI: English for the model
        case .invalidValue(let field, let value):
            value.isEmpty
                ? "“\(field)” needs a value." // not UI: English for the model
                : "“\(value)” is not a valid value for “\(field)”." // not UI: English for the model
        case .spellingTaken(let word):
            "You already have a word spelled “\(word)”." // not UI: English for the model
        case .exampleHasRecording(let word):
            "The example of “\(word)” has a recording, so I won't rewrite it. Remove the recording first." // not UI: English for the model
        case .tooManyWords(let limit):
            "That is too many words at once; the most I can add is \(limit)." // not UI: English for the model
        case .nothingToDo:
            "Nothing would change." // not UI: English for the model
        case .exampleInLanguage(let language):
            "Nothing was proposed: an example is a sentence in \(language) that uses the word. Write one in \(language), or answer the learner." // not UI: English for the model
        case .meaningsInLanguage(let language):
            "Nothing was proposed: the meanings must be in \(language), the language of the learner's meanings. Call add_words again with \(language) meanings." // not UI: English for the model
        case .listUnavailable:
            "A deck on a topic can't be written here. Give the words themselves in words, one per line as `word = meaning`." // not UI: English for the model
        case .oneDeckPerCard:
            "Put all the new words of one answer in one add_words call, with one deck." // not UI: English for the model
        }
    }

    /// The same, from the String Catalog, for the window: the starter deck
    /// sheet and a failed Apply under Wordy's answer.
    var message: String {
        switch self {
        case .forbidden(.deleteWord):
            String(localized: "I can't delete words. To delete one, select it in Library and press Delete.")
        case .forbidden(.deleteDeck):
            String(localized: "I can't delete decks. Right-click the deck in the sidebar and choose Delete.")
        case .forbidden(.schedule):
            String(localized: "I can't change when cards come back. To start a word over, use Forget in Library.")
        case .forbidden(.history):
            String(localized: "I can't change your review history.")
        case .unknownTool(let name):
            String(localized: "I don't have a tool called “\(name)”.")
        case .unknownField(let name):
            String(localized: "I can't change the field “\(name)”. I can change the word, gender, pronunciation, example, its translation and the note.")
        case .unknownWord(let word):
            String(localized: "I can't find the word “\(word)” in this language.")
        case .unknownDeck(let name):
            String(localized: "I can't find a deck called “\(name)”.")
        case .nothingToPractise:
            String(localized: "There are no words to practise with that choice.")
        case .nothingDue:
            String(localized: "Nothing is waiting for review today. I can start a practice of these words instead.")
        case .tooFewForGame(let minimum):
            String(localized: "A game needs at least \(minimum) words, and there are fewer.")
        case .unknownLanguage:
            String(localized: "I can't find that language in your library.")
        case .invalidValue(let field, let value):
            value.isEmpty
                ? String(localized: "“\(field)” needs a value.")
                : String(localized: "“\(value)” is not a valid value for “\(field)”.")
        case .spellingTaken(let word):
            String(localized: "You already have a word spelled “\(word)”.")
        case .exampleHasRecording(let word):
            String(localized: "The example of “\(word)” has a recording, so I won't rewrite it. Remove the recording first.")
        case .tooManyWords(let limit):
            String(localized: "That is too many words at once; the most I can add is \(limit).")
        case .nothingToDo:
            String(localized: "Nothing would change.")
        case .listUnavailable:
            String(localized: "Wordy can’t write a list of words here.")
        case .meaningsInLanguage:
            String(localized: "The meanings were in another language. Ask Wordy again.")
        case .exampleInLanguage(let language):
            String(localized: "An example has to be in \(language).")
        case .oneDeckPerCard:
            String(localized: "I can add words to one deck per answer.")
        }
    }
}
