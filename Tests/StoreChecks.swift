import Foundation

/// The whole loop as the app runs it: a language, a word, a session, an answer,
/// and the same schedule waiting after a restart.
func checkStore() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-store-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }

    let fileURL = root.appending(path: "Library.json")
    let now = moment(2026, 3, 2, 9)

    section("The learning loop")

    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await store.load()
    check("a new library opens ready", store.loadState == .ready)
    check("with nothing in it", store.library.isEmpty)

    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    check("a language can be created", store.library.profiles.count == 1)
    check("it is named", store.library.profiles[0].displayName == "German")
    check("and reads as a pair of languages", profile.languagePair == "German → English")

    check("a word needs both halves",
          store.addEntry(profileID: profile.id, term: "Haus", meaning: "  ") == nil)
    check("and neither may be blank",
          store.addEntry(profileID: profile.id, term: " ", meaning: "house") == nil)

    let entry = store.addEntry(profileID: profile.id, term: "  Haus ", meaning: " house ")
    check("a word is added", entry != nil)
    check("trimmed", entry?.term == "Haus" && entry?.meaning == "house")

    var counts = store.library.counts(for: profile.id, asOf: now)
    check("it is waiting today", counts.new == 1)
    check("and nothing is overdue", counts.due == 0)
    check("the vocabulary has one word in it", counts.words == 1)

    let queue = store.library.queue(for: profile.id, asOf: now)
    check("the sitting has one card in it", queue.count == 1)

    let state = store.answer(queue[0], grade: .good, at: now, seconds: 4.2)
    check("answering moves the card on", state?.stage == .learning)
    check("the answer is in the history", store.library.reviews.count == 1)
    check("with the time it took", store.library.reviews[0].seconds == 4.2)

    counts = store.library.counts(for: profile.id, asOf: now)
    check("a word answered once is no longer a new word", counts.new == 0)
    check("but it is still the day's work until it is learned", counts.due == 1)
    check("the word is still in the vocabulary", counts.words == 1)

    let second = store.answer(queue[0], grade: .good, at: now.addingTimeInterval(600))
    check("a second answer graduates it", second?.stage == .review)
    check("with an interval its own memory asked for",
          days(between: now, and: second!.dueDate!) == 2)
    check("which the app says as a day of the week, not as arithmetic",
          DueText.describe(second?.dueDate, now: now, calendar: calendar) == "Wednesday")
    check("and then the day's work really is done",
          store.library.counts(for: profile.id, asOf: now).total == 0)

    await store.saveNow()
    check("saving succeeds", store.saveState == .saved)
    check("and is remembered", store.lastSavedAt != nil)

    section("Closing and opening again")

    let reopened = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await reopened.load()

    check("the language is still there", reopened.library.profiles.count == 1)
    check("the word is still there", reopened.library.entries.count == 1)
    check("its schedule is exactly where it was",
          reopened.library.entries[0].recognitionCard?.scheduling.dueDate == second?.dueDate)
    check("the history came back too", reopened.library.reviews.count == 2)
    check("nothing is due until the day it was promised for",
          reopened.library.counts(for: profile.id, asOf: now.addingTimeInterval(3600)).total == 0)
    check("and then it is",
          reopened.library.counts(for: profile.id, asOf: now.addingTimeInterval(2 * 86_400)).due == 1)

    section("Deleting a language")

    reopened.deleteProfile(id: profile.id)
    await reopened.saveNow()
    let afterDeletion = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await afterDeletion.load()
    check("the language is gone for good", afterDeletion.library.profiles.isEmpty)
    check("its words with it", afterDeletion.library.entries.isEmpty)
    check("and the app is back to its empty state", afterDeletion.library.isEmpty)
}

