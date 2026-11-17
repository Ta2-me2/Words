import Foundation
import FoundationModels
import WordsCompanion

extension LocalModel {
    /// What the package needs to fetch and run it.
    var weights: ModelWeights {
        ModelWeights(
            name: name,
            repository: repository,
            revision: revision,
            stopTokens: Set(stopTokens),
            seesPictures: capabilities.contains(.seesPictures),
            callsTools: capabilities.contains(.toolCalling)
        )
    }
}

/// A model installed on this Mac, run by MLX.
final class LocalModelEngine: AIEngine {

    let choice: AIEngineChoice
    /// `nil` for an id the catalogue no longer has, Gemma 3 from 1.x among
    /// them. It stays chosen and says so rather than quietly becoming Apple
    /// Intelligence: words must not change hands without the learner choosing
    /// it (С16).
    let model: LocalModel?
    let name: String
    let place = String(localized: "on this Mac")
    let isCloud = false
    private let folder: URL

    init(modelID: String, folder: URL) {
        choice = .local(modelID)
        model = LocalModel.named(modelID)
        name = LocalModel.displayName(for: modelID)
        self.folder = folder
    }

    /// The bridge from MLX to a Foundation Models session needs macOS 27.
    static var canRunHere: Bool {
        if #available(macOS 27, *) { return true }
        return false
    }

    var capabilities: AICapabilities {
        model?.engineCapabilities(canRun: Self.canRunHere) ?? []
    }

    var readiness: AIReadiness {
        let folder = folder
        return LocalModel.readiness(for: choice.stored, canRun: Self.canRunHere) {
            ModelFolder.isInstalled($0, in: folder)
        }
    }

    func makeSession(instructions: String, tools: [AITool], history: [AIHistoryEntry]) -> any AISession {
        let wrapped = tools.compactMap(FoundationTool.init)
        let model = model
        let name = name
        let folder = folder
        return FoundationModelsSession(engineName: name) {
            guard let model else { throw AIFailure.modelMissing(name) }
            guard #available(macOS 27, *) else {
                throw AIFailure.other(AIText.problem(.unsupported) ?? "")
            }
            let mlx = CompanionStore.languageModel(
                model.weights,
                cacheDirectory: folder,
                folder: { ModelFolder.installedSnapshot(of: model, in: folder) }
            )
            if !history.isEmpty {
                return LanguageModelSession(
                    model: mlx, tools: wrapped,
                    transcript: TranscriptHistory.transcript(instructions: instructions, tools: wrapped, history: history))
            }
            return LanguageModelSession(model: mlx, tools: wrapped, instructions: instructions)
        }
    }

    func unload() async {
        await CompanionStore.unload()
    }
}
