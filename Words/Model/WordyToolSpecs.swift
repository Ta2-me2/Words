import Foundation

/// A tool as the model is told about it: the name, what it is for, and the
/// parameters it takes. Every parameter is text, as `AITool` has it; the
/// description says which texts are understood.
nonisolated struct WordyToolSpec: Sendable {
    let name: String
    let description: String
    let parameters: [AITool.Parameter]
}

nonisolated extension WordyTools {

    static let fillMissing = "fill_missing"
    static let startSession = "start_session"
    static let getStatistics = "get_statistics"

    /// The tools that write; Apply is needed for them.
    static let writingTools: Set<String> = [addWords, editWord, changeStudySettings]

    /// The tools that only read or start something.
    static let readingTools: Set<String> = [fillMissing, startSession, getStatistics]

    static func spec(named name: String) -> WordyToolSpec? {
        all.first { $0.name == name }
    }

    /// A tool's parameters with the languages of the chat named where the
    /// description speaks of "the language they learn" and "their own".
    static func parameters(of spec: WordyToolSpec, learning: String, meanings: String) -> [AITool.Parameter] {
        spec.parameters.map { parameter in
            guard spec.name == addWords, parameter.name == "words" else { return parameter }
            return AITool.Parameter(
                name: parameter.name,
                description: "The words to add when the learner names them, one per line, as `word = meaning`: the \(learning) word, then its meaning in \(meanings). Optionally `word = meaning = example sentence in \(learning) = its translation in \(meanings)`. At most 100 lines. Leave out when you give a topic.", // not UI: English for the model
                isRequired: parameter.isRequired, choices: parameter.choices)
        }
    }

    /// Everything Wordy can be asked to do (F29). There is no tool to delete a
    /// word or a deck or to touch the schedule or the history, and there never
    /// will be one: that is what the instructions below tell the model, and
    /// what `WordyChanges` makes true whatever the model does.
    static let all: [WordyToolSpec] = [
        WordyToolSpec(
            name: addWords,
            description: "Adds new words to the learner's language, in a deck if one is named. Give either the words themselves, or a topic for a deck the app writes. Words the learner already has stay as they are; only a missing example is added to them.",
            parameters: [
                .init(name: "words", description: "The words to add when the learner names them, one per line, as `word = meaning`: the word in the language they learn, the meaning in their own. Optionally `word = meaning = example sentence = translation of the example`. At most 100 lines. Leave out when you give a topic.", isRequired: false),
                .init(name: "topic", description: "Instead of words: what a new deck is about, such as airport or cooking, when the learner asks for a deck or some words on a topic without naming them. The app writes the words.", isRequired: false),
                .init(name: "count", description: "With a topic: how many words, a whole number from \(TopicDeck.minimumCount) to \(TopicDeck.maximumCount). Default \(TopicDeck.defaultCount).", isRequired: false),
                .init(name: "deck", description: "The deck to put the new words in, by the name the learner gave it. It is created if there is none of that name. Leave out for no deck.", isRequired: false),
            ]
        ),
        WordyToolSpec(
            name: editWord,
            description: "Changes one field of one word the learner already has: fixes a typo, sets the gender, the pronunciation, the example, its translation or the note.",
            parameters: [
                .init(name: "word", description: "The word to change, spelled exactly as the learner wrote it, typo included."),
                .init(name: "field", description: "Which field to change.", choices: WordyField.allCases.map(\.rawValue)),
                .init(name: "value", description: "The new text of the field. For gender: m, f, n or c."),
            ]
        ),
        WordyToolSpec(
            name: changeStudySettings,
            description: "Changes how much the learner studies: new words a day (on all days, weekdays or weekends), reviews a day, the direction of the cards, the share of words to remember. Give only what the learner asked to change.",
            parameters: [
                .init(name: "newPerDay", description: "New words a day, a whole number.", isRequired: false),
                .init(name: "days", description: "Which days newPerDay applies to. Default all.", isRequired: false, choices: ["all", "weekdays", "weekends"]),
                .init(name: "reviewsPerDay", description: "Reviews a day, a whole number, or none for no limit.", isRequired: false),
                .init(name: "direction", description: "Which way round the cards are asked: wordToMeaning (the word is shown), meaningToWord (the meaning is shown) or mixed.", isRequired: false, choices: StudyDirection.allCases.map(\.rawValue)),
                .init(name: "retention", description: "The share of words to still remember when they come back, in percent, from 80 to 97.", isRequired: false),
            ]
        ),
        WordyToolSpec(
            name: fillMissing,
            description: "Finds the words that have no value in a field, so that values can be written for them. Changes nothing itself.",
            parameters: [
                .init(name: "field", description: "Which field is missing.", choices: WordyFillField.allCases.map(\.rawValue)),
                .init(name: "deck", description: "Only the words of this deck. Leave out for all words.", isRequired: false),
            ]
        ),
        WordyToolSpec(
            name: startSession,
            description: "Starts a review, practice or game with a chosen set of the learner's words.",
            parameters: [
                .init(name: "kind", description: "What to start.", choices: WordySessionKind.allCases.map(\.rawValue)),
                .init(name: "filter", description: "Which words: due (waiting today), difficult (forgotten most), new (not yet seen) or deck (all words of the deck).", choices: WordySessionFilter.allCases.map(\.rawValue)),
                .init(name: "deck", description: "The deck, by its name; required when filter is deck. With another filter it narrows the words to that deck. Leave out for all words.", isRequired: false),
            ]
        ),
        WordyToolSpec(
            name: getStatistics,
            description: "Answers a question about the learner's own statistics with facts from their history.",
            parameters: [
                .init(name: "question", description: "What to answer: mostForgotten (words forgotten most lately), studyTime (time and days studied this week), progress (how many words are learned, accuracy) or dueToday (what is waiting today).", choices: WordyStatisticsQuestion.allCases.map(\.rawValue)),
            ]
        ),
    ]

    /// What the model is told about its job. The refusals are not left to it
    /// alone, but it should not be surprised by them either.
    static let instructions = """
        You are Wordy, a helper inside a vocabulary app. Use a tool when the learner asks you to change or start something, or asks about their own statistics; if no tool fits, just answer. \
        For changes, call the tool with everything it needs: the learner will see a card with what would change and decides whether to apply it. \
        You cannot delete words or decks, and you cannot change when cards come back or the history of answers: if asked, say so and suggest how to do it by hand. \
        Never invent words you were not asked for, and write only what you are sure of.
        """
}
