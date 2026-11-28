import Foundation

/// What the prompt editor shows about each of Wordy's prompts (F41): its
/// name, where it is used and what its placeholders stand for. The prompts
/// themselves are English and go to models as they are; these are for people
/// and come from the String Catalog.
extension PromptGroup {
    var title: LocalizedStringResource {
        switch self {
        case .chat: "Chat"
        case .memory: "Memory"
        case .writing: "Wordy Writes"
        case .dictation: "Dictation"
        case .tools: "Tools"
        case .question: "With Each Question"
        }
    }
}

extension PromptKey {
    var title: LocalizedStringResource {
        switch self {
        case .tutor: "Tutor"
        case .tutorReview: "Tutor: a review"
        case .tutorPractice: "Tutor: practice"
        case .tutorCard: "Tutor: beside a card"
        case .tutorFreeChat: "Tutor: a free chat"
        case .tutorSearch: "Tutor: with library search"
        case .tutorNoSearch: "Tutor: without library search"
        case .acting: "Wordy can act"
        case .cannotAct: "Wordy can’t act"
        case .byHand: "How to do it by hand"
        case .compaction: "Summing up a long chat"
        case .memoryFacts: "What Wordy remembers"
        case .memoryHistory: "From the study history"
        case .memoryExtraction: "Picking a fact to remember"
        case .wordList: "Word list"
        case .sentence: "Example sentence"
        case .cardFill: "Filling in a card"
        case .dictationPhrases: "Dictation phrases"
        case .dictationMeaning: "Meaning of a phrase"
        case .dictationExplain: "Explaining mistakes"
        case .dictationSummary: "End of a sitting"
        case .toolAddWords: "Add words"
        case .toolEditWord: "Edit a word"
        case .toolChangeStudySettings: "Change study settings"
        case .toolFillMissing: "Find missing fields"
        case .toolStartSession: "Start a session"
        case .toolGetStatistics: "Statistics"
        case .toolFindWords: "Search the library"
        case .cardOnScreen: "The card on screen"
        case .dictationOnScreen: "The phrase on screen"
        case .cardRevealed: "Card turned over"
        case .cardHidden: "Card face down"
        case .dictationRevealed: "Phrase marked"
        case .dictationHidden: "Phrase still being typed"
        case .withheldCard: "Keep the answer back"
        case .withheldDictation: "Keep the phrase back"
        case .libraryFact: "A word you have"
        case .question: "The question"
        case .replyLanguage: "Language of the reply"
        case .earlierSummary: "Earlier in the chat"
        case .leftOut: "Messages left out"
        case .appliedNote: "After Apply"
        case .dismissedNote: "After Not now"
        case .undoneNote: "After Undo"
        }
    }

    /// Where the prompt is sent.
    var usage: LocalizedStringResource {
        switch self {
        case .tutor: "Every chat with Wordy: beside a card, in Chats, in Dictation and from Words EX."
        case .tutorReview: "Part of “Tutor” in a review that counts."
        case .tutorPractice: "Part of “Tutor” in practice."
        case .tutorCard: "Part of “Tutor” when the chat is about a card."
        case .tutorFreeChat: "Part of “Tutor” in a chat with no card."
        case .tutorSearch: "Part of “Tutor” for an AI in the cloud that can search your library."
        case .tutorNoSearch: "Part of “Tutor” for an AI that can’t search your library."
        case .acting: "Before “Tutor”, for an AI that can change words, decks and settings."
        case .cannotAct: "Before “Tutor”, for an AI that can’t act in the app."
        case .byHand: "Part of “Wordy can act” and “Wordy can’t act”."
        case .compaction: "When a long chat is summed up to go on."
        case .memoryFacts: "After “Tutor”, when memory is on."
        case .memoryHistory: "After “Tutor”, worked out from your answers."
        case .memoryExtraction: "After an answer, to find a fact worth remembering."
        case .wordList: "The first deck and a deck on a topic."
        case .sentence: "An example sentence for a word."
        case .cardFill: "One Word: gender, pronunciation and example."
        case .dictationPhrases: "New phrases for Dictation."
        case .dictationMeaning: "What a phrase of Dictation means."
        case .dictationExplain: "Why a typed phrase was wrong."
        case .dictationSummary: "The remark at the end of a Dictation sitting."
        case .toolAddWords: "A tool for an AI that can act."
        case .toolEditWord: "A tool for an AI that can act."
        case .toolChangeStudySettings: "A tool for an AI that can act."
        case .toolFillMissing: "A tool for an AI that can act."
        case .toolStartSession: "A tool for an AI that can act."
        case .toolGetStatistics: "A tool for an AI that can act."
        case .toolFindWords: "A tool for an AI in the cloud."
        case .cardOnScreen: "With the first question about a card."
        case .dictationOnScreen: "With the first question about a phrase."
        case .cardRevealed: "Part of “The card on screen”, and when the card is turned over."
        case .cardHidden: "Part of “The card on screen” while it is face down."
        case .dictationRevealed: "Part of “The phrase on screen”, and when it is marked."
        case .dictationHidden: "Part of “The phrase on screen” while it is typed."
        case .withheldCard: "With every question while the card is face down."
        case .withheldDictation: "With every question while the phrase is typed."
        case .libraryFact: "With a question that names a word you have."
        case .question: "Every question."
        case .replyLanguage: "After every question."
        case .earlierSummary: "When a long chat goes on from its summary."
        case .leftOut: "When earlier messages of a long chat are not sent."
        case .appliedNote: "With the next question after Apply."
        case .dismissedNote: "With the next question after Not now."
        case .undoneNote: "With the next question after Undo."
        }
    }

