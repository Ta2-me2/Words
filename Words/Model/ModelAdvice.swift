import Foundation

/// What is known about this Mac when a model is offered.
nonisolated struct MacFacts: Equatable, Sendable {
    var memoryBytes: UInt64
    /// Free on the volume the models are kept on.
    var freeDiskBytes: Int64
}

/// What can be done with a model on this Mac, and if nothing, why.
nonisolated enum ModelOffer: Equatable, Sendable {
    case installed
    case recommended
    case available
    case needsMemory(gigabytes: Int, has: Int)
    case needsDisk(bytes: Int64, free: Int64)
}

/// Which model suits this Mac (DECISIONS п. 98, 108).
///
/// A model fits when its peak memory with a long request is no more than half
/// of the Mac's memory: the rest is the system, the browser and Words.
nonisolated enum ModelAdvice {
    static let ramSteps = [8, 16, 24, 32]
    static let memoryShare = 0.5
    /// Left free after a download.
    static let diskMargin: Int64 = 2_000_000_000

    static func gigabytes(ofMemory bytes: UInt64) -> Int {
        Int((Double(bytes) / 1_073_741_824).rounded())
    }

    /// The smallest Mac, in gigabytes, the model fits in.
    static func minimumRAM(of model: LocalModel) -> Int {
        for gigabytes in ramSteps where Double(model.peakBytes) <= memoryShare * Double(gigabytes) * 1_000_000_000 {
            return gigabytes
        }
        return 64
    }

    /// Among the models that fit: one that can act first (Wordy's actions
    /// need it), then the heavier.
    static func recommended(memoryBytes: UInt64, among models: [LocalModel] = LocalModel.all) -> LocalModel? {
        let gigabytes = gigabytes(ofMemory: memoryBytes)
        return models
            .filter { minimumRAM(of: $0) <= gigabytes }
            .max { lhs, rhs in
                let left = (lhs.capabilities.contains(.toolCalling) ? 1 : 0, lhs.downloadBytes)
                let right = (rhs.capabilities.contains(.toolCalling) ? 1 : 0, rhs.downloadBytes)
                return left < right
            }
    }

    /// Free space a download needs: what is still to come, and the margin.
    static func requiredDisk(for model: LocalModel, alreadyDownloaded: Int64) -> Int64 {
        max(0, model.downloadBytes - alreadyDownloaded) + diskMargin
    }

    static func offer(
        for model: LocalModel,
        facts: MacFacts,
        downloadedBytes: Int64,
        installed: Bool
    ) -> ModelOffer {
        if installed { return .installed }
        let has = gigabytes(ofMemory: facts.memoryBytes)
        let needed = minimumRAM(of: model)
        if needed > has { return .needsMemory(gigabytes: needed, has: has) }
        let disk = requiredDisk(for: model, alreadyDownloaded: downloadedBytes)
        if facts.freeDiskBytes < disk { return .needsDisk(bytes: disk, free: facts.freeDiskBytes) }
        return recommended(memoryBytes: facts.memoryBytes)?.id == model.id ? .recommended : .available
    }
}
