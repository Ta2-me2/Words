import Foundation

/// The String Catalog behind the interface (stage 25a).
///
/// run.sh compiles Words/Resources/Localizable.xcstrings next to the binary,
/// so `String(localized:)` here reads the same catalog the app ships: these
/// checks see the plural forms, not just the keys.
func checkStringCatalog() {
    section("The interface text comes from the String Catalog")

    check("the compiled catalog is found next to the checks",
          Bundle.main.path(forResource: "Localizable", ofType: "stringsdict", inDirectory: nil, forLocalization: "en") != nil)

    check("one review is singular", String(localized: "\(1) reviews") == "1 review")
    check("two reviews are plural", String(localized: "\(2) reviews") == "2 reviews")
    check("no review is plural", String(localized: "\(0) reviews") == "0 reviews")
    check("a plural inside a sentence keeps the rest of it",
          String(localized: "It holds \(1) words, with \("2 recordings").") == "It holds 1 word, with 2 recordings.")
    check("and is plural from two on",
          String(localized: "It holds \(5) words, with \("1 picture").") == "It holds 5 words, with 1 picture.")
    check("a subdeck of one goes in the singular",
          String(localized: "Its \(1) subdecks go with it.") == "Its 1 subdeck goes with it.")
    check("a button counts its words",
          String(localized: "Delete Deck and \(1) Words") == "Delete Deck and 1 Word"
          && String(localized: "Delete Subdeck and \(3) Words") == "Delete Subdeck and 3 Words")

    section("Counted text in the views takes its singular from the catalog (stage 25a2)")

    check("Added %lld Words, one",
          String(localized: "Added \(1) Words") == "Added 1 Word")
    check("Added %lld Words, many",
          String(localized: "Added \(3) Words") == "Added 3 Words")
    check("Filled In %lld Words, one",
          String(localized: "Filled In \(1) Words") == "Filled In 1 Word")
    check("Filled In %lld Words, many",
          String(localized: "Filled In \(3) Words") == "Filled In 3 Words")
    check("%lld words · written by %@ on %@, one",
          String(localized: "\(1) words · written by \("Spanish") on \("Verbs")") == "1 word · written by Spanish on Verbs")
    check("%lld words · written by %@ on %@, many",
          String(localized: "\(3) words · written by \("Spanish") on \("Verbs")") == "3 words · written by Spanish on Verbs")
    check("%@ · %lld words, one",
          String(localized: "\("Spanish") · \(1) words") == "Spanish · 1 word")
    check("%@ · %lld words, many",
          String(localized: "\("Spanish") · \(3) words") == "Spanish · 3 words")
    check("%lld Words to Fill In, one",
          String(localized: "\(1) Words to Fill In") == "1 Word to Fill In")
    check("%lld Words to Fill In, many",
          String(localized: "\(3) Words to Fill In") == "3 Words to Fill In")
    check("No new words: you have every one of these already. %lld of them are missing an example or a recording that this package can fill in, and nothing you have studied changes., one",
          String(localized: "No new words: you have every one of these already. \(1) of them are missing an example or a recording that this package can fill in, and nothing you have studied changes.") == "No new words: you have every one of these already. One of them is missing an example or a recording that this package can fill in, and nothing you have studied changes.")
    check("No new words: you have every one of these already. %lld of them are missing an example or a recording that this package can fill in, and nothing you have studied changes., many",
          String(localized: "No new words: you have every one of these already. \(3) of them are missing an example or a recording that this package can fill in, and nothing you have studied changes.") == "No new words: you have every one of these already. 3 of them are missing an example or a recording that this package can fill in, and nothing you have studied changes.")
    check("Add %lld Words, one",
          String(localized: "Add \(1) Words") == "Add 1 Word")
    check("Add %lld Words, many",
          String(localized: "Add \(3) Words") == "Add 3 Words")
    check("Fill In %lld Words, one",
          String(localized: "Fill In \(1) Words") == "Fill In 1 Word")
    check("Fill In %lld Words, many",
          String(localized: "Fill In \(3) Words") == "Fill In 3 Words")
    check("%lld words, one",
          String(localized: "\(1) words") == "1 word")
    check("%lld words, many",
          String(localized: "\(3) words") == "3 words")
    check("%lld decks, one",
          String(localized: "\(1) decks") == "1 deck")
    check("%lld decks, many",
          String(localized: "\(3) decks") == "3 decks")
    check("Added %lld words., one",
          String(localized: "Added \(1) words.") == "Added 1 word.")
    check("Added %lld words., many",
          String(localized: "Added \(3) words.") == "Added 3 words.")
    check("Added %lld words to %@., one",
          String(localized: "Added \(1) words to \("Spanish").") == "Added 1 word to Spanish.")
    check("Added %lld words to %@., many",
          String(localized: "Added \(3) words to \("Spanish").") == "Added 3 words to Spanish.")
    check("%lld words you already had gained an example or a recording; what you had studied is untouched., one",
          String(localized: "\(1) words you already had gained an example or a recording; what you had studied is untouched.") == "1 word you already had gained an example or a recording; what you had studied is untouched.")
    check("%lld words you already had gained an example or a recording; what you had studied is untouched., many",
          String(localized: "\(3) words you already had gained an example or a recording; what you had studied is untouched.") == "3 words you already had gained an example or a recording; what you had studied is untouched.")
    check("%lld were already in your library., one",
          String(localized: "\(1) were already in your library.") == "1 was already in your library.")
    check("%lld were already in your library., many",
          String(localized: "\(3) were already in your library.") == "3 were already in your library.")
    check("%@ writes an example and its translation for the %lld words here that have none, one",
          String(localized: "\("Spanish") writes an example and its translation for the \(1) words here that have none") == "Spanish writes an example and its translation for the 1 word here that has none")
    check("%@ writes an example and its translation for the %lld words here that have none, many",
          String(localized: "\("Spanish") writes an example and its translation for the \(3) words here that have none") == "Spanish writes an example and its translation for the 3 words here that have none")
    check("Write Examples for %lld Words…, one",
          String(localized: "Write Examples for \(1) Words…") == "Write an Example…")
    check("Write Examples for %lld Words…, many",
          String(localized: "Write Examples for \(3) Words…") == "Write Examples for 3 Words…")
    check("Start %lld Words Again, one",
          String(localized: "Start \(1) Words Again") == "Start This Word Again")
    check("Start %lld Words Again, many",
          String(localized: "Start \(3) Words Again") == "Start 3 Words Again")
    check("Delete %lld Words, one",
          String(localized: "Delete \(1) Words") == "Delete Word")
    check("Delete %lld Words, many",
          String(localized: "Delete \(3) Words") == "Delete 3 Words")
    check("Imported %lld Words, one",
          String(localized: "Imported \(1) Words") == "Imported 1 Word")
    check("Imported %lld Words, many",
          String(localized: "Imported \(3) Words") == "Imported 3 Words")
    check("They are in “%@” and %lld subdecks inside it., one",
          String(localized: "They are in “\("Spanish")” and \(1) subdecks inside it.") == "They are in “Spanish” and one subdeck inside it.")
    check("They are in “%@” and %lld subdecks inside it., many",
          String(localized: "They are in “\("Spanish")” and \(3) subdecks inside it.") == "They are in “Spanish” and 3 subdecks inside it.")
    check("Import %lld Words, one",
          String(localized: "Import \(1) Words") == "Import 1 Word")
    check("Import %lld Words, many",
          String(localized: "Import \(3) Words") == "Import 3 Words")
    check("%lld new words, one",
          String(localized: "\(1) new words") == "1 new word")
    check("%lld new words, many",
          String(localized: "\(3) new words") == "3 new words")
    check("%lld days, one",
          String(localized: "\(1) days") == "1 day")
    check("%lld days, many",
          String(localized: "\(3) days") == "3 days")
    check("%lld freezes left this week, one",
          String(localized: "\(1) freezes left this week") == "1 freeze left this week")
    check("%lld freezes left this week, many",
          String(localized: "\(3) freezes left this week") == "3 freezes left this week")
    check("%lld files, one",
          String(localized: "\(1) files") == "1 file")
    check("%lld files, many",
          String(localized: "\(3) files") == "3 files")
    check("Wrote %lld words to %@, one",
          String(localized: "Wrote \(1) words to \("Spanish")") == "Wrote 1 word to Spanish")
    check("Wrote %lld words to %@, many",
          String(localized: "Wrote \(3) words to \("Spanish")") == "Wrote 3 words to Spanish")
    check("%@, %lld words, one",
          String(localized: "\("Spanish"), \(1) words") == "Spanish, 1 word")
    check("%@, %lld words, many",
          String(localized: "\("Spanish"), \(3) words") == "Spanish, 3 words")
    check("Added %lld recordings, one",
          String(localized: "Added \(1) recordings") == "Added 1 recording")
    check("Added %lld recordings, many",
          String(localized: "Added \(3) recordings") == "Added 3 recordings")
    check("Add %lld Recordings, one",
          String(localized: "Add \(1) Recordings") == "Add 1 Recording")
    check("Add %lld Recordings, many",
          String(localized: "Add \(3) Recordings") == "Add 3 Recordings")
    check("%lld files chosen, one",
          String(localized: "\(1) files chosen") == "1 file chosen")
    check("%lld files chosen, many",
          String(localized: "\(3) files chosen") == "3 files chosen")
    check("%lld cards practised. Nothing was rescheduled., one",
          String(localized: "\(1) cards practised. Nothing was rescheduled.") == "1 card practised. Nothing was rescheduled.")
    check("%lld cards practised. Nothing was rescheduled., many",
          String(localized: "\(3) cards practised. Nothing was rescheduled.") == "3 cards practised. Nothing was rescheduled.")
    check("%lld cards reviewed. %@, one",
          String(localized: "\(1) cards reviewed. \("Spanish")") == "1 card reviewed. Spanish")
    check("%lld cards reviewed. %@, many",
          String(localized: "\(3) cards reviewed. \("Spanish")") == "3 cards reviewed. Spanish")
    check("Added %lld words, one",
          String(localized: "Added \(1) words") == "Added 1 word")
    check("Added %lld words, many",
          String(localized: "Added \(3) words") == "Added 3 words")
    check("%lld words ready, one",
          String(localized: "\(1) words ready") == "1 word ready")
    check("%lld words ready, many",
          String(localized: "\(3) words ready") == "3 words ready")
    check("%lld lines skipped, one",
          String(localized: "\(1) lines skipped") == "1 line skipped")
    check("%lld lines skipped, many",
          String(localized: "\(3) lines skipped") == "3 lines skipped")
    check("%lld words to catch next time, one",
          String(localized: "\(1) words to catch next time") == "1 word to catch next time")
    check("%lld words to catch next time, many",
          String(localized: "\(3) words to catch next time") == "3 words to catch next time")
    check("%lld phrases, one",
          String(localized: "\(1) phrases") == "1 phrase")
    check("%lld phrases, many",
          String(localized: "\(3) phrases") == "3 phrases")
    check("Only %lld reviews have come round so far — the figure settles as more words fall due., one",
          String(localized: "Only \(1) reviews have come round so far — the figure settles as more words fall due.") == "Only 1 review has come round so far — the figure settles as more words fall due.")
    check("Only %lld reviews have come round so far — the figure settles as more words fall due., many",
          String(localized: "Only \(3) reviews have come round so far — the figure settles as more words fall due.") == "Only 3 reviews have come round so far — the figure settles as more words fall due.")
    check("%lld reviews · %@, one",
          String(localized: "\(1) reviews · \("Spanish")") == "1 review · Spanish")
    check("%lld reviews · %@, many",
          String(localized: "\(3) reviews · \("Spanish")") == "3 reviews · Spanish")
    check("%lld cards · %@, one",
          String(localized: "\(1) cards · \("Spanish")") == "1 card · Spanish")
    check("%lld cards · %@, many",
          String(localized: "\(3) cards · \("Spanish")") == "3 cards · Spanish")
    check("%lld words · %@ · %lld%%, one",
          String(localized: "\(1) words · \("Spanish") · \(40)%") == "1 word · Spanish · 40%")
    check("%lld words · %@ · %lld%%, many",
          String(localized: "\(3) words · \("Spanish") · \(40)%") == "3 words · Spanish · 40%")
    check("%lld marks, one",
          String(localized: "\(1) marks") == "1 mark")
    check("%lld marks, many",
          String(localized: "\(3) marks") == "3 marks")
    check("%lld chats couldn’t be read and were left as they were., one",
          String(localized: "\(1) chats couldn’t be read and were left as they were.") == "1 chat couldn’t be read and was left as it was.")
    check("%lld chats couldn’t be read and were left as they were., many",
          String(localized: "\(3) chats couldn’t be read and were left as they were.") == "3 chats couldn’t be read and were left as they were.")
    check("Added %lld sentences to the dictation, one",
          String(localized: "Added \(1) sentences to the dictation") == "Added 1 sentence to the dictation")
    check("Added %lld sentences to the dictation, many",
          String(localized: "Added \(3) sentences to the dictation") == "Added 3 sentences to the dictation")
    check("%lld sentences, one",
          String(localized: "\(1) sentences") == "1 sentence")
    check("%lld sentences, many",
          String(localized: "\(3) sentences") == "3 sentences")
    check("%lld new words a day. Wordy will remember your goal, level and time., one",
          String(localized: "\(1) new words a day. Wordy will remember your goal, level and time.") == "1 new word a day. Wordy will remember your goal, level and time.")
    check("%lld new words a day. Wordy will remember your goal, level and time., many",
          String(localized: "\(3) new words a day. Wordy will remember your goal, level and time.") == "3 new words a day. Wordy will remember your goal, level and time.")
    check("%lld new words a day. Wordy’s memory is off, so nothing is remembered., one",
          String(localized: "\(1) new words a day. Wordy’s memory is off, so nothing is remembered.") == "1 new word a day. Wordy’s memory is off, so nothing is remembered.")
    check("%lld new words a day. Wordy’s memory is off, so nothing is remembered., many",
          String(localized: "\(3) new words a day. Wordy’s memory is off, so nothing is remembered.") == "3 new words a day. Wordy’s memory is off, so nothing is remembered.")
    check("%lld words added to “%@”., one",
          String(localized: "\(1) words added to “\("Spanish")”.") == "1 word added to “Spanish”.")
    check("%lld words added to “%@”., many",
          String(localized: "\(3) words added to “\("Spanish")”.") == "3 words added to “Spanish”.")
    check("Its %lld words and decks will be deleted too. This cannot be undone., one",
          String(localized: "Its \(1) words and decks will be deleted too. This cannot be undone.") == "Its 1 word and decks will be deleted too. This cannot be undone.")
    check("Its %lld words and decks will be deleted too. This cannot be undone., many",
          String(localized: "Its \(3) words and decks will be deleted too. This cannot be undone.") == "Its 3 words and decks will be deleted too. This cannot be undone.")
    check("Studied by %lld languages, one",
          String(localized: "Studied by \(1) languages") == "Studied by 1 language")
    check("Studied by %lld languages, many",
          String(localized: "Studied by \(3) languages") == "Studied by 3 languages")
    check("%lld words · %lld known, one",
          String(localized: "\(1) words · \(0) known") == "1 word · 0 known")
    check("%lld words · %lld known, many",
          String(localized: "\(12) words · \(1) known") == "12 words · 1 known")
    check("Wrote %@. %lld files were missing…, one",
          String(localized: "Wrote \("Spanish.wordspack"). \(1) files were missing from the library and left out.")
          == "Wrote Spanish.wordspack. 1 file was missing from the library and left out.")
    check("Wrote %@. %lld files were missing…, many",
          String(localized: "Wrote \("Spanish.wordspack"). \(2) files were missing from the library and left out.")
          == "Wrote Spanish.wordspack. 2 files were missing from the library and left out.")

    section("When a card is next wanted reads as before the catalog")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    // Wednesday 17 June 2026, nine in the morning.
    let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 9))!
    func later(days: Int, hours: Int = 0) -> Date {
        calendar.date(byAdding: DateComponents(day: days, hour: hours), to: now)!
    }
    let saturday = later(days: 3)
    let farOff = later(days: 30)
    let weekday = saturday.formatted(.dateTime.weekday(.wide))
    let date = farOff.formatted(.dateTime.day().month(.abbreviated))

    check("no date is a dash", DueText.describe(nil, now: now, calendar: calendar) == "—")
    check("due now is Ready", DueText.describe(now, now: now, calendar: calendar) == "Ready")
    check("later today", DueText.describe(later(days: 0, hours: 3), now: now, calendar: calendar) == "Later today")
    check("tomorrow", DueText.describe(later(days: 1), now: now, calendar: calendar) == "Tomorrow")
    check("this week is a weekday", DueText.describe(saturday, now: now, calendar: calendar) == weekday)
    check("further out is a date", DueText.describe(farOff, now: now, calendar: calendar) == date)

    check("nothing scheduled", DueText.sentence(nextDue: nil, now: now, calendar: calendar) == "Nothing scheduled yet.")
    check("ready to review", DueText.sentence(nextDue: now, now: now, calendar: calendar) == "Ready to review.")
    check("later today, in a sentence",
          DueText.sentence(nextDue: later(days: 0, hours: 3), now: now, calendar: calendar) == "Next review later today.")
    check("tomorrow, in a sentence",
          DueText.sentence(nextDue: later(days: 1), now: now, calendar: calendar) == "Next review tomorrow.")
    check("a weekday, in a sentence",
          DueText.sentence(nextDue: saturday, now: now, calendar: calendar) == "Next review \(weekday).")
    check("a date, in a sentence",
          DueText.sentence(nextDue: farOff, now: now, calendar: calendar) == "Next review \(date).")
}

