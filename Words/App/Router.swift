import Foundation
import Observation

/// A game Wordy picked the words for, waiting for the Games section to open it.
struct GameLaunch: Hashable {
    let profileID: UUID
    let selection: StudySelection
}

/// What is on screen: which language is being studied, which section is open,
/// and what is presented over it.
///
/// Sheets live here rather than in the screen that opens them, because the menu
/// bar opens the same ones from wherever the window happens to be.
@Observable
final class Router {

    /// The language everything on screen is about.
    var profileID: UUID? {
        didSet {
            guard oldValue != profileID else { return }
            UserDefaults.standard.set(profileID?.uuidString, forKey: Self.profileKey)
            // A deck belongs to one language; carrying its selection across
            // would show an empty list under another language's name.
            lastDeckID = nil
            showsHardWords = false
            if case .deck = sidebar { sidebar = .section(.library) }
        }
    }

    var sidebar: SidebarItem = .section(.home) {
        didSet {
            // Compared, because a list may write back the selection it has.
            if oldValue != sidebar { showsHardWords = false }
            switch sidebar {
            case .section(let section):
                UserDefaults.standard.set(section.rawValue, forKey: Self.sectionKey)
            case .deck(let id):
                lastDeckID = id
            }
        }
    }

    /// Whether the Library lists only the words on Home's Hard to Remember. It
    /// lasts until something else is selected: coming back to the Library
    /// shows every word, and it is not kept between launches.
    private(set) var showsHardWords = false

    /// The deck last looked at, which is the one new words are filed into.
    ///
    /// Going from a deck to the Add Words screen has to keep the deck, or
    /// filling a deck would mean picking it again for every word.
    private(set) var lastDeckID: UUID?

    var sheet: SheetRoute?

    /// Set when the Start button under one of Wordy's answers is a game; the
    /// Games section takes it and clears it.
    var gameLaunch: GameLaunch?

    /// A command from the menu bar for a screen's own button (Д-031). The menu
    /// opens the screen and leaves the command here; the screen takes it and
    /// clears it, as Games takes `gameLaunch`.
    var command: ScreenCommand?

    /// The one search field in the window. It belongs to the Library.
    var searchText = ""

    /// Bumped when something outside the Add Words screen asks it for the
    /// cursor — the ⌘N that used to open a sheet now takes you there instead.
    private(set) var addWordsFocus = 0

    /// Which side of the Add Words screen is showing.
    ///
    /// Kept here rather than in the screen because the menu bar chooses it too,
    /// and a screen that has not been built yet cannot be told anything.
    var addMode: AddMode = .single

    private static let profileKey = "selectedProfile"
    private static let sectionKey = "selectedSection"

    init() {
        profileID = UserDefaults.standard.string(forKey: Self.profileKey).flatMap(UUID.init(uuidString:))
        let section = UserDefaults.standard.string(forKey: Self.sectionKey)
            .flatMap(AppSection.init(rawValue:)) ?? .home
        sidebar = .section(section)
    }

    // MARK: - Where we are

    var section: AppSection {
        switch sidebar {
        case .section(let section): section
        case .deck: .library
        }
    }

    /// The deck the Library is filtered by, or `nil` for the whole language.
    var deckID: UUID? {
        if case .deck(let id) = sidebar { return id }
        return nil
    }

    /// Picks up where the last session left off, or on the first language
    /// there is. A window that opens on nothing selected asks the user to do
    /// work the app could have done.
    func restoreSelection(in library: Library) {
        if let profileID, library.profile(id: profileID) != nil { return }
        profileID = library.profiles.first?.id
    }

    // MARK: - Intents

    func show(_ section: AppSection) {
        sidebar = .section(section)
    }

    /// The whole of Home's Hard to Remember, in the Library.
    func showHardWords() {
        show(.library)
        searchText = ""
        showsHardWords = true
    }

    func showAllWords() {
        showsHardWords = false
    }

    func show(deck: UUID) {
        sidebar = .deck(deck)
    }

    func newLanguage() {
        sheet = .newLanguage
    }

    func editLanguage(_ id: UUID) {
        sheet = .editLanguage(id)
    }

    /// Adding a word is a screen, not a sheet: it is the thing a learner does
    /// most often, and it deserves room to grow.
    func newWord() {
        addMode = .single
        show(.add)
        addWordsFocus += 1
    }

    /// Lines a folder of recordings up against the vocabulary.
    func matchAudio() {
        guard let profileID else { return }
        sheet = .matchAudio(profileID: profileID)
    }

    /// Takes the Add Words screen to its list side.
    func importWords() {
        addWords(.list)
    }

    /// Takes the Add Words screen to the side asked for.
    func addWords(_ mode: AddMode) {
        addMode = mode
        show(.add)
    }

