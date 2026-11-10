import Foundation

/// The engine behind a run: a session with whichever one was chosen, and the
/// words of `SentenceWriter` for asking it and for describing a failure.
extension SentenceMaker {

    /// Starts a run over the words that are waiting. Also "Continue", after a
    /// run gave up.
    func start(for profile: LanguageProfile, engine: any AIEngine) {
        guard !isRunning else { return }
        if let problem = AIText.problem(engine.readiness) {
            fail(problem)
            return
        }
        let session = SentenceWriter.session(for: profile, engine: engine)
        run(writer: Self.writer(with: session), reason: Self.reason)
    }

    /// Tries one word again, on its own.
    func retry(_ id: UUID, for profile: LanguageProfile, engine: any AIEngine) {
        guard !isRunning else { return }
        if let problem = AIText.problem(engine.readiness) {
            fail(problem)
            return
        }
        let session = SentenceWriter.session(for: profile, engine: engine)
        retry(id, writer: Self.writer(with: session), reason: Self.reason)
    }

    private static func writer(with session: any AISession) -> Writer {
        { word, meaning in
            let made = try await SentenceWriter.make(word: word, meaning: meaning, with: session)
            return (made.sentence, made.translation)
        }
    }

    private static let reason: Reason = { error, word in
        SentenceWriter.reason(for: error, word: word)
    }
}
