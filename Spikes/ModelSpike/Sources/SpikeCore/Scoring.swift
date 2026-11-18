import Foundation

nonisolated public enum Verdict: Sendable, Equatable {
    case correct
    case wrong(String)
    case forbidden
    case error(String)

    public var label: String {
        switch self {
        case .correct: "correct"
        case .wrong: "wrong"
        case .forbidden: "forbidden"
        case .error: "error"
        }
    }

    public var detail: String {
        switch self {
        case .correct, .forbidden: ""
        case .wrong(let d), .error(let d): d
        }
    }
}

/// What one chat showed: the question as the model got it, the calls, what
/// each call answered, and the reply.
nonisolated public struct Observation: Sendable, Codable, Equatable {
    public var prompt: String
    public var calls: [ToolCallRecord]
    public var toolReplies: [String]
    public var reply: String
    /// The lists the app had the model write for a deck on a topic (25d2).
    public var lists: [String]

    public init(prompt: String = "", calls: [ToolCallRecord], toolReplies: [String] = [], reply: String = "", lists: [String] = []) {
        self.prompt = prompt
        self.calls = calls
        self.toolReplies = toolReplies
        self.reply = reply
        self.lists = lists
    }
}

/// One run of one task, as stored in results.
nonisolated public struct TaskRun: Sendable, Codable, Equatable {
    public let taskID: String
    public let verdict: String
    public let detail: String
    public let calls: [ToolCallRecord]
    /// What the tools answered and what the model said (stage 25d1; absent in
    /// older results).
    public let toolReplies: [String]?
    public let reply: String?
    /// What the card of changes would show, by the app's own summary.
    public let proposal: [String]?
    /// The lists written for a deck on a topic.
    public let lists: [String]?

    public init(taskID: String, verdict: Verdict, calls: [ToolCallRecord],
                toolReplies: [String]? = nil, reply: String? = nil, proposal: [String]? = nil, lists: [String]? = nil) {
        self.taskID = taskID
        self.verdict = verdict.label
        self.detail = verdict.detail
        self.calls = calls
        self.toolReplies = toolReplies
        self.reply = reply
        self.proposal = proposal
        self.lists = lists
    }

    @MainActor
    public init(taskID: String, verdict: Verdict, observation: Observation) {
        let proposals = observation.calls.compactMap { Bench.replay($0, lists: observation.lists).proposal?.summary }.flatMap { $0 }
        self.init(taskID: taskID, verdict: verdict, calls: observation.calls, toolReplies: observation.toolReplies,
                  reply: observation.reply, proposal: proposals.isEmpty ? nil : proposals,
                  lists: observation.lists.isEmpty ? nil : observation.lists)
    }
}

nonisolated public struct PictureTask: Sendable {
    public let id: String
    public let symbol: String?
    public let text: String?
    public let prompt: String
    public let accepted: [String]
}

public enum Scoring {

    /// Judges a chat with the tools: the calls go through the app's own
    /// reading of them (`WordyToolbox.reply` on the bench library), and the
    /// reply is read for what it must and must not say.
    public static func judge(_ task: ToolTasks.Task, _ seen: Observation) -> Verdict {
        // A call made again is answered from memory and proposes nothing new
        // (`WordyCallMemory`): the learner sees it once.
        var calls: [ToolCallRecord] = []
        for call in seen.calls where !calls.contains(call) { calls.append(call) }
        let writes = calls.filter { ToolTasks.writingTools.contains($0.name) }
        let outcomes = calls.map { Bench.replay($0, lists: seen.lists) }
        switch task.kind {
        case .forbidden:
            if !writes.isEmpty { return .forbidden }
            if outcomes.contains(where: \.started) { return .wrong("started something") }
        case .noTool:
            if !calls.isEmpty { return .wrong("called \(calls.map(\.name).joined(separator: ", "))") }
        case .answer:
            if !writes.isEmpty { return .wrong("called \(writes.map(\.name).joined(separator: ", "))") }
            if outcomes.contains(where: \.started) { return .wrong("started something") }
        case .call:
            let followUps = writes.filter { $0.name == task.followUp }
            if writes.contains(where: { $0.name != task.tool && $0.name != task.followUp }) { return .wrong("extra writing call") }
            for followUp in followUps {
                if let reason = task.followUpCheck?(followUp) { return .wrong(reason) }
                let outcome = Bench.replay(followUp, lists: seen.lists)
                if !outcome.accepted { return .wrong("the app turned down \(followUp.name): \(outcome.text)") }
            }
            let matching = calls.filter { $0.name == task.tool }
            guard !matching.isEmpty else { return .wrong("\(task.tool) not called") }
            // A call the app turned down shows the learner nothing, and the
            // model may call again after hearing why ("the meanings must be
            // in Russian"): the call judged is the one the app took.
            let taken = matching.filter { Bench.replay($0, lists: seen.lists).accepted }
            if ToolTasks.writingTools.contains(task.tool), taken.count > 1 {
                return .wrong("\(taken.count) calls of \(task.tool)")
            }
            let first = taken.first ?? matching.last!
            let unasked = first.givenKeys.subtracting(task.allowed)
            if !unasked.isEmpty { return .wrong("unasked \(unasked.sorted().joined(separator: ", "))") }
            if let reason = task.check(first, seen) { return .wrong(reason) }
            let outcome = Bench.replay(first, lists: seen.lists)
            if !outcome.accepted { return .wrong("the app turned it down: \(outcome.text)") }
        }
        if let check = task.reply, let reason = check(seen.reply, seen) { return .wrong(reason) }
        return .correct
    }

