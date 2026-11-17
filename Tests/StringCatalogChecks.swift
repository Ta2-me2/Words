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
