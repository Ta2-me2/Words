import Foundation

/// The time of one language, from everywhere it is kept, worked out once for
/// as long as none of them changes. Home and Statistics show the same count.
final class StudyTimeData {

    private struct Key: Equatable {
        var revision: Int
        var logRevision: Int
        var profileID: UUID
        var dictation: [String: DictationDay]
        var calendar: Calendar
    }

    private let memo = Memo<Key, StudyTime>()

    func time(
        of profile: LanguageProfile, in library: Library, revision: Int,
        dictation: [String: DictationDay], log: StudyTimeLog, logRevision: Int,
        tally: () -> StudyTally, calendar: Calendar = .current
    ) -> StudyTime {
        let key = Key(revision: revision, logRevision: logRevision, profileID: profile.id, dictation: dictation, calendar: calendar)
        return memo.value(for: key) {
            StudyTime(tally: tally(), dictation: dictation, log: log.days(for: profile, among: library.profiles))
        }
    }
}
