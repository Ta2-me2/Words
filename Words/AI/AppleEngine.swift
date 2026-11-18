import Foundation
import FoundationModels
import Security

/// Apple Intelligence — on the Mac, or Private Cloud Compute for an app that
/// has been granted it.
final class AppleEngine: AIEngine {

    let choice = AIEngineChoice.apple
    let name = "Apple Intelligence" // not UI: product name
    /// Whether the answers come from Private Cloud Compute.
    let isCloud: Bool
    var place: String { isCloud ? "Private Cloud Compute" : String(localized: "on this Mac") } // not UI: Private Cloud Compute is a product name

    init() {
        isCloud = Self.canUseCloud
    }

    /// For Settings, which shows Apple's row whatever is chosen.
    static var currentReadiness: AIReadiness {
        switch SystemLanguageModel.default.availability {
        case .available: .ready
        case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
        case .unavailable(.modelNotReady): .preparing
        case .unavailable: .unsupported
        }
    }

    var readiness: AIReadiness { Self.currentReadiness }

    /// Whether Wordy's actions are given to Apple Intelligence: not since
    /// stage 25d2 — on the app's own tools it got 68 % right and wrote
    /// "tomorrow" into the example of a word asked to come back tomorrow
    /// (DECISIONS п. 182). It says plainly that it cannot instead. Its tool
    /// calls still serve the library search in the cloud.
    static let acts = false

    var canAct: Bool { Self.acts }

    var capabilities: AICapabilities {
        // It calls tools (the library search in the cloud); whether it is
        // given Wordy's actions is `acts` (DECISIONS п. 182).
        var result: AICapabilities = [.toolCalling]
        if #available(macOS 27, *) {
            let vision = isCloud
                ? PrivateCloudComputeLanguageModel().capabilities.contains(.vision)
                : SystemLanguageModel.default.capabilities.contains(.vision)
            if vision { result.insert(.seesPictures) }
        }
        return result
    }

    func makeSession(instructions: String, tools: [AITool], history: [AIHistoryEntry]) -> any AISession {
        let wrapped = tools.compactMap(FoundationTool.init)
        let isCloud = isCloud
        return FoundationModelsSession(engineName: name) {
            if !history.isEmpty {
                let transcript = TranscriptHistory.transcript(instructions: instructions, tools: wrapped, history: history)
                if isCloud, #available(macOS 27, *) {
                    return LanguageModelSession(model: PrivateCloudComputeLanguageModel(), tools: wrapped, transcript: transcript)
                }
                return LanguageModelSession(tools: wrapped, transcript: transcript)
            }
            if isCloud, #available(macOS 27, *) {
                return LanguageModelSession(
                    model: PrivateCloudComputeLanguageModel(),
                    tools: wrapped,
                    instructions: instructions
                )
            }
            return LanguageModelSession(tools: wrapped, instructions: instructions)
        }
    }

    func unload() async {}

    // MARK: - Private Cloud Compute

    /// Private Cloud Compute is a managed entitlement Apple grants to an app.
    /// Without it every request fails, so it is only tried by an app that has
    /// it — and then only when the service says it is ready.
    private static var canUseCloud: Bool {
        guard #available(macOS 27, *), hasCloudEntitlement else { return false }
        return PrivateCloudComputeLanguageModel().isAvailable
    }

    private static var hasCloudEntitlement: Bool {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.private-cloud-compute" as CFString, nil)
        else { return false }
        return (value as? Bool) == true
    }
}
