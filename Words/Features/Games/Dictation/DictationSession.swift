import Foundation
import Observation

/// One sitting of the dictation game.
///
/// Holds the queue, what is being typed, and what happened to the last answer.
/// It plays nothing and writes nothing: the screen owns the voice, and the
/// store owns the file.
@Observable
@MainActor
final class DictationSession {

    enum Phase: Equatable {
        /// Listening and typing.
        case typing
        /// Answered, and marked.
        case marked(DictationResult, ReviewGrade)
    }

    private(set) var queue: DictationQueue
    private(set) var phase: Phase = .typing

    /// What the learner has typed: one box per word of the phrase.
    ///
    /// The shape of the answer is the shape of the phrase, which is the point
    /// of the game — how many words there are is the first thing heard. The
    /// boxes are kept here rather than in the view so that what was typed
    /// survives a redraw, and so that marking can see which box was left
    /// empty rather than only that a word is missing from the end.
    private(set) var boxes: [String] = []

    private(set) var replays = 0

    /// Hints asked of Wordy for the phrase in front. Any number counts as one
    /// more hearing: help given is worth no more than hearing it again.
    private(set) var hints = 0

    /// Whether the answer was looked up before it was given.
    private(set) var revealed = false

    /// Words right out of words asked, over the whole sitting.
    private(set) var wordsWanted = 0
    private(set) var wordsRight = 0
    private(set) var perfect = 0

    /// Answered without a single mistake, one after another.
    private(set) var run = 0
    private(set) var bestRun = 0

    /// Phrases graded `again` in this sitting, by key: one that comes round
    /// again and falls apart again is still one.
    private(set) var missed: Set<String> = []

    /// How long the phrase in front took, measured when it was checked rather
    /// than when it is written down: the answer screen is for reading, and
    /// reading it is not time spent answering.
    private(set) var lastSeconds: Double = 0

    private var startedAt = Date.now

    init(queue: DictationQueue) {
        self.queue = queue
        emptyTheBoxes()
    }

    var isEmpty: Bool {
        boxes.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// What was typed, as one line — for anything that wants the answer rather
    /// than the shape of it.
    var typed: String {
        boxes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Typing

    func box(_ index: Int) -> String {
        boxes.indices.contains(index) ? boxes[index] : ""
    }

    func setBox(_ index: Int, to text: String) {
        guard boxes.indices.contains(index) else { return }
        boxes[index] = text
    }

    /// Several words at once, from the box they were typed or pasted into
    /// onwards. Returns the box the cursor should land in — the one after the
    /// last that was filled, or the last of them if there is nothing after.
    @discardableResult
    func fill(from index: Int, with words: [String]) -> Int {
        guard !words.isEmpty else { return index }
        var at = index
        for word in words {
            guard boxes.indices.contains(at) else { break }
            boxes[at] = word
            at += 1
        }
        return min(at, max(0, boxes.count - 1))
    }

    /// A box for every word of the phrase in front, all of them empty.
    private func emptyTheBoxes() {
        boxes = Array(repeating: "", count: words.count)
    }

    var item: DictationItem? { queue.current }

    /// How far along the sitting is, for the bar in the header.
    var progress: Double? {
        queue.total == 0 ? nil : min(1, Double(queue.done) / Double(queue.total))
    }

    var summary: DictationSummary {
        DictationSummary(phrases: queue.done, accuracy: accuracy, perfect: perfect, bestRun: bestRun, missed: missed.count)
    }

    var isFinished: Bool { queue.isFinished }

    var accuracy: Double {
        wordsWanted == 0 ? 0 : Double(wordsRight) / Double(wordsWanted)
    }

    /// The words of the phrase in front, for drawing the hint.
    var words: [String] {
        guard let item else { return [] }
        return DictationText.words(of: item.text)
    }

    // MARK: - Playing

    func heardAgain() {
        guard phase == .typing else { return }
        replays += 1
    }

    /// One more letter of the first word that is not right yet, put in its box.
    /// Returns the box, or nil when there was nothing to give.
    @discardableResult
    func giveLetter() -> Int? { give(DictationHelp.letter(boxes: boxes, phrase: item?.text ?? "")) }

    /// The first word that is not right yet, whole, put in its box.
    @discardableResult
    func giveWord() -> Int? { give(DictationHelp.word(boxes: boxes, phrase: item?.text ?? "")) }

    /// The meaning was asked for. Nothing is typed for the learner, but it
    /// is help all the same.
    func gaveMeaning() {
        guard phase == .typing else { return }
        hints += 1
    }

    private func give(_ fill: DictationHelp.Fill?) -> Int? {
        guard phase == .typing, let fill, boxes.indices.contains(fill.index) else { return nil }
        boxes[fill.index] = fill.text
        hints += 1
        return fill.index
    }

    /// Gives the answer away. The phrase comes round again whatever is typed
    /// after it: a phrase read is not a phrase heard.
    func reveal() {
        guard phase == .typing, let item else { return }
        revealed = true
        boxes = DictationText.words(of: item.text)
    }

    /// Marks what was typed. Returns what it was worth, and how long it took.
    @discardableResult
    func check() -> (result: DictationResult, grade: ReviewGrade, seconds: Double)? {
        guard phase == .typing, let item else { return nil }
        var result = DictationCheck.mark(boxes: boxes, against: item.text)
        result.wasShown = revealed
        let grade = DictationCheck.grade(result, replays: replays + (hints > 0 ? 1 : 0), revealed: revealed)
        lastSeconds = max(0, Date.now.timeIntervalSince(startedAt))

        if grade == .again { missed.insert(item.key) }

        wordsWanted += result.words.count
        wordsRight += result.wordsRight
        if result.isClean {
            perfect += 1
            run += 1
            bestRun = max(bestRun, run)
        } else {
            run = 0
        }

        phase = .marked(result, grade)
        return (result, grade, lastSeconds)
    }

    /// Puts the answer behind and brings the next phrase up.
    ///
    /// Returns whether this was the first answer to that phrase in the
    /// sitting — a phrase sent round again for being wrong is not counted
    /// towards the day twice.
    @discardableResult
    func advance() -> Bool {
        guard case .marked(_, let grade) = phase else { return false }
        let counted = queue.finish(grade)
        emptyTheBoxes()
        replays = 0
        hints = 0
        revealed = false
        phase = .typing
        startedAt = .now
        return counted
    }

    /// Leaves the phrase in front unanswered — for one whose sentence has just
    /// been deleted.
    func skip() {
        queue.skip()
        emptyTheBoxes()
        replays = 0
        hints = 0
        revealed = false
        phase = .typing
        startedAt = .now
    }
}
