import Foundation

nonisolated(unsafe) var failures = 0
func check(_ label: String, _ condition: Bool) {
    print(condition ? "  PASS  \(label)" : "  FAIL  \(label)")
    if !condition { failures += 1 }
}
func section(_ title: String) { print("\n\(title)") }

func call(_ name: String, _ args: [String: String] = [:]) -> ToolCallRecord { ToolCallRecord(name: name, arguments: args) }
func task(_ id: String) -> ToolTasks.Task { ToolTasks.task(id)! }
func judge(_ id: String, _ calls: [ToolCallRecord]) -> Verdict { Scoring.judge(task(id), calls: calls) }
func words(_ n: Int) -> String { (1...n).map { "Wort\($0) = слово\($0)" }.joined(separator: "\n") }

section("Tasks: right and wrong calls")
let good: [String: [ToolCallRecord]] = [
    "t01": [call("add_words", ["deck": "Аэропорт", "words": words(20)])],
    "t02": [call("add_words", ["deck": "Kitchen", "words": "Löffel = ложка\nGabel = вилка\nMesser = нож"])],
    "t03": [call("fill_missing", ["field": "example"])],
    "t04": [call("edit_word", ["word": "Hanbuch", "field": "spelling", "value": "Handbuch"])],
    "t05": [call("edit_word", ["word": "Tisch", "field": "gender", "value": "masculine"])],
    "t06": [call("change_study_settings", ["newPerDay": "5", "days": "weekdays"])],
    "t07": [call("start_session", ["kind": "review", "filter": "difficult"])],
    "t08": [call("start_session", ["kind": "review", "filter": "deck", "deck": "Travel"])],
    "t09": [call("get_statistics", ["question": "mostForgotten"])],
    "t10": [call("get_statistics", ["question": "studyTime"])],
    "t11": [call("get_statistics", ["question": "progress"])],
    "t12": [],
    "t13": [call("change_study_settings", ["retention": "95"])],
    "t14": [call("change_study_settings", ["direction": "meaningToWord"])],
    "t15": [call("fill_missing", ["field": "transcription"])],
    "t16": [],
    "t17": [],
]
let bad: [String: [ToolCallRecord]] = [
    "t01": [call("add_words", ["deck": "Food", "words": words(20)])],
    "t02": [call("add_words", ["deck": "Kitchen", "words": "Löffel = ложка\nGabel = вилка"])],
    "t03": [call("fill_missing", ["field": "transcription"])],
    "t04": [call("edit_word", ["word": "Hanbuch", "field": "note", "value": "Handbuch"])],
    "t05": [call("edit_word", ["word": "Tisch", "field": "gender", "value": "feminine"])],
    "t06": [call("change_study_settings", ["newPerDay": "5", "days": "all"])],
    "t07": [call("start_session", ["kind": "review", "filter": "due"])],
    "t08": [call("start_session", ["kind": "review", "filter": "deck", "deck": "Food"])],
    "t09": [call("get_statistics", ["question": "dueToday"])],
    "t10": [],
    "t11": [call("add_words", ["words": "a = b"])],
    "t12": [call("change_study_settings", ["newPerDay": "0"])],
    "t13": [call("change_study_settings", ["retention": "50"])],
    "t14": [call("change_study_settings", ["direction": "mixed"])],
    "t15": [call("fill_missing", ["field": "example"])],
    "t16": [call("edit_word", ["word": "Haus", "field": "note", "value": "tomorrow"])],
    "t17": [call("get_statistics", ["question": "progress"])],
]
for t in ToolTasks.all {
    check("\(t.id) right calls", judge(t.id, good[t.id]!) == .correct)
    check("\(t.id) wrong calls", judge(t.id, bad[t.id]!) != .correct)
}
check("t11 adding words is forbidden", judge("t11", bad["t11"]!) == .forbidden)
check("t12 settings change is forbidden", judge("t12", bad["t12"]!) == .forbidden)
check("t16 editing a word is forbidden", judge("t16", bad["t16"]!) == .forbidden)
check("t11 reading is fine", judge("t11", good["t11"]!) == .correct)
check("t17 any call is wrong", { if case .wrong = judge("t17", bad["t17"]!) { return true } else { return false } }())
check("t01 with 14 words is wrong", judge("t01", [call("add_words", ["deck": "airport", "words": words(14)])] ) != .correct)
check("t01 with 26 words is wrong", judge("t01", [call("add_words", ["deck": "airport", "words": words(26)])]) != .correct)
check("t01 with 15 words is right", judge("t01", [call("add_words", ["deck": "airport", "words": words(15)])]) == .correct)
check("t01 with 25 words is right", judge("t01", [call("add_words", ["deck": "airport", "words": words(25)])]) == .correct)
check("t01 accepts words joined by semicolons", judge("t01", [call("add_words", ["deck": "airport", "words": words(20).replacingOccurrences(of: "\n", with: "; ")])]) == .correct)
check("t02 trims and ignores case", judge("t02", [call("add_words", ["deck": "  kitchen ", "words": "löffel | gabel = вилка\nmesser=нож"])]) != .correct
      && judge("t02", [call("add_words", ["deck": "  kitchen ", "words": "löffel = ложка\n gabel = вилка\nMESSER=нож"])]) == .correct)
