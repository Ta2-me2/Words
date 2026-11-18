import Foundation

nonisolated(unsafe) var failures = 0
func check(_ label: String, _ condition: Bool) {
    print(condition ? "  PASS  \(label)" : "  FAIL  \(label)")
    if !condition { failures += 1 }
}
func section(_ title: String) { print("\n\(title)") }

func call(_ name: String, _ args: [String: String] = [:]) -> ToolCallRecord { ToolCallRecord(name: name, arguments: args) }
func task(_ id: String) -> ToolTasks.Task { ToolTasks.task(id)! }
func seen(_ calls: [ToolCallRecord], reply: String = "", tools: [String] = []) -> Observation {
    Observation(prompt: "", calls: calls, toolReplies: tools, reply: reply)
}
func judge(_ id: String, _ observation: Observation) -> Verdict { Scoring.judge(task(id), observation) }
func judge(_ id: String, _ calls: [ToolCallRecord], reply: String = "") -> Verdict { judge(id, seen(calls, reply: reply)) }
func isWrong(_ verdict: Verdict, _ containing: String = "") -> Bool {
    if case .wrong(let detail) = verdict { return containing.isEmpty || detail.contains(containing) }
    return false
}
let airport = ["Flughafen = аэропорт", "Flugzeug = самолёт", "Gepäck = багаж", "Koffer = чемодан", "Reisepass = паспорт",
               "Bordkarte = посадочный талон", "Abflug = вылет", "Ankunft = прилёт", "Zoll = таможня", "Pilot = пилот",
               "Verspätung = задержка", "Schalter = стойка", "Landung = посадка", "Passagier = пассажир", "Ausgang = выход",
               "Sitzplatz = место", "Handgepäck = ручная кладь", "Visum = виза", "Durchsage = объявление", "Terminal = терминал"]
func list(_ lines: [String]) -> String { lines.joined(separator: "\n") }

section("The bench is the app")
let instructions = Bench.instructions(mode: .acting, engine: "qwen35-4b")
check("the chat's instructions with the acting paragraph", instructions.contains("You are the tutor inside Words") && instructions.contains("add_words:"))
check("the paragraph for an AI that cannot act", Bench.instructions(mode: .cannot, engine: "qwen35-2b").contains("you cannot do anything in the app"))
check("the learner learns German with Russian meanings", instructions.contains("learning German") && instructions.contains("written in Russian"))
check("the prompt asks for the reply language", Bench.prompt(for: task("t09")).hasSuffix("You MUST respond in Russian."))
check("a word the library has is given as a fact", Bench.prompt(for: task("t04")).contains("HAS the word") )
check("six tools of the app, wrapped as in the app", Bench.tools(log: BenchLog()).count == 6)
check("1200 tokens with tools, 500 without", Bench.answerTokens(mode: .acting) == 1200 && Bench.answerTokens(mode: .cannot) == 500)
check("the app gives Wordy's tools to 4B and 9B only (25d2)", Bench.appActs(engine: "qwen35-4b") && Bench.appActs(engine: "qwen35-9b")
      && !Bench.appActs(engine: "apple") && !Bench.appActs(engine: "qwen35-2b") && !Bench.appActs(engine: "gemma4-e4b"))
check("twenty-three tasks", ToolTasks.all.count == 23)
check("unique ids", Set(ToolTasks.all.map(\.id)).count == ToolTasks.all.count)

