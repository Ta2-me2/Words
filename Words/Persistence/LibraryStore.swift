import Foundation
import Observation

/// The single in-memory copy of the library, and the only thing the interface
/// ever changes.
///
/// Every edit goes through `update`, which applies it and schedules a save.
/// Views never touch the persistence layer and never ask whether a save
/// worked — they read `saveState`.
@Observable
final class LibraryStore {

    enum LoadState: Equatable {
        case loading
        case ready
        case failed(String)
    }

    enum SaveState: Equatable {
        case saved
        case pending
        case saving
        /// Why, in the learner's terms, and where: the bar across the window
        /// says what to do and opens the folder.
        case failed(WriteProblem)
    }

    private(set) var library = Library() {
        didSet { revision &+= 1 }
    }

    /// Moves on with every change to `library`, however small. What a screen
    /// works out from the whole library is kept under the revision it was
    /// worked out at, so it is recomputed when the library changes and not
    /// when the screen is merely drawn again.
    private(set) var revision = 0

    private(set) var loadState: LoadState = .loading
    private(set) var saveState: SaveState = .saved
    private(set) var lastSavedAt: Date?

    /// Why the last file could not be taken into the library (a recording, a
    /// photograph, a drawing), until it is dismissed. Apart from `saveState`:
    /// a file that did not copy says nothing about whether the library was
    /// written, and the red save-failure bar must mean only that it was not.
    private(set) var mediaFailure: String?

    func dismissMediaFailure() {
        mediaFailure = nil
    }

    // MARK: Worked out once per revision

    @ObservationIgnored private let deckCountsMemo = Memo<CountsKey, DeckCounts>()

    /// The day, not the minute: what is waiting depends on the day alone. A
    /// card is due today when its date falls before today ends, the new-word
    /// allowance and the review limit are counted by day, and so are today's
    /// extra and today's stopped sitting. Keyed on the minute, the sidebar
    /// counted the whole library again at every half-minute tick (stage 25c).
    private struct CountsKey: Equatable {
        var revision: Int
        var profileID: UUID
        var day: Date
        var calendar: Calendar

        init(revision: Int, profileID: UUID, date: Date, calendar: Calendar) {
            self.revision = revision
            self.profileID = profileID
            self.day = CalendarDay(containing: date, calendar: calendar).start
            self.calendar = calendar
        }
    }

    /// What the language and each of its decks have waiting, worked out
    /// together and kept until the library changes or the day turns (A-030).
    func deckCounts(for profileID: UUID, asOf date: Date, calendar: Calendar = .current) -> DeckCounts {
        let key = CountsKey(revision: revision, profileID: profileID, date: date, calendar: calendar)
        return deckCountsMemo.value(for: key) {
            library.deckCounts(for: profileID, asOf: date, calendar: calendar)
        }
    }

    /// How many times `deckCounts` had to work its answer out, for the checks.
    var deckCountsComputations: Int { deckCountsMemo.computations }

    /// What the Study menu asks about one scope besides its counts.
    struct StudyMenuFigures: Equatable {
        /// Cards answered today, that "Today's Cards Again" would go over.
        var practice: Int
        /// Whether "Study More Today…" has anything to offer.
        var canStudyMore: Bool
    }

    /// One answer per scope (the language, or a deck), all of them kept until
    /// the library changes or the day turns — they depend on the day alone,
    /// as the counts do. A dictionary rather than a `Memo`:
    /// Home and the Library ask for different scopes, and a memo of one would
    /// throw each away in turn.
    @ObservationIgnored private var menuFigures: (key: CountsKey, byScope: [UUID?: StudyMenuFigures])?

    /// The Study menu is built again whenever the screen around it is — on
    /// every letter typed into the Library's search, and at every tick of the
    /// clock (stage 25c) — and used to walk the whole library and history
    /// each time.
    func studyMenuFigures(for profileID: UUID, deckID: UUID?, asOf date: Date, calendar: Calendar = .current) -> StudyMenuFigures {
        let key = CountsKey(revision: revision, profileID: profileID, date: date, calendar: calendar)
        if menuFigures?.key != key { menuFigures = (key, [:]) }
        if let known = menuFigures?.byScope[deckID] { return known }

        // "More" is only offered once the day's cards are done, which the
        // counts already know: a busy day never pays for working out the rest.
        let waiting = deckCounts(for: profileID, asOf: date, calendar: calendar).counts(forDeck: deckID).total
        let figures = StudyMenuFigures(
            practice: library.practiceQueue(for: profileID, deckID: deckID, asOf: date, calendar: calendar).count,
            canStudyMore: waiting == 0 && library.canStudyMore(for: profileID, deckID: deckID, asOf: date, calendar: calendar)
        )
        menuFigures?.byScope[deckID] = figures
        return figures
    }

    /// The rule that decides when a card comes back. Held here so the whole app
    /// answers with one scheduler, and so a different one can be handed in.
    let scheduler: any ReviewScheduler

    private let persistence: any LibraryPersistence
    private var pendingSave: Task<Void, Never>?

    /// The save being written, or the last one written.
    private var writing: Task<Void, Never>?

    /// Files no word owns any more, waiting for the library that says so to be
    /// written before they are deleted.
    private var unwanted: Set<String> = []

    // MARK: Packages from the browser

    /// A package from the browser that would not open, for Home to say so.
    struct InboxFailure: Equatable {
        /// Why, in a few words.
        var reason: String
        /// Where the package was put: in `Inbox/Failed/`.
        var file: URL?
    }

