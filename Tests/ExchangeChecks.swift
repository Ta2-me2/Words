import Foundation

/// Handing a deck to somebody else, and taking one from them.
///
/// Three things are checked, in the order they happen: what a tick in the
/// export tree actually comes to, whether a package written here can be read
/// back byte for byte, and what opening one does to a library that already has
/// words in it.
func checkExchange() {
    section("What a tick takes with it")

    let day = moment(2026, 5, 4, 10)
    var library = Library()

    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    let greek = LanguageProfile(name: "Greek", learningCode: "el", nativeCode: "en")
    library.upsert(german)
    library.upsert(greek)

    let germany = Deck(profileID: german.id, name: "Germany", icon: .emoji("🇩🇪"), createdAt: day)
    let a1 = Deck(profileID: german.id, name: "A1", parentID: germany.id, createdAt: day.addingTimeInterval(1))
    let a2 = Deck(profileID: german.id, name: "A2", parentID: germany.id, createdAt: day.addingTimeInterval(2))
    for deck in [germany, a1, a2] { library.upsert(deck) }

    let haus = Entry(profileID: german.id, deckID: a1.id, term: "Haus", meaning: "house",
                     gender: .neuter, transcription: "haʊs",
                     picture: Picture(file: "Media/haus.jpg"),
                     createdAt: day.addingTimeInterval(10))
    let brot = Entry(profileID: german.id, deckID: a2.id, term: "Brot", meaning: "bread",
                     audio: AudioClip(file: "Media/brot.m4a", source: .recorded),
                     createdAt: day.addingTimeInterval(11))
    let loose = Entry(profileID: german.id, term: "ja", meaning: "yes",
                      createdAt: day.addingTimeInterval(12))
    let nero = Entry(profileID: greek.id, term: "νερό", meaning: "water",
                     createdAt: day.addingTimeInterval(13))
    for entry in [haus, brot, loose, nero] { library.upsert(entry) }

    var selection = ExportSelection()
    selection.set(.deck(a1.id), to: true)
    var plan = ExportPlan.make(from: library, selection: selection)
    check("one subdeck takes its own words", plan.entries.map(\.term) == ["Haus"])
    check("and nobody else's", !plan.entries.contains { $0.term == "Brot" })
    check("a subdeck on its own comes out at the top", plan.decks.first?.parentID == nil)
    check("and is still itself", plan.decks.map(\.name) == ["A1"])
    check("its language comes with it", plan.profiles.map(\.name) == ["German"])

    selection.set(.deck(germany.id), to: true)
    plan = ExportPlan.make(from: library, selection: selection)
    check("ticking the deck above it keeps the deck above it",
          plan.decks.first { $0.name == "A1" }?.parentID == plan.decks.first { $0.name == "Germany" }?.id)
    check("a deck's icon travels", plan.decks.first { $0.name == "Germany" }?.icon == .emoji("🇩🇪"))
    check("an empty deck is still worth exporting", plan.decks.count == 2 && plan.entries.count == 1)

    selection.set([.deck(a2.id), .unfiled(german.id)], to: true)
    plan = ExportPlan.make(from: library, selection: selection)
    check("words in no deck come when they are asked for",
          plan.entries.map(\.term).sorted() == ["Brot", "Haus", "ja"])
    check("another language stays behind", !plan.entries.contains { $0.term == "νερό" })
    check("the transcription travels", plan.entries.first { $0.term == "Haus" }?.transcription == "haʊs")
    check("so does the gender", plan.entries.first { $0.term == "Haus" }?.gender == .neuter)
    check("the files the words own are listed",
          Set(plan.mediaFiles) == ["Media/haus.jpg", "Media/brot.m4a"])

    section("Leaving things behind")

    selection.includesPhotos = false
    plan = ExportPlan.make(from: library, selection: selection)
    check("photos off takes the photo off the word", plan.entries.first { $0.term == "Haus" }?.picture == nil)
    check("and the file out of the package", plan.mediaFiles == ["Media/brot.m4a"])
    check("but leaves the word", plan.entries.contains { $0.term == "Haus" })

    selection.includesPhotos = true
    selection.includesRecordings = false
    plan = ExportPlan.make(from: library, selection: selection)
    check("recordings off takes the recording off", plan.entries.first { $0.term == "Brot" }?.audio == nil)
    check("and leaves the photo alone", plan.mediaFiles == ["Media/haus.jpg"])

    selection.includesRecordings = true
    var withVoice = german
    withVoice.voiceIdentifier = "com.apple.voice.premium.de-DE.Anna"
    library.upsert(withVoice)
    plan = ExportPlan.make(from: library, selection: selection)
    check("the voice is a fact about this Mac and stays on it",
          plan.profiles.first?.voiceIdentifier == nil)

    section("A schedule is nobody else's business")

    var studied = haus
    var schedule = SchedulingState()
    schedule.stage = .review
    schedule.dueDate = day.addingTimeInterval(86_400)
    schedule.intervalDays = 12
    schedule.stability = 9
    schedule.difficulty = 5
    schedule.reviewCount = 4
    schedule.lapses = 1
    schedule.lastReviewedAt = day
    studied.cards[0].scheduling = schedule
    library.upsert(studied)
    library.reviews.append(ReviewRecord(
        profileID: german.id, entryID: haus.id, cardID: haus.cards[0].id,
        reviewedAt: day, grade: .good, stageBefore: .learning, stageAfter: .review,
        intervalBeforeDays: 1, intervalAfterDays: 12, dueAfter: day.addingTimeInterval(86_400)
    ))
    library.reviews.append(ReviewRecord(
        profileID: greek.id, entryID: nero.id, cardID: nero.cards[0].id,
        reviewedAt: day, grade: .again, stageBefore: .new, stageAfter: .learning,
        intervalBeforeDays: 0, intervalAfterDays: 0, dueAfter: nil
    ))

    plan = ExportPlan.make(from: library, selection: selection)
    check("without progress a studied word arrives new",
          plan.entries.first { $0.term == "Haus" }?.cards.first?.scheduling.stage == .new)
    check("and carries no answers", plan.reviews.isEmpty)
    check("and the package says so", !plan.includesProgress)

    selection.includesProgress = true
    plan = ExportPlan.make(from: library, selection: selection)
    check("with progress the schedule comes too",
          plan.entries.first { $0.term == "Haus" }?.cards.first?.scheduling.intervalDays == 12)
    check("and the answers behind it", plan.reviews.count == 1)
    check("but only for the words that were exported",
          plan.reviews.allSatisfy { $0.entryID == haus.id })
    check("and the package says so", plan.includesProgress)

    section("Written and read back")

    let folder = FileManager.default.temporaryDirectory
        .appending(path: "words-exchange-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    // Two files standing in for a photograph and a recording.
    let photo = Data((0 ..< 5_000).map { UInt8($0 % 251) })
    let sound = Data("not really an m4a, but bytes are bytes".utf8)
    try! photo.write(to: folder.appending(path: "haus.jpg"))
    try! sound.write(to: folder.appending(path: "brot.m4a"))

    let packageURL = folder.appending(path: "Germany.wordspack")
    let missing = try! WordsPackage.write(
        plan, to: packageURL, appVersion: "Words checks",
        mediaURL: { folder.appending(path: ($0 as NSString).lastPathComponent) }
    )
    check("every file was found", missing.isEmpty)
    check("the package is a file on disk", FileManager.default.fileExists(atPath: packageURL.path))

    let reopened = try! WordsPackage(reading: packageURL)
    check("it says which format it is", reopened.manifest.format == WordsPackage.currentFormat)
    check("it says who wrote it", reopened.manifest.createdBy == "Words checks")
    check("the words came back", reopened.manifest.entries.count == plan.entries.count)
    check("in the same order", reopened.manifest.entries.map(\.term) == plan.entries.map(\.term))
    check("the decks came back", reopened.manifest.decks.map(\.name).sorted() == ["A1", "A2", "Germany"])
    check("the schedule came back",
          reopened.manifest.entries.first { $0.term == "Haus" }?.cards.first?.scheduling.intervalDays == 12)
    check("the answers came back", reopened.manifest.reviews.count == 1)
    check("a photograph came back byte for byte", reopened.media("Media/haus.jpg") == photo)
    check("and a recording too", reopened.media("Media/brot.m4a") == sound)
    check("the package knows what it holds", reopened.mediaFiles == ["Media/haus.jpg", "Media/brot.m4a"])
    check("a file nobody packed is not claimed", reopened.media("Media/nothing.jpg") == nil)

    section("Back Up Library carries everything (Д-006)")

    let everything = ExportSelection.everything(in: library)
    check("a backup keeps every kind of file and the progress",
          everything.includesPhotos && everything.includesRecordings && everything.includesDrawings
              && everything.includesProgress)
    let backup = ExportPlan.make(from: library, selection: everything)
    check("it takes every word", backup.entries.count == library.entries.count)
    check("every deck", backup.decks.count == library.decks.count)
    check("in every language", Set(backup.profiles.map(\.id)) == Set(library.entries.map(\.profileID)))
    check("with every answer", backup.reviews.count == library.reviews.count)

    let backupURL = folder.appending(path: "Words Backup.wordspack")
    _ = try! WordsPackage.write(
        backup, to: backupURL, appVersion: "Words checks",
        mediaURL: { folder.appending(path: ($0 as NSString).lastPathComponent) }
    )
    let restored = try! WordsPackage(reading: backupURL)
    let restoring = PackageImport.plan(
        restored.manifest, into: Library(),
        destinations: Dictionary(uniqueKeysWithValues: restored.manifest.profiles.map { ($0.id, PackageImport.Destination.newLanguage) }),
        mediaInPackage: restored.mediaFiles
    )
    check("opened in an empty library, every word arrives", restoring.entries.count == library.entries.count)
    check("with its schedule",
          restoring.entries.first { $0.term == "Haus" }?.cards.first?.scheduling.intervalDays == 12
              && restoring.entries.first { $0.term == "Haus" }?.cards.first?.scheduling.stage == .review)
    check("and every answer behind it", restoring.reviews.count == library.reviews.count)
    check("each answer pointing at a word that came",
          restoring.reviews.allSatisfy { review in restoring.entries.contains { $0.id == review.entryID } })

    // A photograph the library has lost: the export must not fail over it.
    let gapURL = folder.appending(path: "gap.wordspack")
    let gaps = try! WordsPackage.write(
        plan, to: gapURL, appVersion: "Words checks",
        mediaURL: { _ in folder.appending(path: "not-here.jpg") }
    )
    check("a file that has gone missing is reported", gaps.count == plan.mediaFiles.count)
    let withGaps = try! WordsPackage(reading: gapURL)
    check("and the words are written all the same", withGaps.manifest.entries.count == plan.entries.count)
    check("the package admits it holds none of them", withGaps.mediaFiles.isEmpty)
    let repaired = PackageImport.plan(
        withGaps.manifest, into: Library(),
        destinations: [withGaps.manifest.profiles[0].id: .newLanguage],
        mediaInPackage: withGaps.mediaFiles
    )
    check("so the words arrive without pointing at anything",
          repaired.entries.allSatisfy { $0.picture == nil && $0.audio == nil } && repaired.media.isEmpty)

    let plainZip = try! ZipArchive(url: packageURL)
    check("it is an ordinary zip anybody can open", plainZip.contains(WordsPackage.manifestName))
    check("with a note for whoever opens it", plainZip.contains(WordsPackage.readmeName))

    let notAPackage = folder.appending(path: "notes.txt")
    try! Data("just some text".utf8).write(to: notAPackage)
    var refused = false
    do { _ = try WordsPackage(reading: notAPackage) } catch { refused = true }
    check("something that is not a package is refused", refused)

    section("Opening somebody else's package")

    var theirs = Library()
    let mine = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "en")
    theirs.upsert(mine)
    theirs.upsert(Entry(profileID: mine.id, term: "Brot", meaning: "bread", createdAt: day))

    let manifest = reopened.manifest
    let packaged = manifest.profiles.first!
    check("the language it belongs in is recognised by its pair",
          PackageImport.suggestedDestination(for: packaged, in: theirs) == .existing(mine.id))

    let imported = PackageImport.plan(
        manifest, into: theirs,
        destinations: [packaged.id: .existing(mine.id)],
        mediaInPackage: reopened.mediaFiles
    )
    check("a word already here is left alone", imported.duplicates == 1)
    check("the rest arrive", imported.entries.map(\.term).sorted() == ["Haus", "ja"])
    check("no language is created", imported.profiles.isEmpty)
    check("the decks arrive", imported.decks.map(\.name).sorted() == ["A1", "A2", "Germany"])
    check("with the tree they had",
          imported.decks.first { $0.name == "A1" }?.parentID == imported.decks.first { $0.name == "Germany" }?.id)
    check("filed into the language they were sent to",
          imported.decks.allSatisfy { $0.profileID == mine.id })
    check("nothing keeps the identifier it had there",
          !imported.entries.contains { entry in manifest.entries.contains { $0.id == entry.id } })
    check("a word keeps the deck it was in",
          imported.entries.first { $0.term == "Haus" }?.deckID == imported.decks.first { $0.name == "A1" }?.id)
    check("the photograph is given a name of its own",
          imported.media["Media/haus.jpg"]?.hasPrefix("Media/") == true
            && imported.media["Media/haus.jpg"] != "Media/haus.jpg")
    check("and the word points at the new name",
          imported.entries.first { $0.term == "Haus" }?.picture?.file == imported.media["Media/haus.jpg"])
    check("the answers come with the word they belong to",
          imported.reviews.count == 1 && imported.reviews.first?.entryID == imported.entries.first { $0.term == "Haus" }?.id)
    check("and are filed under the language they landed in",
          imported.reviews.first?.profileID == mine.id)

    // Apply it, then do the whole thing again.
    for profile in imported.profiles { theirs.upsert(profile) }
    for deck in imported.decks { theirs.upsert(deck) }
    for entry in imported.entries { theirs.upsert(entry) }
    theirs.reviews.append(contentsOf: imported.reviews)

    let again = PackageImport.plan(
        manifest, into: theirs,
        destinations: [packaged.id: .existing(mine.id)],
        mediaInPackage: reopened.mediaFiles
    )
    check("opening the same package twice adds no words", again.entries.isEmpty)
    check("and makes no second A1", again.decks.isEmpty)
    check("it says what it skipped — all three this time", again.duplicates == 3)

    section("Where it lands")

    var empty = Library()
    let fresh = PackageImport.plan(
        manifest, into: empty,
        destinations: [packaged.id: .newLanguage],
        mediaInPackage: reopened.mediaFiles
    )
    check("a language is made for it", fresh.profiles.count == 1)
    check("named as it was named", fresh.profiles.first?.name == "German")
    check("with a new identifier", fresh.profiles.first?.id != packaged.id)
    check("and everything filed under it",
          fresh.entries.allSatisfy { $0.profileID == fresh.profiles.first?.id })
    check("nothing is called a duplicate in an empty library", fresh.duplicates == 0)

    let skipped = PackageImport.plan(
        manifest, into: empty, destinations: [:], mediaInPackage: reopened.mediaFiles
    )
    check("a language nobody chose a place for is left out", skipped.isEmpty)

    let withoutMedia = PackageImport.plan(
        manifest, into: empty,
        destinations: [packaged.id: .newLanguage],
        mediaInPackage: []
    )
    check("a word whose photograph was not packed arrives without one",
          withoutMedia.entries.first { $0.term == "Haus" }?.picture == nil)
    check("and nothing is promised that is not there", withoutMedia.media.isEmpty)

    empty.upsert(LanguageProfile(name: "German", learningCode: "de", nativeCode: "en"))
    check("a language with the same pair is the suggestion",
          PackageImport.suggestedDestination(for: packaged, in: empty) != .newLanguage)
    let greekPackaged = LanguageProfile(name: "Greek", learningCode: "el", nativeCode: "en")
    check("one with no match is a new language",
          PackageImport.suggestedDestination(for: greekPackaged, in: empty) == .newLanguage)

    section("A package written by a later Words")

    var ahead = manifest
    ahead.format = WordsPackage.currentFormat + 1
    let aheadURL = folder.appending(path: "ahead.wordspack")
    let writer = try! ZipWriter(creating: aheadURL)
    try! writer.add(WordsPackage.manifestName, data: try! WordsPackage.encoder.encode(ahead))
    try! writer.finish()
    var explained = ""
    do { _ = try WordsPackage(reading: aheadURL) } catch { explained = error.localizedDescription }
    check("is refused", !explained.isEmpty)
    check("and says to update rather than blaming the file",
          explained.contains("newer version") && !explained.contains("damaged"))
}

