// Writes a large library for profiling (stage 25c): 20 000 German words in 30
// decks, 300 French words and a little over 100 000 answers, one or more on
// every one of the last 400 days. Built from the app's own types and answered
// through the app's own scheduler, so the file is in the current format and the
// app opens it without converting anything.
//
// Compiled together with Words/Model and Words/Scheduling by
// Scripts/make-big-library.sh; not part of the app or of Tests/run.sh.
//
//   BigLibrary <folder>    writes <folder>/Library.json

import Foundation

/// The same numbers on every run: a profile taken today compares with one
/// taken next week.
struct Generator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@main
struct BigLibrary {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("usage: BigLibrary <folder>\n".utf8))
            exit(2)
        }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var random = Generator(state: 25)
        let calendar = Calendar.current
        // Whole seconds: the file stores dates as ISO 8601 without fractions,
        // and a date that lost its fraction on the way back would be a loss.
        let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))
        let today = calendar.startOfDay(for: now)
        let days = 400

        var library = Library()
        library.createdAt = calendar.date(byAdding: .day, value: -days - 1, to: today)!

        let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en", dailyNewLimit: 40, createdAt: library.createdAt)
        let french = LanguageProfile(name: "French", learningCode: "fr", nativeCode: "en", createdAt: library.createdAt)
        library.profiles = [german, french]

        // Ten decks with two subdecks each: thirty, two levels, as Words allows.
        var shelves: [UUID?] = [nil]
        for index in 0..<10 {
            let deck = Deck(profileID: german.id, name: "Deck \(index)", createdAt: library.createdAt)
            library.decks.append(deck)
            shelves.append(deck.id)
            for part in 0..<2 {
                let subdeck = Deck(profileID: german.id, name: "Part \(index).\(part)", parentID: deck.id, createdAt: library.createdAt)
                library.decks.append(subdeck)
                shelves.append(subdeck.id)
            }
        }

        let genders: [Gender?] = [.masculine, .feminine, .neuter, nil, nil]
        func word(_ index: Int, profile: LanguageProfile, deckID: UUID?, created: Date) -> Entry {
            let lead = profile.learningCode == "de" ? "Wort" : "mot"
            return Entry(
                profileID: profile.id,
                deckID: deckID,
                term: "\(lead)\(index)",
                meaning: "word \(index)",
                gender: genders[index % genders.count],
                example: index % 3 == 0 ? "Das ist \(lead)\(index) in einem Satz." : "",
                exampleTranslation: index % 3 == 0 ? "This is word \(index) in a sentence." : "",
                note: index % 7 == 0 ? "note \(index)" : "",
                createdAt: created,
                updatedAt: created
            )
        }

        // Added a few hundred a day for the first fifty days, then in the
        // order they are introduced.
        for index in 0..<20_000 {
            let created = calendar.date(byAdding: .day, value: -days + index / 400, to: today)!
                .addingTimeInterval(Double(index % 400) * 60)
            library.entries.append(word(index, profile: german, deckID: shelves[index % shelves.count], created: created))
        }
        for index in 0..<300 {
            let created = calendar.date(byAdding: .day, value: -30, to: today)!.addingTimeInterval(Double(index) * 60)
            library.entries.append(word(index, profile: french, deckID: nil, created: created))
        }

        // Every day: due cards first (up to a limit), then new ones, answered
        // through the scheduler the app uses, in the order they happened.
        let scheduler = FSRSScheduler()
        var introduced = 0
        var reviews: [ReviewRecord] = []
        reviews.reserveCapacity(110_000)
        func answer(_ entryIndex: Int, at date: Date) {
            let before = library.entries[entryIndex].cards[0].scheduling
            let roll = random.next() % 100
            let grade: ReviewGrade = roll < 10 ? .again : roll < 25 ? .hard : roll < 90 ? .good : .easy
            let after = scheduler.nextState(for: before, grade: grade, at: date, retention: Retention.standard)
            library.entries[entryIndex].cards[0].scheduling = after
            let entry = library.entries[entryIndex]
            reviews.append(ReviewRecord(
                profileID: entry.profileID, entryID: entry.id, cardID: entry.cards[0].id,
                reviewedAt: date, grade: grade,
                stageBefore: before.stage, stageAfter: after.stage,
                intervalBeforeDays: before.intervalDays, intervalAfterDays: after.intervalDays,
                dueAfter: after.dueDate, seconds: Double(2 + random.next() % 10)
            ))
        }
        for day in stride(from: -days, through: -1, by: 1) {
            let start = calendar.date(byAdding: .day, value: day, to: today)!.addingTimeInterval(9 * 3600)
            let end = calendar.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-9 * 3600)
            var clock = start
            var due = 0
            for index in 0..<introduced where due < 210 {
                guard let when = library.entries[index].cards[0].scheduling.dueDate, when < end else { continue }
                answer(index, at: clock)
                clock += 7
                due += 1
            }
            for _ in 0..<40 where introduced < 20_000 {
                answer(introduced, at: clock)
                clock += 7
                // Most new words are seen again the same day, as learning steps.
                if random.next() % 2 == 0 { answer(introduced, at: clock + 600) }
                introduced += 1
            }
        }
        // The French words were added a month ago; a few answers on each.
        for index in 0..<150 {
            let at = calendar.date(byAdding: .day, value: -20 + index % 20, to: today)!.addingTimeInterval(20 * 3600 + Double(index))
            answer(20_000 + index, at: at)
        }
        reviews.sort { $0.reviewedAt < $1.reviewedAt }
        library.reviews = reviews

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(library)

        // What the app reads must be exactly what was written: read it back
        // the way FileLibraryPersistence does and write it again.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let reread = try decoder.decode(Library.self, from: data)
        guard try encoder.encode(reread) == data else {
            FileHandle.standardError.write(Data("the library does not read back unchanged\n".utf8))
            exit(1)
        }

        let url = folder.appending(path: "Library.json")
        try data.write(to: url, options: .atomic)
        print("wrote \(url.path): \(library.entries.count) words, \(library.decks.count) decks, \(library.reviews.count) answers, format \(library.formatVersion), \(data.count / 1_000_000) MB")
    }
}