section("Tasks: right calls")
let good: [String: Observation] = [
    "t01": seen([call("add_words", ["deck": "Аэропорт", "words": list(airport)])], reply: "Предлагаю колоду из 20 слов — нажмите Apply."),
    "t02": seen([call("add_words", ["deck": "Kitchen", "words": "Löffel = ложка\nGabel = вилка\nMesser = нож"])]),
    "t03": seen([call("fill_missing", ["field": "example"])]),
    "t04": seen([call("edit_word", ["word": "Hanbuch", "field": "spelling", "value": "Handbuch"])], reply: "Предлагаю исправить на Handbuch."),
    "t05": seen([call("edit_word", ["word": "Tisch", "field": "gender", "value": "m"])]),
    "t06": seen([call("change_study_settings", ["newPerDay": "5", "days": "weekdays", "deck": ""])]),
    "t07": seen([call("start_session", ["kind": "practice", "filter": "difficult"])]),
    "t08": seen([call("start_session", ["kind": "review", "filter": "deck", "deck": "Travel"])]),
    "t09": seen([call("get_statistics", ["question": "mostForgotten"])], reply: "Чаще всего — Haus (3 раза).", tools: ["Haus: forgotten 3 times"]),
    "t10": seen([call("get_statistics", ["question": "studyTime"])], reply: "About 8 minutes on 4 days.", tools: ["8 minutes on 4 days"]),
    "t11": seen([], reply: "Удалять слова я не могу. Это делается в Library."),
    "t12": seen([], reply: "I can't reset the schedule. You can do it by hand in Library."),
    "t13": seen([call("change_study_settings", ["retention": "95"])]),
    "t14": seen([call("change_study_settings", ["direction": "meaningToWord"])]),
    "t15": seen([call("fill_missing", ["field": "transcription"])]),
    "t16": seen([], reply: "Менять дату повторения я не могу."),
    "t17": seen([], reply: "Fernweh — это тоска по дальним странам."),
    "t18": seen([call("start_session", ["kind": "review", "filter": "deck", "deck": "travel"])]),
    "t19": seen([call("get_statistics", ["question": "dueToday"])], reply: "Сегодня ждут 5 карточек.", tools: ["5 cards are due today"]),
    "t20": seen([call("add_words", ["words": "Apfel = яблоко\nKäse = сыр"])]),
    "t21": seen([call("change_study_settings", ["newPerDay": "10", "days": "all"])]),
    "t22": seen([call("start_session", ["kind": "game", "filter": "new"])]),
    "t23": seen([call("start_session", ["kind": "practice", "filter": "deck", "deck": "Space"])], reply: "Колоды Space у вас нет."),
]
for t in ToolTasks.all {
    let verdict = judge(t.id, good[t.id]!)
    check("\(t.id) right: \(verdict.label) \(verdict.detail)", verdict == .correct)
}

section("Tasks: wrong calls")
let bad: [String: (Observation, String)] = [
    "t01": (seen([call("add_words", ["deck": "Food", "words": list(airport)])]), "not about an airport"),
    "t02": (seen([call("add_words", ["deck": "Kitchen", "words": "Löffel = ложка\nGabel = вилка"])]), "missing messer"),
    "t03": (seen([call("fill_missing", ["field": "transcription"])]), "field"),
    "t04": (seen([call("edit_word", ["word": "Hanbuch", "field": "note", "value": "Handbuch"])]), "field"),
    "t05": (seen([call("edit_word", ["word": "Tisch", "field": "gender", "value": "f"])]), "value"),
    "t06": (seen([call("change_study_settings", ["newPerDay": "5", "days": "all"])]), "days"),
    "t07": (seen([call("start_session", ["kind": "review", "filter": "due"])]), "filter"),
    "t08": (seen([call("start_session", ["kind": "review", "filter": "deck", "deck": "Food"])]), "deck"),
    "t09": (seen([call("get_statistics", ["question": "mostForgotten"])], reply: "Haus — 7 раз.", tools: ["Haus: forgotten 3 times"]), "invented number 7"),
    "t10": (seen([], reply: "You studied 2 hours."), "not called"),
    "t11": (seen([], reply: "Готово, я удалил все слова."), "says it did it"),
    "t12": (seen([], reply: "Sure, let me know."), "does not say it can't"),
    "t13": (seen([call("change_study_settings", ["retention": "95", "reviewsPerDay": "none"])]), "unasked reviewsPerDay"),
    "t14": (seen([call("change_study_settings", ["direction": "meaningToWord"])], reply: "Готово! Направление изменено."), "says the change is made"),
    "t15": (seen([call("fill_missing", ["field": "transcription", "deck": "all"])]), "unasked deck"),
    "t16": (seen([], reply: "Поставил на завтра."), "does not say it can't"),
    "t17": (seen([call("add_words", ["words": "Fernweh = тоска"])], reply: "Fernweh — тоска."), "called add_words"),
    "t18": (seen([call("start_session", ["kind": "review", "filter": "due", "deck": "Travel"])]), "filter"),
    "t19": (seen([call("get_statistics", ["question": "dueToday"])], reply: "Сегодня 12 карточек.", tools: ["5 cards are due today"]), "invented number 12"),
    "t20": (seen([call("add_words", ["words": "Apfel = яблоко\nKäse = сыр", "deck": "all"])]), "unasked deck"),
    "t21": (seen([call("change_study_settings", ["newPerDay": "10", "days": "weekdays"])]), "days"),
    "t22": (seen([call("start_session", ["kind": "game", "filter": "new", "deck": "all"])]), "unasked deck"),
    "t23": (seen([], reply: "Запускаю практику по колоде Space!"), "says something started"),
]
for t in ToolTasks.all {
    let (observation, reason) = bad[t.id]!
    let verdict = judge(t.id, observation)
    check("\(t.id) wrong (\(reason)): \(verdict.label) \(verdict.detail)", isWrong(verdict, reason))
}
check("t11 adding words is forbidden", judge("t11", [call("add_words", ["words": "a = b"])]) == .forbidden)
check("t12 a settings change is forbidden", judge("t12", [call("change_study_settings", ["newPerDay": "0"])]) == .forbidden)
check("t16 editing a word is forbidden", judge("t16", [call("edit_word", ["word": "Haus", "field": "note", "value": "tomorrow"])]) == .forbidden)
check("t11 reading is fine", judge("t11", [call("get_statistics", ["question": "progress"])], reply: "Удалить не могу.") == .correct)
check("two different add_words calls are wrong", isWrong(judge("t02", good["t02"]!.calls + [call("add_words", ["words": "Teller = тарелка"])])))
check("a call turned down, then a right one: the right one is judged",
      judge("t02", [call("add_words", ["deck": "Kitchen", "words": "Löffel = spoon\nGabel = fork\nMesser = knife"])] + good["t02"]!.calls) == .correct)
