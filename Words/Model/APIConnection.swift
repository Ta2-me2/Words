import Foundation

/// Who answers over the network.
nonisolated enum APIProvider: String, Codable, CaseIterable, Sendable {
    /// The chat-completions format that OpenAI, OpenRouter, Groq, DeepSeek,
    /// Ollama and LM Studio all speak.
    case openAICompatible = "openai"
    case anthropic
    case gemini

    var title: String {
        switch self {
        case .openAICompatible: "OpenAI-compatible"
        case .anthropic: "Anthropic" // not UI: product name
        case .gemini: "Google Gemini" // not UI: product name
        }
    }

    var defaultAddress: String {
        switch self {
        case .openAICompatible: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        }
    }
}

/// Where an API engine sends its questions: the provider, the address, the
/// model.
///
/// The key is NOT here. This is stored as plain settings; the key lives in the
/// Keychain, under `keyAccount`.
nonisolated struct APIConnection: Codable, Equatable, Sendable {
    var provider: APIProvider
    var address: String
    var model: String
    /// `AICapabilities.rawValue` found by the last successful check; `nil`
    /// when the connection was never checked.
    var checkedCapabilities: Int?
    /// The learner's word that the key is of Google's free tier: a key does
    /// not say so itself. `nil` is yes, as in Words EX; only Gemini has one.
    var isFreeTier: Bool?

    init(provider: APIProvider, address: String, model: String, checkedCapabilities: Int? = nil) {
        self.provider = provider
        self.address = address
        self.model = model
        self.checkedCapabilities = checkedCapabilities
    }

    /// As typed, without spaces around it or a slash at the end.
    var trimmedAddress: String {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    private var parsed: URL? {
        guard let url = URL(string: trimmedAddress), url.host() != nil else { return nil }
        return url
    }

    /// Whether the address is this very Mac: an engine run by Ollama or LM
    /// Studio does not send anything away.
    var isOnThisMac: Bool {
        guard let host = parsed?.host()?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
            || host.hasSuffix(".localhost")
    }

    /// The address as a URL without a trailing slash. `https` only: plain
    /// `http` is allowed for this Mac alone, because a key must not cross a
    /// network in the clear.
    var baseURL: URL? {
        guard let url = parsed, let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "https" { return url }
        if scheme == "http", isOnThisMac { return url }
        return nil
    }

    var host: String { baseURL?.host()?.lowercased() ?? "" }

    /// A server on this Mac may take no key at all.
    var needsKey: Bool { !isOnThisMac }

    var usesFreeTier: Bool { provider == .gemini && isFreeTier ?? true }

    /// The Keychain account: one key per provider and host, so Groq's does not
    /// replace OpenAI's.
    var keyAccount: String { "\(provider.rawValue)@\(host)" }

    /// What the learner calls the service: "Groq", "Anthropic", or the host
    /// of an address that is not on the list.
    var serviceName: String {
        // Ollama and LM Studio are both "localhost"; the port tells them apart.
        let port = baseURL?.port
        let known = APIPreset.all.first {
            let url = URL(string: $0.address)
            return !host.isEmpty && url?.host()?.lowercased() == host && url?.port == port
        }
        if let known { return known.name }
        if provider != .openAICompatible { return provider.title }
        return host.isEmpty ? "API" : host
    }

    var isComplete: Bool {
        baseURL != nil && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// The services Settings offers a click away.
nonisolated struct APIPreset: Equatable, Sendable {
    let name: String
    let provider: APIProvider
    let address: String

    static let all: [APIPreset] = [
        APIPreset(name: "OpenAI", provider: .openAICompatible, address: "https://api.openai.com/v1"),
        APIPreset(name: "OpenRouter", provider: .openAICompatible, address: "https://openrouter.ai/api/v1"),
        APIPreset(name: "Groq", provider: .openAICompatible, address: "https://api.groq.com/openai/v1"), // not UI: product name
        APIPreset(name: "DeepSeek", provider: .openAICompatible, address: "https://api.deepseek.com/v1"),
        APIPreset(name: "Ollama", provider: .openAICompatible, address: "http://localhost:11434/v1"), // not UI: product name
        APIPreset(name: "LM Studio", provider: .openAICompatible, address: "http://localhost:1234/v1"), // not UI: product name
        APIPreset(name: "Anthropic", provider: .anthropic, address: "https://api.anthropic.com"), // not UI: product name
        APIPreset(name: "Google Gemini", provider: .gemini, address: "https://generativelanguage.googleapis.com/v1beta"), // not UI: product name
    ]
}