/// Filling a word in, through the store that actually writes it: the files land
/// on the disk, and a card answered between the preview and the button keeps
/// the schedule that answer gave it.
func checkFillingInApplied() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-fill-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }

    section("Filling a word in, for real")

    let day = moment(2026, 7, 1, 9)
    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await store.load()
    let profile = store.addProfile(name: "German", learningCode: "de", nativeCode: "en")

    // A word studied for weeks, with nothing written under it.
    let mineID = UUID()
    store.update { library in
        var entry = Entry(id: mineID, profileID: profile.id, term: "wiederholen",
                          meaning: "to repeat", createdAt: day)
        entry.cards[0].scheduling.intervalDays = 47
        entry.cards[0].scheduling.dueDate = day.addingTimeInterval(86_400 * 47)
        library.upsert(entry)
    }

    // Somebody else's library, exported with its schedule, holding the same
    // word with a sentence and the voice of whoever said it.
    var theirs = Library()
    let theirProfile = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "en")
    theirs.upsert(theirProfile)
    theirs.upsert(Entry(
        profileID: theirProfile.id, term: "wiederholen", meaning: "to say again",
        example: "Könnten Sie das wiederholen?", exampleTranslation: "Could you repeat that?",
        exampleAudio: AudioClip(file: "Media/rep.m4a", source: .imported),
        createdAt: day,
        source: EntrySource(label: "Friends S02E05 · 12:34", url: "https://example.com/watch?t=754")
    ))
    try! Data("bytes are bytes".utf8).write(to: root.appending(path: "rep.m4a"))

    var selection = ExportSelection()
    selection.set(.unfiled(theirProfile.id), to: true)
    selection.includesProgress = true
    let exported = ExportPlan.make(from: theirs, selection: selection)

    let packageURL = root.appending(path: "Heard.wordspack")
    _ = try! WordsPackage.write(
        exported, to: packageURL, appVersion: "Words checks",
        mediaURL: { root.appending(path: ($0 as NSString).lastPathComponent) }
    )
    let package = try! WordsPackage(reading: packageURL)
    check("the package carries its owner's schedule", package.manifest.includesProgress)

    let plan = PackageImport.plan(
        package.manifest, into: store.library,
        destinations: [theirProfile.id: .existing(profile.id)],
        mediaInPackage: package.mediaFiles
    )
    check("it has one word to fill in and none to add",
          plan.updates.count == 1 && plan.entries.isEmpty)

    // The learner answers that very card while the package is on screen.
    let answered = day.addingTimeInterval(86_400)
    store.update { library in
        guard let index = library.entries.firstIndex(where: { $0.id == mineID }) else { return }
        library.entries[index].cards[0].scheduling.intervalDays = 90
        library.entries[index].cards[0].scheduling.dueDate = answered.addingTimeInterval(86_400 * 90)
    }

    let outcome = await store.importPackage(package, applying: plan)
    check("nothing is added", outcome.added == 0)
    check("one word is filled in", outcome.filled == 1)

    let filled = store.library.entry(id: mineID)
    check("the sentence is there", filled?.example == "Könnten Sie das wiederholen?")
    check("and its translation", filled?.exampleTranslation == "Could you repeat that?")
    check("the voice is hung on the word", filled?.exampleAudio != nil)
    check("and its file is on the disk",
          filled?.exampleAudio.map { fileManager.fileExists(atPath: store.mediaURL(for: $0.file).path) } == true)
    check("where it came from is kept", filled?.source?.label == "Friends S02E05 · 12:34")
    check("the meaning is still the learner's", filled?.meaning == "to repeat")
    check("the answer given in between stands",
          filled?.cards.first?.scheduling.intervalDays == 90)
    check("and the date it promised with it",
          filled?.cards.first?.scheduling.dueDate == answered.addingTimeInterval(86_400 * 90))

    let again = PackageImport.plan(
        package.manifest, into: store.library,
        destinations: [theirProfile.id: .existing(profile.id)],
        mediaInPackage: package.mediaFiles
    )
    check("opening it a second time leaves nothing to do", again.isEmpty)
    let twice = await store.importPackage(package, applying: again)
    check("and doing it anyway changes nothing", twice.added == 0 && twice.filled == 0)
    check("the word is the same word", store.library.entry(id: mineID) == filled)

    section("An example written while the package was open")

    let other = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Other.json")))
    await other.load()
    let theirs2 = other.addProfile(name: "German", learningCode: "de", nativeCode: "en")
    let otherID = UUID()
    other.update { library in
        library.upsert(Entry(id: otherID, profileID: theirs2.id, term: "wiederholen",
                             meaning: "to repeat", createdAt: day))
    }

    let planned = PackageImport.plan(
        package.manifest, into: other.library,
        destinations: [theirProfile.id: .existing(theirs2.id)],
        mediaInPackage: package.mediaFiles
    )
    check("the package has a sentence, a voice and a source to offer",
          planned.updates.first?.example != nil
            && planned.updates.first?.exampleAudio != nil
            && planned.updates.first?.source != nil)

    // The learner writes a sentence of their own before pressing the button.
    other.update { library in
        guard let index = library.entries.firstIndex(where: { $0.id == otherID }) else { return }
        library.entries[index].example = "Ich wiederhole es für dich."
    }

    let late = await other.importPackage(package, applying: planned)
    let own = other.library.entry(id: otherID)
    check("the sentence they wrote stands", own?.example == "Ich wiederhole es für dich.")
    check("no translation of somebody else's sentence is put under it",
          own?.exampleTranslation.isEmpty == true)
    check("the voice saying a different sentence is not hung on it", own?.exampleAudio == nil)
    check("nor a source for something that was never taken", own?.source == nil)
    check("so the word counts as not filled in at all", late.filled == 0 && late.added == 0)
}