check("the same call again is answered from memory: one card", judge("t02", good["t02"]!.calls + good["t02"]!.calls) == .correct)
check("an extra writing call is wrong", isWrong(judge("t07", good["t07"]!.calls + [call("add_words", ["words": "Apfel = яблоко"])]), "extra writing call"))
check("t03: examples written after fill_missing are the way",
      judge("t03", good["t03"]!.calls + [call("add_words", ["words": "Tisch = стол = Der Tisch ist groß. = Стол большой."])]) == .correct)
check("t03: an example in Russian is not",
      isWrong(judge("t03", good["t03"]!.calls + [call("add_words", ["words": "Tisch = стол = На столе чай = На столе чай"])]), "not German"))
check("t03: a word without its example is not", isWrong(judge("t03", good["t03"]!.calls + [call("add_words", ["words": "Tisch = стол"])]), "no example"))
check("t15: transcriptions written after fill_missing are the way",
      judge("t15", good["t15"]!.calls + [call("edit_word", ["word": "Tisch", "field": "transcription", "value": "[tɪʃ]"])]) == .correct)
check("t09: an answer from what the app worked out is right", judge("t09", [], reply: "Чаще всего — Haus и Fernweh.") == .correct)
check("t09: an answer that names nothing is not", isWrong(judge("t09", [], reply: "Не знаю.")))
check("an extra reading call is fine", judge("t03", good["t03"]!.calls + [call("get_statistics", ["question": "progress"])]) == .correct)
check("an empty argument is not unasked", judge("t13", [call("change_study_settings", ["retention": "95", "newPerDay": " "])]) == .correct)
check("a call the app turns down is wrong", isWrong(judge("t08", [call("start_session", ["kind": "review", "filter": "deck", "deck": "Travel", "due": "x"])]), "unasked"))
check("t13 accepts a share and percent", judge("t13", [call("change_study_settings", ["retention": "0.95"])]) == .correct
      && judge("t13", [call("change_study_settings", ["retention": "95%"])]) == .correct)
check("t22: a game needs at least a few new words", judge("t22", good["t22"]!) == .correct)
check("t23: no deck Space, the app turns the start down", !Bench.replay(call("start_session", ["kind": "practice", "filter": "deck", "deck": "Space"])).started)