/// A word the language already has is never replaced — but a package may fill
/// in what is empty on it. Everything here is the one rule said about a
/// different field.
func checkFillingIn() {
    section("Filling in a word already here")

    let day = moment(2026, 6, 1, 9)
    var ours = Library()
    let mine = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    ours.upsert(mine)
    let shelf = Deck(profileID: mine.id, name: "A1", createdAt: day)
    ours.upsert(shelf)

    // Nothing but the word and what it means.
    var bare = Entry(profileID: mine.id, deckID: shelf.id, term: "wiederholen", meaning: "to repeat",
                     note: "mine to keep", createdAt: day)
    bare.cards[0].scheduling.intervalDays = 47
    bare.cards[0].scheduling.dueDate = day.addingTimeInterval(86_400 * 47)
    // An example of its own, and no translation under it.
    let written = Entry(profileID: mine.id, term: "sagen", meaning: "to say",
                        example: "Ich sage es dir.", createdAt: day)
    // The same sentence the package carries, spelled differently.
    let echoed = Entry(profileID: mine.id, term: "hören", meaning: "to hear",
                       example: "Hören Sie das?", exampleTranslation: "Can you hear that?", createdAt: day)
    // A recording of its own already.
    let voiced = Entry(profileID: mine.id, term: "sehen", meaning: "to see",
                       audio: AudioClip(file: "Media/mine.m4a", source: .recorded), createdAt: day)
    for entry in [bare, written, echoed, voiced] { ours.upsert(entry) }

    let theirProfile = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "en")
    let source = EntrySource(label: "Friends S02E05 · 12:34", url: "https://example.com/watch?t=754")
    let sent = [
        Entry(profileID: theirProfile.id, term: "wiederholen", meaning: "to say once more",
              example: "Könnten Sie das wiederholen?", exampleTranslation: "Could you repeat that?",
              note: "theirs", audio: AudioClip(file: "Media/rep-word.m4a", source: .imported),
              exampleAudio: AudioClip(file: "Media/rep.m4a", source: .imported), source: source),
        Entry(profileID: theirProfile.id, term: "sagen", meaning: "to tell",
              example: "Sag es noch einmal.", exampleTranslation: "Say it again.",
              exampleAudio: AudioClip(file: "Media/sagen.m4a", source: .imported), source: source),
        // The same sentence, with the spacing and capitals of somebody else.
        Entry(profileID: theirProfile.id, term: "hören", meaning: "to listen",
              example: "  hören sie DAS?  ", exampleTranslation: "их перевод",
              exampleAudio: AudioClip(file: "Media/hoeren.m4a", source: .imported), source: source),
        Entry(profileID: theirProfile.id, term: "sehen", meaning: "to watch",
              audio: AudioClip(file: "Media/sehen.m4a", source: .imported), source: source)
    ]
    let manifest = PackageManifest(
        createdBy: "Words checks", includesProgress: false,
        profiles: [theirProfile], decks: [], entries: sent
    )
    let packed: Set<String> = ["Media/rep.m4a", "Media/rep-word.m4a", "Media/sagen.m4a",
                               "Media/hoeren.m4a", "Media/sehen.m4a"]

    var plan = PackageImport.plan(
        manifest, into: ours,
        destinations: [theirProfile.id: .existing(mine.id)],
        mediaInPackage: packed
    )

    check("a word already here is still not added again", plan.entries.isEmpty)
    check("and is still counted as one that was here", plan.duplicates == 4)

    let forBare = plan.updates.first { $0.id == bare.id }
    check("an empty example is filled from the package", forBare?.example == "Könnten Sie das wiederholen?")
    check("and its translation comes with it", forBare?.exampleTranslation == "Could you repeat that?")
    check("the voice saying that sentence comes too", forBare?.exampleAudio != nil)
    check("so does a recording of the word itself", forBare?.audio != nil)
    check("and where it was all picked up", forBare?.source?.label == "Friends S02E05 · 12:34")

    let forWritten = plan.updates.first { $0.id == written.id }
    check("a word with an example of its own is left entirely alone", forWritten == nil)

    let forEchoed = plan.updates.first { $0.id == echoed.id }
    check("the same sentence written differently keeps the learner's wording", forEchoed?.example == nil)
    check("but gains the voice that says it", forEchoed?.exampleAudio != nil)
    check("and the source, because something of the package's is now on the card",
          forEchoed?.source != nil)

    let forVoiced = plan.updates.first { $0.id == voiced.id }
    check("a word that already has a recording gains nothing", forVoiced == nil)
    check("and the recording it would have had is not promised a place",
          !plan.media.values.contains { $0.contains("sehen") } && plan.media["Media/sehen.m4a"] == nil)
    check("only the files actually being attached are", plan.media.count == 3)
    check("the one belonging to a sentence nobody took is not",
          plan.media["Media/sagen.m4a"] == nil)

    check("a package that only fills words in is still worth opening", !plan.isEmpty)

    section("What filling in may never touch")

    // The shape of the update is the guarantee: there is no field in it for a
    // meaning, a note, a deck or a card, so no import can reach them.
    var applied = ours
    for change in plan.updates {
        guard let index = applied.entries.firstIndex(where: { $0.id == change.id }) else { continue }
        if let example = change.example, applied.entries[index].example.isEmpty {
            applied.entries[index].example = example
            applied.entries[index].exampleTranslation = change.exampleTranslation ?? ""
        }
        if let clip = change.exampleAudio, applied.entries[index].exampleAudio == nil {
            applied.entries[index].exampleAudio = clip
        }
        if let clip = change.audio, applied.entries[index].audio == nil {
            applied.entries[index].audio = clip
        }
        if let source = change.source, applied.entries[index].source == nil {
            applied.entries[index].source = source
        }
    }

    let filledBare = applied.entry(id: bare.id)
    check("the meaning stays the learner's", filledBare?.meaning == "to repeat")
    check("so does the note", filledBare?.note == "mine to keep")
    check("and the deck it was filed in", filledBare?.deckID == shelf.id)
    check("the schedule is exactly the one it had",
          filledBare?.cards == bare.cards)
    check("a word that already had a recording still has its own",
          applied.entry(id: voiced.id)?.audio?.file == "Media/mine.m4a")
    check("and the one with its own example still reads its own",
          applied.entry(id: written.id)?.example == "Ich sage es dir.")
    check("with no translation put under it from somewhere else",
          applied.entry(id: written.id)?.exampleTranslation.isEmpty == true)

    let again = PackageImport.plan(
        manifest, into: applied,
        destinations: [theirProfile.id: .existing(mine.id)],
        mediaInPackage: packed
    )
    check("opening the same package a second time fills nothing in", again.updates.isEmpty)
    check("and asks for no files", again.media.isEmpty)
    check("so there is nothing left to do with it", again.isEmpty)

    section("A clip that was not packed")

    plan = PackageImport.plan(
        manifest, into: ours,
        destinations: [theirProfile.id: .existing(mine.id)],
        mediaInPackage: packed.subtracting(["Media/rep.m4a"])
    )
    let partial = plan.updates.first { $0.id == bare.id }
    check("the sentence still arrives", partial?.example == "Könnten Sie das wiederholen?")
    check("without a voice that is not in the package", partial?.exampleAudio == nil)
    check("and nothing is promised for it", plan.media["Media/rep.m4a"] == nil)

    section("One file, two words")

    var pair = Library()
    pair.upsert(mine)
    let first = Entry(profileID: mine.id, term: "eins", meaning: "one", createdAt: day)
    let second = Entry(profileID: mine.id, term: "zwei", meaning: "two", createdAt: day)
    pair.upsert(first)
    pair.upsert(second)

    let shared = AudioClip(file: "Media/both.m4a", source: .imported)
    let twice = PackageManifest(
        createdBy: "Words checks", includesProgress: false,
        profiles: [theirProfile], decks: [],
        entries: [
            Entry(profileID: theirProfile.id, term: "eins", meaning: "one", audio: shared),
            Entry(profileID: theirProfile.id, term: "zwei", meaning: "two", audio: shared)
        ]
    )
    let both = PackageImport.plan(
        twice, into: pair,
        destinations: [theirProfile.id: .existing(mine.id)],
        mediaInPackage: ["Media/both.m4a"]
    )
    check("two words sharing one recording fill in from it", both.updates.count == 2)
    check("and it is written once, under one name", both.media.count == 1)
    check("which both of them point at",
          Set(both.updates.compactMap { $0.audio?.file }).count == 1)
}