    func editWord(_ id: UUID) {
        sheet = .editWord(entryID: id)
    }

    /// A new deck at the top of the language, or inside the deck given.
    func newDeck(inside parentID: UUID? = nil) {
        guard let profileID else { return }
        sheet = .newDeck(profileID: profileID, parentID: parentID)
    }

    func editDeck(_ id: UUID) {
        sheet = .editDeck(deckID: id)
    }

    /// Starts a sitting. From the Library with a deck selected it is that
    /// deck's sitting; everywhere else it is the whole language.
    func startStudy(deckID: UUID? = nil, mode: StudyMode = .scheduled) {
        guard let profileID else { return }
        present(.study(profileID: profileID, deckID: deckID ?? self.deckID, mode: mode))
    }

    /// Puts a sheet up in place of the one showing. The same sitting again —
    /// "Today's Cards Again" from the end of today's practice — is the same
    /// route, which SwiftUI would leave as it is: that one is closed first and
    /// opened anew a moment later.
    private func present(_ route: SheetRoute) {
        guard sheet == route else {
            sheet = route
            return
        }
        sheet = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            self?.sheet = route
        }
    }

    /// Opens what the Start button under Wordy's answer promises: the
    /// ordinary review, a practice of the words it picked, or a game.
    func launch(_ start: WordyStart) {
        profileID = start.profileID
        switch start {
        case .review(let id, let deckID, _, _):
            sheet = .study(profileID: id, deckID: deckID, mode: .scheduled)
        case .practice(let id, let selection):
            sheet = .study(profileID: id, deckID: nil, mode: .chosen(selection))
        case .game(let id, let selection):
            sheet = nil
            gameLaunch = GameLaunch(profileID: id, selection: selection)
            show(.games)
        }
    }

    /// Opens the screen a menu command belongs to and hands it the command.
    func perform(_ command: ScreenCommand) {
        guard profileID != nil else { return }
        switch command {
        case .newChat:
            show(.chats)
        case .export, .saveStatistics:
            show(.export)
        case .writeExamples:
            // A deck being looked at stays: the examples are written for it.
            if section != .library { show(.library) }
        }
        self.command = command
    }

    /// Asks how much more to take on today, once today's cards are done.
    func studyMore(deckID: UUID? = nil) {
        guard let profileID else { return }
        present(.studyMore(profileID: profileID, deckID: deckID ?? self.deckID))
    }
}

/// What the menu bar asks of a screen that has the button for it.
enum ScreenCommand: Equatable {
    /// Chats: a new conversation.
    case newChat
    /// Export: the screen's one action, Export… or Back Up….
    case export
    /// Library: Write Examples for what is in view.
    case writeExamples
    /// Export → Statistics: Save PDF… or Save JSON….
    case saveStatistics(Report)

    /// The two files of Export → Statistics.
    enum Report: Equatable { case teacher, ai }
}

/// The two ways of adding words.
nonisolated enum AddMode: String, CaseIterable, Identifiable, Sendable {
    case single
    case list
    case anki
    /// A package another copy of Words wrote.
    case package

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .single: "One Word"
        case .list: "A List"
        case .anki: "From Anki"
        case .package: "From Words"
        }
    }
}

/// Everything the window can present over itself.
enum SheetRoute: Identifiable, Hashable {
    case newLanguage
    case editLanguage(UUID)
    case editWord(entryID: UUID)
    case newDeck(profileID: UUID, parentID: UUID?)
    case editDeck(deckID: UUID)
    case matchAudio(profileID: UUID)
    case study(profileID: UUID, deckID: UUID?, mode: StudyMode)
    case studyMore(profileID: UUID, deckID: UUID?)
    /// "Introduce yourself" from Getting Started.
    case introduction(profileID: UUID)
    /// The first deck, written by Wordy.
    case starterDeck(profileID: UUID)

    var id: String {
        switch self {
        case .newLanguage: "new-language"
        case .editLanguage(let id): "edit-language-\(id)"
        case .editWord(let id): "edit-word-\(id)"
        case .matchAudio(let id): "match-audio-\(id)"
        case .newDeck(let id, let parent): "new-deck-\(id)-\(parent?.uuidString ?? "top")"
        case .editDeck(let id): "edit-deck-\(id)"
        case .study(let profile, let deck, let mode):
            "study-\(profile)-\(deck?.uuidString ?? "all")-\(mode)"
        case .studyMore(let profile, let deck):
            "study-more-\(profile)-\(deck?.uuidString ?? "all")"
        case .introduction(let id): "introduction-\(id)"
        case .starterDeck(let id): "starter-deck-\(id)"
        }
    }
}