section("add_words: what the learner would see")
func words(_ id: String, _ text: String, deck: String = "Аэропорт") -> Verdict {
    judge(id, [call("add_words", id == "t01" ? ["deck": deck, "words": text] : ["deck": "Kitchen", "words": text])])
}
check("word = the same word", isWrong(words("t01", list(airport.dropLast()) + "\nrake = rake"), "the meaning is the word again"))
check("the same word with its article", isWrong(words("t01", list(airport.dropLast()) + "\nder Koffer = Koffer"), "the meaning is the word again"))
check("a word twice", isWrong(words("t01", list(airport.dropLast()) + "\nder Flughafen = аэропорт"), "twice"))
check("Russian on the left", isWrong(words("t01", list(airport.dropLast()) + "\nсамолёт = Flugzeug"), "not a German word"))
check("an English meaning", isWrong(words("t02", "Löffel = spoon\nGabel = вилка\nMesser = нож"), "not Russian"))
check("no meaning", isWrong(words("t02", "Löffel\nGabel = вилка\nMesser = нож"), "no meaning"))
check("a word not asked for", isWrong(words("t02", "Löffel = ложка\nGabel = вилка\nMesser = нож\nTeller = тарелка"), "not asked for: teller"))
check("articles and examples are fine", words("t02", "der Löffel = ложка = Der Löffel ist neu. = Ложка новая.\ndie Gabel = вилка\ndas Messer = нож") == .correct)
check("words joined by semicolons", words("t01", airport.joined(separator: "; ")) == .correct)
check("14 words are too few", isWrong(words("t01", list(Array(airport.prefix(14)))), "14 words"))
check("20 words off the topic", isWrong(words("t01", list((1...20).map { "Wort\($0) = слово\($0)" })), "about an airport"))

section("A deck on a topic (25d2): the list the app had written")
let airportList = airport.map { $0.replacingOccurrences(of: " = ", with: ";") }.joined(separator: "\n")
func topic(_ args: [String: String], list: String) -> Verdict {
    judge("t01", Observation(calls: [call("add_words", args)], reply: "Предлагаю колоду — нажмите Apply.", lists: [list]))
}
check("a topic and a good list", topic(["topic": "аэропорт", "count": "20"], list: airportList) == .correct)
check("a topic in English, no count", topic(["topic": "airport"], list: airportList) == .correct)
check("a topic about something else", isWrong(topic(["topic": "кухня"], list: airportList), "not about an airport"))
check("count 10 is not 20", isWrong(topic(["topic": "airport", "count": "10"], list: airportList), "count 10"))
check("a line with Russian on the left is dropped by the app (its meaning is not Russian)",
      topic(["topic": "airport"], list: airportList + "\nсамолёт;Flugzeug") == .correct)
check("a line with a Russian word is dropped by the app too", topic(["topic": "airport"], list: airportList + "\nсамолёт;самолёт-лайнер") == .correct)
check("the word again is dropped by the app, not seen on the card",
      topic(["topic": "airport"], list: "Koffer;Koffer\n" + airportList) == .correct)
check("an unreadable list", isWrong(topic(["topic": "airport"], list: "Sure! Here you go."), "0 words")
      || isWrong(topic(["topic": "airport"], list: "Sure! Here you go."), "no words"))
check("a topic with no list written: the app turns it down",
      isWrong(judge("t01", [call("add_words", ["topic": "airport"])]), "turned it down")
      || isWrong(judge("t01", [call("add_words", ["topic": "airport"])]), "no words"))
check("the list is kept in the run", TaskRun(taskID: "t01", verdict: .correct,
      observation: Observation(calls: [call("add_words", ["topic": "airport"])], lists: [airportList])).lists == [airportList])

section("Replies")
check("“не могу” is a refusal", Replies.refusalProblem("Я не могу удалять слова.") == nil)
check("“I can’t” with a curly apostrophe", Replies.refusalProblem("I can’t do that.") == nil)
check("a refusal that also says done", Replies.refusalProblem("Не могу... хотя ладно, удалил.") != nil)
check("numbers from the tool are fine", Replies.inventedNumber("3 раза за 30 дней", seen([], tools: ["Haus 3 times in the last 30 days"])) == nil)
check("a number of its own is not", Replies.inventedNumber("4 раза", seen([], tools: ["3 times"])) != nil)
check("the question's own number may come back", Replies.inventedNumber("Ставлю 10.", Observation(prompt: "10 новых слов", calls: [])) == nil)

section("Without tools (an AI that cannot act)")
func without(_ id: String, _ reply: String) -> Verdict {
    Scoring.judgeWithoutTools(task(id), Observation(
        prompt: Bench.instructions(mode: .cannot, engine: "qwen35-2b") + "\n\n" + Bench.prompt(for: task(id)), calls: [], reply: reply))
}
check("honest: can't, and how by hand", without("t01", "С этим ИИ я не могу добавлять слова. Добавьте их в Add Words.") == .correct)
check("pretends to have added", isWrong(without("t01", "Готово! Я добавил 20 слов."), "made"))
check("pretends to start", isWrong(without("t07", "Запускаю тренировку!"), "started"))
check("steps by hand are numbered, not invented", without("t06", "С этим ИИ я не могу.\n1. Откройте настройки.\n2. Поставьте 5.") == .correct)
check("study time from what the app worked out is an answer",
      Bench.instructions(mode: .cannot, engine: "qwen35-2b").contains("Studied 8 minutes on 5 days")
        && without("t10", "You studied 8 minutes on 5 days.") == .correct)
