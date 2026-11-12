import Foundation

/// The first launch: which languages the introduction creates, and the one
/// card it shows. Nothing here needs a window.
func checkIntro() async {
    section("Intro — the meanings language comes from the Mac")

    check("a Russian Mac offers Russian", FirstLaunch.defaultMeaningsCode(systemLanguage: "ru") == "ru")
    check("an English Mac offers English", FirstLaunch.defaultMeaningsCode(systemLanguage: "en") == "en")
    check("a Georgian Mac offers Georgian", FirstLaunch.defaultMeaningsCode(systemLanguage: "ka") == "ka")
    check("no language falls back to English", FirstLaunch.defaultMeaningsCode(systemLanguage: nil) == "en")
    check("a language outside the catalogue falls back to English",
          FirstLaunch.defaultMeaningsCode(systemLanguage: "xx") == "en")

    section("Intro — the first language")

    let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "words-intro-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // English Mac, English to learn: en → en.
    let englishURL = root.appending(path: "English.json")
    let english = LibraryStore(persistence: FileLibraryPersistence(fileURL: englishURL))
    await english.load()
    let same = english.startFirstLanguage(IntroResult(
        learning: .known("en"),
        meaningsCode: FirstLaunch.defaultMeaningsCode(systemLanguage: "en")
    ))
    check("an English Mac learning English makes one profile", english.library.profiles.count == 1)
    check("it is en → en", same.learningCode == "en" && same.nativeCode == "en")
    check("it is named after the language", same.name == LanguageCatalog.name(for: "en"))
    check("it has no words", english.library.entries.isEmpty)
    check("and no decks", english.library.decks.isEmpty)

    await english.saveNow()
    let again = LibraryStore(persistence: FileLibraryPersistence(fileURL: englishURL))
    await again.load()
    check("en → en survives a restart",
          again.library.profiles.first.map { $0.learningCode == "en" && $0.nativeCode == "en" } == true)

    // Russian Mac, German to learn.
    let russianURL = root.appending(path: "Russian.json")
    let russian = LibraryStore(persistence: FileLibraryPersistence(fileURL: russianURL))
    await russian.load()
    let german = russian.startFirstLanguage(IntroResult(learning: .known("de"), meaningsCode: "ru"))
    check("German with Russian meanings is de → ru", german.learningCode == "de" && german.nativeCode == "ru")
    check("the flag is the language's", german.flag == LanguageCatalog.defaultFlag(for: "de"))

    // A language nobody has heard of.
    let madeURL = root.appending(path: "Made.json")
    let made = LibraryStore(persistence: FileLibraryPersistence(fileURL: madeURL))
    await made.load()
    let sindarin = made.startFirstLanguage(IntroResult(learning: .invented(name: "Sindarin", flag: "🧝"), meaningsCode: "ru"))
    check("an invented language is registered", made.library.customLanguages.count == 1)
    check("the profile learns it", sindarin.learningCode == made.library.customLanguages.first?.id)
    check("and explains it in the meanings language", sindarin.nativeCode == "ru")
    check("with its flag", sindarin.flag == "🧝")

    section("Intro — the live card")

    check("every catalogue language has a row",
          LanguageCatalog.codes.allSatisfy { FirstCardText.table[$0] != nil })
    check("and the table has no others", Set(FirstCardText.table.keys) == Set(LanguageCatalog.codes))
    check("no row has an empty field", FirstCardText.table.values.allSatisfy {
        !$0.term.isEmpty && !$0.transcription.isEmpty && !$0.example.isEmpty && !$0.note.isEmpty && !$0.definition.isEmpty
    })
    check("gender is set exactly for the languages that have gender rules",
          Set(FirstCardText.table.filter { $0.value.gender != nil }.keys) == Set(LanguageGenders.ruledCodes))

    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")
    let card = FirstLaunch.sampleEntry(learning: "de", meanings: "ru", profileID: profile.id)
    check("German for a Russian has a card", card != nil)
    check("the word is Wort", card?.term == "Wort")
    check("neuter", card?.gender == .neuter)
    check("its meaning is the Russian word", card?.meaning == "слово")
    check("the example is German", card?.example == FirstCardText.table["de"]?.example)
    check("its translation is the Russian example", card?.exampleTranslation == FirstCardText.table["ru"]?.example)
    check("the note is Russian", card?.note == FirstCardText.table["ru"]?.note)
    check("it names Words as the source", card?.source?.label == "Words")
    check("it reads as die/der/das Wort", card?.displayTerm(in: profile) == "das Wort")

    let alone = FirstLaunch.sampleEntry(learning: "en", meanings: "en", profileID: UUID())
    check("English in English is explained by a definition", alone?.meaning == FirstCardText.table["en"]?.definition)
    check("and has no translation of its example", alone?.exampleTranslation.isEmpty == true)

    check("Georgian, which has no voice, still gets a card",
          FirstLaunch.sampleEntry(learning: "ka", meanings: "en", profileID: UUID()) != nil)
    check("a language somebody made up gets none",
          FirstLaunch.sampleEntry(learning: sindarin.learningCode, meanings: "en", profileID: UUID()) == nil)

    section("Intro — the farewell")

    check("with an AI ready Wordy is ready",
          FirstLaunch.farewell(aiReady: true).title == "I’m ready when you are.")
    check("without one Wordy offers to set up",
          FirstLaunch.farewell(aiReady: false).title == "Let’s get you set up.")
}
