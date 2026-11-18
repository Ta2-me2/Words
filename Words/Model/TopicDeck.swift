import Foundation

/// "Make a deck of 20 words about the airport" (F29, С11): the model in the
/// chat names the topic and the number with `add_words`, and the list is
/// written by a request of its own, without tools, the way the first deck is
/// (`WordyWordList`, DECISIONS п. 181).
///
/// Written inside a tool call, the list came back as "рейк = рейк", in the
/// wrong language or not at all; asked for alone, in the format A List reads,
/// the same models write it.
nonisolated enum TopicDeck {

    static let minimumCount = 5
    static let maximumCount = 30
    static let defaultCount = 20

    /// What an `add_words` call with a topic asks for.
    nonisolated struct Request: Hashable, Sendable {
        var topic: String
        var count: Int
        /// The deck the words go into: the one named, or one named after the topic.
        var deckName: String
    }

    /// The request in a call, `nil` when the call gives words or no topic.
    /// A number out of range is brought into it, not refused: "100 words"
    /// gets the most there may be.
    static func request(from call: WordyToolCall, profileID: UUID, in library: Library) -> Request? {
        func text(_ key: String) -> String {
            call.arguments[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let topic = text("topic")
        guard !topic.isEmpty, text("words").isEmpty else { return nil }
        let asked = Int(text("count").filter(\.isNumber)) ?? defaultCount
        let count = min(maximumCount, max(minimumCount, asked))
        let deck = WordyTools.deckName(call, profileID: profileID, in: library) ?? deckName(for: topic)
        return Request(topic: topic, count: count, deckName: deck)
    }

    /// "airport" → "Airport".
    static func deckName(for topic: String) -> String {
        topic.prefix(1).uppercased() + topic.dropFirst()
    }

    /// What the list-writing session is asked.
    static func request(_ request: Request, profile: LanguageProfile, existing: [Entry]) -> String {
        let language = LanguageCatalog.englishName(for: profile.learningCode)
        var lines = [
            "Write \(request.count) \(language) words about this topic: \(request.topic).", // not UI: English for the model
            "Only words a learner would really need for it, the most useful first.", // not UI: English for the model
            "Every meaning in \(LanguageCatalog.englishName(for: profile.nativeCode)).", // not UI: English for the model
        ]
        // A line of their own shows which language goes where better than
        // the names of the languages do: asked in English, a small model
        // wrote English meanings.
        let scripts = MeaningScript.expected(for: profile, in: Library())
        if let sample = existing.first(where: { entry in
            !entry.meaning.isEmpty && scripts.map { MeaningScript.fits(entry.meaning, $0) } ?? true
        }) {
            lines.append("A line of theirs, to show the languages: \(sample.term);\(sample.meaning)") // not UI: English for the model
        }
        lines += WordyWordList.requestTail(existing: existing)
        return lines.joined(separator: "\n")
    }

    /// Said when the first list had its meanings in the wrong language.
    static func again(_ request: Request, profile: LanguageProfile, existing: [Entry]) -> String {
        let meanings = LanguageCatalog.englishName(for: profile.nativeCode)
        return "The meanings must be in \(meanings), not in English. " // not UI: English for the model
            + self.request(request, profile: profile, existing: existing)
    }

    /// The written list as a card of changes in the request's deck.
    static func proposal(
        from answer: String,
        for request: Request,
        profile: LanguageProfile,
        in library: Library,
        newID: () -> UUID = UUID.init
    ) -> Result<WordyProposal, WordyWordList.Problem> {
        WordyWordList.proposal(
            from: answer, limit: request.count, deckName: request.deckName,
            profile: profile, in: library, newID: newID)
    }
}
