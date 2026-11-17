import Foundation

extension ChatOrigin {
    /// For the list of chats.
    var title: String {
        switch self {
        case .review: String(localized: "Review")
        case .practice: String(localized: "Practice")
        case .dictation: String(localized: "Dictation")
        case .wordsEX: "Words EX" // not UI: product name
        case .free: String(localized: "Chat")
        }
    }

    var symbol: String {
        switch self {
        case .review: "rectangle.on.rectangle"
        case .practice: "figure.mind.and.body"
        case .dictation: "keyboard"
        case .wordsEX: "puzzlepiece.extension"
        case .free: "bubble.left"
        }
    }
}

extension Chat {
    /// The row's title: the word it is about, or how the learner began.
    var title: String {
        if let card, !card.word.isEmpty { return card.word }
        if let first = messages.first(where: { $0.role == .learner }) {
            let line = first.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? first.text
            return line.count > 48 ? String(line.prefix(48)) + "…" : line
        }
        return String(localized: "New chat")
    }

    /// The row's second line: the start of the last thing said.
    var preview: String {
        guard let last = ChatContext.modelBound(messages).last else { return "" }
        let flat = last.text.replacingOccurrences(of: "\n", with: " ")
        return flat.count > 80 ? String(flat.prefix(80)) + "…" : flat
    }
}

/// Finding a chat by what was said in it.
nonisolated enum ChatSearch {

    /// Every word of the query is somewhere in the chat: a message, the word
    /// it is about or that word's meaning. Case and accents do not matter.
    static func matches(_ chat: Chat, query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        var haystack = chat.messages.map(\.text)
        if let card = chat.card { haystack += [card.word, card.meaning] }
        let text = haystack.joined(separator: "\n")
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    static func filter(_ chats: [Chat], query: String) -> [Chat] {
        chats.filter { matches($0, query: query) }
    }
}

extension LearnerBrief {
    init(profile: LanguageProfile, library: Library, streakAsOf now: Date, isPractice: Bool) {
        let entries = library.entries(in: profile.id)
        let knownWell = entries.count {
            guard let state = $0.recognitionCard?.scheduling else { return false }
            return state.stage == .review && state.isMature
        }
        self.init(
            learning: LanguageCatalog.englishName(for: profile.learningCode),
            meanings: LanguageCatalog.englishName(for: profile.nativeCode),
            words: entries.count,
            knownWell: knownWell,
            streakDays: library.streak(asOf: now).length,
            isPractice: isPractice
        )
    }
}

extension CardBrief {
    /// A card as a chat started from the Chats section knows it: the word as
    /// it stands in the library, with its answer showing.
    init(entry: Entry, profile: LanguageProfile, library: Library) {
        let state = entry.recognitionCard?.scheduling ?? SchedulingState()
        self.init(
            word: entry.displayTerm(in: profile),
            gender: entry.articlePrefix(in: profile) == nil ? entry.gender?.title.lowercased() : nil,
            meaning: entry.meaning,
            example: entry.example,
            exampleTranslation: entry.exampleTranslation,
            note: entry.note,
            deck: library.deck(id: entry.deckID).map { library.path(of: $0) },
            stage: state.stage,
            lapses: state.lapses,
            isStruggling: false,
            shows: .word,
            isRevealed: true,
            hasPicture: false
        )
    }

    /// A phrase of the dictation, as it is at the moment it is heard.
    init(dictating item: DictationItem) {
        self.init(
            word: item.text, gender: nil, meaning: item.meaning, example: "", exampleTranslation: "",
            note: "", deck: nil, stage: .new, lapses: 0, isStruggling: false, shows: .word,
            isRevealed: false, hasPicture: false, isDictation: true
        )
    }

    /// A word since deleted: all that the chat remembers of it.
    init(remembered card: ChatCard) {
        self.init(
            word: card.word, gender: nil, meaning: card.meaning, example: "", exampleTranslation: "",
            note: "", deck: nil, stage: .new, lapses: 0, isStruggling: false, shows: .word,
            isRevealed: true, hasPicture: false
        )
    }
}

/// Where an answer of Wordy's can be put on the card it is about.
nonisolated enum AnswerTarget: Sendable {
    case note, example
}

extension Library {
    /// Puts Wordy's answer on a card and marks what it wrote (F30). The note
    /// is added to what is there; the example replaces what is there, and its
    /// translation, which would no longer fit. False for a word that is gone
    /// or an empty answer.
    @discardableResult
    mutating func put(answer: String, as target: AnswerTarget, on entryID: UUID) -> Bool {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let index = entries.firstIndex(where: { $0.id == entryID }) else { return false }
        switch target {
        case .note:
            let old = entries[index].note.trimmingCharacters(in: .whitespacesAndNewlines)
            entries[index].note = old.isEmpty ? text : old + "\n\n" + text
            // Marked only when the note is nothing but Wordy's.
            var marks = entries[index].aiWritten.subtracting([.note])
            if old.isEmpty { marks.insert(.note) }
            entries[index].aiWritten = marks
        case .example:
            entries[index].example = text
            entries[index].exampleTranslation = ""
            entries[index].aiWritten = entries[index].aiWritten
                .subtracting([.example, .exampleTranslation]).union([.example])
        }
        entries[index].updatedAt = .now
        return true
    }
}

extension Library {
    /// The words of a language as the assistant's library search sees them.
    func wordFacts(in profile: LanguageProfile) -> [WordFact] {
        entries(in: profile.id).map { entry in
            let state = entry.recognitionCard?.scheduling ?? SchedulingState()
            return WordFact(
                term: entry.term,
                word: entry.displayTerm(in: profile),
                meaning: String(entry.meaning.prefix(80)),
                stage: state.stage,
                intervalDays: state.intervalDays
            )
        }
    }
}