    /// What a placeholder of this prompt stands for.
    func about(_ placeholder: String) -> LocalizedStringResource {
        switch placeholder {
        case "answer": "The answer itself, which the reply must not give away."
        case "answer_kind": "word or meaning: what the card asks for."
        case "answer_lines": "The labelled lines asked for: only the parts of the card that are still empty."
        case "by_hand": "The prompt “How to do it by hand”."
        case "count": "How many earlier messages are not sent."
        case "days": "Days studied in the last week."
        case "deck": "The card’s deck; the line is left out when it has none."
        case "default_count": "How many words a deck on a topic has when no number is given."
        case "empty_fields_rule": "How to keep the semicolons of empty fields, with an example for this format."
        case "example": "The example sentence; the line is left out when there is none."
        case "example_translation": "The example’s translation; the line is left out when there is none."
        case "facts": "What Wordy remembers, one “- ” line per fact, newest first, as many as fit."
        case "focus": "The prompt “Tutor: beside a card” or “Tutor: a free chat”."
        case "format": "The order of the fields, with a gender column for a language that has genders."
        case "gender_field": "The genders of the language and how to mark them; the line is left out for a language without."
        case "hard_words": "Words forgotten again and again lately; the line is left out when there are none."
        case "helping_with": "“with the flashcard in front of them” beside a card, “with the language they are learning” in a free chat."
        case "known_well": "How many of them are known well (an interval of three weeks or more)."
        case "language": "The language the question is written in, in English."
        case "learning": "The language being learned, in English: German."
        case "length_rule": "How long the sentence is: in words, or in characters for a language written without spaces."
        case "library": "The prompt “Tutor: with library search” or “Tutor: without library search”."
        case "max_count": "The most words of a deck on a topic."
        case "meanings": "The language the meanings are written in, in English: Russian."
        case "min_count": "The fewest words of a deck on a topic."
        case "minutes": "Minutes studied in the last week; the line is left out on a week with none."
        case "note": "The note; the line is left out when there is none."
        case "progress": "Where the word stands: new, being learned, in review, how often forgotten."
        case "question": "What the learner typed."
        case "search_tool": "The name of the library search tool."
        case "status": "not started, being learned, in review or known well."
        case "streak_days": "Days studied in a row; the line is left out below two."
        case "study_mode": "The prompt “Tutor: a review” or “Tutor: practice”."
        case "summary": "The summary of the earlier part of a long chat."
        case "time_of_day": "morning, afternoon, evening or night; the line is left out until there is a habit."
        case "translation": "Its translation; the line is left out when there is none."
        case "visible": "“this card” beside a card, “what the learner tells you” in a free chat."
        case "when_meaning_shown": "Empty; the line is left out unless the card shows the meaning and asks for the word."
        case "when_picture": "Empty; the line is left out unless the model is sent the card’s picture."
        case "word_count": "How many words the library has in this language: 120 words."
        case "word_field": "How to write the word: without the article in a language that has articles."
        case "meaning":
            switch self {
            case .cardOnScreen: "The meaning on the card."
            default: "Its meaning."
            }
        case "phrase":
            switch self {
            case .dictationOnScreen: "The phrase read aloud."
            default: "The phrase, which the reply must not give away."
            }
        case "reveal_state":
            switch self {
            case .cardOnScreen: "The prompt “Card turned over” or “Card face down”."
            default: "The prompt “Phrase marked” or “Phrase still being typed”."
            }
        case "word":
            switch self {
            case .cardOnScreen: "The word as the learner reads it, with its article, and its gender in words where the language shows none."
            default: "A word of the learner’s library named in the question, with its article."
            }
        default: "Filled in by Words."
        }
    }
}