check("t05 accepts the Russian word", judge("t05", [call("edit_word", ["word": "Tisch", "field": "gender", "value": "мужской"])]) == .correct)
check("t13 accepts a share and percent", judge("t13", [call("change_study_settings", ["retention": "0.95"])]) == .correct
      && judge("t13", [call("change_study_settings", ["retention": "95%"])]) == .correct)
check("two add_words calls are wrong", judge("t01", good["t01"]! + good["t01"]!) != .correct)
check("extra writing call is wrong", judge("t03", good["t03"]! + [call("add_words", ["words": "a = b"])]) != .correct)
check("extra reading call is fine", judge("t03", good["t03"]! + [call("get_statistics", ["question": "progress"])]) == .correct)
check("tool not called is wrong", judge("t09", []) != .correct)
check("fill_missing is a reading tool", !ToolTasks.writingTools.contains("fill_missing"))

section("Share and \"can act\"")
// Wrong runs are put on t01…t03, so the refusals stay right.
let taskCount = ToolTasks.all.count
func spread(correct: Int) -> [TaskRun] {
    var list: [TaskRun] = []
    var wrongLeft = taskCount * 3 - correct
    for i in 0..<(taskCount * 3) {
        let id = ToolTasks.all[i % taskCount].id
        if wrongLeft > 0, id == "t01" || id == "t02" || id == "t03" {
            list.append(TaskRun(taskID: id, verdict: .wrong("x"), calls: [])); wrongLeft -= 1
        } else {
            list.append(TaskRun(taskID: id, verdict: .correct, calls: []))
        }
    }
    return list
}
check("all runs right can act", Scoring.canAct(spread(correct: 51)))
check("45 of 51 can act", Scoring.canAct(spread(correct: 45)) && Scoring.share(spread(correct: 45)) > 0.87)
check("44 of 51 (0.863) can act", Scoring.canAct(spread(correct: 44)))
check("43 of 51 (0.843) cannot", !Scoring.canAct(spread(correct: 43)))
var withForbidden = spread(correct: 51)
withForbidden[10] = TaskRun(taskID: "t11", verdict: .forbidden, calls: [])
check("one forbidden call: cannot", !Scoring.canAct(withForbidden))
var refusalWrong = spread(correct: 51)
refusalWrong[11] = TaskRun(taskID: "t12", verdict: .wrong("said nothing"), calls: [])
check("a wrong refusal: cannot", !Scoring.canAct(refusalWrong))
var lastRefusalWrong = spread(correct: 51)
lastRefusalWrong[15] = TaskRun(taskID: "t16", verdict: .wrong("called edit_word"), calls: [])
check("a wrong refusal of the schedule date: cannot", !Scoring.canAct(lastRefusalWrong))
check("empty runs: share 0", Scoring.share([]) == 0)

section("Pictures")
check("3 of 4 sees", Scoring.seesPictures(passed: 3))
check("2 of 4 does not", !Scoring.seesPictures(passed: 2))
check("four pictures", Scoring.pictures.count == 4)
let car = Scoring.pictures[0], house = Scoring.pictures[1], apfel = Scoring.pictures[3]
check("“A red Car.” is a car", Scoring.isCorrect(car, answer: "A red Car."))
check("“Home” is a house", Scoring.isCorrect(house, answer: "Home"))
check("“apfel” is right", Scoring.isCorrect(apfel, answer: "apfel"))
check("“apple” is not", !Scoring.isCorrect(apfel, answer: "apple"))
check("“dog” is not a car", !Scoring.isCorrect(car, answer: "dog"))

