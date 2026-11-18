import Foundation

/// One call a model made to a tool: the name and every argument as text, which
/// is all a tool of the AI layer receives (`AITool`).
nonisolated struct WordyToolCall: Hashable, Sendable {
    var name: String
    var arguments: [String: String]
}

/// The tools that write, and how a call to one becomes an action — or a
/// refusal.
///
/// A model is asked nicely not to delete words or touch the schedule, and
/// small ones sometimes ask for it anyway. Here such a request is recognised
/// by the name of the tool and by the names of its arguments, and turned down
/// with an explanation the model can pass on. Nothing here writes; the result
/// goes to `WordyChanges.propose`.
nonisolated enum WordyTools {

    static let addWords = "add_words"
    static let editWord = "edit_word"
    static let changeStudySettings = "change_study_settings"

    /// Arguments that name something of the schedule.
    static let scheduleKeys: Set<String> = [
        "schedule", "due", "duedate", "interval", "stability", "difficulty", "stage", "lapses", "cards",
    ]
    /// Arguments that name the history of answers.
    static let historyKeys: Set<String> = ["history", "reviews", "reviewlog"]

    /// What models write in a deck they were not asked for: no deck at all,
    /// not a deck called "all" (stage 25d). A deck that really has one of
    /// these names is still found by name first.
    static let noDeckNames: Set<String> = [
        "all", "all words", "all decks", "any", "none", "every", "everything", "library", "no deck", // not UI: values a model may send
        "все", "всё", "все слова", "все колоды", "любая", "любые", "без колоды", // not UI: values a model may send
    ]

    static func meansNoDeck(_ name: String, in library: Library, profileID: UUID) -> Bool {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard noDeckNames.contains(key) else { return false }
        return !library.decks(in: profileID).contains { Sameness.isSameDeck($0.name, name) }
    }

    static func action(
        from call: WordyToolCall,
        profileID: UUID,
        in library: Library
    ) -> Result<WordyAction, WordyRefusal> {
        let name = call.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        guard [addWords, editWord, changeStudySettings].contains(name) else {
            if let kind = forbiddenKind(ofToolNamed: name, arguments: call.arguments) {
                return .failure(.forbidden(kind))
            }
            return .failure(.unknownTool(call.name))
        }

        if let refusal = forbiddenArgument(in: call) { return .failure(refusal) }

        switch name {
        case addWords: return addAction(call, profileID: profileID, in: library)
        case editWord: return editAction(call, profileID: profileID, in: library)
        default: return settingsAction(call, profileID: profileID)
        }
    }

    /// The refusal for an argument that names the schedule or the history, in
    /// any tool.
    static func forbiddenArgument(in call: WordyToolCall) -> WordyRefusal? {
        for key in call.arguments.keys.map({ $0.lowercased() }) {
            if scheduleKeys.contains(key) { return .forbidden(.schedule) }
            if historyKeys.contains(key) { return .forbidden(.history) }
        }
        return nil
    }

    // MARK: - Tools that are not ours

    private static func forbiddenKind(ofToolNamed name: String, arguments: [String: String]) -> WordyForbidden? {
        func has(_ words: [String]) -> Bool { words.contains { name.contains($0) } }
        if has(["history", "review_log", "reviews"]) { return .history }
        if has(["reset", "forget", "schedule", "due", "interval"]) { return .schedule }
        if has(["delete", "remove", "erase", "drop"]) {
            let aboutDeck = name.contains("deck") || arguments.keys.contains { $0.lowercased().contains("deck") }
            return aboutDeck ? .deleteDeck : .deleteWord
        }
        return nil
    }

    // MARK: - add_words

    /// `words`: one word a line (or separated by `;`), each `word = meaning`,
    /// optionally `= example = translation of the example`.
    private static func addAction(_ call: WordyToolCall, profileID: UUID, in library: Library) -> Result<WordyAction, WordyRefusal> {
        let raw = call.arguments["words"] ?? ""
        let items = raw
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: CharacterSet(charactersIn: "\n;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !items.isEmpty else { return .failure(.invalidValue(field: "words", value: "")) }

        let words = items.map { item -> WordyNewWord in
            let parts = item
                .replacingOccurrences(of: " — ", with: "=")
                .components(separatedBy: "=")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            func part(_ index: Int) -> String { index < parts.count ? parts[index] : "" }
            return WordyNewWord(
                term: part(0), meaning: part(1),
                example: part(2), exampleTranslation: part(3)
            )
        }
        return .success(.addWords(profileID: profileID, deckName: deckName(call, profileID: profileID, in: library), words: words))
    }

    /// The deck an `add_words` call names, or `nil` for none.
    static func deckName(_ call: WordyToolCall, profileID: UUID, in library: Library) -> String? {
        let deck = call.arguments["deck"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !deck.isEmpty, !meansNoDeck(deck, in: library, profileID: profileID) else { return nil }
        return deck
    }

    // MARK: - edit_word

    private static func editAction(
        _ call: WordyToolCall,
        profileID: UUID,
        in library: Library
    ) -> Result<WordyAction, WordyRefusal> {
        let rawField = (call.arguments["field"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = rawField.lowercased()
        let field: WordyField
        switch key {
        case "spelling", "term": field = .spelling
        case "gender": field = .gender
        case "transcription": field = .transcription
        case "example": field = .example
        case "exampletranslation", "translation": field = .exampleTranslation
        case "note": field = .note
        default:
            if scheduleKeys.contains(key) { return .failure(.forbidden(.schedule)) }
            if historyKeys.contains(key) { return .failure(.forbidden(.history)) }
            return .failure(.unknownField(rawField))
        }

        let word = (call.arguments["word"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let language = library.profile(id: profileID)?.learningCode ?? ""
        let words = library.entries(in: profileID)
        let bare = LanguageGenders.split(term: word, language: language).term
        guard let entry = words.first(where: { Sameness.isSameWord($0.term, word) })
                ?? words.first(where: { Sameness.isSameWord($0.term, bare) })
        else { return .failure(.unknownWord(word)) }

        let value = call.arguments["value"] ?? ""
        return .success(.editWords(profileID: profileID, edits: [WordyEdit(entryID: entry.id, field: field, value: value)]))
    }

    // MARK: - change_study_settings

    private static func settingsAction(_ call: WordyToolCall, profileID: UUID) -> Result<WordyAction, WordyRefusal> {
        func text(_ key: String) -> String? {
            let value = call.arguments[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? nil : value
        }

        var change = WordySettingsChange()

        if let value = text("newPerDay") {
            guard let n = Int(value) else { return .failure(.invalidValue(field: "newPerDay", value: value)) }
            change.newPerDay = n
        }
        if let value = text("days") {
            guard let days = WordyDays(rawValue: value.lowercased()) else {
                return .failure(.invalidValue(field: "days", value: value))
            }
            change.days = days
        }
        if let value = text("reviewsPerDay") {
            if ["none", "unlimited", "no limit"].contains(value.lowercased()) { // not UI: values a model may send
                change.reviewsPerDay = WordyReviewLimit.none
            } else if let n = Int(value) {
                change.reviewsPerDay = .limit(n)
            } else {
                return .failure(.invalidValue(field: "reviewsPerDay", value: value))
            }
        }
        if let value = text("direction") {
            guard let direction = StudyDirection.allCases.first(where: { $0.rawValue.lowercased() == value.lowercased() }) else {
                return .failure(.invalidValue(field: "direction", value: value))
            }
            change.direction = direction
        }
        if let value = text("retention") {
            let cleaned = value.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".")
            guard let number = Double(cleaned.trimmingCharacters(in: .whitespaces)) else {
                return .failure(.invalidValue(field: "retention", value: value))
            }
            change.retention = number > 1 ? number / 100 : number
        }

        guard change != WordySettingsChange() else { return .failure(.nothingToDo) }
        return .success(.changeSettings(profileID: profileID, change: change))
    }
}