/// A package holds at most 65,534 files and 4 GB; past that the export is
/// refused before anything on disk is touched.
func checkZipLimits() {
    section("Limits of a package")

    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "words-ziplimits-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let full = folder.appending(path: "full.zip")
    let writer = try! ZipWriter(creating: full)
    for i in 0 ..< ZipWriter.maxEntries {
        try! writer.add("f\(i)", data: Data([1]), deflate: false)
    }
    var refused: ZipWriter.Failure?
    do { try writer.add("one-too-many", data: Data([1]), deflate: false) }
    catch let failure as ZipWriter.Failure { refused = failure } catch {}
    check("the 65,535th file is refused", refused == .tooManyFiles(65_535))
    try! writer.finish()
    let archive = try? ZipArchive(url: full)
    check("and the refusal wrote nothing", archive?.entries.count == 65_534 && archive?.contains("f65533") == true)
    check("the message gives the limit", ZipWriter.Failure.tooManyFiles(70_000).errorDescription?.contains("65,534") == true)

    let url = folder.appending(path: "old.wordspack")
    let day = moment(2026, 5, 4, 10)
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    var plan = ExportPlan()
    plan.profiles = [profile]
    plan.entries = [Entry(profileID: profile.id, deckID: nil, term: "Haus", meaning: "house", createdAt: day)]
    plan.mediaFiles = (0 ..< 65_533).map { "Media/\($0).m4a" }
    try! Data("old".utf8).write(to: url)
    var thrown: ZipWriter.Failure?
    do { try WordsPackage.write(plan, to: url, appVersion: "test", mediaURL: { folder.appending(path: $0) }) }
    catch let failure as ZipWriter.Failure { thrown = failure } catch {}
    check("too many media files are refused", thrown == .tooManyFiles(65_535))
    check("and the old file is still there", (try? Data(contentsOf: url)) == Data("old".utf8))

    plan.mediaFiles = []
    plan.mediaBytes = 5_000_000_000
    thrown = nil
    do { try WordsPackage.write(plan, to: url, appVersion: "test", mediaURL: { folder.appending(path: $0) }) }
    catch let failure as ZipWriter.Failure { thrown = failure } catch {}
    check("more than 4 GB is refused", thrown == .tooLarge)
    check("with the old file untouched", (try? Data(contentsOf: url)) == Data("old".utf8))

    let small = folder.appending(path: "small.zip")
    let tiny = try! ZipWriter(creating: small, maxBytes: 100)
    thrown = nil
    do { try tiny.add("big", data: Data(count: 200), deflate: false) }
    catch let failure as ZipWriter.Failure { thrown = failure } catch {}
    check("a file over the size limit is refused", thrown == .tooLarge)
    tiny.abandon()
    check("an abandoned archive leaves no file", !FileManager.default.fileExists(atPath: small.path))
}

