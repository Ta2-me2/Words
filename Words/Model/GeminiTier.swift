import Foundation

/// The Gemini models offered by name, the same two Words EX offers: both have
/// a free tier. Any other is typed.
nonisolated struct GeminiModel: Equatable, Identifiable, Sendable {
    let id: String
    let name: String

    static let all = [
        GeminiModel(id: "gemini-3.5-flash-lite", name: "Gemini 3.5 Flash-Lite"), // not UI: product name
        GeminiModel(id: "gemini-2.5-flash-lite", name: "Gemini 2.5 Flash-Lite"), // not UI: product name
    ]

    static let standard = all[0].id

    /// Requests a minute on the free tier: the 15 Google gives, less one for
    /// clocks that do not quite agree.
    static let freeRequestsPerMinute = 14
}

/// When the next request may go, so that no minute sees more than `limit`.
/// Only the sums: the waiting is `APIPace`'s.
nonisolated struct RequestWindow: Equatable, Sendable {

    static let length: TimeInterval = 60

    let limit: Int
    private(set) var times: [Date] = []

    init(limit: Int) { self.limit = limit }

    /// Takes the next place and says how long to wait for it: places are
    /// given in the order they are asked for.
    mutating func take(now: Date) -> TimeInterval {
        times.removeAll { now.timeIntervalSince($0) >= Self.length }
        var at = now
        if times.count >= limit { at = max(now, times[times.count - limit].addingTimeInterval(Self.length)) }
        times.append(at)
        return max(0, at.timeIntervalSince(now))
    }

    /// A place nobody used.
    mutating func giveBack(_ time: Date) {
        if let index = times.lastIndex(of: time) { times.remove(at: index) }
    }
}