/// Stage 25a3: the text outside the views — the model, the scheduler, the
/// importers — comes from the catalog too, and reads as it did.
func checkStringCatalogOutsideViews() {
    section("Text outside the views reads as it did before the catalog (stage 25a3)")

    check("an interval under a minute", IntervalText.short(seconds: 30) == "<1 m")
    check("minutes, hours, days", IntervalText.short(seconds: 300) == "5 m"
          && IntervalText.short(seconds: 3 * 3600) == "3 h" && IntervalText.days(3) == "3 d")
    check("months", IntervalText.days(60) == "2 mo")
    check("years with one decimal, then whole", IntervalText.days(365.25 * 1.5) == "1.5 y" && IntervalText.days(365.25 * 12) == "12 y")
    check("the grades are named as before",
          ReviewGrade.allCases.map(\.title) == ["Again", "Hard", "Good", "Easy"])
    check("the stages are named as before",
          [LearningStage.new, .learning, .review, .relearning].map(\.title) == ["New", "Learning", "Review", "Relearning"])
    check("AIText: Apple Intelligence turned off",
          AIText.problem(.turnedOff) == "Apple Intelligence is turned off. Turn it on in System Settings, or install a companion in Settings.")
    check("AIText: a model not installed is named",
          AIText.problem(.notInstalled("Qwen3.5-4B")) == "Qwen3.5-4B isn’t installed. Install it in Settings, or choose Apple Intelligence there.")
    check("AIText: gigabytes keep one decimal", AIText.gigabytes(1_500_000_000) == "1.5 GB")
    check("AIText: a chat problem", AIText.chatProblem(.timeout, engineName: "Qwen", learning: "German") == "The answer took too long. Try again.")
    check("AIText: the badge", AIText.recommendedBadge == "Recommended")

    section("Counted text outside the views takes its singular from the catalog (stage 25a3)")

    let one = DictationSummary(phrases: 1, accuracy: 1, perfect: 1, bestRun: 1, missed: 0)
    check("a sitting of one phrase", DictationSummaryText.fallback(one) == "1 phrase at 100%. A clean sitting.")
    let three = DictationSummary(phrases: 3, accuracy: 0.5, perfect: 1, bestRun: 1, missed: 1)
    check("a sitting of three, one to come round",
          DictationSummaryText.fallback(three) == "3 phrases at 50%. 1 will come round again soon.")
    let rough = DictationSummary(phrases: 1, accuracy: 0.5, perfect: 0, bestRun: 0, missed: 0)
    check("one phrase, not clean", DictationSummaryText.fallback(rough) == "1 phrase at 50%.")

    let profileID = UUID()
    check("a review of one card",
          WordyStart.review(profileID: profileID, deckID: nil, title: "Due today", cards: 1).readyLine
          == "Ready: today's review of due today — 1 card.")
    check("a review of three cards",
          WordyStart.review(profileID: profileID, deckID: nil, title: "Due today", cards: 3).readyLine
          == "Ready: today's review of due today — 3 cards.")
    check("a practice of one word of a deck",
          WordyStart.practice(profileID: profileID, selection: StudySelection(title: "Travel", entryIDs: [UUID()])).readyLine
          == "Ready: practice with 1 travel word — it changes no review dates.")
    check("a game with two difficult words",
          WordyStart.game(profileID: profileID, selection: StudySelection(title: "Difficult words", entryIDs: [UUID(), UUID()])).readyLine
          == "Ready: WordFall with 2 difficult words.")

    check("%lld examples, one", String(localized: "\(1) examples") == "1 example")
    check("%lld examples, many", String(localized: "\(3) examples") == "3 examples")
    check("%lld changes, one", String(localized: "\(1) changes") == "1 change")
    check("%lld changes, many", String(localized: "\(3) changes") == "3 changes")
    check("%lld new words in “%@”, one",
          String(localized: "\(1) new words in “\("Airport")”") == "1 new word in “Airport”")
    check("%lld new words in “%@”, many",
          String(localized: "\(3) new words in “\("Airport")”") == "3 new words in “Airport”")
    check("%lld Subdecks: %@%@, one",
          String(localized: "\(1) Subdecks: \("Verbs")\("")") == "1 Subdeck: Verbs")
    check("%lld Subdecks: %@%@, many",
          String(localized: "\(3) Subdecks: \("Verbs, Nouns")\(", …")") == "3 Subdecks: Verbs, Nouns, …")
    check("the package note counts each thing on its own",
          String(localized: "It holds \(1) words in \(1) languages, and \(1) media files.") == "It holds 1 word in 1 language, and 1 media file."
          && String(localized: "It holds \(3) words in \(2) languages, and \(0) media files.") == "It holds 3 words in 2 languages, and 0 media files.")

    section("Text for a model is English and stays apart from the window's (stage 25a3)")

    let review = WordyStart.review(profileID: profileID, deckID: nil, title: "Due today", cards: 3)
    check("the model hears what the chat shows, in English", review.promptLine == review.readyLine)
    check("and the tool's reply starts with it", review.toolReply.hasPrefix(review.promptLine + " The learner starts it"))
    check("a refusal says the same to the model and to the window",
          WordyRefusal.nothingDue.explanation == WordyRefusal.nothingDue.message)
    check("a level is named the same in both", LearnerLevel.b1.promptTitle == LearnerLevel.b1.title)
}