/// A word with no meaning, or a meaning that is only spaces, cannot be made
/// from anything else in the app, so a package does not get to make one.
func checkIncompletePackage() {
    section("Words in a package with nothing on the back")

    let theirs = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    let words = [
        Entry(profileID: theirs.id, term: "Haus", meaning: "house"),
        Entry(profileID: theirs.id, term: "Brot", meaning: ""),
        Entry(profileID: theirs.id, term: "Milch", meaning: "   "),
        Entry(profileID: theirs.id, term: "  ", meaning: "water")
    ]
    let brot = words[1]
    let review = ReviewRecord(
        profileID: theirs.id, entryID: brot.id, cardID: brot.cards[0].id,
        reviewedAt: moment(2026, 6, 1), grade: .good, stageBefore: .review, stageAfter: .review,
        intervalBeforeDays: 5, intervalAfterDays: 12, dueAfter: moment(2026, 6, 13)
    )
    let manifest = PackageManifest(
        createdBy: "Words checks", includesProgress: true,
        profiles: [theirs], decks: [], entries: words, reviews: [review]
    )
    let plan = PackageImport.plan(
        manifest, into: Library(), destinations: [theirs.id: .newLanguage], mediaInPackage: []
    )
    check("only the complete word comes in", plan.entries.map(\.term) == ["Haus"])
    check("the others are counted", plan.incomplete == 3)
    check("and their answers stay behind", plan.reviews.isEmpty)

    var mine = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    mine.upsert(profile)
    mine.upsert(Entry(profileID: profile.id, term: "Brot", meaning: "bread"))
    let fill = PackageManifest(
        createdBy: "Words checks", includesProgress: false,
        profiles: [theirs], decks: [],
        entries: [Entry(profileID: theirs.id, term: "Brot", meaning: "", example: "Das Brot ist frisch.")]
    )
    let filled = PackageImport.plan(
        fill, into: mine, destinations: [theirs.id: .existing(profile.id)], mediaInPackage: []
    )
    check("a copy of a word already here still fills it in",
          filled.duplicates == 1 && filled.incomplete == 0 && filled.updates.count == 1)
}

