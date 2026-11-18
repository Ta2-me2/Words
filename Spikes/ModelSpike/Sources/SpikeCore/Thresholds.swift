import Foundation

/// What was measured about one model, as the recommendation needs it.
nonisolated public struct Measured: Sendable, Equatable {
    public let id: String
    public let tokensPerSecond: Double
    public let peakBytesLong: Int64
    public let bytesOnDisk: Int64
    public let canAct: Bool

    public init(id: String, tokensPerSecond: Double, peakBytesLong: Int64, bytesOnDisk: Int64, canAct: Bool) {
        self.id = id
        self.tokensPerSecond = tokensPerSecond
        self.peakBytesLong = peakBytesLong
        self.bytesOnDisk = bytesOnDisk
        self.canAct = canAct
    }
}

nonisolated public enum Thresholds {
    public static let ramSteps = [8, 16, 24, 32]
    /// The share of memory a model may take; the rest is the system, the browser and Words.
    public static let memoryShare = 0.5
    public static let minimumSpeed = 12.0
    public static let diskMargin: Int64 = 2_000_000_000

    /// The smallest Mac (in GB) a model with this peak memory fits in.
    public static func minimumRAM(peakBytes: Int64) -> Int {
        for gb in ramSteps where Double(peakBytes) <= memoryShare * Double(gb) * 1_000_000_000 {
            return gb
        }
        return 64
    }

    /// Among the models that fit this Mac's memory and are fast enough, one
    /// that can act is preferred (Wordy's actions need it), then the heavier.
    public static func recommended(models: [Measured], ramBytes: UInt64) -> String? {
        let gb = Int((Double(ramBytes) / 1_073_741_824).rounded())
        return models
            .filter { minimumRAM(peakBytes: $0.peakBytesLong) <= gb && $0.tokensPerSecond >= minimumSpeed }
            .max { ($0.canAct ? 1 : 0, $0.bytesOnDisk) < ($1.canAct ? 1 : 0, $1.bytesOnDisk) }?
            .id
    }

    public static func requiredDisk(bytesOnDisk: Int64) -> Int64 {
        bytesOnDisk + diskMargin
    }
}
