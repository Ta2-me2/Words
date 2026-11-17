import Foundation
import Observation

/// Asking the companion for one example sentence.
///
/// The companion writes examples in three places: one word at a time in Add
/// Words, row by row in a pasted list, and in a run over every word in the
/// library that has none. All three ask the same thing in the same words, and
/// what is shared lives here — how the session is made, what is asked, what
/// counts as an answer, and how a model that has gone wrong is described.
/// `SentenceMaker` is the run over many words; this is one word at a time,
/// which is the case where the answer lands in a field somebody is editing.
///
/// One request at a time, on purpose. The model answers one at a time whatever
/// is asked of it, and a second spinner would promise work that has not
/// started.
@Observable
@MainActor
final class SentenceWriter {

    /// What is going on, and which word it is about.
    enum State: Equatable {
        case idle
        /// The word being written for, named so a row can show its own spinner.
        case writing(String)
        /// The word that was asked for, and why what came back was no use.
        case refused(String, String)
    }

    private(set) var state: State = .idle

    /// The kind of the last failure, if the last attempt failed in the engine
    /// rather than in what came back.
    private(set) var lastFailure: AIFailure?

    @ObservationIgnored private var work: Task<Void, Never>?

    var isWriting: Bool {
        if case .writing = state { return true }
        return false
    }

    func isWriting(_ key: String) -> Bool { state == .writing(key) }

    /// Why the last attempt for this word came to nothing, if it did.
    func refusal(for key: String) -> String? {
        guard case .refused(let asked, let reason) = state, asked == key else { return nil }
        return reason
    }

    /// The same, whichever word it was about, for a screen with one place to
    /// say it rather than one per row.
    var lastRefusal: String? {
        guard case .refused(_, let reason) = state else { return nil }
        return reason
    }

    /// Forgets what was said about the last attempt, for when the word it was
    /// about has been typed over.
    func forget() {
        lastFailure = nil
        guard case .refused = state else { return }
        state = .idle
    }

    // MARK: - Asking

    /// Asks for one sentence, and hands back what came if anything did.
    ///
    /// `filled` is given the sentence and its translation, and is called only
    /// once both have been read and checked — never with half an answer, and
    /// never after the request was let go of.
    func write(
        _ key: String,
        word: String,
        meaning: String,
        for profile: LanguageProfile,
        engine: any AIEngine,
        filled: @escaping (String, String) -> Void
    ) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isWriting, !word.isEmpty else { return }
        lastFailure = nil
        // An engine that cannot answer is said so at once, with nothing asked.
        if let problem = AIText.problem(engine.readiness) {
            state = .refused(key, problem)
            return
        }
        state = .writing(key)

        work = Task { [weak self] in
            do {
                let session = Self.session(for: profile, engine: engine)
                let made = try await Self.make(word: word, meaning: meaning, with: session)
                guard let self, !Task.isCancelled else { return }
                filled(made.sentence, made.translation)
                state = .idle
            } catch is CancellationError {
                self?.state = .idle
            } catch {
                self?.lastFailure = error as? AIFailure
                self?.state = .refused(key, Self.reason(for: error, word: word))
            }
        }
    }

    /// Asks for the parts of a card that are still empty — any of gender,
    /// pronunciation and example (`CardFillPrompt.fillable`) — and hands back
    /// what could be read (F33).
    ///
    /// The same one-at-a-time request as `write`, with the same refusals.
    /// Asked for an example alone, it asks exactly what `write` asks.
    func fill(
        _ key: String,
        word: String,
        meaning: String,
        wanted: Set<EntryField>,
        for profile: LanguageProfile,
        engine: any AIEngine,
        filled: @escaping (CardFill) -> Void
    ) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = wanted.intersection(CardFillPrompt.fillable)
        guard !isWriting, !word.isEmpty, !wanted.isEmpty else { return }
        lastFailure = nil
        if let problem = AIText.problem(engine.readiness) {
            state = .refused(key, problem)
            return
        }
        state = .writing(key)

        work = Task { [weak self] in
            do {
                let made = try await Self.fill(word: word, meaning: meaning, wanted: wanted, for: profile, engine: engine)
                guard let self, !Task.isCancelled else { return }
                filled(made)
                state = .idle
            } catch is CancellationError {
                self?.state = .idle
            } catch {
                self?.lastFailure = error as? AIFailure
                self?.state = .refused(key, Self.reason(for: error, word: word))
            }
        }
    }

    /// Lets go of a request in flight. Whatever the model does with it
    /// afterwards is its own business; none of it reaches the field.
    func cancel() {
        lastFailure = nil
        work?.cancel()
        work = nil
        state = .idle
    }

    // MARK: - The model

    /// A session with whichever engine was chosen in Settings, told how to
    /// write an example for this language pair.
    static func session(for profile: LanguageProfile, engine: any AIEngine) -> any AISession {
        engine.makeSession(instructions: SentencePrompt.instructions(for: profile), tools: [])
    }

    /// One sentence, asked for and read, or `SentenceError` if what came back
    /// was not one.
    static func make(
        word: String,
        meaning: String,
        with session: any AISession
    ) async throws -> (sentence: String, translation: String) {
        // Low temperature: an example sentence is wanted correct, not
        // interesting. Two short lines is the whole answer, so 200 tokens: a
        // model that has started rambling is stopped here rather than read
        // and refused — and a runaway answer on a Mac costs the learner the wait.
        let answer = try await session.respond(
            AIPrompt(text: SentencePrompt.ask(word: word, meaning: meaning)),
            options: AIOptions(temperature: 0.3, maximumTokens: 200)
        )
        guard let made = SentencePrompt.read(answer, word: word) else {
            throw SentenceError(reason: String(localized: "What came back wasn’t a sentence using “\(word)”."))
        }
        return made
    }

    /// The missing parts of one card, asked for and read, or `SentenceError`
    /// if nothing that came back could be used.
    static func fill(
        word: String,
        meaning: String,
        wanted: Set<EntryField>,
        for profile: LanguageProfile,
        engine: any AIEngine
    ) async throws -> CardFill {
        if wanted == [.example] {
            let made = try await make(word: word, meaning: meaning, with: session(for: profile, engine: engine))
            return CardFill(example: made.sentence, exampleTranslation: made.translation)
        }

        let session = engine.makeSession(
            instructions: CardFillPrompt.instructions(for: profile, wanted: wanted),
            tools: []
        )
        // Four short lines at most; the ceiling is for a model that does not
        // stop.
        let answer = try await session.respond(
            AIPrompt(text: CardFillPrompt.ask(word: word, meaning: meaning)),
            options: AIOptions(temperature: 0.3, maximumTokens: 300)
        )
        guard let fill = CardFillPrompt.read(answer, word: word, language: profile.learningCode, wanted: wanted) else {
            throw SentenceError(reason: String(localized: "What came back couldn’t be used for “\(word)”."))
        }
        return fill
    }

    /// What went wrong, said in a line that fits beside a field.
    static func reason(for error: any Error, word: String) -> String {
        if let error = error as? SentenceError { return error.reason }
        if let failure = error as? AIFailure { return AIText.sentenceProblem(failure, word: word) }
        return error.localizedDescription
    }
}

/// What came back could not be used as an example, and why — in a line meant
/// to be read by the person who asked, not logged.
nonisolated struct SentenceError: Error {
    let reason: String
}