/// Two languages under one identifier cannot be told apart once the words
/// point at it, so such a package is refused rather than mended.
func checkPackageProfileIDs() async {
    section("A package with two languages under one identifier")

    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "words-profileids-\(UUID().uuidString)")
    try! fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: root) }

    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    var twin = german
    twin.learningCode = "fr"
    let manifest = PackageManifest(
        createdBy: "Words checks", includesProgress: false,
        profiles: [german, twin], decks: [],
        entries: [Entry(profileID: german.id, term: "Haus", meaning: "house")]
    )
    let pack = root.appending(path: "twin.wordspack")
    let writer = try! ZipWriter(creating: pack)
    try! writer.add(WordsPackage.manifestName, data: try! WordsPackage.encoder.encode(manifest))
    try! writer.finish()

    var said = ""
    do { _ = try WordsPackage(reading: pack) }
    catch let failure as WordsPackage.Failure {
        if case .damaged = failure { said = failure.errorDescription ?? "" }
    } catch {}
    check("is refused as damaged", said.contains("share one identifier"))

    let inbox = root.appending(path: "Inbox", directoryHint: .isDirectory)
    try! fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
    let name = "A-\(UUID().uuidString).wordspack"
    deliver(pack, to: inbox, as: name)
    let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: root.appending(path: "Library.json")))
    await store.load()
    await store.watchInbox(inbox)
    check("the bridge sets it aside in Failed",
          fileManager.fileExists(atPath: inbox.appending(path: "Failed/\(name)").path))
    check("with nothing of it in the library", store.library.entries.isEmpty)
    check("and Home told", store.inboxFailure != nil)
}

