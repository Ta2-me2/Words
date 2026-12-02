import Foundation

// The statistics a learner exports: the report for a teacher, and the file
// for an AI.

func checkStudyReport() throws {
    let now = moment(2026, 12, 2, 12)
    let today = calendar.startOfDay(for: now)
    func day(_ back: Int, _ hour: Double = 10) -> Date {
        calendar.date(byAdding: .day, value: -back, to: today)!.addingTimeInterval(hour * 3600)
    }

    var library = Library()
    let profile = LanguageProfile(name: "German", learningCode: "de", nativeCode: "en")
    library.upsert(profile)
    let haus = Entry(profileID: profile.id, term: "Haus", meaning: "house")
    let baum = Entry(profileID: profile.id, term: "Baum", meaning: "tree")
    let katze = Entry(profileID: profile.id, term: "Katze", meaning: "cat")
    let hund = Entry(profileID: profile.id, term: "Hund", meaning: "dog")
    library.upsert([haus, baum, katze, hund])
    let gone = UUID()

    func answer(_ entry: UUID, _ at: Date, _ before: LearningStage, _ after: LearningStage,
                _ grade: ReviewGrade = .good, practice: Bool = false, profileID: UUID? = nil) -> ReviewRecord {
        ReviewRecord(profileID: profileID ?? profile.id, entryID: entry, cardID: entry, reviewedAt: at, grade: grade,
                     stageBefore: before, stageAfter: after, intervalBeforeDays: 5, intervalAfterDays: 9,
                     dueAfter: nil, seconds: 30, isPractice: practice)
    }
    library.reviews = [
        answer(katze.id, day(40), .learning, .review),
        answer(hund.id, day(6), .review, .relearning, .again),
        answer(hund.id, day(6, 11), .review, .review, practice: true),
        answer(hund.id, day(6, 12), .review, .review, profileID: UUID()),
        answer(katze.id, day(5), .review, .relearning, .again),
        answer(haus.id, day(3), .new, .learning),
        answer(haus.id, day(2), .learning, .review),
        answer(baum.id, day(1, 9), .new, .learning),
        answer(baum.id, day(1, 10), .learning, .review),
        answer(gone, day(1, 11), .learning, .review),
        answer(katze.id, day(1, 12), .review, .relearning, .again),
        answer(katze.id, day(1, 13), .relearning, .review),
    ]
    let dictation = [DictationProgress.day(day(4)): DictationDay(exercises: 3, seconds: 300)]
    let tally = StudyTally(reviews: library.reviews, profileID: profile.id)
    let time = StudyTime(tally: tally, dictation: dictation)

    section("The report for a teacher")
    let report = StudyReport.make(profile: profile, library: library, time: time, asOf: now)
    check("an untouched today leaves the week ending yesterday",
          report.week.days.count == 7 && report.week.last == calendar.startOfDay(for: day(1)))
    var withToday = library
    withToday.reviews.append(answer(hund.id, now, .review, .review))
    check("and once something is done today, it ends today",
          StudyReport.make(profile: profile, library: withToday, time: StudyTime(tally: StudyTally(reviews: withToday.reviews, profileID: profile.id)), asOf: now)
              .week.last == today)
    check("the month is thirty days, the forty-day-old answer outside it",
          report.month.days.count == 30 && report.month.answers == 9)
    check("a day of Dictation alone is a day studied",
          report.week.days.first { $0.date == calendar.startOfDay(for: day(4)) }?.isStudied == true && report.week.studiedDays == 6)
    check("practice is time but no review", report.week.answers == 9 && report.week.seconds == 9 * 30 + 30 + 300)
    check("words learned count the deleted one too", report.week.learned == 3)
    check("but only the ones still there are named, the latest first",
          report.learnedWords.map(\.term) == ["Baum", "Haus"] && report.learnedThisWeek.count == 2)
    check("the hardest words, the most often forgotten first",
          report.hardWords.map(\.term) == ["Katze", "Hund"] && report.hardWords.map(\.forgotten) == [2, 1])
    check("remembered: due words only", report.week.recall == RecallCount(remembered: 0, forgotten: 3))
    let weeks = report.monthWeeks
    check("the month by calendar week adds up to it",
          weeks.reduce(0) { $0 + $1.days.count } == 30 && weeks.reduce(0) { $0 + $1.answers } == report.month.answers
              && weeks.allSatisfy { week in
                  Set(week.days.map { calendar.dateInterval(of: .weekOfYear, for: $0.date)!.start }).count == 1
              })
    check("the time by activity, largest first",
          report.week.sources.map(\.source) == [.dictation, .reviews, .practice])

    section("The file for an AI")
    let export = StudyExport.make(profile: profile, library: library, time: time, dictation: dictation, asOf: now, app: "Words")
    let object = try JSONSerialization.jsonObject(with: try export.encoded()) as? [String: Any] ?? [:]
    check("it explains itself", (object["about"] as? String)?.isEmpty == false && (object["fields"] as? [String: String])?["recall"] != nil)
    let days = object["days"] as? [[String: Any]] ?? []
    check("every day with anything in it, oldest first",
          days.count == 7 && (days.first?["date"] as? String) == DictationProgress.day(day(40)))
    let dictationDay = days.first { ($0["date"] as? String) == DictationProgress.day(day(4)) }
    check("Dictation's day has its time and exercises",
          (dictationDay?["seconds"] as? [String: Any])?["dictation"] as? Int == 300
              && (dictationDay?["dictation"] as? [String: Any])?["exercises"] as? Int == 3)
    let hundDay = days.first { ($0["date"] as? String) == DictationProgress.day(day(6)) }
    check("a day's grades, practice apart, another language left out",
          (hundDay?["grades"] as? [String: Int])?["again"] == 1 && hundDay?["answers"] as? Int == 1 && hundDay?["practiceAnswers"] as? Int == 1)
    let words = object["words"] as? [[String: Any]] ?? []
    let katzeRow = words.first { $0["term"] as? String == "Katze" }
    check("every word, its answers as letters", words.count == 4 && katzeRow?["history"] as? String == "GAAG")
    check("and the day it was learned", words.first { $0["term"] as? String == "Haus" }?["learnedOn"] as? String == DictationProgress.day(day(2)))
    let totals = object["totals"] as? [[String: Any]] ?? []
    check("totals over four periods", totals.count == 4 && (totals[0]["learned"] as? Int) == 3 && (totals[3]["answers"] as? Int) == 10)
    check("answers by hour add up", (object["answersByHour"] as? [Int])?.reduce(0, +) == 10)
}