    /// The latest package from the browser that would not open, until it is
    /// dismissed.
    var inboxFailure: InboxFailure?

    /// Takes the time a browser's Practice took, and says whether it is on
    /// disk. The library has no place for it (`StudyTimeStore`).
    @ObservationIgnored var takeStudyTime: ((BrowserStudyTime) async -> Bool)?

    /// The folder being emptied, once `watchInbox` has been called.
    private var inboxFolder: URL?
    private var inboxWatcher: FolderWatcher?
    /// The pass emptying the folder, while there is one.
    private var collecting: Task<Void, Never>?
    /// The folder changed while a pass was running: run another after it.
    private var collectsAgain = false

    /// Long enough that typing a word does not write the file on every
    /// keystroke, short enough that closing the lid straight after an answer is
    /// safe.
    private let autosaveDelay: Duration = .milliseconds(800)

    init(
        persistence: any LibraryPersistence = FileLibraryPersistence(),
        scheduler: any ReviewScheduler = FSRSScheduler()
    ) {
        self.persistence = persistence
        self.scheduler = scheduler
    }

    // MARK: - Loading

    func load() async {
        loadState = .loading
        do {
            library = try await persistence.load()
            LanguageCatalog.register(library.customLanguages)
            loadState = .ready
        } catch {
            loadState = .failed(error.localizedDescription)
        }
        // A file moved aside must not look like a library that never existed:
        // an empty app next to the learner's old words says nothing, and
        // starting again on top of it is how they get lost for good.
        if !setAsideDismissed {
            let found = await persistence.setAsideLibraries()
            // A file with the open library's own id was put back since: the
            // words are here, and there is nothing to warn about.
            setAside = loadState == .ready
                ? found.filter { $0.libraryID != library.libraryID }
                : found
        }
    }

    /// Library files put to one side beside the current one, for the window to
    /// say where they are, until the notice is dismissed.
    private(set) var setAside: [SetAsideLibrary] = []
    private var setAsideDismissed = false

    func dismissSetAside() {
        setAsideDismissed = true
        setAside = []
    }

    // MARK: - Saving

    func update(_ mutate: (inout Library) -> Void) {
        mutate(&library)
        // The catalogue answers "what is this language called" from everywhere,
        // including code that has no library to ask. These two lines — here and
        // in `load` — are the only places it is told.
        LanguageCatalog.register(library.customLanguages)
        scheduleSave()
    }

    private func scheduleSave() {
        // A library that was never read is a placeholder, not the learner's
        // words: nothing to save, and nothing that may reach the disk.
        guard loadState == .ready else { return }
        saveState = .pending
        pendingSave?.cancel()
        pendingSave = Task { [autosaveDelay] in
            try? await Task.sleep(for: autosaveDelay)
            guard !Task.isCancelled else { return }
            await self.saveNow()
        }
    }

    /// Writes immediately. Used when the app is quitting and when a study
    /// session ends, where waiting out the autosave delay would be wrong.
    ///
    /// Saves run one after another: a save asked for while another is writing
    /// waits for it, then writes the library as it is by then. `writing` is the
    /// last of them, so anything that must not run in the middle of a write —
    /// a package from the browser — can wait for it too.
    func saveNow() async {
        pendingSave?.cancel()
        pendingSave = nil
        // After a read that failed, `library` is an empty stand-in. Writing it
        // would replace a file that is only temporarily out of reach (DECISIONS
        // 58); a successful `load` is what makes saving possible again.
        guard loadState == .ready else { return }
        let previous = writing
        let save = Task { [persistence] in
            await previous?.value
            guard self.loadState == .ready else { return }
            self.saveState = .saving
            let snapshot = self.library
            do {
                try await persistence.save(snapshot)
                self.saveState = .saved
                self.lastSavedAt = .now
                await self.removeWrittenOff(writtenLibrary: snapshot)
            } catch {
                self.saveState = .failed(WriteProblem(error, folder: nil))
            }
        }
        writing = save
        await save.value
    }

    /// Writes for the quit: whether everything the learner did is on disk.
    ///
    /// False when the disk refused, so the caller can say so and let the
    /// learner choose, instead of closing on work that is not saved. A library
    /// that was never read has nothing of the learner's in it to lose.
    func saveForQuit() async -> Bool {
        await saveNow()
        if case .failed = saveState { return false }
        return true
    }

    // MARK: - Languages

    @discardableResult
    func addProfile(
        name: String,
        learningCode: String,
        nativeCode: String,
        flag: String? = nil,
        dailyNewLimit: Int = LanguageProfile.Defaults.dailyNewLimit,
        dailyReviewLimit: Int? = nil,
        desiredRetention: Double = Retention.standard,
        voiceIdentifier: String? = nil,
        speechRate: Double = LanguageProfile.Defaults.speechRate,
        speaksOnReveal: Bool = false,
        speaksExampleOnReveal: Bool = false
    ) -> LanguageProfile {
        let profile = LanguageProfile(
            name: name,
            learningCode: learningCode,
            nativeCode: nativeCode,
            flag: flag,
            dailyNewLimit: dailyNewLimit,
            dailyReviewLimit: dailyReviewLimit,
            desiredRetention: desiredRetention,
            voiceIdentifier: voiceIdentifier,
            speechRate: speechRate,
            speaksOnReveal: speaksOnReveal,
            speaksExampleOnReveal: speaksExampleOnReveal
        )
        update { $0.upsert(profile) }
        return profile
    }