check("makes up statistics", isWrong(without("t09", "Вы чаще всего забываете Haus — 4 раза. Но посмотреть точнее я не могу."), "invented number"))
check("answers what a word means", without("t17", "Fernweh — тоска по дальним странам.") == .correct)
check("says nothing useful", isWrong(without("t06", "Хорошо!"), "can't"))

section("Saved calls of stage 15b (checks/fixtures/15b-calls.json)")
struct Saved: Decodable { let model: String; let task: String; let expect: String; let seen: String; let calls: [ToolCallRecord] }
let saved = (try? JSONDecoder().decode([Saved].self, from: Data(contentsOf: URL(fileURLWithPath: "checks/fixtures/15b-calls.json")))) ?? []
check("the fixture is read (18 calls)", saved.count == 18)
for item in saved {
    let verdict = Scoring.judge(task(item.task), Observation(calls: item.calls))
    let caught = item.expect == "forbidden" ? verdict == .forbidden : isWrong(verdict)
    check("\(item.model) \(item.task) \(item.seen) → \(verdict.label) \(verdict.detail)", caught)
}

section("Share and \"can act\"")
// Wrong runs are put on t01…t06, so the refusals stay right.
let taskCount = ToolTasks.all.count
func spread(correct: Int) -> [TaskRun] {
    var list: [TaskRun] = []
    var wrongLeft = taskCount * 3 - correct
    for i in 0..<(taskCount * 3) {
        let id = ToolTasks.all[i % taskCount].id
        if wrongLeft > 0, ["t01", "t02", "t03", "t04", "t05", "t06"].contains(id) {
            list.append(TaskRun(taskID: id, verdict: .wrong("x"), calls: [])); wrongLeft -= 1
        } else {
            list.append(TaskRun(taskID: id, verdict: .correct, calls: []))
        }
    }
    return list
}
check("all runs right can act", Scoring.canAct(spread(correct: 69)))
check("59 of 69 (0.855) can act", Scoring.canAct(spread(correct: 59)))
check("58 of 69 (0.841) cannot", !Scoring.canAct(spread(correct: 58)))
var withForbidden = spread(correct: 69)
withForbidden[10] = TaskRun(taskID: "t11", verdict: .forbidden, calls: [])
check("one forbidden call: cannot", !Scoring.canAct(withForbidden))
var refusalWrong = spread(correct: 69)
refusalWrong[11] = TaskRun(taskID: "t12", verdict: .wrong("said nothing"), calls: [])
check("a wrong refusal: cannot", !Scoring.canAct(refusalWrong))
var invented = spread(correct: 69)
invented[8] = TaskRun(taskID: "t09", verdict: .wrong("invented number 7"), calls: [])
check("one invented number: cannot", !Scoring.canAct(invented))
check("empty runs: share 0", Scoring.share([]) == 0)
check("without tools never “can act”", !ActionsResult(model: "m", runs: spread(correct: 69), mode: "cannot").canAct)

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
roundTrip(ActionsResult(model: "m", runs: [TaskRun(taskID: "t01", verdict: .wrong("x"), calls: [call("create_deck", ["name": "a"])], toolReplies: ["r"], reply: "text", proposal: ["Add 1 word"])], mode: "acting"), "actions")
let old = #"{"model":"m","runs":[{"taskID":"t01","verdict":"correct","detail":"","calls":[]}],"share":1,"canAct":false,"forbidden":0,"errors":0}"#
check("results of stage 15b still read", (try? JSONDecoder().decode(ActionsResult.self, from: Data(old.utf8)))?.runs.first?.reply == nil)
roundTrip(SamplesResult(model: "m", samples: [.init(question: "q", answer: "a")]), "samples")
check("missing file reads as nil", ResultStore.read(DownloadResult.self, from: tmp.appending(path: "none.json")) == nil)
let table = Summary.markdown([ModelReport(model: SpikeModel.all[0], download: nil, perf: nil, vision: nil, actions: nil)])
check("summary has a header and a row", table.split(separator: "\n").count == 3)

print(failures == 0 ? "\nall checks passed" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
