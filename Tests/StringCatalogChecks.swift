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