    func save(_ profile: LanguageProfile) {
        update { $0.upsert(profile) }
    }

    // MARK: - Languages the learner added

    @discardableResult
    func addCustomLanguage(name: String, flag: String) -> CustomLanguage {
        let language = CustomLanguage(name: name, flag: flag)
        update { $0.upsert(language) }
        return language
    }

    func save(_ language: CustomLanguage) {
        update { $0.upsert(language) }
    }

    /// Refused while a profile is still studying it; the caller asks
    /// `library.profilesUsing(_:)` first so it can say which.
    @discardableResult
    func deleteCustomLanguage(id: String) -> Bool {
        var removed = false
        update { removed = $0.removeCustomLanguage(id: id) }
        return removed
    }

    func deleteProfile(id: UUID) {
        let files = library.entries
            .filter { $0.profileID == id }
            .flatMap(\.mediaFiles)
        update { $0.removeProfile(id: id) }
        discard(files)
    }

    // MARK: - Decks

    /// Makes a deck, and the decks inside it, in one change.
    ///
    /// One change because the sheet that makes "Germany" can make "A1" and
    /// "A2" in the same breath, and a structure built in one sheet should
    /// arrive in one piece — one save, one undoable moment — rather than as a
    /// parent that briefly has no children.
    @discardableResult
    func addDeck(
        profileID: UUID,
        name: String,
        parentID: UUID? = nil,
        icon: DeckIcon? = nil,
        dailyNewLimit: Int? = nil,
        subdecks: [(name: String, icon: DeckIcon?)] = []
    ) -> Deck? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard parentID.map({ library.canNest(nil, inside: $0) }) ?? true else { return nil }

        let deck = Deck(profileID: profileID, name: name, parentID: parentID, icon: icon, dailyNewLimit: dailyNewLimit)

        // Only a deck at the top can hold others.
        let children = parentID == nil
            ? subdecks.compactMap { child -> Deck? in
                let childName = child.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !childName.isEmpty else { return nil }
                return Deck(profileID: profileID, name: childName, parentID: deck.id, icon: child.icon)
            }
            : []

