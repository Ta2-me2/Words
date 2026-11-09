import Foundation
import FoundationModels
import WordsCompanion

/// The model behind a run: a session with whichever companion was chosen, and
/// the words of `SentenceWriter` for asking it and for describing a failure.
extension SentenceMaker {

    /// Starts a run over the words that are waiting. Also "Continue", after a
    /// run gave up.
    func start(for profile: LanguageProfile, companion: CompanionModel?) {
        guard !isRunning else { return }
        let session: LanguageModelSession
        do {
            session = try SentenceWriter.session(for: profile, companion: companion)
        } catch {
            fail(error.localizedDescription)
            return
        }
        run(writer: Self.writer(with: session), reason: Self.reason)
    }

    /// Tries one word again, on its own.
    func retry(_ id: UUID, for profile: LanguageProfile, companion: CompanionModel?) {
        guard !isRunning else { return }
        do {
            let session = try SentenceWriter.session(for: profile, companion: companion)
            retry(id, writer: Self.writer(with: session), reason: Self.reason)
        } catch {
            fail(error.localizedDescription)
        }
    }

    private static func writer(with session: LanguageModelSession) -> Writer {
        { word, meaning in
            let made = try await SentenceWriter.make(word: word, meaning: meaning, with: session)
            return (made.sentence, made.translation)
        }
    }

    private static let reason: Reason = { error, word in
        SentenceWriter.reason(for: error, word: word)
    }
}