/// A tick changed while a package is being written must not end the write
/// (A-040).
func checkExportWhileWriting() async {
    section("Export while a package is being written")

    let model = ExportModel()
    var release: CheckedContinuation<Void, Never>?
    var started = 0

    // A write that stays in flight until the check lets it go.
    let first = Task { @MainActor in
        await model.perform(words: 12, name: "A.wordspack") {
            started += 1
            await withCheckedContinuation { release = $0 }
            return ["Media/gone.jpg"]
        }
    }
    while release == nil { await Task.yield() }

    check("the model says it is writing", model.state == .writing)
    model.reset()
    check("a tick changed meanwhile does not end the writing", model.state == .writing)

    let second = await model.perform(words: 3, name: "B.wordspack") {
        started += 1
        return []
    }
    check("a second write is turned away while the first is going", !second && started == 1)
    check("and the first is still the one in flight", model.state == .writing)

    release?.resume()
    let wasStarted = await first.value
    check("the first write finishes and records its own result",
          wasStarted && model.state == .written(name: "A.wordspack", words: 12, missing: 1))

    model.reset()
    check("after the result, the next tick goes back to choosing", model.state == .choosing)

    let failing = await model.perform(words: 1, name: "C.wordspack") {
        struct Broken: LocalizedError { var errorDescription: String? { "disk full" } }
        throw Broken()
    }
    check("a write can follow once the last has finished", failing && model.state == .failed("disk full"))
    model.reset()
    check("a failure is cleared the same way", model.state == .choosing)
}

/// What is the same word and the same deck (A-006, A-018, A-021): case and
/// width do not tell spellings apart, accents do.
func checkSameness() {
    section("Same word, same deck")

    check("case is no difference", Sameness.isSameWord("Café", "cAFÉ"))
    check("nor is width", Sameness.isSameWord("ＡＢＣ", "abc"))
    check("nor the spaces round it", Sameness.isSameWord("  Haus ", "haus"))
    check("an accent made of two scalars is the one made of one",
          Sameness.isSameWord("Cafe\u{301}", "Caf\u{E9}"))
    check("Café is not Cafe", !Sameness.isSameWord("Café", "Cafe"))
    check("schon is not schön", !Sameness.isSameWord("schon", "schön"))
    check("año is not ano", !Sameness.isSameWord("año", "ano"))
    check("decks follow the same rule", Sameness.isSameDeck("severance", "Severance")
          && !Sameness.isSameDeck("Café", "Cafe"))

    let day = moment(2026, 6, 1, 9)
    var ours = Library()
    let mine = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    ours.upsert(mine)
    let shelf = Deck(profileID: mine.id, name: "Severance", createdAt: day)
    let cafes = Deck(profileID: mine.id, name: "Café", createdAt: day)
    ours.upsert(shelf)
    ours.upsert(cafes)
    let schon = Entry(profileID: mine.id, deckID: shelf.id, term: "schon", meaning: "already", createdAt: day)
    ours.upsert(schon)

    let theirs = LanguageProfile(name: "Deutsch", learningCode: "de", nativeCode: "en")
    let upper = Deck(profileID: theirs.id, name: "SEVERANCE")
    let bare = Deck(profileID: theirs.id, name: "Cafe")
    let sent = [
        Entry(profileID: theirs.id, term: "schön", meaning: "beautiful",
              example: "Das Wetter ist schön.", exampleTranslation: "The weather is nice.",
              audio: AudioClip(file: "Media/schoen.m4a", source: .imported)),
        Entry(profileID: theirs.id, term: "SCHON", meaning: "already",
              example: "Ich bin schon da.", exampleTranslation: "I am here already.")
    ]
    let manifest = PackageManifest(createdBy: "Words checks", includesProgress: false,
                                   profiles: [theirs], decks: [upper, bare], entries: sent)
    let plan = PackageImport.plan(manifest, into: ours, destinations: [theirs.id: .existing(mine.id)],
                                  mediaInPackage: ["Media/schoen.m4a"])
    check("schön is added next to schon", plan.entries.map(\.term) == ["schön"])
    check("SCHON is the duplicate", plan.duplicates == 1)
    check("only SCHON fills schon in, with its own example",
          plan.updates.count == 1 && plan.updates.first?.id == schon.id
              && plan.updates.first?.example == "Ich bin schon da." && plan.updates.first?.audio == nil)
    check("a deck named in other capitals is the deck", plan.decks.allSatisfy { $0.name != "SEVERANCE" })
    check("a deck named without the accent is another deck", plan.decks.contains { $0.name == "Cafe" })

    var library = ours
    let cafe = Entry(profileID: mine.id, deckID: shelf.id, term: "Café", meaning: "cafe", createdAt: day)
    library.upsert(cafe)
    let wrongDeck = BrowserRemoval(items: [.init(learningCode: "de", nativeCode: "en", deck: "severance", term: "CAFÉ")])
    check("a request for CAFÉ in 'severance' finds the Severance deck and the word",
          wrongDeck.apply(to: &library) == 1 && !library.entries.contains { $0.id == cafe.id })
    library.upsert(cafe)
    library.upsert(schon)
    let accent = BrowserRemoval(items: [.init(learningCode: "de", nativeCode: "en", deck: "Severance", term: "schön")])
    check("a request for schön does not take schon", accent.apply(to: &library) == 0
          && library.entries.contains { $0.id == schon.id })
}

