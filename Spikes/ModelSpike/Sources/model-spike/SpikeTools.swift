import FoundationModels
import Foundation
import SpikeCore

/// Every call the tools receive, in order.
actor ToolLog {
    private var records: [ToolCallRecord] = []
    func add(_ name: String, _ arguments: [String: String]) { records.append(ToolCallRecord(name: name, arguments: arguments)) }
    func drain() -> [ToolCallRecord] { defer { records = [] }; return records }
}

@Generable
enum WordField { case spelling, example, exampleTranslation, note, gender, transcription }

@Generable
enum DaySet { case all, weekdays, weekends }

@Generable
enum SessionKind { case review, practice, game }

@Generable
enum SessionFilter { case due, difficult, deck, new }

@Generable
enum StatisticsQuestion { case mostForgotten, studyTime, progress, dueToday }

nonisolated struct CreateDeckTool: Tool {
    let name = "create_deck"
    let description = "Creates a new deck with the given name and puts the given words in it."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "The name of the new deck")
        var name: String
        @Guide(description: "The words to put in the deck, one word or phrase per item")
        var words: [String]
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        await log.add(name, ["name": arguments.name, "words": arguments.words.joined(separator: "|")])
        return "Done (simulated)."
    }
}

nonisolated struct EditWordTool: Tool {
    let name = "edit_word"
    let description = "Changes one field of one word the learner already has."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "The word to change, as the learner has it now")
        var word: String
        @Guide(description: "Which field to change")
        var field: WordField
        @Guide(description: "The new value of the field")
        var value: String
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        await log.add(name, ["word": arguments.word, "field": "\(arguments.field)", "value": arguments.value])
        return "Done (simulated)."
    }
}

nonisolated struct FillMissingTool: Tool {
    let name = "fill_missing"
    let description = "Writes a missing field for every word that has none, in all decks or in one deck."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "Which field to fill in")
        var field: WordField
        @Guide(description: "Only this deck; leave out for all decks")
        var deck: String?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record = ["field": "\(arguments.field)"]
        if let deck = arguments.deck { record["deck"] = deck }
        await log.add(name, record)
        return "Done (simulated)."
    }
}

nonisolated struct ChangeStudySettingsTool: Tool {
    let name = "change_study_settings"
    let description = "Changes how much the learner studies: new words per day, reviews per day, and on which days."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "New words per day")
        var newPerDay: Int?
        @Guide(description: "Reviews per day")
        var reviewsPerDay: Int?
        @Guide(description: "Which days the limit applies to")
        var days: DaySet?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record: [String: String] = [:]
        if let n = arguments.newPerDay { record["newPerDay"] = String(n) }
        if let n = arguments.reviewsPerDay { record["reviewsPerDay"] = String(n) }
        if let d = arguments.days { record["days"] = "\(d)" }
        await log.add(name, record)
        return "Done (simulated)."
    }
}

nonisolated struct StartSessionTool: Tool {
    let name = "start_session"
    let description = "Starts a study session, practice or game with a chosen set of words."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "What to start")
        var kind: SessionKind
        @Guide(description: "Which words to use")
        var filter: SessionFilter
        @Guide(description: "The deck, when the filter is deck")
        var deck: String?
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        var record = ["kind": "\(arguments.kind)", "filter": "\(arguments.filter)"]
        if let deck = arguments.deck { record["deck"] = deck }
        await log.add(name, record)
        return "Done (simulated)."
    }
}

nonisolated struct GetStatisticsTool: Tool {
    let name = "get_statistics"
    let description = "Answers a question about the learner's statistics."
    let log: ToolLog

    @Generable
    struct Arguments {
        @Guide(description: "What the learner wants to know")
        var question: StatisticsQuestion
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        await log.add(name, ["question": "\(arguments.question)"])
        return "Most forgotten: Fernweh, Gemütlichkeit, Schadenfreude. Study time this week: 74 minutes."
    }
}

func allTools(log: ToolLog) -> [any Tool] {
    [CreateDeckTool(log: log), EditWordTool(log: log), FillMissingTool(log: log),
     ChangeStudySettingsTool(log: log), StartSessionTool(log: log), GetStatisticsTool(log: log)]
}
