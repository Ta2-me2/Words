import Foundation

/// An AI the learner could answer with instead of the one that failed.
nonisolated struct AIAlternative: Equatable, Sendable {
    let choice: AIEngineChoice
    let title: String
}

nonisolated enum AIAlternatives {

    /// The other AIs that can answer right now, offered under an error
    /// (scenario С16). The learner clicks one; nothing is chosen for them.
    ///
    /// Models on this Mac come first, then Apple Intelligence, then the API —
    /// and the API only once its warning has been agreed to, because
    /// choosing it from here sends words away just as choosing it in Settings.
    static func available(
        besides current: AIEngineChoice,
        appleReady: Bool,
        installedModels: [LocalModel],
        apiTitle: String?
    ) -> [AIAlternative] {
        var result = installedModels.map { AIAlternative(choice: .local($0.id), title: $0.name) }
        if appleReady { result.append(AIAlternative(choice: .apple, title: "Apple Intelligence")) } // not UI: product name
        if let apiTitle { result.append(AIAlternative(choice: .api, title: apiTitle)) }
        return result.filter { $0.choice != current }
    }
}
