import Foundation

/// What a model reached over the network can do.
///
/// Known models are listed; any other is text only until a check proves more
/// (`checkedCapabilities`). The two are joined, never swapped, so one failed
/// check does not take away what the model is known to do.
nonisolated enum APIModels {

    private static let both: AICapabilities = [.seesPictures, .toolCalling]

    /// What is known about the model beforehand; `nil` when it is unknown.
    static func known(_ provider: APIProvider, model: String) -> AICapabilities? {
        // OpenRouter names a model "vendor/name".
        let name = (model.lowercased().split(separator: "/").last.map(String.init) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch provider {
        case .anthropic:
            return isClaude(name) ? both : nil
        case .gemini:
            return isGemini(name) ? both : nil
        case .openAICompatible:
            if isClaude(name) { return both }
            let sighted = ["gpt-4o", "gpt-4.1", "gpt-5", "o3", "o4-mini", "gemini-1.5", "gemini-2", "gemini-3"]
            if sighted.contains(where: name.hasPrefix) { return both }
            if ["deepseek-chat", "deepseek-v3"].contains(where: name.hasPrefix) { return [.toolCalling] }
            return nil
        }
    }

    private static func isClaude(_ name: String) -> Bool {
        name.hasPrefix("claude-") && !name.hasPrefix("claude-2") && !name.hasPrefix("claude-instant")
    }

    private static func isGemini(_ name: String) -> Bool {
        name.hasPrefix("gemini-") && !name.hasPrefix("gemini-1.0") && name != "gemini-pro"
    }

    /// Whether the model can be asked to think (F47).
    static func thinks(_ connection: APIConnection) -> Bool {
        let model = connection.model
        switch connection.provider {
        case .anthropic:
            return AnthropicFormat.Thinking(model: model) != nil
        case .gemini:
            return GeminiFormat.thinks(model)
        case .openAICompatible:
            guard isOpenRouter(connection) else { return false }
            let name = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
            let reasoners = ["gpt-5", "o3", "o4", "deepseek-r1", "qwen3", "grok-4", "grok-3-mini"]
            return AnthropicFormat.Thinking(model: model) != nil || GeminiFormat.thinks(model)
                || reasoners.contains(where: name.hasPrefix)
        }
    }

    static func isOpenRouter(_ connection: APIConnection) -> Bool {
        connection.provider == .openAICompatible && connection.host.lowercased().hasSuffix("openrouter.ai")
    }

    static func capabilities(of connection: APIConnection) -> AICapabilities {
        var result = known(connection.provider, model: connection.model) ?? []
        if thinks(connection) { result.insert(.thinks) }
        if let checked = connection.checkedCapabilities {
            result.formUnion(AICapabilities(rawValue: checked))
        }
        return result
    }
}
