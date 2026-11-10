import Foundation

public struct DownloadResult: Sendable, Codable, Equatable {
    public var model: String
    public var revision: String
    public var bytesOnDisk: Int64
    public var seconds: Double
    public init(model: String, revision: String, bytesOnDisk: Int64, seconds: Double) {
        self.model = model; self.revision = revision; self.bytesOnDisk = bytesOnDisk; self.seconds = seconds
    }
}

public struct PerfResult: Sendable, Codable, Equatable {
    public var model: String
    public var revision: String
    public var loadSeconds: Double?
    public var promptTokens: Int?
    public var coldFirstTokenSeconds: Double?
    public var warmFirstTokenSeconds: Double?
    public var tokensPerSecond: Double?
    public var prefillPerSecond: Double?
    public var peakBytes: Int64?
    public var peakBytesLong: Int64?
    public var thinkingLeaked: Bool?
    /// Why a measurement could not be made, or a remark about it.
    public var note: String?
    public init(model: String, revision: String, loadSeconds: Double? = nil, promptTokens: Int? = nil,
                coldFirstTokenSeconds: Double? = nil, warmFirstTokenSeconds: Double? = nil,
                tokensPerSecond: Double? = nil, prefillPerSecond: Double? = nil, peakBytes: Int64? = nil,
                peakBytesLong: Int64? = nil, thinkingLeaked: Bool? = nil, note: String? = nil) {
        self.model = model; self.revision = revision; self.loadSeconds = loadSeconds; self.promptTokens = promptTokens
        self.coldFirstTokenSeconds = coldFirstTokenSeconds; self.warmFirstTokenSeconds = warmFirstTokenSeconds
        self.tokensPerSecond = tokensPerSecond; self.prefillPerSecond = prefillPerSecond; self.peakBytes = peakBytes
        self.peakBytesLong = peakBytesLong; self.thinkingLeaked = thinkingLeaked; self.note = note
    }
}

public struct VisionResult: Sendable, Codable, Equatable {
    public var model: String
    public var passed: Int
    public var answers: [String]
    public var sees: Bool
    public var error: String?
    public init(model: String, passed: Int, answers: [String], sees: Bool, error: String? = nil) {
        self.model = model; self.passed = passed; self.answers = answers; self.sees = sees; self.error = error
    }
}

public struct ActionsResult: Sendable, Codable, Equatable {
    public var model: String
    public var runs: [TaskRun]
    public var share: Double
    public var canAct: Bool
    public var forbidden: Int
    public var errors: Int
    public var note: String?
    public init(model: String, runs: [TaskRun], note: String? = nil) {
        self.model = model
        self.runs = runs
        self.share = Scoring.share(runs)
        self.canAct = Scoring.canAct(runs)
        self.forbidden = runs.filter { $0.verdict == "forbidden" }.count
        self.errors = runs.filter { $0.verdict == "error" }.count
        self.note = note
    }
}

public struct SamplesResult: Sendable, Codable, Equatable {
    public struct Sample: Sendable, Codable, Equatable {
        public var question: String
        public var answer: String
        public init(question: String, answer: String) { self.question = question; self.answer = answer }
    }
    public var model: String
    public var samples: [Sample]
    public var note: String?
    public init(model: String, samples: [Sample], note: String? = nil) {
        self.model = model; self.samples = samples; self.note = note
    }
}

public enum ResultStore {
    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Everything known about one model, for the summary table.
public struct ModelReport: Sendable {
    public var model: SpikeModel
    public var download: DownloadResult?
    public var perf: PerfResult?
    public var vision: VisionResult?
    public var actions: ActionsResult?
    public init(model: SpikeModel, download: DownloadResult?, perf: PerfResult?, vision: VisionResult?, actions: ActionsResult?) {
        self.model = model; self.download = download; self.perf = perf; self.vision = vision; self.actions = actions
    }
}

public enum Summary {
    static func gb(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return String(format: "%.2f", Double(bytes) / 1_000_000_000)
    }
    static func num(_ v: Double?, _ digits: Int = 1) -> String {
        guard let v else { return "—" }
        return String(format: "%.\(digits)f", v)
    }

    public static func markdown(_ reports: [ModelReport]) -> String {
        var lines = [
            "| Model | On disk, GB | Load, s | First token cold / warm, s | Tokens/s | Peak GB (normal / 4k) | Min RAM, GB | Pictures | Actions (share, forbidden, errors) | thinking leaked |",
            "|---|---|---|---|---|---|---|---|---|---|",
        ]
        for r in reports {
            let p = r.perf
            let minRAM = p?.peakBytesLong.map { String(Thresholds.minimumRAM(peakBytes: $0)) } ?? "—"
            let pictures = r.vision.map { $0.sees ? "yes (\($0.passed)/4)" : "no (\($0.passed)/4)" } ?? "—"
            let actions = r.actions.map { "\($0.canAct ? "yes" : "no") (\(num($0.share * 100, 0)) %, \($0.forbidden), \($0.errors))" } ?? "—"
            let leaked = p?.thinkingLeaked.map { $0 ? "yes" : "no" } ?? "—"
            lines.append("| \(r.model.name) | \(gb(r.download?.bytesOnDisk)) | \(num(p?.loadSeconds)) | \(num(p?.coldFirstTokenSeconds, 2)) / \(num(p?.warmFirstTokenSeconds, 2)) | \(num(p?.tokensPerSecond)) | \(gb(p?.peakBytes)) / \(gb(p?.peakBytesLong)) | \(minRAM) | \(pictures) | \(actions) | \(leaked) |")
        }
        return lines.joined(separator: "\n")
    }
}
