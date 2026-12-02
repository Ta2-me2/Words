import Foundation

// The time spent: what is counted, from where, and how the browser's comes in.

private let english = LanguageProfile(name: "English", learningCode: "en", nativeCode: "ru")
private let englishToo = LanguageProfile(name: "English", learningCode: "en", nativeCode: "de")
private let german = LanguageProfile(name: "German", learningCode: "de", nativeCode: "ru")

private func answer(_ date: Date, seconds: Double, practice: Bool = false) -> ReviewRecord {
    ReviewRecord(profileID: english.id, entryID: UUID(), cardID: UUID(), reviewedAt: date, grade: .good,
                 stageBefore: .review, stageAfter: .review, intervalBeforeDays: 1, intervalAfterDays: 1,
                 dueAfter: nil, seconds: seconds, isPractice: practice)
}

func checkStudyTime() async {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: moment(2026, 12, 2))
    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
    func key(_ offset: Int) -> String { DictationProgress.day(day(offset)) }

    section("Study time: where it comes from")
    do {
        let tally = StudyTally(reviews: [
            answer(day(-1).addingTimeInterval(3600), seconds: 30),
            answer(today.addingTimeInterval(3600), seconds: 40),
            answer(today.addingTimeInterval(3700), seconds: 500, practice: true),
        ], profileID: english.id)
        var log = StudyTimeLog.Days()
        log.wordFall = [key(0): 25, "not a day": 99, "2026-13-01": 99, "2026-02-30": 99, "2026-12": 99]
        log.wordsEX = [key(-3): 100]
        let time = StudyTime(tally: tally, dictation: [key(0): DictationDay(seconds: 10, practiceSeconds: 5)], log: log)
        check("every source, on its own day", time.days == [
            day(0): [.reviews: 40, .practice: 60, .dictation: 15, .wordFall: 25], day(-1): [.reviews: 30], day(-3): [.wordsEX: 100],
        ])
        check("a day's sum", time.seconds(on: day(0)) == 140 && time.seconds(on: day(-2)) == 0)
        check("the first day is the earliest of any of them", time.first == day(-3))
        check("a stretch, both ends counted", time.spent(from: day(-1), to: day(0)) == [.reviews: 70, .practice: 60, .dictation: 15, .wordFall: 25])
        check("all of it", time.spent().values.reduce(0, +) == 270 && time.spent(to: day(-2)) == [.wordsEX: 100])
        check("the sources met, in their own order", time.sources == StudySource.allCases)
        check("nothing spent on is not a source", StudyTime(tally: tally).sources == [.reviews, .practice])
        check("the bars are of one source or of all", time.counts(.reviews) == [day(0): 40, day(-1): 30] && time.counts()[day(0)] == 140)
        let page = ChartPage.past(time.counts(), span: .days(30), page: 0, asOf: day(0))
        let parts = StudySource.allCases.map { page.sums(time.counts($0)) }
        check("the parts of a bar add up to it", page.bars.indices.allSatisfy { i in parts.reduce(0) { $0 + $1[i] } == page.bars[i].count })
        check("no time at all", StudyTime().first == nil && StudyTime().sources.isEmpty && StudyTime().spent().isEmpty)
    }

    section("Study time: the log")
    do {
        var log = StudyTimeLog()
        log.addWordFall(10, profileID: english.id, day: key(0))
        log.addWordFall(5, profileID: english.id, day: key(0))
        log.addWordFall(0, profileID: german.id, day: key(0))
        check("WordFall adds up by day and language", log.wordFall == [english.id.uuidString: [key(0): 15]])
        log.addWordFall(1_000_000, profileID: english.id, day: key(-1))
        check("a day has no more than a day in it", log.wordFall[english.id.uuidString]?[key(-1)] == 86_400)

        func sent(_ device: String, _ seconds: Double, pair: (String, String) = ("en", "ru"), on offset: Int = 0) -> BrowserStudyTime {
            BrowserStudyTime(device: device, items: [.init(learningCode: pair.0, nativeCode: pair.1, day: key(offset), seconds: seconds)])
        }
        check("a browser's day is news once", log.take(sent("chrome", 60)) && !log.take(sent("chrome", 60)))
        check("its sum grows", log.take(sent("chrome", 90)))
        check("and takes nothing back", !log.take(sent("chrome", 20)) && log.browsers["chrome"]?["en→ru"]?[key(0)] == 90)
        _ = log.take(sent("dia", 10))
        let all = [english, german]
        check("two browsers are added", log.days(for: english, among: all).wordsEX == [key(0): 100])
        check("another language gets none of it", log.days(for: german, among: all) == .init())
        _ = log.take(sent("dia", 7, pair: ("en", "fr"), on: -1))
        check("a pair nobody has goes to the first that learns the language",
              log.days(for: english, among: [english, englishToo]).wordsEX == [key(0): 100, key(-1): 7]
                  && log.days(for: englishToo, among: [english, englishToo]).wordsEX.isEmpty)
        _ = log.take(sent("dia", 3, pair: ("en", "de"), on: -2))
        check("a pair somebody has goes to them", log.days(for: englishToo, among: [english, englishToo]).wordsEX == [key(-2): 3])
        log.forget(profileID: english.id)
        check("a language deleted takes its game's time along", log.wordFall.isEmpty)
    }

    section("Study time: the file")
    let root = FileManager.default.temporaryDirectory.appending(path: "time-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appending(path: StudyTimeStore.filename)
    do {
        let store = StudyTimeStore(root: root)
        store.addWordFall(5, profileID: english.id)
        check("nothing is written before it has been read", !FileManager.default.fileExists(atPath: url.path))
        await store.load()
        check("no file is no time, and none is made", store.isLoaded && !FileManager.default.fileExists(atPath: url.path))
        store.addWordFall(5, profileID: english.id)
        let taken = await store.take(BrowserStudyTime(device: "d", items: [.init(learningCode: "en", nativeCode: "ru", day: key(0), seconds: 9)]))
        let again = StudyTimeStore(root: root)
        await again.load()
        check("both are on disk", taken && again.log == store.log && again.log.days(for: english, among: [english]).wordsEX == [key(0): 9])
        let old = #"{"wordFall":{},"anything":1}"#
        check("a file with less in it is read", (try? JSONDecoder().decode(StudyTimeLog.self, from: Data(old.utf8))) == StudyTimeLog())

        for (label, text) in [("cannot be read", "{ nope"), ("is of a newer version", #"{"formatVersion":2}"#)] {
            try? Data(text.utf8).write(to: url)
            let blind = StudyTimeStore(root: root)
            await blind.load()
            blind.addWordFall(5, profileID: english.id)
            let refused = await blind.take(BrowserStudyTime(device: "d", items: []))
            await blind.flush()
            check("a file that \(label) is left as it is", !refused && !blind.isLoaded && (try? Data(contentsOf: url)) == Data(text.utf8))
        }
    }

    section("Bridge: time.put")
    do {
        let folder = root.appending(path: "bridge", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let handler = BridgeHandler(folder: folder, wordsVersion: "1", readSetting: { _ in nil })
        func ask(_ json: String) -> [String: Any] {
            (try? JSONSerialization.jsonObject(with: handler.respond(to: Data(json.utf8)))) as? [String: Any] ?? [:]
        }
        func put(_ item: String, device: String = "\"chrome-1\"") -> [String: Any] {
            ask(#"{"v":1,"id":"t","op":"time.put","device":\#(device),"items":[\#(item)]}"#)
        }
        let good = #"{"learningCode":"en","nativeCode":"ru","day":"2026-12-02","seconds":90.5}"#
        let inbox = folder.appending(path: "Inbox")
        func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).sorted() }
        let bad = [
            #"{"nativeCode":"ru","day":"2026-12-02","seconds":1}"#, #"{"learningCode":"","nativeCode":"ru","day":"2026-12-02","seconds":1}"#,
            #"{"learningCode":"en","nativeCode":"ru","day":"2026-2-2","seconds":1}"#, #"{"learningCode":"en","nativeCode":"ru","day":"2026-02-30","seconds":1}"#,
            #"{"learningCode":"en","nativeCode":"ru","day":"2026-13-01","seconds":1}"#, #"{"learningCode":"en","nativeCode":"ru","day":"2026-12-02","seconds":-1}"#,
            #"{"learningCode":"en","nativeCode":"ru","day":"2026-12-02","seconds":86401}"#, #"{"learningCode":"en","nativeCode":"ru","day":"2026-12-02","seconds":true}"#,
            #"{"learningCode":"en","nativeCode":"ru","day":"2026-12-02","seconds":"1"}"#, #""x""#, "",
        ].map { put($0) } + [
            put(good, device: "\"\""), put(good, device: "1"), put(good, device: "\"\(String(repeating: "x", count: 65))\""),
            put(Array(repeating: good, count: 401).joined(separator: ",")), ask(#"{"v":1,"id":"t","op":"time.put"}"#),
        ]
        check("what is not to the letter is bad-request", bad.allSatisfy { $0["code"] as? String == "bad-request" })
        check("and nothing of it is written", files().isEmpty)
        let reply = put(good)
        let name = (reply["value"] as? [String: Any])?["queued"] as? String
        check("a good one waits in the inbox", name?.hasSuffix(".wordstime") == true && files() == [name ?? ""])
        let data = (try? Data(contentsOf: inbox.appending(path: name ?? ""))) ?? Data()
        check("as the app reads it", (try? BrowserStudyTime(parsing: data))
            == BrowserStudyTime(device: "chrome-1", items: [.init(learningCode: "en", nativeCode: "ru", day: "2026-12-02", seconds: 90.5)]))
        check("the broker wrote nothing but the inbox",
              ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) == ["Inbox"])
    }

    section("The inbox: time spent")
    do {
        let home = root.appending(path: "home", directoryHint: .isDirectory)
        let inbox = home.appending(path: "Inbox", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        func drop(_ text: String, _ number: Int) {
            try? Data(text.utf8).write(to: inbox.appending(path: "\(String(format: "%013d", number))-a.wordstime"))
        }
        func waiting() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).filter { $0.hasSuffix(".wordstime") }.sorted()
        }
        func text(_ seconds: Int) -> String {
            #"{"v":1,"device":"d","items":[{"learningCode":"en","nativeCode":"ru","day":"2026-12-02","seconds":\#(seconds)}]}"#
        }
        let times = StudyTimeStore(root: home)
        let store = LibraryStore(persistence: FileLibraryPersistence(fileURL: home.appending(path: "Library.json")))
        await store.load()
        drop(text(60), 1)
        await store.watchInbox(inbox)
        check("with nobody to take it, it waits", waiting().count == 1 && store.inboxFailure == nil)
        var works = false
        store.takeStudyTime = { works ? await times.take($0) : false }
        await store.collectInbox()
        check("so does one that could not be kept", waiting().count == 1)
        works = true
        drop(text(90), 2)
        await store.collectInbox()
        check("kept, they go, in the order they were sent",
              waiting().isEmpty && times.log.browsers["d"]?["en→ru"]?["2026-12-02"] == 90)
        drop(text(60), 3)
        await store.collectInbox()
        check("an older one is taken and changes nothing", waiting().isEmpty && times.log.browsers["d"]?["en→ru"]?["2026-12-02"] == 90)
        drop("{ nope", 4)
        drop(#"{"v":2}"#, 5)
        await store.collectInbox()
        let failed = (try? FileManager.default.contentsOfDirectory(atPath: inbox.appending(path: "Failed").path)) ?? []
        check("one that cannot be read is set aside and said", waiting().isEmpty && failed.count == 2 && store.inboxFailure != nil)
    }

    section("Dictation: time outside the plan")
    do {
        let store = DictationStore(root: root)
        await store.load(for: english.id)
        let item = DictationItem(key: "written:1", text: "Guten Tag", meaning: "", source: .written, entryID: nil)
        let result = DictationCheck.mark("Guten Tag", against: item.text)
        store.record(item, result: result, grade: .good, seconds: 12, countsTowardsTheDay: true, retention: 0.9, at: day(0))
        store.record(item, result: result, grade: .good, seconds: 7, countsTowardsTheDay: false, retention: 0.9, at: day(0))
        let kept = store.progress.day(on: day(0))
        check("counts as time and as nothing else", kept.seconds == 12 && kept.practiceSeconds == 7 && kept.exercises == 1)
        await store.flush()
        let read = await DictationStore.peekDays(for: english.id, root: root)
        check("and is kept", read[key(0)] == kept)
    }
}