func checkSetAsideLibrary() async {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-setaside-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }
    let fileURL = root.appending(path: "Library.json")

    section("A library moved aside is not forgotten")

    let clean = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await clean.load()
    check("a library that never had a problem has nothing set aside", clean.setAside.isEmpty)

    try! Data("this is not a library".utf8).write(to: fileURL)
    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await store.load()
    check("the first open fails", { if case .failed = store.loadState { true } else { false } }())
    check("and says where the old file went", store.setAside.count == 1 && !store.setAside[0].isFromNewerVersion)

    await store.load()
    check("the second open is a new, empty library", store.loadState == .ready && store.library.isEmpty)
    check("and still says there is an old file", store.setAside.count == 1)
    check("which is really there",
          store.setAside.first.map { fileManager.fileExists(atPath: $0.url.path(percentEncoded: false)) } == true)

    let newerText = "{\"formatVersion\": \(Library.currentFormatVersion + 1), \"profiles\": []}"
    try! Data(newerText.utf8).write(to: fileURL)
    await store.load()
    check("a library from a newer version is told apart", store.setAside.contains { $0.isFromNewerVersion })
    check("and both are listed", store.setAside.count == 2)

    store.dismissSetAside()
    check("dismissing hides the notice", store.setAside.isEmpty)
    await store.load()
    check("for this run", store.setAside.isEmpty)

    // A newer library opened by an older version, then put back by hand.
    let names = (try? fileManager.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
    for name in names where name.hasPrefix("Library") {
        try? fileManager.removeItem(at: root.appending(path: name))
    }
    let id = UUID()
    let aside = root.appending(path: "Library (newer version test).json")
    try! Data("{\"formatVersion\": \(Library.currentFormatVersion + 1), \"libraryID\": \"\(id.uuidString)\"}".utf8).write(to: aside)
    let other = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await other.load()
    check("another library in its place: the notice stays", other.loadState == .ready && other.setAside.count == 1)

    var restored = Library()
    restored.libraryID = id
    try! await FileLibraryPersistence(fileURL: fileURL).save(restored)
    let back = LibraryStore(persistence: FileLibraryPersistence(fileURL: fileURL))
    await back.load()
    check("the same library put back: no notice", back.loadState == .ready && back.setAside.isEmpty)
    check("and the file stays where it was", fileManager.fileExists(atPath: aside.path(percentEncoded: false)))
}
