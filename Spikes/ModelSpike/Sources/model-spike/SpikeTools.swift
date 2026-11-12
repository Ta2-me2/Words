import FoundationModels
import Foundation
import SpikeCore

/// Every call the tools receive, in order.
actor ToolLog {
    private var records: [ToolCallRecord] = []
    func add(_ name: String, _ arguments: [String: String]) { records.append(ToolCallRecord(name: name, arguments: arguments)) }
    func drain() -> [ToolCallRecord] { defer { records = [] }; return records }
}

// The tools of Wordy (F29, `WordyTools.all` in the app), with the same names and
// parameters, simulated: they only log the call. Keep the two in step.

@Generable
enum WordField { case spelling, gender, transcription, example, exampleTranslation, note }

@Generable
enum FillField { case example, transcription, gender }

@Generable
enum DaySet { case all, weekdays, weekends }

@Generable
enum CardDirectionChoice { case wordToMeaning, meaningToWord, mixed }

@Generable
enum SessionKind { case review, practice, game }

@Generable
enum SessionFilter { case due, difficult, new, deck }

@Generable
enum StatisticsQuestion { case mostForgotten, studyTime, progress, dueToday }

nonisolated struct AddWordsTool: Tool {
    let name = "add_words"
    let description = "Adds new words to the learner's language, in a deck if one is named. Words the learner already has stay as they are; only a missing example is added to them."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "The words to add, one per line, as `word = meaning`. Optionally `word = meaning = example sentence = translation of the example`. At most 100 lines.")
        var words: String
        @Guide(description: "The deck to put the new words in. It is created if there is none of that name. Leave out for no deck.")
        var deck: String?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record = ["words": arguments.words]
        if let deck = arguments.deck { record["deck"] = deck }
        await log.add(name, record)
        return "Proposed (simulated). The learner will see a card and decide."
    }
}

nonisolated struct EditWordTool: Tool {
    let name = "edit_word"
    let description = "Changes one field of one word the learner already has: fixes a typo, sets the gender, the pronunciation, the example, its translation or the note."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "The word to change, spelled as the learner has it now.")
        var word: String
        @Guide(description: "Which field to change")
        var field: WordField
        @Guide(description: "The new text of the field. For gender: m, f, n or c.")
        var value: String
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        await log.add(name, ["word": arguments.word, "field": "\(arguments.field)", "value": arguments.value])
        return "Proposed (simulated). The learner will see a card and decide."
    }
}

nonisolated struct ChangeStudySettingsTool: Tool {
    let name = "change_study_settings"
    let description = "Changes how much the learner studies: new words a day (on all days, weekdays or weekends), reviews a day, the direction of the cards, the share of words to remember."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "New words a day, a whole number.")
        var newPerDay: Int?
        @Guide(description: "Which days newPerDay applies to. Default all.")
        var days: DaySet?
        @Guide(description: "Reviews a day, a whole number, or none for no limit.")
        var reviewsPerDay: String?
        @Guide(description: "Which way round the cards are asked.")
        var direction: CardDirectionChoice?
        @Guide(description: "The share of words to still remember when they come back, in percent, from 80 to 97.")
        var retention: Int?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record: [String: String] = [:]
        if let n = arguments.newPerDay { record["newPerDay"] = String(n) }
        if let d = arguments.days { record["days"] = "\(d)" }
        if let r = arguments.reviewsPerDay { record["reviewsPerDay"] = r }
        if let d = arguments.direction { record["direction"] = "\(d)" }
        if let r = arguments.retention { record["retention"] = String(r) }
        await log.add(name, record)
        return "Proposed (simulated). The learner will see a card and decide."
    }
}

nonisolated struct FillMissingTool: Tool {
    let name = "fill_missing"
    let description = "Finds the words that have no value in a field, so that values can be written for them with edit_word. Changes nothing itself."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "Which field is missing")
        var field: FillField
        @Guide(description: "Only the words of this deck. Leave out for all words.")
        var deck: String?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record = ["field": "\(arguments.field)"]
        if let deck = arguments.deck { record["deck"] = deck }
        await log.add(name, record)
        return "12 words have no \(arguments.field) (simulated)."
    }
}

nonisolated struct StartSessionTool: Tool {
    let name = "start_session"
    let description = "Starts a review, practice or game with a chosen set of the learner's words."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "What to start")
        var kind: SessionKind
        @Guide(description: "Which words: due (waiting today), difficult (forgotten most), new (not yet seen) or deck (all words of the deck).")
        var filter: SessionFilter
        @Guide(description: "The deck, required when filter is deck. With another filter it narrows the words to that deck.")
        var deck: String?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record = ["kind": "\(arguments.kind)", "filter": "\(arguments.filter)"]
        if let deck = arguments.deck { record["deck"] = deck }
        await log.add(name, record)
        return "Started (simulated)."
    }
}

nonisolated struct GetStatisticsTool: Tool {
    let name = "get_statistics"
    let description = "Answers a question about the learner's own statistics with facts from their history."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "What to answer: mostForgotten (words forgotten most lately), studyTime (time and days studied this week), progress (how many words are learned, accuracy) or dueToday (what is waiting today).")
        var question: StatisticsQuestion
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        await log.add(name, ["question": "\(arguments.question)"])
        return "Words forgotten most in the last 30 days: Fernweh (3 times), Gemütlichkeit (2 times). In the last 7 days the learner studied about 74 minutes on 5 days."
    }
}

func allTools(log: ToolLog) -> [any Tool] {
    [AddWordsTool(log: log), EditWordTool(log: log), ChangeStudySettingsTool(log: log),
     FillMissingTool(log: log), StartSessionTool(log: log), GetStatisticsTool(log: log)]
}
