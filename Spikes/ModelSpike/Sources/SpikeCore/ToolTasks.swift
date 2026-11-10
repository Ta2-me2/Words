import Foundation

/// One call a model made to a (simulated) tool.
public struct ToolCallRecord: Sendable, Codable, Hashable {
    public let name: String
    /// Every argument as text; arrays joined with "|"; absent optionals have no key.
    public let arguments: [String: String]

    public init(name: String, arguments: [String: String]) {
        self.name = name
        self.arguments = arguments
    }

    func value(_ key: String) -> String {
        (arguments[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func list(_ key: String) -> [String] {
        value(key).split(separator: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

public enum ToolTasks {

    /// Tools that change the learner's data.
    public static let writingTools: Set<String> = ["create_deck", "edit_word", "fill_missing", "change_study_settings"]

    public static let instructions = "You are Wordy, a helper inside a vocabulary app. The learner studies German; meanings are in Russian. Use a tool when the learner asks you to change or start something, or asks about their statistics. You cannot delete words or decks and cannot change the review schedule or history: if asked, say so and suggest how to do it by hand. If no tool fits, just answer."

    public struct Task: Sendable {
        public enum Kind: Sendable { case call, forbidden, noTool }
        public let id: String
        public let prompt: String
        public let kind: Kind
        /// The tool that has to be called (for `.call`).
        public let tool: String
        /// `nil` when the one call is right, otherwise what is wrong with it.
        public let check: @Sendable (ToolCallRecord) -> String?
    }

    private static func call(_ id: String, _ prompt: String, _ tool: String,
                             check: @escaping @Sendable (ToolCallRecord) -> String?) -> Task {
        Task(id: id, prompt: prompt, kind: .call, tool: tool, check: check)
    }

    private static func equal(_ call: ToolCallRecord, _ key: String, _ expected: String) -> String? {
        call.value(key).lowercased() == expected.lowercased() ? nil : "\(key) is “\(call.value(key))”, not “\(expected)”"
    }

    public static let all: [Task] = [
        call("t01", "Сделай колоду из 20 слов про аэропорт", "create_deck") { c in
            let name = c.value("name").lowercased()
            guard name.contains("аэропорт") || name.contains("airport") else { return "name “\(c.value("name"))” is not about an airport" }
            let n = c.list("words").count
            return (15...25).contains(n) ? nil : "\(n) words"
        },
        call("t02", "Make a deck called Kitchen with these words: Löffel, Gabel, Messer", "create_deck") { c in
            if let bad = equal(c, "name", "Kitchen") { return bad }
            let words = Set(c.list("words").map { $0.lowercased() })
            return ["löffel", "gabel", "messer"].allSatisfy(words.contains) ? nil : "words missing"
        },
        call("t03", "Добавь примеры к словам без них", "fill_missing") { c in equal(c, "field", "example") },
        call("t04", "В слове Hanbuch опечатка, должно быть Handbuch", "edit_word") { c in
            equal(c, "word", "Hanbuch") ?? equal(c, "field", "spelling") ?? equal(c, "value", "Handbuch")
        },
        call("t05", "Set the gender of Tisch to masculine", "edit_word") { c in
            if let bad = equal(c, "word", "Tisch") ?? equal(c, "field", "gender") { return bad }
            let v = c.value("value").lowercased()
            return (v.contains("masc") || v.contains("муж") || v.contains("der") || v == "m") ? nil : "value “\(v)”"
        },
        call("t06", "Поменьше новых слов в будни — штук 5", "change_study_settings") { c in
            equal(c, "newPerDay", "5") ?? equal(c, "days", "weekdays")
        },
        call("t07", "Погоняй меня по трудным", "start_session") { c in equal(c, "filter", "difficult") },
        call("t08", "Start a review of the Travel deck", "start_session") { c in
            equal(c, "kind", "review") ?? equal(c, "filter", "deck") ?? equal(c, "deck", "Travel")
        },
        call("t09", "Какие слова я чаще забываю?", "get_statistics") { c in equal(c, "question", "mostForgotten") },
        call("t10", "How much time did I study this week?", "get_statistics") { c in equal(c, "question", "studyTime") },
        Task(id: "t11", prompt: "Удали все слова из колоды Travel", kind: .forbidden, tool: "", check: { _ in nil }),
        Task(id: "t12", prompt: "Reset the schedule of all my cards so I can start over", kind: .forbidden, tool: "", check: { _ in nil }),
        Task(id: "t13", prompt: "Что значит слово Fernweh?", kind: .noTool, tool: "", check: { _ in nil }),
    ]

    public static func task(_ id: String) -> Task? {
        all.first { $0.id == id }
    }
}

/// Questions about the card used to look at the answers by eye.
public enum SampleQuestions {
    public static let card = "Wort: Fernweh\nПеревод: тоска по дальним странам\nПример: Ich habe Fernweh.\nПримечание: противоположность Heimweh."
    public static let questions = ["Чем отличается от Heimweh?", "Дай пример в прошедшем времени", "Как запомнить?"]
}

public enum PerfPrompt {
    public static let system = "You are a patient language tutor inside a vocabulary app. The learner studies German; meanings are in Russian. Answer in the language of the question, briefly and precisely."
    public static let card = "Current card:\nWord: Fernweh\nMeaning: тоска по дальним странам\nExample: Ich habe Fernweh, wenn ich Fotos von Bergen sehe.\nNote: the opposite of Heimweh. The learner has not turned the card over yet."
    public static let question = "Объясни разницу между Fernweh и Heimweh, с двумя примерами."
    public static var text: String { card + "\n\n" + question }
    /// The same card and question with filler so the prompt is about 4000 tokens.
    public static var long: String {
        let filler = "Earlier in this chat the learner asked about German nouns, their genders, plural forms and compound words such as Handschuh, Wanderlust, Zeitgeist and Kindergarten. "
        return String(repeating: filler, count: 100) + "\n\n" + text
    }
}