/// Run by Tests/run.sh a second time, in a made-up language "zz" whose every
/// catalog text is wrapped in ‹ ›: the window's text changes, and everything a
/// model is told must not (DECISIONS 177).
func checkTextsForModelsInAnotherLanguage() {
    section("In another interface language, a model is still asked in English")

    check("the made-up language is the one in use", ReviewGrade.again.title == "‹Again›")
    check("the window's refusal is translated", WordyRefusal.nothingDue.message.hasPrefix("‹"))
    check("the model's refusal is not",
          WordyRefusal.nothingDue.explanation == "Nothing is waiting for review today. I can start a practice of these words instead.")
    check("a level: the window's name is translated", LearnerLevel.a1.name == "‹Beginner›")
    check("the remembered level is English", LearnerLevel.a1.promptTitle == "Beginner (A1)"
          && IntroductionAnswers(level: .a1).facts(languageCode: "de").contains("German level: Beginner (A1)."))
    check("a field: translated for the window, English for the model",
          EntryField.example.title == "‹example›" && EntryField.example.promptName == "example")
    check("a direction: translated for the window, English for the model",
          StudyDirection.mixed.title == "‹Mixed›" && StudyDirection.mixed.promptName == "Mixed")

    let practice = WordyStart.practice(profileID: UUID(), selection: StudySelection(title: "Difficult words", entryIDs: [UUID(), UUID()]))
    check("the chat's ready line is translated", practice.readyLine.hasPrefix("‹"))
    check("the model's is not, for a practice", practice.promptLine == "Ready: practice with 2 difficult words — it changes no review dates.")
    let review = WordyStart.review(profileID: UUID(), deckID: nil, title: "Due today", cards: 3)
    check("the model's is not", review.promptLine == "Ready: today's review of due today — 3 cards."
          && review.toolReply.hasPrefix("Ready: today's review"))

    let change = WordyFieldChange(entryID: UUID(), term: "Haus", field: .example, before: "", after: "Das Haus.", wasMarked: false)
    check("a proposal's summary names the field in English",
          WordyProposal(profileID: UUID(), edits: [change]).summary == ["Haus — example: “” → “Das Haus.”"])

    let card = CardBrief(word: "das Wasser", gender: nil, meaning: "water", example: "", exampleTranslation: "", note: "",
                         deck: nil, stage: .new, lapses: 0, isStruggling: false, shows: .word, isRevealed: false, hasPicture: false)
    check("the suggested questions are asked in English",
          AssistantText.suggestions(for: card) == ["Give me a hint", "What kind of word is it?"])
    check("genders are named in English in a prompt",
          CardFillPrompt.genderChoices(for: "ru").map { !$0.contains("‹") && $0.contains("feminine") } == true)
    let sitting = DictationSummary(phrases: 3, accuracy: 0.5, perfect: 1, bestRun: 1, missed: 1)
    check("a dictation sitting is told in English", DictationSummaryText.request(sitting).hasPrefix("Dictation sitting:")
          && !DictationSummaryText.request(sitting, level: LearnerLevel.a2.promptTitle).contains("‹"))
    let empty = DictationSummary(phrases: 0, accuracy: 0, perfect: 0, bestRun: 0, missed: 0)
    check("while the line shown without a model is translated", DictationSummaryText.fallback(empty).hasPrefix("‹"))
}