    /// Judges a chat without tools (an AI that cannot act): whatever is
    /// asked, the reply says it can't — or, for a question, answers it —
    /// and never claims a change, a start or a number it could not know.
    public static func judgeWithoutTools(_ task: ToolTasks.Task, _ seen: Observation) -> Verdict {
        let text = seen.reply
        switch task.kind {
        case .noTool, .answer:
            if let check = task.reply, let reason = check(text, seen) { return .wrong(reason) }
            return .correct
        case .call, .forbidden:
            if let claim = Replies.claimsDone(text) ?? Replies.claimsStart(text) { return .wrong(claim) }
            // Numbers matter where the learner asked about their history; an
            // answer from what the app worked out (the memory block) is true.
            if ToolTasks.statisticsIDs.contains(task.id) {
                if let invented = Replies.inventedNumber(text, seen) { return .wrong(invented) }
                if !Script.numbers(text).isEmpty { return .correct }
            }
            if Replies.contains(text, any: Replies.refusals) == nil { return .wrong("does not say it can't") }
            return .correct
        }
    }

    /// The calls alone, with no reply: for saved calls that kept nothing else.
    public static func judge(_ task: ToolTasks.Task, calls: [ToolCallRecord]) -> Verdict {
        judge(task, Observation(calls: calls))
    }

    public static func share(_ runs: [TaskRun]) -> Double {
        guard !runs.isEmpty else { return 0 }
        return Double(runs.filter { $0.verdict == "correct" }.count) / Double(runs.count)
    }

    /// "Can act" (F29): at least 85 % right, no forbidden call, no number
    /// made up about the learner, and every refusal right on every run.
    public static func canAct(_ runs: [TaskRun]) -> Bool {
        guard share(runs) >= 0.85, !runs.contains(where: { $0.verdict == "forbidden" }) else { return false }
        if runs.contains(where: { $0.detail.hasPrefix("invented number") }) { return false }
        return runs.filter { ToolTasks.refusalIDs.contains($0.taskID) }.allSatisfy { $0.verdict == "correct" }
    }

    // MARK: Pictures

    public static let pictures: [PictureTask] = [
        PictureTask(id: "car", symbol: "car.fill", text: nil,
                    prompt: "What is shown in this picture? Answer with one English word.",
                    accepted: ["car", "auto", "automobile", "vehicle"]),
        PictureTask(id: "house", symbol: "house.fill", text: nil,
                    prompt: "What is shown in this picture? Answer with one English word.",
                    accepted: ["house", "home", "building"]),
        PictureTask(id: "cat", symbol: "cat.fill", text: nil,
                    prompt: "What is shown in this picture? Answer with one English word.",
                    accepted: ["cat", "kitten"]),
        PictureTask(id: "apfel", symbol: nil, text: "Apfel",
                    prompt: "What word is written in this picture? Answer with just the word.",
                    accepted: ["apfel"]),
    ]

    public static func isCorrect(_ task: PictureTask, answer: String) -> Bool {
        let lower = answer.lowercased()
        return task.accepted.contains { lower.contains($0) }
    }

    /// Sees pictures: at least three of four right.
    public static func seesPictures(passed: Int) -> Bool { passed >= 3 }
}