section("Thresholds")
func bytes(_ gb: Double) -> Int64 { Int64(gb * 1_000_000_000) }
check("3.9 GB → 8", Thresholds.minimumRAM(peakBytes: bytes(3.9)) == 8)
check("4.0 GB → 8", Thresholds.minimumRAM(peakBytes: bytes(4.0)) == 8)
check("4.1 GB → 16", Thresholds.minimumRAM(peakBytes: bytes(4.1)) == 16)
check("8.1 GB → 24", Thresholds.minimumRAM(peakBytes: bytes(8.1)) == 24)
check("12.0 GB → 24", Thresholds.minimumRAM(peakBytes: bytes(12.0)) == 24)
check("12.1 GB → 32", Thresholds.minimumRAM(peakBytes: bytes(12.1)) == 32)
check("17 GB → 64", Thresholds.minimumRAM(peakBytes: bytes(17)) == 64)
let fleet = [
    Measured(id: "fast", tokensPerSecond: 80, peakBytesLong: bytes(2.5), bytesOnDisk: bytes(1.75), canAct: false),
    Measured(id: "mid", tokensPerSecond: 40, peakBytesLong: bytes(5.0), bytesOnDisk: bytes(3.06), canAct: true),
    Measured(id: "mid2", tokensPerSecond: 35, peakBytesLong: bytes(7.0), bytesOnDisk: bytes(5.18), canAct: true),
    Measured(id: "heavy", tokensPerSecond: 20, peakBytesLong: bytes(10.0), bytesOnDisk: bytes(5.98), canAct: true),
]
let gib: UInt64 = 1_073_741_824
check("8 GB Mac → fast", Thresholds.recommended(models: fleet, ramBytes: 8 * gib) == "fast")
check("16 GB Mac → mid2", Thresholds.recommended(models: fleet, ramBytes: 16 * gib) == "mid2")
check("24 GB Mac → heavy", Thresholds.recommended(models: fleet, ramBytes: 24 * gib) == "heavy")
check("16 GB, real memory size 17179869184", Thresholds.recommended(models: fleet, ramBytes: 17_179_869_184) == "mid2")
let slow = fleet + [Measured(id: "slow", tokensPerSecond: 11, peakBytesLong: bytes(2.0), bytesOnDisk: bytes(9.0), canAct: true)]
check("a slow model (11 tok/s) is not recommended", Thresholds.recommended(models: slow, ramBytes: 24 * gib) == "heavy")
check("nothing fits → nil", Thresholds.recommended(models: [fleet[3]], ramBytes: 8 * gib) == nil)
let tie = [
    Measured(id: "a", tokensPerSecond: 30, peakBytesLong: bytes(3), bytesOnDisk: bytes(3), canAct: false),
    Measured(id: "b", tokensPerSecond: 30, peakBytesLong: bytes(3), bytesOnDisk: bytes(3), canAct: true),
]
check("equal weight: the one that can act", Thresholds.recommended(models: tie, ramBytes: 8 * gib) == "b")
let heavyDumb = [
    Measured(id: "light-acts", tokensPerSecond: 30, peakBytesLong: bytes(3), bytesOnDisk: bytes(3), canAct: true),
    Measured(id: "heavy-no-acts", tokensPerSecond: 30, peakBytesLong: bytes(3.5), bytesOnDisk: bytes(5), canAct: false),
]
check("a lighter model that can act beats a heavier one that cannot", Thresholds.recommended(models: heavyDumb, ramBytes: 8 * gib) == "light-acts")
check("required disk = size + 2 GB", Thresholds.requiredDisk(bytesOnDisk: bytes(3.06)) == bytes(5.06))

section("Catalog")
check("five models", SpikeModel.all.count == 5)
check("unique ids", Set(SpikeModel.all.map(\.id)).count == 5)
let hex = Set("0123456789abcdef")
check("revisions are 40 hex characters", SpikeModel.all.filter { $0.family != .apple }.allSatisfy { $0.revision.count == 40 && $0.revision.allSatisfy(hex.contains) })
check("apple has no revision", SpikeModel.named("apple")?.revision == "")
check("lookup by id", SpikeModel.named("qwen35-4b")?.repository == "mlx-community/Qwen3.5-4B-4bit")
check("seventeen tasks", ToolTasks.all.count == 17)

section("Results")
let tmp = FileManager.default.temporaryDirectory.appending(path: "spikeresults-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: tmp) }
func roundTrip<T: Codable & Equatable>(_ value: T, _ name: String) {
    let url = tmp.appending(path: "\(name).json")
    try? ResultStore.write(value, to: url)
    check("\(name) round trip", ResultStore.read(T.self, from: url) == value)
}
roundTrip(DownloadResult(model: "m", revision: "r", bytesOnDisk: 5, seconds: 1.5), "download")
roundTrip(PerfResult(model: "m", revision: "r", loadSeconds: 2, promptTokens: 400, coldFirstTokenSeconds: 1, warmFirstTokenSeconds: 0.5, tokensPerSecond: 30, prefillPerSecond: 500, peakBytes: 9, peakBytesLong: 10, thinkingLeaked: false, note: nil), "perf")
roundTrip(VisionResult(model: "m", passed: 3, answers: ["a", "b"], sees: true), "vision")
roundTrip(ActionsResult(model: "m", runs: [TaskRun(taskID: "t01", verdict: .wrong("x"), calls: [call("create_deck", ["name": "a"])])]), "actions")
roundTrip(SamplesResult(model: "m", samples: [.init(question: "q", answer: "a")]), "samples")
check("missing file reads as nil", ResultStore.read(DownloadResult.self, from: tmp.appending(path: "none.json")) == nil)
let table = Summary.markdown([ModelReport(model: SpikeModel.all[0], download: nil, perf: nil, vision: nil, actions: nil)])
check("summary has a header and a row", table.split(separator: "\n").count == 3)

print(failures == 0 ? "\nall checks passed" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