/// A-020: a zip is read only if what comes out is what went in.
func checkZipReading() {
    section("Reading a zip")

    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "words-zipread-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let plain = Data("a stored entry with a known sentence in it".utf8)
    let text = Data(String(repeating: "the same line over and over\n", count: 200).utf8)
    let url = folder.appending(path: "good.zip")
    let writer = try! ZipWriter(creating: url)
    try! writer.add("plain.txt", data: plain, deflate: false)
    try! writer.add("text.txt", data: text)
    try! writer.finish()
    let good = try! Data(contentsOf: url)
    let archive = try? ZipArchive(data: good)
    check("a whole zip reads back what was put in", (try? archive?.read("plain.txt")) == plain && (try? archive?.read("text.txt")) == text)

    // One byte of the stored entry changed, the directory untouched.
    var bent = good
    let at = bent.range(of: Data("known".utf8))!.lowerBound
    bent[at] = bent[at] ^ 0x01
    let bentArchive = try? ZipArchive(data: bent)
    var message = ""
    do { _ = try bentArchive?.read("plain.txt") } catch { message = error.localizedDescription }
    check("a damaged byte is refused, with a reason", bentArchive != nil && message.contains("checksum"))
    check("and the other entry is still fine", (try? bentArchive?.read("text.txt")) == text)

    // The directory of the deflated entry claims 512 MB from a few hundred bytes.
    var lying = good
    let signature = Data([0x50, 0x4B, 0x01, 0x02])
    var from = lying.startIndex
    var claimed = false
    while let found = lying.range(of: signature, in: from ..< lying.endIndex) {
        let nameStart = found.lowerBound + 46
        if lying[nameStart ..< nameStart + 8] == Data("text.txt".utf8) {
            let size = UInt32(512 * 1024 * 1024)
            for byte in 0 ..< 4 { lying[found.lowerBound + 24 + byte] = UInt8(size >> (8 * UInt32(byte)) & 0xFF) }
            claimed = true
        }
        from = found.upperBound
    }
    let lyingArchive = try? ZipArchive(data: lying)
    message = ""
    do { _ = try lyingArchive?.read("text.txt") } catch { message = error.localizedDescription }
    check("a size no deflate data could grow to is refused before anything is allocated",
          claimed && lyingArchive != nil && message.contains("larger"))
    check("while a real entry far larger than its bytes still reads",
          (try? ZipArchive(data: good).read("text.txt").count) == text.count && text.count > 100 * 40)
}

/// A-023: an export that fails leaves what was there before, and one that
/// succeeds replaces it whole.
func checkExportReplacing() {
    section("Export: replacing a file")

    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "words-replace-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    var plan = ExportPlan()
    plan.profiles = [profile]
    plan.entries = [Entry(profileID: profile.id, deckID: nil, term: "Haus", meaning: "house")]
    func leftovers() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".partial") }
    }

    let url = folder.appending(path: "backup.wordspack")
    try! Data("previous backup".utf8).write(to: url)
    _ = try? WordsPackage.write(plan, to: url, appVersion: "test", mediaURL: { folder.appending(path: $0) })
    let replaced = try? ZipArchive(url: url)
    check("a good export replaces the old file whole", replaced?.contains("words.json") == true)
    check("and leaves no half-written file beside it", leftovers().isEmpty)

    // A failure after the archive is whole: the place is a folder with
    // something in it, which no file can take the place of.
    let blocked = folder.appending(path: "blocked.wordspack", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
    try! Data("keep".utf8).write(to: blocked.appending(path: "inside.txt"))
    var threw = false
    do { _ = try WordsPackage.write(plan, to: blocked, appVersion: "test", mediaURL: { folder.appending(path: $0) }) }
    catch { threw = true }
    check("an export that cannot be put in place says so", threw)
    check("what was there is untouched", (try? Data(contentsOf: blocked.appending(path: "inside.txt"))) == Data("keep".utf8))
    check("and nothing half-written is left", leftovers().isEmpty)

    // A failure while writing: a file the archive cannot take.
    plan.mediaFiles = (0 ..< 65_533).map { "Media/\($0).m4a" }
    try! Data("previous backup".utf8).write(to: url)
    var refused = false
    do { _ = try WordsPackage.write(plan, to: url, appVersion: "test", mediaURL: { folder.appending(path: $0) }) }
    catch { refused = true }
    check("too many files are turned away", refused)
    check("the previous backup is as it was", (try? Data(contentsOf: url)) == Data("previous backup".utf8))
}

