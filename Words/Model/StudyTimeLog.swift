import Foundation

/// The time of what keeps no days of its own: WordFall, which the app counts
/// as it is played, and Practice in Words EX, which the browser sends.
///
/// `StudyTime.json` beside the library. Reviews, practice and Dictation are
/// not in it: their time is in the history and in Dictation's own file.
nonisolated struct StudyTimeLog: Codable, Hashable, Sendable {

    static let currentVersion = 1
    static let longestDay: Double = 86_400

    var formatVersion = currentVersion
    /// Language id → day (`yyyy-MM-dd`) → seconds.
    var wordFall: [String: [String: Double]] = [:]
    /// Browser → "en-ru" → day → seconds. Each browser sends the day's whole
    /// sum, so one sent twice is counted once.
    var browsers: [String: [String: [String: Double]]] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? Self.currentVersion
        wordFall = try container.decodeIfPresent([String: [String: Double]].self, forKey: .wordFall) ?? [:]
        browsers = try container.decodeIfPresent([String: [String: [String: Double]]].self, forKey: .browsers) ?? [:]
    }

    mutating func addWordFall(_ seconds: Double, profileID: UUID, day: String) {
        guard seconds > 0 else { return }
        let before = wordFall[profileID.uuidString]?[day] ?? 0
        wordFall[profileID.uuidString, default: [:]][day] = min(Self.longestDay, before + seconds)
    }

    mutating func forget(profileID: UUID) {
        wordFall[profileID.uuidString] = nil
    }

    /// Whether anything in it was news. A day's sum only grows: a file that
    /// arrives late, or twice, takes nothing back.
    @discardableResult
    mutating func take(_ time: BrowserStudyTime) -> Bool {
        var changed = false
        for item in time.items {
            let pair = Self.pair(item.learningCode, item.nativeCode)
            let before = browsers[time.device]?[pair]?[item.day] ?? 0
            let seconds = min(Self.longestDay, item.seconds)
            guard seconds > before else { continue }
            browsers[time.device, default: [:]][pair, default: [:]][item.day] = seconds
            changed = true
        }
        return changed
    }

    /// What of it belongs to one language.
    nonisolated struct Days: Hashable, Sendable {
        var wordFall: [String: Double] = [:]
        var wordsEX: [String: Double] = [:]
    }

    /// Practice in the browser belongs to the language of the same pair. With
    /// none, to the first one that learns the same language: the meanings may
    /// be set to another language there.
    func days(for profile: LanguageProfile, among profiles: [LanguageProfile]) -> Days {
        var out = Days(wordFall: wordFall[profile.id.uuidString] ?? [:])
        let mine = profiles.filter { $0.learningCode == profile.learningCode }
        let pairs = Set(mine.map { Self.pair($0.learningCode, $0.nativeCode) })
        for byPair in browsers.values {
            for (pair, days) in byPair {
                let owner: LanguageProfile?
                if pairs.contains(pair) {
                    owner = mine.first { Self.pair($0.learningCode, $0.nativeCode) == pair }
                } else {
                    owner = pair.hasPrefix(profile.learningCode + "→") ? mine.first : nil
                }
                guard owner?.id == profile.id else { continue }
                out.wordsEX.merge(days, uniquingKeysWith: +)
            }
        }
        return out
    }

    /// Not a hyphen: a language's code may have one of its own.
    private static func pair(_ learning: String, _ native: String) -> String { "\(learning)→\(native)" }
}

/// The time a browser's Practice took, as it sends it (BRIDGE.md, `time.put`).
nonisolated struct BrowserStudyTime: Equatable, Sendable {

    nonisolated struct Item: Equatable, Sendable {
        var learningCode: String
        var nativeCode: String
        /// `yyyy-MM-dd`, the learner's own day.
        var day: String
        /// All of that day so far, not what was added.
        var seconds: Double
    }

    nonisolated enum Failure: Error, LocalizedError, Equatable {
        case notTime, unknownVersion

        var errorDescription: String? {
            switch self {
            case .notTime: String(localized: "It is not a record of time spent.")
            case .unknownVersion: String(localized: "It was written by a newer version of the bridge.")
            }
        }
    }

    static let fileExtension = "wordstime"

    var device: String
    var items: [Item]

    init(device: String, items: [Item]) {
        self.device = device
        self.items = items
    }

    init(parsing data: Data) throws {
        guard let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Failure.notTime }
        guard let v = body["v"] as? NSNumber, v.intValue == 1, v.doubleValue == 1 else { throw Failure.unknownVersion }
        guard let device = body["device"] as? String, !device.isEmpty, let raw = body["items"] as? [Any] else { throw Failure.notTime }
        items = try raw.map { element in
            guard let fields = element as? [String: Any],
                  let learning = fields["learningCode"] as? String, !learning.isEmpty,
                  let native = fields["nativeCode"] as? String, !native.isEmpty,
                  let day = fields["day"] as? String, StudyTime.date(of: day, calendar: Calendar(identifier: .gregorian)) != nil,
                  let seconds = (fields["seconds"] as? NSNumber)?.doubleValue, seconds.isFinite, seconds >= 0
            else { throw Failure.notTime }
            return Item(learningCode: learning, nativeCode: native, day: day, seconds: seconds)
        }
        self.device = device
    }
}
