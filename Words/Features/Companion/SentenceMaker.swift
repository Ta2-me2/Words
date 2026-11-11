import Foundation
import Observation

/// Asking the companion for one short, correct sentence per word, over a run
/// of words that have none.
///
/// The sentences are written onto the words themselves, as their examples, so
/// the work shows up everywhere a word does: on the card during an ordinary
/// sitting, and in the dictation game. Nothing is saved until the learner has
/// read it — a model writing grammar for somebody who cannot yet check it is
/// exactly the case where a review step is not optional.
///
/// This file is the run itself — which word is next, when to give up, what a
/// stop leaves behind — and knows nothing of the model: the asking is a closure
/// (`Writer`), supplied by `SentenceMaker+Companion.swift`. That is what lets
/// the rules of a run be checked without a model to ask.
@Observable
@MainActor
final class SentenceMaker {

    /// One word, and what came back for it.
    struct Line: Identifiable {
        let id: UUID
        let term: String
        let meaning: String
        var sentence = ""
        var translation = ""
        /// What the model wrote, kept apart from what is in the fields now so
        /// that an edit before saving can be told from an untouched answer.
        var wordySentence = ""
        var wordyTranslation = ""
        var state: State = .waiting
        /// Whether it will be written to the library.
        var isKept = true

        /// The fields still saying what Wordy wrote (F30).
        var aiWritten: Set<EntryField> {
            AIMark.kept(written: [.example: wordySentence, .exampleTranslation: wordyTranslation],
                        saved: [.example: sentence, .exampleTranslation: translation])
        }

        enum State: Equatable {
            case waiting
            case writing
            case done
            /// What came back could not be used, and why.
            case refused(String)
        }
    }

    /// Asks for one sentence and its translation for a word.
    typealias Writer = @MainActor (_ word: String, _ meaning: String) async throws -> (sentence: String, translation: String)
    /// Says in a line why an error was a refusal.
    typealias Reason = @MainActor (_ error: any Error, _ word: String) -> String

    /// How many words in a row may be refused before the run stops. One bad
    /// answer is a bad answer; a model that has stopped responding is every
    /// answer after it. Refusals with a good answer between them are not a
    /// model that has stopped.
    static let refusalsInARow = 4

    private(set) var lines: [Line] = []
    private(set) var isRunning = false
    private(set) var failure: String?

    private var work: Task<Void, Never>?
    /// Which run is the current one; a stop or a new run moves it on.
    private var generation = 0

    var finished: Int { lines.count { $0.state == .done } }
    var usable: [Line] { lines.filter { $0.state == .done && $0.isKept && !$0.sentence.isEmpty } }

    /// Whether a run that stopped on its own has words left to go on with.
    var canContinue: Bool {
        !isRunning && failure != nil && lines.contains { $0.state == .waiting }
    }

    // MARK: - Setting up

    func prepare(_ entries: [Entry]) {
        guard !isRunning else { return }
        lines = entries.map { Line(id: $0.id, term: $0.term, meaning: $0.meaning) }
        failure = nil
    }

    func setKept(_ kept: Bool, for id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].isKept = kept
    }

    func edit(_ id: UUID, sentence: String? = nil, translation: String? = nil) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        if let sentence { lines[index].sentence = sentence }
        if let translation { lines[index].translation = translation }
    }

    // MARK: - Running

    /// Goes through the words that are still waiting, one at a time, in order.
    ///
    /// Also what "Continue" does after a run gave up: the words already done
    /// stay done, the refused ones stay refused (each has its own "Try
    /// Again"), and the count of refusals in a row starts from nothing.
    func run(writer: @escaping Writer, reason: @escaping Reason) {
        guard !isRunning, lines.contains(where: { $0.state == .waiting }) else { return }
        isRunning = true
        failure = nil
        generation += 1
        let mine = generation

        // The task holds the maker weakly between words, so a maker that goes
        // away (its window closed and nothing else keeping it) ends the loop
        // instead of being kept alive by it. And it only touches the maker
        // while its own run is the current one: a run that was stopped must
        // not undo the one started after it.
        work = Task { [weak self] in
            var refusedInARow = 0
            while self?.generation == mine {
                guard let word = self?.begin() else { break }

                let outcome: Result<(sentence: String, translation: String), any Error>
                do {
                    outcome = .success(try await writer(word.term, word.meaning))
                } catch {
                    outcome = .failure(error)
                }

                guard let self, generation == mine else { return }
                switch outcome {
                case .success(let made):
                    refusedInARow = 0
                    finish(word.id, sentence: made.sentence, translation: made.translation)
                case .failure(let error) where error is CancellationError:
                    putBack(word.id)
                    isRunning = false
                    return
                case .failure(let error):
                    let why = reason(error, word.term)
                    refuse(word.id, why)
                    refusedInARow += 1
                    if refusedInARow >= Self.refusalsInARow {
                        failure = why
                        isRunning = false
                        return
                    }
                }
            }
            if let self, generation == mine { isRunning = false }
        }
    }

    /// Tries one word again, on its own.
    func retry(_ id: UUID, writer: @escaping Writer, reason: @escaping Reason) {
        guard !isRunning, let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].state = .waiting
        isRunning = true
        failure = nil
        generation += 1
        let mine = generation
        work = Task { [weak self] in
            guard let word = self?.begin(only: id) else { return }
            let outcome: Result<(sentence: String, translation: String), any Error>
            do {
                outcome = .success(try await writer(word.term, word.meaning))
            } catch {
                outcome = .failure(error)
            }
            guard let self, generation == mine else { return }
            switch outcome {
            case .success(let made):
                finish(id, sentence: made.sentence, translation: made.translation)
            case .failure(let error) where error is CancellationError:
                putBack(id)
            case .failure(let error):
                refuse(id, reason(error, word.term))
            }
            isRunning = false
        }
    }

    func stop() {
        work?.cancel()
        work = nil
        generation += 1
        isRunning = false
        for index in lines.indices where lines[index].state == .writing {
            lines[index].state = .waiting
        }
    }

    /// Ends a run that was only waiting on a model that is not there.
    func fail(_ message: String) {
        work?.cancel()
        work = nil
        generation += 1
        isRunning = false
        failure = message
    }

    // MARK: - One step

    private func begin(only id: UUID? = nil) -> (id: UUID, term: String, meaning: String)? {
        let next = lines.firstIndex { $0.state == .waiting && (id == nil || $0.id == id) }
        guard let index = next else { return nil }
        lines[index].state = .writing
        return (lines[index].id, lines[index].term, lines[index].meaning)
    }

    private func finish(_ id: UUID, sentence: String, translation: String) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].sentence = sentence
        lines[index].translation = translation
        lines[index].wordySentence = sentence
        lines[index].wordyTranslation = translation
        lines[index].state = .done
    }

    private func refuse(_ id: UUID, _ why: String) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].state = .refused(why)
    }

    private func putBack(_ id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }), lines[index].state == .writing else { return }
        lines[index].state = .waiting
    }
}