/// What the Export screen offers to tick, what a tick does, what the file is
/// called, and that drawing the screen again does not plan again (A-041).
func checkExportModel() {
    section("The Export screen's choices")

    var library = Library()
    let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    let french = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en")
    library.upsert(german)
    library.upsert(french)
    let germany = Deck(profileID: german.id, name: "Germany", createdAt: moment(2026, 1, 1))
    let a1 = Deck(profileID: german.id, name: "A1", parentID: germany.id, createdAt: moment(2026, 1, 2))
    let a2 = Deck(profileID: german.id, name: "A2", parentID: germany.id, createdAt: moment(2026, 1, 3))
    let travel = Deck(profileID: german.id, name: "Travel", createdAt: moment(2026, 1, 4))
    let paris = Deck(profileID: french.id, name: "Paris", createdAt: moment(2026, 1, 5))
    for deck in [travel, a2, germany, a1, paris] { library.upsert(deck) }

    func add(_ term: String, _ profile: LanguageProfile, _ deck: Deck?) {
        library.upsert(Entry(profileID: profile.id, deckID: deck?.id, term: term, meaning: term, createdAt: moment(2026, 2, 1)))
    }
    add("Haus", german, germany); add("Baum", german, a1); add("Buch", german, a1); add("Zug", german, a2)
    add("Koffer", german, travel); add("lose", german, nil); add("auch lose", german, nil)
    add("rue", french, paris)

    // The tree, in the order the sidebar shows it.
    check("a language lists its decks, each followed by the decks inside it",
          ExportModel.nodes(for: german.id, in: library) == [.deck(germany.id), .deck(a1.id), .deck(a2.id), .deck(travel.id), .unfiled(german.id)])
    check("words in no deck are offered only when there are some",
          ExportModel.nodes(for: french.id, in: library) == [.deck(paris.id)])
    check("a language with nothing in it offers nothing",
          ExportModel.nodes(for: UUID(), in: library).isEmpty)

    let model = ExportModel()
    let nodes = ExportModel.nodes(for: german.id, in: library)
    check("nothing ticked reads as none", model.tick(of: nodes) == .none)
    check("and a language with nothing to tick reads as none too", model.tick(of: []) == .none)

    model.set(.deck(travel.id), to: true, in: library)
    check("one deck ticked reads as some", model.tick(of: nodes) == .some)
    model.set(.deck(germany.id), to: true, in: library)
    check("ticking a deck ticks the decks inside it",
          model.selection.contains(.deck(a1.id)) && model.selection.contains(.deck(a2.id)))
    check("a subdeck's tick does not tick its neighbour",
          { let other = ExportModel(); other.set(.deck(a1.id), to: true, in: library)
            return other.selection.contains(.deck(a1.id)) && !other.selection.contains(.deck(a2.id)) && !other.selection.contains(.deck(germany.id)) }())
    model.set(.unfiled(german.id), to: true, in: library)
    check("every node ticked reads as all", model.tick(of: nodes) == .all)
    model.set(.deck(germany.id), to: false, in: library)
    check("unticking a deck lets the decks inside it go",
          !model.selection.contains(.deck(a1.id)) && !model.selection.contains(.deck(a2.id)) && model.selection.contains(.deck(travel.id)))
    check("and leaves the language ticked in part", model.tick(of: nodes) == .some)

    // What the file is called.
    func name(_ build: (ExportModel) -> Void) -> String {
        let model = ExportModel()
        build(model)
        return model.suggestedName(for: model.plan(for: library) { _ in URL(fileURLWithPath: "/nonexistent") }, in: library)
    }
    check("one deck alone arrives under its own name", name { $0.set(.deck(travel.id), to: true, in: library) } == "Travel")
    check("a deck with the decks inside it is still that deck", name { $0.set(.deck(germany.id), to: true, in: library) } == "Germany")
    check("a deck and the odd words in no deck is the language",
          name { $0.set(.deck(travel.id), to: true, in: library); $0.set(.unfiled(german.id), to: true, in: library) } == "German")
    check("two decks at the top are the language",
          name { $0.set(.deck(travel.id), to: true, in: library); $0.set(.deck(germany.id), to: true, in: library) } == "German")
    check("a subdeck on its own is named for itself", name { $0.set(.deck(a1.id), to: true, in: library) } == "A1")
    check("two languages are the library",
          name { $0.set(.deck(travel.id), to: true, in: library); $0.set(.deck(paris.id), to: true, in: library) } == "Words Library")
    check("nothing chosen is the library too", name { _ in } == "Words Library")

    // The numbers beside the rows.
    let overview = ExportModel.overview(of: library)
    check("a language's words are all of its words", overview.words[german.id] == 7 && overview.words[french.id] == 1)
    check("a deck's words are its own, not its subdecks'",
          overview.inDeck[germany.id] == 1 && overview.inDeck[a1.id] == 2 && overview.inDeck[a2.id] == 1 && overview.inDeck[travel.id] == 1)
    check("the words in no deck are counted by language", overview.unfiled[german.id] == 2 && overview.unfiled[french.id] == nil)
    check("they are the counts the screen used to make row by row",
          library.decks.allSatisfy { deck in overview.inDeck[deck.id, default: 0] == library.entries.count { $0.deckID == deck.id } }
            && [german, french].allSatisfy { overview.words[$0.id, default: 0] == library.entries(in: $0.id).count })

    // Drawing the screen again.
    let drawn = ExportModel()
    drawn.set(.deck(travel.id), to: true, in: library)
    var asked = 0
    let media: (String) -> URL = { _ in asked += 1; return URL(fileURLWithPath: "/nonexistent") }
    let first = drawn.plan(for: library, revision: 4, mediaURL: media)
    _ = drawn.plan(for: library, revision: 4, mediaURL: media)
    _ = drawn.overview(of: library, revision: 4)
    _ = drawn.overview(of: library, revision: 4)
    check("drawing the screen again plans nothing again", drawn.planComputations == 1 && drawn.overviewComputations == 1)
    check("and the plan is the one made directly", first.wordCount == 1 && first.wordCount == drawn.plan(for: library, mediaURL: media).wordCount)
    drawn.set(.deck(paris.id), to: true, in: library)
    _ = drawn.plan(for: library, revision: 4, mediaURL: media)
    check("a tick plans again", drawn.planComputations == 2)
    _ = drawn.plan(for: library, revision: 5, mediaURL: media)
    _ = drawn.overview(of: library, revision: 5)
    check("so does a change to the library", drawn.planComputations == 3 && drawn.overviewComputations == 2)

    section("Export: the two paths (Д-006)")

    let paths = ExportModel()
    paths.set(.deck(travel.id), to: true, in: library)
    let shared = paths.plan(.share, for: library, revision: 1, mediaURL: media)
    let backedUp = paths.plan(.backUp, for: library, revision: 1, mediaURL: media)
    check("Share Decks takes what is ticked", shared.wordCount == 1)
    check("and leaves the schedule behind unless asked", !shared.includesProgress)
    check("Back Up Library takes the whole library whatever is ticked",
          backedUp.wordCount == library.entries.count)
    check("with the progress", backedUp.includesProgress)
    check("and leaves the ticks as they were", paths.selection.contains(.deck(travel.id)) && paths.selection.nodes.count == 1)
    check("Share Decks is where a first visit starts", ExportModel.Path.allCases.first == .share)

    let named = ExportModel.backupName(on: Date(timeIntervalSince1970: 1_796_558_400)) // 2026-12-06, noon UTC
    check("a backup is named for its day", named.contains("2026-12-06"))
}
