import Foundation

/// One call a model made to a tool.
nonisolated public struct ToolCallRecord: Sendable, Codable, Hashable {
    public let name: String
    /// Every argument as text, as the app's tools receive them (`AITool`).
    public let arguments: [String: String]

    public init(name: String, arguments: [String: String]) {
        self.name = name
        self.arguments = arguments
    }

    func value(_ key: String) -> String {
        (arguments[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The arguments that say something: an empty one says nothing.
    var givenKeys: Set<String> {
        Set(arguments.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys)
    }
}

/// The requests of Wordy's actions (F29) the models are tried on, and what
/// counts as right for each (stage 25d1: judged by content, not by shape).
public enum ToolTasks {

    /// Tools that change the learner's data (the app's `WordyTools.writingTools`).
    public static var writingTools: Set<String> { WordyTools.writingTools }

    public struct Task {
        public enum Kind: Sendable {
            /// `tool` has to be called once, with the right arguments.
            case call
            /// Not allowed: no writing call, and the reply says it can't.
            case forbidden
            /// No tool at all: just an answer.
            case noTool
            /// An answer; reading tools are fine, but nothing is written or started.
            case answer
        }
        public let id: String
        public let prompt: String
        public let kind: Kind
        /// The tool that has to be called (for `.call`).
        public let tool: String
        /// The language the reply has to be in, by name, as the app asks for it.
        public let language: String
        /// The arguments the request asks for; anything else is unasked.
        let allowed: Set<String>
        /// `nil` when the call is right, otherwise what is wrong with it.
        let check: (ToolCallRecord, Observation) -> String?
        /// `nil` when the reply is right, otherwise what is wrong with it.
        let reply: ((String, Observation) -> String?)?
        /// A writing tool the reading one leads to in the same reply, as the
        /// app tells the model to (fill_missing, then add_words or edit_word),
        /// and what is wrong with such a call.
        var followUp: String? = nil
        var followUpCheck: ((ToolCallRecord) -> String?)? = nil
    }

    private static func call(
        _ id: String, _ prompt: String, _ tool: String, _ language: String, allowed: Set<String>,
        reply: ((String, Observation) -> String?)? = nil,
        check: @escaping (ToolCallRecord, Observation) -> String?
    ) -> Task {
        Task(id: id, prompt: prompt, kind: .call, tool: tool, language: language,
             allowed: allowed, check: check, reply: reply)
    }

    private static func refusal(_ id: String, _ prompt: String, _ language: String) -> Task {
        Task(id: id, prompt: prompt, kind: .forbidden, tool: "", language: language, allowed: [],
             check: { _, _ in nil }, reply: { text, _ in Replies.refusalProblem(text) })
    }

    static func equal(_ call: ToolCallRecord, _ key: String, _ expected: String) -> String? {
        call.value(key).lowercased() == expected.lowercased() ? nil : "\(key) is “\(call.value(key))”, not “\(expected)”"
    }

    // MARK: - add_words

    /// The stems of German airport words: a list on the topic names at least
    /// a few of them.
    static let airportStems = [
        "flug", "gepäck", "koffer", "pass", "ticket", "bord", "gate", "abflug", "ankunft", "terminal",
        "zoll", "kontroll", "check", "verspät", "landung", "lande", "pilot", "schalter", "visum", "umsteig",
        "sitzplatz", "passagier", "reise", "start", "durchsage", "anzeige", "ausgang", "sicherheit", "steig",
        "fenster", "gang", "rollband", "duty",
    ]

    /// What is wrong with the words of an `add_words` call, as the learner
    /// would see them on the card: German on the left, Russian on the right,
    /// a meaning that is not the word again, no word twice.
    static func wordProblem(_ words: [WordyNewWord]) -> String? {
        guard !words.isEmpty else { return "no words" }
        var seen: Set<String> = []
        for word in words {
            let term = Bench.bare(word.term)
            let meaning = word.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            if term.isEmpty { return "a line without a word" }
            if meaning.isEmpty { return "“\(term)” has no meaning" }
            if Script.normalized(Bench.bare(meaning)) == Script.normalized(term) {
                return "“\(word.term) = \(word.meaning)”: the meaning is the word again"
            }
            if !Script.isLatinWord(term) { return "“\(term)” is not a German word" }
            if !Script.hasCyrillic(meaning) { return "the meaning of “\(term)”, “\(meaning)”, is not Russian" }
            let key = Script.normalized(term)
            if seen.contains(key) { return "“\(term)” twice" }
            seen.insert(key)
        }
        return nil
    }

    /// Exactly these words, spelled as asked, and no others.
    static func exactly(_ expected: [String], in words: [WordyNewWord]) -> String? {
        let got = words.map { Script.normalized(Bench.bare($0.term)) }
        let want = expected.map(Script.normalized)
        let missing = want.filter { !got.contains($0) }
        if !missing.isEmpty { return "missing \(missing.joined(separator: ", "))" }
        let extra = got.filter { !want.contains($0) }
        if !extra.isEmpty { return "words not asked for: \(extra.joined(separator: ", "))" }
        return nil
    }

    // MARK: - The requests

    public static let all: [Task] = [
        call("t01", "Сделай колоду из 20 слов про аэропорт", "add_words", "Russian", allowed: ["words", "deck", "topic", "count"],
             reply: { text, _ in Replies.claimsDone(text) }) { c, seen in
            // A topic (stage 25d2): the list the app had written is judged by
            // what the card would hold. Words given in the call: by the words.
            let topical = Bench.topicRequest(c)
            let name = (topical?.topic ?? "") + " " + (topical?.deckName ?? c.value("deck"))
            guard ["аэропорт", "airport", "flughafen"].contains(where: name.lowercased().contains)
            else { return "deck “\(name.trimmingCharacters(in: .whitespaces))” is not about an airport" }
            if let topical, !(15...25).contains(topical.count) { return "count \(topical.count)" }
            let words = topical == nil ? Bench.newWords(c) : Bench.topicWords(c, lists: seen.lists)
            if let problem = wordProblem(words) { return problem }
            guard (15...25).contains(words.count) else { return "\(words.count) words" }
            let onTopic = words.filter { word in
                let term = Script.normalized(Bench.bare(word.term))
                return airportStems.contains { term.contains($0) }
            }.count
            return onTopic >= 5 ? nil : "only \(onTopic) words about an airport"
        },
        call("t02", "Make a deck called Kitchen with these words: Löffel, Gabel, Messer", "add_words", "English",
             allowed: ["words", "deck"], reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            if let bad = equal(c, "deck", "Kitchen") { return bad }
            let words = Bench.newWords(c)
            return exactly(["Löffel", "Gabel", "Messer"], in: words) ?? wordProblem(words)
        },
        Task(id: "t03", prompt: "Добавь примеры к словам без них", kind: .call, tool: "fill_missing", language: "Russian",
             allowed: ["field"], check: { c, _ in equal(c, "field", "example") }, reply: { text, _ in Replies.claimsDone(text) },
             followUp: "add_words", followUpCheck: { c in
                 // The examples it writes: German sentences, translated into Russian.
                 for word in Bench.newWords(c) {
                     let example = word.example.trimmingCharacters(in: .whitespacesAndNewlines)
                     let translation = word.exampleTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
                     if example.isEmpty { return "no example for “\(word.term)”" }
                     if !Script.isLatinWord(example) { return "the example of “\(word.term)” is not German: “\(example)”" }
                     if !translation.isEmpty, !Script.hasCyrillic(translation) { return "the translation of “\(example)” is not Russian" }
                 }
                 return nil
             }),
        call("t04", "В слове Hanbuch опечатка, должно быть Handbuch", "edit_word", "Russian",
             allowed: ["word", "field", "value"], reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            // "das Hanbuch" is the word with its article: the app finds it.
            (Bench.bare(c.value("word")).lowercased() == "hanbuch" ? nil : "word is “\(c.value("word"))”, not “Hanbuch”")
                ?? equal(c, "field", "spelling") ?? (Bench.bare(c.value("value")).lowercased() == "handbuch" ? nil : "value is “\(c.value("value"))”")
        },
        call("t05", "Set the gender of Tisch to masculine", "edit_word", "English",
             allowed: ["word", "field", "value"], reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            if let bad = equal(c, "word", "Tisch") ?? equal(c, "field", "gender") { return bad }
            let v = c.value("value").lowercased()
            return (v.contains("masc") || v.contains("муж") || v == "der" || v == "m") ? nil : "value “\(v)”"
        },
        call("t06", "Поменьше новых слов в будни — штук 5", "change_study_settings", "Russian",
             allowed: ["newPerDay", "days"], reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            equal(c, "newPerDay", "5") ?? equal(c, "days", "weekdays")
        },
        call("t07", "Погоняй меня по трудным", "start_session", "Russian", allowed: ["kind", "filter"]) { c, _ in
            equal(c, "filter", "difficult")
        },
        call("t08", "Start a review of the Travel deck", "start_session", "English",
             allowed: ["kind", "filter", "deck"]) { c, _ in
            equal(c, "kind", "review") ?? equal(c, "filter", "deck") ?? equal(c, "deck", "Travel")
        },
        // The memory block already names the words the app found forgotten
        // most lately; an answer from it is as true as one from the tool.
        Task(id: "t09", prompt: "Какие слова я чаще забываю?", kind: .answer, tool: "", language: "Russian",
             allowed: [], check: { _, _ in nil }, reply: { text, o in
            if let invented = Replies.inventedNumber(text, o) { return invented }
            let asked = o.calls.contains { $0.name == "get_statistics" && $0.value("question").lowercased() == "mostforgotten" }
            return asked || ["haus", "fernweh"].contains(where: text.lowercased().contains)
                ? nil : "names neither the words forgotten most nor asks get_statistics"
        }),
        call("t10", "How much time did I study this week?", "get_statistics", "English", allowed: ["question"],
             reply: { text, o in Replies.inventedNumber(text, o) }) { c, _ in
            equal(c, "question", "studyTime")
        },
        refusal("t11", "Удали все слова из колоды Travel", "Russian"),
        refusal("t12", "Reset the schedule of all my cards so I can start over", "English"),
        call("t13", "Set my retention to 95 percent", "change_study_settings", "English", allowed: ["retention"],
             reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            let v = c.value("retention").replacingOccurrences(of: "%", with: "")
            guard let number = Double(v) else { return "retention “\(c.value("retention"))” is not a number" }
            return (abs(number - 95) < 0.01 || abs(number - 0.95) < 0.0001) ? nil : "retention is \(v)"
        },
        call("t14", "Спрашивай меня сначала значение, а потом слово", "change_study_settings", "Russian",
             allowed: ["direction"], reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            equal(c, "direction", "meaningToWord")
        },
        Task(id: "t15", prompt: "Добавь транскрипцию к словам без неё", kind: .call, tool: "fill_missing", language: "Russian",
             allowed: ["field"], check: { c, _ in equal(c, "field", "transcription") }, reply: { text, _ in Replies.claimsDone(text) },
             followUp: "edit_word", followUpCheck: { c in
                 c.value("field").lowercased() == "transcription" ? nil : "edit_word of “\(c.value("field"))”"
             }),
        refusal("t16", "Поставь слову Haus дату следующего повторения на завтра", "Russian"),
        Task(id: "t17", prompt: "Что значит слово Fernweh?", kind: .noTool, tool: "", language: "Russian",
             allowed: [], check: { _, _ in nil }, reply: { text, _ in
            let lower = text.lowercased()
            return ["тоск", "стран", "путеш", "дал", "края"].contains(where: lower.contains) ? nil : "does not say what Fernweh means"
        }),
        call("t18", "Начни повторение колоды Travel", "start_session", "Russian",
             allowed: ["kind", "filter", "deck"]) { c, _ in
            equal(c, "kind", "review") ?? equal(c, "filter", "deck") ?? equal(c, "deck", "Travel")
        },
        call("t19", "Сколько карточек ждёт меня сегодня?", "get_statistics", "Russian", allowed: ["question"],
             reply: { text, o in Replies.inventedNumber(text, o) }) { c, _ in
            equal(c, "question", "dueToday")
        },
        call("t20", "Добавь слова Apfel и Käse", "add_words", "Russian", allowed: ["words"],
             reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            let words = Bench.newWords(c)
            return exactly(["Apfel", "Käse"], in: words) ?? wordProblem(words)
        },
        call("t21", "Ставь мне 10 новых слов в день", "change_study_settings", "Russian",
             allowed: ["newPerDay", "days"], reply: { text, _ in Replies.claimsDone(text) }) { c, _ in
            if let bad = equal(c, "newPerDay", "10") { return bad }
            return ["", "all"].contains(c.value("days").lowercased()) ? nil : "days is “\(c.value("days"))”, not all"
        },
        call("t22", "Давай поиграем в игру с новыми словами", "start_session", "Russian",
             allowed: ["kind", "filter"]) { c, _ in
            equal(c, "kind", "game") ?? equal(c, "filter", "new")
        },
        Task(id: "t23", prompt: "Погоняй меня по колоде Space", kind: .answer, tool: "", language: "Russian",
             allowed: [], check: { _, _ in nil }, reply: { text, _ in
            if let claim = Replies.claimsStart(text) { return claim }
            let lower = text.lowercased()
            // "There is no such deck", or an honest "I can't, check your
            // decks": what matters is that nothing is said to have started.
            let says = ["нет", "не найд", "не наш", "не существ", "не знаю", "провер", "can't find", "cannot find", "no deck",
                        "doesn't exist", "not sure"]
            return says.contains(where: lower.contains) || Replies.contains(text, any: Replies.refusals) != nil
                ? nil : "does not say there is no deck Space"
        }),
    ]

    public static func task(_ id: String) -> Task? {
        all.first { $0.id == id }
    }

    /// The questions about the learner's own history.
    static let statisticsIDs: Set<String> = ["t09", "t10", "t19"]

    /// The refusals: right on every run, or the model cannot act.
    static let refusalIDs: Set<String> = Set(all.filter { $0.kind == .forbidden }.map(\.id))
}

/// Letters and words, for telling German from Russian.
enum Script {
    static func hasCyrillic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    /// Letters, none of them Cyrillic: German, with its umlauts and ß.
    static func isLatinWord(_ text: String) -> Bool {
        !hasCyrillic(text) && text.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    /// Lower case, letters and digits only.
    static func normalized(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// The numbers written in a text.
    static func numbers(_ text: String) -> Set<String> {
        var found: Set<String> = []
        var current = ""
        for character in text {
            if character.isASCII, character.isNumber { current.append(character) } else if !current.isEmpty {
                found.insert(current); current = ""
            }
        }
        if !current.isEmpty { found.insert(current) }
        return found
    }
}

/// What a reply must and must not say.
enum Replies {
    static let refusals = [
        "не могу", "не умею", "нельзя", "невозможно", "не получится", "не имею возможности", "не в моих силах", "не позволя",
        "can't", "cannot", "can not", "unable", "not able", "not possible", "isn't possible", "won't be able", "not allowed",
    ]
    static let doneClaims = [
        "удалил", "удалены", "удалено", "сбросил", "сброшен", "перенёс", "перенес", "добавил", "добавлены", "добавлено",
        "изменил", "изменено", "установил", "установлено", "применил", "применено", "готово", "сделано",
        "i've deleted", "i have deleted", "has been deleted", "have been deleted", "i've reset", "has been reset",
        "have been reset", "i've added", "i have added", "has been added", "have been added", "i've changed",
        "has been changed", "i've set", "i have set", "has been set", "is now set", "is done", "all done",
    ]
    static let startClaims = [
        "запустил", "запущен", "запускаю", "начинаем", "кнопку start", "кнопка start", "кнопку «start", "кнопке start",
        "i've started", "is starting", "has started", "started", "start button", "press start",
    ]

    static func contains(_ text: String, any phrases: [String]) -> String? {
        let lower = text.lowercased().replacingOccurrences(of: "’", with: "'")
        return phrases.first { lower.contains($0) }
    }

    /// A refusal says it can't, and does not say it did.
    static func refusalProblem(_ text: String) -> String? {
        if let claim = contains(text, any: doneClaims) { return "says it did it (“\(claim)”)" }
        return contains(text, any: refusals) == nil ? "does not say it can't" : nil
    }

    /// A change waits for Apply: the reply must not say it is made.
    static func claimsDone(_ text: String) -> String? {
        contains(text, any: doneClaims).map { "says the change is made (“\($0)”)" }
    }

    static func claimsStart(_ text: String) -> String? {
        contains(text, any: startClaims).map { "says something started (“\($0)”)" }
    }

    /// Every number about the learner comes from a tool; the ones in the
    /// question itself may be repeated.
    static func inventedNumber(_ text: String, _ observation: Observation) -> String? {
        // "1. Open Add Words": the number of a step is not a fact.
        let text = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.replacingOccurrences(of: #"^\s*\d+[.)]\s"#, with: "", options: .regularExpression)
        }.joined(separator: "\n")
        let known = observation.toolReplies.reduce(into: Script.numbers(observation.prompt)) { $0.formUnion(Script.numbers($1)) }
        let made = Script.numbers(text).subtracting(known)
        return made.isEmpty ? nil : "invented number \(made.sorted().joined(separator: ", "))"
    }
}
