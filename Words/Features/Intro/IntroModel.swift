import Foundation
import Observation

/// Where the introduction has got to.
///
/// One value for the whole scene: what Wordy is feeling, what it says and what
/// is on screen beside it are different views of the same moment, and views
/// that each keep their own idea of "are we there yet" drift apart.
nonisolated enum IntroStage: Equatable, Sendable {

    /// Nothing yet. Wordy is asleep and about to wake.
    case waking

    /// "What are you learning?"
    case asking

    /// Working out what was typed. The pause is short and honest theatre.
    case thinking

    /// Several languages write it that way, so it asks.
    case choosing([String])

    /// It did not recognise what was typed.
    case lost

    /// It knows, and says hello back.
    case replying(IntroChoice)

    /// "And the meanings?"
    case meanings(IntroChoice)

    /// The one live card. Never saved.
    case card(IntroResult)

    /// Wordy's last line.
    case farewell(IntroResult)

    /// The wordmark forms.
    case becoming(IntroResult)

    /// Finished. The library gets its language and the app opens.
    case done(IntroResult)

    var wordy: WordyState {
        switch self {
        case .waking: .sleeping
        case .asking: .greeting
        case .thinking: .thinking
        case .choosing: .talking
        case .lost: .sympathy
        case .replying: .happy
        case .meanings: .talking
        case .card: .rest
        case .farewell: .happy
        case .becoming, .done: .rest
        }
    }
}

/// The introduction, as a thing that happens rather than a screen that is drawn.
@MainActor @Observable
final class IntroModel {

    private(set) var stage: IntroStage = .waking

    /// What has been typed into the field.
    var typed = ""

    /// The language the meanings are written in. Starts as the Mac's own.
    var meaningsCode: String

    private var work: Task<Void, Never>?

    init(systemLanguage: String? = Locale.current.language.languageCode?.identifier) {
        meaningsCode = FirstLaunch.defaultMeaningsCode(systemLanguage: systemLanguage)
    }

    // MARK: - The sequence

    /// After the prelude (F50) Wordy is already awake, so the question comes sooner.
    func begin(after delay: Duration = .milliseconds(900)) {
        guard stage == .waking else { return }
        schedule(after: delay) { $0.stage = .asking }
    }

    /// Return was pressed in the field.
    func submit() {
        let asked = typed
        guard !Greetings.normalise(asked).isEmpty else { return }
        stage = .thinking
        schedule(after: .milliseconds(700)) { $0.settle(on: Greetings.match(asked)) }
    }

    private func settle(on match: GreetingMatch) {
        switch match {
        case .one(let code): choose(.known(code))
        case .several(let codes): stage = .choosing(codes)
        case .unknown: stage = .lost
        }
    }

    /// A language was picked — typed, chosen from two or three, from the list,
    /// or made up on the spot.
    func choose(_ choice: IntroChoice) {
        stage = .replying(choice)
        schedule(after: .milliseconds(1800)) { model in
            guard case .replying(let choice) = model.stage else { return }
            model.stage = .meanings(choice)
        }
    }

    /// The meanings' language was settled (or left as offered).
    func confirmMeanings() {
        guard case .meanings(let choice) = stage else { return }
        let result = IntroResult(learning: choice, meaningsCode: meaningsCode)
        stage = Self.hasCard(for: result) ? .card(result) : .farewell(result)
        armFarewell()
    }

    /// The card was graded — any grade; nothing is kept.
    func finishCard() {
        guard case .card(let result) = stage else { return }
        stage = .farewell(result)
        armFarewell()
    }

    /// A made-up language has no text for a card, so it goes without one.
    static func hasCard(for result: IntroResult) -> Bool {
        guard case .known(let code) = result.learning else { return false }
        return FirstCardText.table[code] != nil && FirstCardText.table[result.meaningsCode] != nil
    }

    /// The farewell goes on to the wordmark by itself — no button: the line
    /// is typed out (about three seconds) and then left to be read.
    static let farewellLength: Duration = .milliseconds(5200)

    private func armFarewell() {
        guard case .farewell = stage else { return }
        schedule(after: Self.farewellLength) { $0.leave() }
    }

    /// Off to the wordmark.
    func leave() {
        guard case .farewell(let result) = stage else { return }
        stage = .becoming(result)
    }

    /// The wordmark has formed.
    func finish() {
        guard case .becoming(let result) = stage else { return }
        stage = .done(result)
    }

    /// Start again from the question.
    func askAgain() {
        work?.cancel()
        typed = ""
        stage = .asking
    }

    /// Weakly held and cancellable, so a window closed in the middle takes its
    /// unfinished beats with it.
    private func schedule(after delay: Duration, _ step: @escaping @MainActor (IntroModel) -> Void) {
        work?.cancel()
        work = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            step(self)
        }
    }
}