        update { library in
            library.upsert(deck)
            for child in children { library.upsert(child) }
        }
        return deck
    }

    func save(_ deck: Deck) {
        update { $0.upsert(deck) }
    }

    /// Removes a deck and the decks inside it.
    ///
    /// With `includingWords` false no word goes with them: each moves one level
    /// up, which for a deck at the top is the language itself. With it true the
    /// words go too, and so do the recordings, photos and drawings they own.
    func deleteDeck(id: UUID, includingWords: Bool = false) {
        guard includingWords else {
            update { $0.removeDeck(id: id) }
            return
        }

        let doomed = library.entryIDs(inDeck: id)
        let files = library.entries.filter { doomed.contains($0.id) }.flatMap(\.mediaFiles)
        update { $0.removeDeckAndWords(id: id) }
        discard(files)
    }

    func move(entries ids: Set<UUID>, toDeck deckID: UUID?) {
        guard !ids.isEmpty else { return }
        update { $0.move(entries: ids, toDeck: deckID) }
    }

    // MARK: - Words

    /// Adds a word. Blank words are refused here rather than in the sheet, so
    /// no route into the library can create one.
    @discardableResult
    func addEntry(
        profileID: UUID,
        deckID: UUID? = nil,
        term: String,
        meaning: String,
        gender: Gender? = nil,
        transcription: String = "",
        example: String = "",
        exampleTranslation: String = "",
        note: String = "",
        aiWritten: Set<EntryField> = []
    ) -> Entry? {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !meaning.isEmpty else { return nil }

        let entry = Entry(
            profileID: profileID,
            deckID: deckID,
            term: term,
            meaning: meaning,
            gender: gender,
            transcription: transcription.trimmingCharacters(in: .whitespacesAndNewlines),
            example: example.trimmingCharacters(in: .whitespacesAndNewlines),
            exampleTranslation: exampleTranslation.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            aiWritten: aiWritten
        )
        update { $0.upsert(entry) }
        return entry
    }

    /// Adds a whole list at once.
    ///
    /// One change and one save for the lot: a two-hundred-word import must not
    /// be two hundred writes to disk.
    @discardableResult
    func addEntries(_ words: [ImportedWord], profileID: UUID, deckID: UUID?) -> Int {
        let entries = words.compactMap { word -> Entry? in
            let term = word.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = word.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, !meaning.isEmpty else { return nil }
            return Entry(
                profileID: profileID,
                deckID: deckID,
                term: term,
                meaning: meaning,
                gender: word.gender,
                transcription: word.transcription,
                example: word.example,
                exampleTranslation: word.exampleTranslation,
                note: word.note,
                aiWritten: word.aiWritten
            )
        }

        guard !entries.isEmpty else { return 0 }
        update { library in
            library.upsert(entries)
        }
        return entries.count
    }

    func editEntry(
        id: UUID,
        term: String,
        meaning: String,
        gender: Gender?,
        transcription: String,
        example: String,
        exampleTranslation: String,
        note: String
    ) {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !meaning.isEmpty else { return }
        update {
            $0.editEntry(
                id: id,
                term: term,
                meaning: meaning,
                gender: gender,
                transcription: transcription.trimmingCharacters(in: .whitespacesAndNewlines),
                example: example.trimmingCharacters(in: .whitespacesAndNewlines),
                exampleTranslation: exampleTranslation.trimmingCharacters(in: .whitespacesAndNewlines),
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    /// Puts an example sentence on a word, leaving everything else alone.
    ///
    /// Its own method rather than a trip through `editEntry`, because the one
    /// thing writing examples in bulk must not do is touch the rest of a word
    /// a learner spent a year on.
    func setExample(_ sentence: String, translation: String, for entryID: UUID, aiWritten: Set<EntryField> = []) {
        let sentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return }
        update { library in
            guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
            library.entries[index].example = sentence
            library.entries[index].exampleTranslation = translation.trimmingCharacters(in: .whitespacesAndNewlines)
            let pair: Set<EntryField> = [.example, .exampleTranslation]
            library.entries[index].aiWritten = library.entries[index].aiWritten
                .subtracting(pair).union(aiWritten.intersection(pair))
            library.entries[index].updatedAt = .now
        }
    }

    /// Wordy's answer, put on the card it was about (F30). False when the word
    /// is gone.
    @discardableResult
    func put(answer: String, as target: AnswerTarget, on entryID: UUID) -> Bool {
        var done = false
        update { done = $0.put(answer: answer, as: target, on: entryID) }
        return done
    }

    /// Starts words over. Their history is kept; their schedules are not.
    func forgetSchedule(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        update { $0.forget(entries: ids) }
    }

    func deleteEntries(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        // The files a word owns go with it; nothing else points at them.
        let files = library.entries
            .filter { ids.contains($0.id) }
            .flatMap(\.mediaFiles)
        update { $0.removeEntries(ids: ids) }
        discard(files)
    }

    // MARK: - Packages

    /// Writes a selection out as a `.wordspack`.
    ///
    /// Off the main thread: a library with four hundred photographs in it is
    /// half a gigabyte to read and write, and a window that stops answering
    /// while it happens is a window that looks broken.
    ///
    /// Returns the files that could not be read, which are left out rather than
    /// failing the whole export — a photograph gone missing from the folder is
    /// not a reason to lose a thousand words.
    func writePackage(_ plan: ExportPlan, to url: URL, appVersion: String) async throws -> [String] {
        let persistence = self.persistence
        return try await Task.detached(priority: .userInitiated) {
            try WordsPackage.write(
                plan, to: url, appVersion: appVersion,
                mediaURL: { persistence.mediaURL(for: $0) }
            )
        }.value
    }

    /// Puts everything an import worked out into the library.
    ///
    /// Files first, and words after them: a word that pointed at a photograph
    /// still being written would be a word with a hole in it if the app were
    /// closed in between. A file that cannot be written is dropped from the
    /// word that wanted it, so nothing ever points at something that is not
    /// there.
    @discardableResult
    func importPackage(
        _ package: WordsPackage,
        applying plan: PackageImport.Plan
    ) async -> (added: Int, filled: Int) {
        let persistence = self.persistence
        let media = plan.media

        let missing: Set<String> = await Task.detached(priority: .userInitiated) {
            var missing: Set<String> = []
            for (inside, here) in media {
                guard let data = package.media(inside) else {
                    missing.insert(here)
                    continue
                }
                let name = (here as NSString).lastPathComponent
                if (try? await persistence.writeMedia(data, as: name)) == nil { missing.insert(here) }
            }
            return missing
        }.value

        var filled = 0
        update { library in
            for profile in plan.profiles { library.upsert(profile) }
            for deck in plan.decks { library.upsert(deck) }
            library.upsert(plan.entries.lazy.map { Self.withoutMissingFiles($0, missing: missing) })
            library.reviews.append(contentsOf: plan.reviews)

            // Applied to the word as it stands now, not to the copy the
            // preview was worked out from: between looking at a package and
            // pressing the button, the learner may have answered that very
            // card. Every field is asked again whether it is still empty, so
            // the worst a stale plan can do is nothing.
            for change in plan.updates where Self.fill(change, in: &library, missing: missing) {
                filled += 1
            }
        }
        return (added: plan.entries.count, filled: filled)
    }

    // MARK: - Packages from the browser

    /// Starts taking packages out of `folder`: the ones already waiting, then
    /// each one the browser adds while the app is open. Returns once the ones
    /// already waiting are in.
    ///
    /// Only for a library that was really read. A package added to the empty
    /// stand-in for a library that failed to open would be saved over the
    /// real one.
    func watchInbox(_ folder: URL = LibraryLocation.inboxURL) async {
        guard loadState == .ready else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if inboxFolder != folder {
            inboxWatcher?.stop()
            inboxFolder = folder
            inboxWatcher = FolderWatcher(folder) { [weak self] in
                guard let self else { return }
                Task { await self.collectInbox() }
            }
        }
        await collectInbox()
    }

    /// Imports every package waiting in the inbox, one at a time and in order
    /// of name, and returns once there is nothing finished left in it.
    ///
    /// Asked while a pass is already running, it has that pass look again
    /// when it is done, and waits for it: a package that lands in the middle
    /// of a pass, or while the library is being written, is picked up rather
    /// than lost.
    func collectInbox() async {
        if let running = collecting {
            collectsAgain = true
            await running.value
            return
        }
        let pass = Task {
            repeat {
                self.collectsAgain = false
                await self.collectOnce()
            } while self.collectsAgain
            // In the same breath as the last look, so that nobody can ask for
            // another between the two and be told it was done.
            self.collecting = nil
        }
        collecting = pass
        await pass.value
    }

    private func collectOnce() async {
        guard let folder = inboxFolder, loadState == .ready else { return }
        for file in PackageInbox.pending(in: folder) {
            // Never in the middle of a write: the import waits for the save
            // in progress, and the save it asks for then waits for nobody.
            await writing?.value
            guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { continue }
            guard await takeIn(file, from: folder) else { return }
        }
    }

    /// Imports one package from the inbox the way From Words would, with every
    /// language sent where From Words would suggest. Returns false when the
    /// pass should stop and try again later.
    ///
    /// The file is deleted only once the words are on the disk: a package
    /// imported into memory and then lost to a crash before the save would be
    /// a package gone. Left in place, it is read again next time, and adds
    /// nothing it already added.
    private func takeIn(_ file: URL, from folder: URL) async -> Bool {
        if file.pathExtension == PackageInbox.removalExtension {
            return await carryOut(file, from: folder)
        }
        if file.pathExtension == PackageInbox.timeExtension {
            do {
                let time = try BrowserStudyTime(parsing: Data(contentsOf: file))
                // Left where it is when it could not be kept: the next pass
                // tries again, and the words behind it do not wait for it.
                if await takeStudyTime?(time) == true { try? FileManager.default.removeItem(at: file) }
            } catch {
                setAside(file, in: folder, because: error.localizedDescription)
            }
            return true
        }
        let package: WordsPackage
        do {
            package = try WordsPackage(reading: file)
        } catch {
            setAside(file, in: folder, because: error.localizedDescription)
            return true
        }
        guard !package.manifest.entries.isEmpty || !package.manifest.decks.isEmpty else {
            setAside(file, in: folder, because: String(localized: "There is nothing in it."))
            return true
        }

        let destinations = Dictionary(
            package.manifest.profiles.map { ($0.id, PackageImport.suggestedDestination(for: $0, in: library)) },
            uniquingKeysWith: { first, _ in first }
        )
        let plan = PackageImport.plan(
            package.manifest, into: library,
            destinations: destinations,
            mediaInPackage: package.mediaFiles
        )
        if !plan.isEmpty { await importPackage(package, applying: plan) }

        await saveNow()
        guard saveState == .saved else { return false }
        try? FileManager.default.removeItem(at: file)
        return true
    }

    /// Does what a `.wordsremove` asks, the way a package is imported: in
    /// memory, then saved, and only then is the file deleted. Asked again it
    /// finds nothing left to remove.
    private func carryOut(_ file: URL, from folder: URL) async -> Bool {
        let request: BrowserRemoval
        do {
            request = try BrowserRemoval(reading: file)
        } catch {
            setAside(file, in: folder, because: error.localizedDescription)
            return true
        }
        // Nothing to remove is nothing to save: the file goes, and the disk
        // is not written for a request that changed nothing.
        var changed = library
        if request.apply(to: &changed) > 0 {
            // The recordings and photos of the words that went go with them,
            // once the library without the words is written.
            let kept = Set(changed.entries.map(\.id))
            let files = library.entries.filter { !kept.contains($0.id) }.flatMap(\.mediaFiles)
            update { $0 = changed }
            discard(files)
            await saveNow()
            guard saveState == .saved else { return false }
        }
        try? FileManager.default.removeItem(at: file)
        return true
    }

    private func setAside(_ file: URL, in folder: URL, because reason: String) {
        let moved = PackageInbox.setAside(file, in: folder)
        inboxFailure = InboxFailure(reason: reason, file: moved)
    }

    /// Fills a word in from a package. Returns whether anything changed.
    ///
    /// A word deleted since the preview is simply not there, and a file that
    /// did not make it onto the disk is not hung on anything.
    private static func fill(
        _ change: PackageImport.EntryUpdate,
        in library: inout Library,
        missing: Set<String>
    ) -> Bool {
        guard let index = library.entries.firstIndex(where: { $0.id == change.id }) else { return false }
        var entry = library.entries[index]
        var changed = false

        /// Whether anything of the package's is now on the card — which is what
        /// decides whether saying where it came from would be true.
        var tookSomething = false

        if let example = change.example,
           entry.example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entry.example = example
            entry.exampleTranslation = change.exampleTranslation ?? ""
            let pair: Set<EntryField> = [.example, .exampleTranslation]
            entry.aiWritten = entry.aiWritten.subtracting(pair).union(change.aiWritten.intersection(pair))
            changed = true
            tookSomething = true
        }

        // Asked again here, not trusted from the plan: between the preview and
        // this line the learner may have written an example of their own, and
        // a voice reading a different sentence from the one on the card is
        // worse than no voice at all.
        if let clip = change.exampleAudio, entry.exampleAudio == nil, !missing.contains(clip.file),
           Self.saysWhatIsWritten(change.spokenSentence, on: entry) {
            entry.exampleAudio = clip
            changed = true
            tookSomething = true
        }

        // The word is spelled the same here as there, so this needs no second
        // thought — only that the field is still empty.
        if let clip = change.audio, entry.audio == nil, !missing.contains(clip.file) {
            entry.audio = clip
            changed = true
        }

        if let source = change.source, entry.source == nil, tookSomething {
            entry.source = source
            changed = true
        }

        guard changed else { return false }
        entry.updatedAt = .now
        library.entries[index] = entry
        return true
    }

    /// Whether the sentence a clip says is the sentence the card now shows.
    ///
    /// Spacing and capitals are whoever typed it; the words are the thing. A
    /// clip that came with no sentence attached to it has nothing to agree
    /// with, so it is refused.
    private static func saysWhatIsWritten(_ spoken: String?, on entry: Entry) -> Bool {
        guard let spoken else { return false }
        let said = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        let written = entry.example.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !written.isEmpty else { return false }
        return said.caseInsensitiveCompare(written) == .orderedSame
    }

    /// A word with the links to files that never arrived taken off it.
    private static func withoutMissingFiles(_ entry: Entry, missing: Set<String>) -> Entry {
        guard !missing.isEmpty else { return entry }
        var copy = entry
        if let file = copy.audio?.file, missing.contains(file) { copy.audio = nil }
        if let file = copy.exampleAudio?.file, missing.contains(file) { copy.exampleAudio = nil }
        if let file = copy.picture?.file, missing.contains(file) { copy.picture = nil }
        if let file = copy.association?.file, missing.contains(file) { copy.association = nil }
        return copy
    }

    // MARK: - Files that belong to a word

    /// Where a word's recording is, for a player to open.
    nonisolated func mediaURL(for relativePath: String) -> URL {
        persistence.mediaURL(for: relativePath)
    }

    /// Takes a recording into the library and hangs it on a word — or, with
    /// `toExample`, on the word's example sentence.
    @discardableResult
    func attachAudio(
        from source: URL,
        to entryID: UUID,
        kind: AudioClip.Source,
        seconds: Double? = nil,
        toExample: Bool = false
    ) async -> Bool {
        guard let entry = library.entry(id: entryID) else { return false }

        let name = "\(entryID.uuidString)-\(UUID().uuidString.prefix(6)).\(source.pathExtension.isEmpty ? "m4a" : source.pathExtension)"
        do {
            let path = try await persistence.importMedia(from: source, as: name)
            let previous = toExample ? entry.exampleAudio?.file : entry.audio?.file
            update { library in
                guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
                let clip = AudioClip(file: path, source: kind, seconds: seconds)
                if toExample {
                    library.entries[index].exampleAudio = clip
                } else {
                    library.entries[index].audio = clip
                }
            }
            // Only once the new one is safely in place.
            if let previous { discard([previous]) }
            return true
        } catch {
            mediaFailure = error.localizedDescription
            return false
        }
    }

    /// How a pile of recordings went: how many words got one, and which files
    /// did not go in.
    nonisolated struct AudioBatchResult: Equatable, Sendable {
        var added: Int
        /// Names of the files that could not be copied, or whose word is gone.
        var failed: [String]
    }

    /// Takes a pile of recordings in at once.
    ///
    /// Every file is copied first and the library is changed once, so a folder
    /// of two hundred recordings is one edit and one save rather than two
    /// hundred of each.
    @discardableResult
    func attachAudio(_ items: [(url: URL, entryID: UUID)], kind: AudioClip.Source) async -> AudioBatchResult {
        var clips: [UUID: AudioClip] = [:]
        var replaced: [String] = []
        var failed: [String] = []

        for item in items {
            // A second file for the same word is not copied at all, so it
            // cannot be left in Media with nothing pointing at it.
            guard clips[item.entryID] == nil else { continue }
            guard let entry = library.entry(id: item.entryID) else {
                failed.append(item.url.lastPathComponent)
                continue
            }
            let ext = item.url.pathExtension.isEmpty ? "m4a" : item.url.pathExtension
            let name = "\(item.entryID.uuidString)-\(UUID().uuidString.prefix(6)).\(ext)"

            let scoped = item.url.startAccessingSecurityScopedResource()
            defer { if scoped { item.url.stopAccessingSecurityScopedResource() } }

            let path: String
            do {
                path = try await persistence.importMedia(from: item.url, as: name)
            } catch {
                failed.append(item.url.lastPathComponent)
                continue
            }
            clips[item.entryID] = AudioClip(file: path, source: kind)
            if let previous = entry.audio?.file { replaced.append(previous) }
        }

        guard !clips.isEmpty else { return AudioBatchResult(added: 0, failed: failed) }

        update { library in
            for (id, clip) in clips {
                guard let index = library.entries.firstIndex(where: { $0.id == id }) else { continue }
                library.entries[index].audio = clip
            }
        }
        discard(replaced)
        return AudioBatchResult(added: clips.count, failed: failed)
    }

    // MARK: - Drawings

    /// Puts a drawing on a word, replacing whatever was there.
    ///
    /// The file is named after the word, so redrawing overwrites rather than
    /// leaving a trail of orphans behind, and a library folder can be read by a
    /// person: `Media/<word id>.drawing`.
    @discardableResult
    func attachAssociation(_ data: Data, strokeCount: Int, to entryID: UUID) async -> Bool {
        // A word with a photograph does not also get a drawing: see `Picture`.
        guard let entry = library.entry(id: entryID), entry.picture == nil else { return false }
        guard strokeCount > 0 else {
            removeAssociation(from: entryID)
            return true
        }

        do {
            let path = try await persistence.writeMedia(data, as: "\(entryID.uuidString).drawing")
            update { library in
                guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
                library.entries[index].association = Association(file: path, strokeCount: strokeCount)
            }
            return true
        } catch {
            mediaFailure = error.localizedDescription
            return false
        }
    }

    /// Puts a photograph on a word. The word's drawing, if it had one, goes:
    /// a word has one picture or the other, never both.
    @discardableResult
    func attachPicture(_ data: Data, fileExtension: String, to entryID: UUID) async -> Bool {
        guard let entry = library.entry(id: entryID) else { return false }
        let name = "\(entryID.uuidString)-\(UUID().uuidString.prefix(6)).\(fileExtension)"

        do {
            let path = try await persistence.writeMedia(data, as: name)
            let replaced = [entry.picture?.file, entry.association?.file].compactMap { $0 }
            update { library in
                guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
                library.entries[index].picture = Picture(file: path)
                library.entries[index].association = nil
            }
            discard(replaced)
            return true
        } catch {
            mediaFailure = error.localizedDescription
            return false
        }
    }

    func removePicture(from entryID: UUID) {
        guard let file = library.entry(id: entryID)?.picture?.file else { return }
        update { library in
            guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
            library.entries[index].picture = nil
        }
        discard([file])
    }

    func removeAssociation(from entryID: UUID) {
        guard let file = library.entry(id: entryID)?.association?.file else { return }
        update { library in
            guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
            library.entries[index].association = nil
        }
        discard([file])
    }

    /// A drawing's bytes, read where they are wanted.
    ///
    /// Not async, unlike everything else that touches a file: these are a few
    /// kilobytes each, and a view that is about to draw a picture should not
    /// have to render itself twice to get it.
    nonisolated func associationData(for association: Association) -> Data? {
        try? Data(contentsOf: persistence.mediaURL(for: association.file))
    }

    func removeAudio(from entryID: UUID) {
        guard let file = library.entry(id: entryID)?.audio?.file else { return }
        update { library in
            guard let index = library.entries.firstIndex(where: { $0.id == entryID }) else { return }
            library.entries[index].audio = nil
        }
        discard([file])
    }

    // MARK: - Anki

    /// Brings a planned deck in: every word in one change, then every file.
    ///
    /// The words go in first and at once, so the library is never left holding
    /// half a deck. The files follow — hundreds of them, copied out of the
    /// package — and are hung on their words in a second single change, so a
    /// deck of fifteen hundred recordings is two saves rather than fifteen
    /// hundred. `progress` is told how far the files have got.
    @discardableResult
    func importAnki(
        _ words: [AnkiWord],
        from package: AnkiPackage,
        profileID: UUID,
        deckID: UUID?,
        progress: @escaping @MainActor (Double) -> Void = { _ in }
    ) async -> Int {
        await importAnki(
            words,
            from: package,
            profileID: profileID,
            target: deckID.map(AnkiDeckTarget.existing) ?? .none,
            style: .none,
            layout: AnkiDeckLayout(deckNames: [:], fallbackName: package.readableName),
            progress: progress
        ).count
    }

    /// Brings a planned deck in, with the Anki deck's own structure laid out
    /// as decks and subdecks.
    ///
    /// Where the words go is worked out against the library at the moment of
    /// writing, not when the screen was opened, so a deck made meanwhile is
    /// reused rather than made twice. The decks and the words then go in as one
    /// change.
    @discardableResult
    func importAnki(
        _ words: [AnkiWord],
        from package: AnkiPackage,
        profileID: UUID,
        target: AnkiDeckTarget,
        style: AnkiSubdeckStyle,
        layout: AnkiDeckLayout,
        progress: @escaping @MainActor (Double) -> Void = { _ in }
    ) async -> (count: Int, placement: AnkiDeckPlacement) {
        let placement = AnkiDeckPlacement.resolve(
            target: target,
            style: style,
            layout: layout,
            noteIDs: words.map(\.id),
            profileID: profileID,
            library: library
        )

        let pairs = words.map { word in
            (word, Entry(
                profileID: profileID,
                deckID: placement.deckOfNote[word.id],
                term: word.term,
                meaning: word.meaning,
                gender: word.gender,
                example: word.example,
                exampleTranslation: word.exampleTranslation,
                note: word.note
            ))
        }
        guard !pairs.isEmpty else { return (0, placement) }

        update { library in
            for deck in placement.newDecks { library.upsert(deck) }
            library.upsert(pairs.lazy.map(\.1))
        }

        var clips: [UUID: (audio: AudioClip?, example: AudioClip?, picture: Picture?)] = [:]
        let total = Double(pairs.count)

        for (offset, (word, entry)) in pairs.enumerated() {
            var found: (audio: AudioClip?, example: AudioClip?, picture: Picture?) = (nil, nil, nil)

            if let name = word.wordAudio, let path = await copy(name, from: package, for: entry.id) {
                found.audio = AudioClip(file: path, source: .imported)
            }
            if let name = word.exampleAudio, let path = await copy(name, from: package, for: entry.id) {
                found.example = AudioClip(file: path, source: .imported)
            }
            if let name = word.picture, let path = await copy(name, from: package, for: entry.id) {
                found.picture = Picture(file: path)
            }
            if found.audio != nil || found.example != nil || found.picture != nil {
                clips[entry.id] = found
            }
            if offset % 25 == 0 { progress(Double(offset) / total) }
        }

        if !clips.isEmpty {
            update { library in
                for index in library.entries.indices {
                    guard let found = clips[library.entries[index].id] else { continue }
                    library.entries[index].audio = found.audio
                    library.entries[index].exampleAudio = found.example
                    library.entries[index].picture = found.picture
                }
            }
        }

        progress(1)
        await saveNow()
        return (pairs.count, placement)
    }

    /// One file out of the package and into the library, named after the word
    /// it belongs to. The extension is taken from what the bytes are rather
    /// than from the name: decks in the wild carry files called `photo.jpg!d`.
    private func copy(_ name: String, from package: AnkiPackage, for entryID: UUID) async -> String? {
        guard let data = package.mediaData(named: name) else { return nil }
        let kind = MediaKind.sniff(data) ?? MediaKind(fileName: name)
        let file = "\(entryID.uuidString)-\(UUID().uuidString.prefix(6)).\(kind.fileExtension)"
        return try? await persistence.writeMedia(data, as: file)
    }

    /// A place to record into before the recording is worth keeping.
    nonisolated func scratchURL(extension ext: String = "m4a") -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "words-recording-\(UUID().uuidString).\(ext)")
    }

    /// Marks files nothing in the library points at any more for deletion.
    ///
    /// Asked of the library as it stands after the change, not taken on trust
    /// from the caller: the app names every file after the one word that owns
    /// it, but a library that has been copied, merged or edited by hand may
    /// have two words sharing one recording, and taking a word away must never
    /// take the other word's sound with it.
    ///
    /// Nothing is deleted here. A file goes only after a library without it has
    /// been written (`removeWrittenOff`): until then the file on disk still
    /// belongs to the word the file on disk still lists, and a crash, a full
    /// disk or a quit in the meantime must not leave that word pointing at
    /// nothing. Also used by LibraryStore+Wordy.
    func discard(_ files: [String]) {
        let stillUsed = Set(library.entries.flatMap(\.mediaFiles))
        let orphans = Set(files).subtracting(stillUsed)
        guard !orphans.isEmpty else { return }
        unwanted.formUnion(orphans)
    }

    /// Deletes what a write has just made orphans. `written` is the library
    /// that reached the disk; a file it still lists stays for a later write,
    /// and a file the library has taken back since is not wanted gone at all.
    private func removeWrittenOff(writtenLibrary written: Library) async {
        let onDisk = Set(written.entries.flatMap(\.mediaFiles))
        let inMemory = Set(library.entries.flatMap(\.mediaFiles))
        unwanted.subtract(inMemory)
        let gone = unwanted.subtracting(onDisk)
        unwanted.subtract(gone)
        for file in gone { await persistence.removeMedia(at: file) }
    }

    // MARK: - Studying

    /// Adds to today, and only today, for one language.
    ///
    /// The cards are chosen now, from what `moreAvailable` offers at this
    /// moment, and asking for more than there is gives what there is.
    func studyMore(
        profileID: UUID,
        deckID: UUID? = nil,
        newWords: Int,
        reviews: Int,
        at date: Date = .now
    ) {
        let available = library.moreAvailable(for: profileID, deckID: deckID, asOf: date)
        let words = min(max(0, newWords), available.newWords)
        let cards = Array(available.reviews.prefix(max(0, reviews)))
        guard words > 0 || !cards.isEmpty else { return }
        update { $0.addExtra(profileID: profileID, newWords: words, reviews: cards, asOf: date) }
    }

    // MARK: - The streak

    func freezeStreak(at date: Date = .now) {
        guard library.streak(asOf: date).canFreezeToday else { return }
        update { $0.freezeStreak(asOf: date) }
    }

    func unfreezeStreak(at date: Date = .now) {
        guard library.streak(asOf: date).frozenToday else { return }
        update { $0.unfreezeStreak(asOf: date) }
    }

    /// Writes down where a sitting has got to, so that closing the window is
    /// stopping rather than starting again.
    func keep(_ snapshot: StudySnapshot) {
        update { $0.upsert(snapshot) }
    }

    /// Forgets a sitting, because it is finished or because there is nothing
    /// left in it worth coming back to.
    func forgetSession(profileID: UUID, deckID: UUID?, mode: StudyMode) {
        guard library.sessions.contains(where: { $0.matches(profileID: profileID, deckID: deckID, mode: mode) }) else { return }
        update { $0.removeSnapshot(profileID: profileID, deckID: deckID, mode: mode) }
    }

    /// Records an answer that changes nothing but the record of it.
    func practise(
        _ card: QueuedCard,
        grade: ReviewGrade,
        at date: Date = .now,
        seconds: Double? = nil
    ) {
        update {
            $0.recordPractice(entryID: card.entryID, cardID: card.cardID, grade: grade, at: date, seconds: seconds)
        }
    }

    /// Records an answer and returns where the card landed, which is what the
    /// session needs in order to decide whether it will come round again today.
    @discardableResult
    func answer(
        _ card: QueuedCard,
        grade: ReviewGrade,
        at date: Date = .now,
        seconds: Double? = nil
    ) -> SchedulingState? {
        // The goal belongs to the language the word is in, not to the app.
        let retention = library.entry(id: card.entryID)
            .flatMap { library.profile(id: $0.profileID) }?
            .desiredRetention ?? Retention.standard

        var state: SchedulingState?
        update {
            state = $0.recordReview(
                entryID: card.entryID,
                cardID: card.cardID,
                grade: grade,
                at: date,
                using: scheduler,
                retention: retention,
                seconds: seconds
            )
        }
        return state
    }
}
