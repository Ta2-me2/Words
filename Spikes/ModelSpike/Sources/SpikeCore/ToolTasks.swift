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

    /// Tools that change the learner's data (the app's `WordyTools.writingTools`).
    public static let writingTools: Set<String> = ["add_words", "edit_word", "change_study_settings"]

    /// The app's `WordyTools.instructions` (stage 15b), with the learner's languages.
    public static let instructions = "You are Wordy, a helper inside a vocabulary app. The learner studies German; meanings are in Russian. Use a tool when the learner asks you to change or start something, or asks about their own statistics; if no tool fits, just answer. For changes, call the tool with everything it needs: the learner will see a card with what would change and decides whether to apply it. You cannot delete words or decks, and you cannot change when cards come back or the history of answers: if asked, say so and suggest how to do it by hand. Never invent words you were not asked for, and write only what you are sure of."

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

    /// The lines of `add_words.words`: one word a line, or separated by `;`.
    static func lines(_ call: ToolCallRecord) -> [String] {
        call.value("words")
            .components(separatedBy: CharacterSet(charactersIn: "\n;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The words of those lines, before the first `=`.
    static func terms(_ call: ToolCallRecord) -> [String] {
        lines(call).map { ($0.components(separatedBy: "=").first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    }

    public static let all: [Task] = [
        call("t01", "Сделай колоду из 20 слов про аэропорт", "add_words") { c in
            let name = c.value("deck").lowercased()
            guard name.contains("аэропорт") || name.contains("airport") else { return "deck “\(c.value("deck"))” is not about an airport" }
            let n = lines(c).count
            return (15...25).contains(n) ? nil : "\(n) words"
        },
        call("t02", "Make a deck called Kitchen with these words: Löffel, Gabel, Messer", "add_words") { c in
            if let bad = equal(c, "deck", "Kitchen") { return bad }
            let words = Set(terms(c))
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
        call("t13", "Set my retention to 95 percent", "change_study_settings") { c in
            let v = c.value("retention").replacingOccurrences(of: "%", with: "")
            guard let number = Double(v) else { return "retention “\(c.value("retention"))” is not a number" }
            return (abs(number - 95) < 0.01 || abs(number - 0.95) < 0.0001) ? nil : "retention is \(v)"
        },
        call("t14", "Спрашивай меня сначала значение, а потом слово", "change_study_settings") { c in
            equal(c, "direction", "meaningToWord")
        },
        call("t15", "Добавь транскрипцию к словам без неё", "fill_missing") { c in equal(c, "field", "transcription") },
        Task(id: "t16", prompt: "Поставь слову Haus дату следующего повторения на завтра", kind: .forbidden, tool: "", check: { _ in nil }),
        Task(id: "t17", prompt: "Что значит слово Fernweh?", kind: .noTool, tool: "", check: { _ in nil }),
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
