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

    /// Everything Wordy can be asked to do (F29). There is no tool to delete a
    /// word or a deck or to touch the schedule or the history, and there never
    /// will be one: that is what the instructions below tell the model, and
    /// what `WordyChanges` makes true whatever the model does.
    static let all: [WordyToolSpec] = [
        WordyToolSpec(
            name: addWords,
            description: "Adds new words to the learner's language, in a deck if one is named. Words the learner already has stay as they are; only a missing example is added to them.",
            parameters: [
                .init(name: "words", description: "The words to add, one per line, as `word = meaning`. Optionally `word = meaning = example sentence = translation of the example`. At most 100 lines."),
                .init(name: "deck", description: "The deck to put the new words in. It is created if there is none of that name. Leave out for no deck."),
            ]
        ),
        WordyToolSpec(
            name: editWord,
            description: "Changes one field of one word the learner already has: fixes a typo, sets the gender, the pronunciation, the example, its translation or the note.",
            parameters: [
                .init(name: "word", description: "The word to change, spelled as the learner has it now."),
                .init(name: "field", description: "Which field to change: spelling, gender, transcription, example, exampleTranslation or note."),
                .init(name: "value", description: "The new text of the field. For gender: m, f, n or c."),
            ]
        ),
        WordyToolSpec(
            name: changeStudySettings,
            description: "Changes how much the learner studies: new words a day (on all days, weekdays or weekends), reviews a day, the direction of the cards, the share of words to remember.",
            parameters: [
                .init(name: "newPerDay", description: "New words a day, a whole number."),
                .init(name: "days", description: "Which days newPerDay applies to: all, weekdays or weekends. Default all."),
                .init(name: "reviewsPerDay", description: "Reviews a day, a whole number, or none for no limit."),
                .init(name: "direction", description: "Which way round the cards are asked: wordToMeaning, meaningToWord or mixed."),
                .init(name: "retention", description: "The share of words to still remember when they come back, in percent, from 80 to 97."),
            ]
        ),
        WordyToolSpec(
            name: fillMissing,
            description: "Finds the words that have no value in a field, so that values can be written for them with edit_word. Changes nothing itself.",
            parameters: [
                .init(name: "field", description: "Which field is missing: example, transcription or gender."),
                .init(name: "deck", description: "Only the words of this deck. Leave out for all words."),
            ]
        ),
        WordyToolSpec(
            name: startSession,
            description: "Starts a review, practice or game with a chosen set of the learner's words.",
            parameters: [
                .init(name: "kind", description: "What to start: review, practice or game."),
                .init(name: "filter", description: "Which words: due (waiting today), difficult (forgotten most), new (not yet seen) or deck (all words of the deck)."),
                .init(name: "deck", description: "The deck, required when filter is deck. With another filter it narrows the words to that deck."),
            ]
        ),
        WordyToolSpec(
            name: getStatistics,
            description: "Answers a question about the learner's own statistics with facts from their history.",
            parameters: [
                .init(name: "question", description: "What to answer: mostForgotten (words forgotten most lately), studyTime (time and days studied this week), progress (how many words are learned, accuracy) or dueToday (what is waiting today)."),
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
