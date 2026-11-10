import AppKit
import Foundation
import FoundationModels
import WordsCompanion

/// A `LanguageModelSession` as an `AISession`. Apple's models and the ones run
/// by MLX are both a Foundation Models `LanguageModel`, so one adapter serves
/// them all.
final class FoundationModelsSession: AISession {

    private let session: LanguageModelSession?
    /// Why the session could not be made; every `stream` throws it.
    private let unavailable: AIFailure?

    init(engineName: String, make: () throws -> LanguageModelSession) {
        do {
            session = try make()
            unavailable = nil
        } catch {
            session = nil
            unavailable = AIFailure.from(error, engineName: engineName)
        }
    }

    func prewarm() {
        session?.prewarm()
    }

    func stream(_ prompt: AIPrompt, options: AIOptions) -> AsyncThrowingStream<String, any Error> {
        guard let session else {
            let failure = unavailable ?? AIFailure.other("No session.")
            return AsyncThrowingStream { $0.finish(throwing: failure) }
        }
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    var generation = GenerationOptions()
                    generation.temperature = options.temperature
                    generation.maximumResponseTokens = options.maximumTokens

                    let responses: LanguageModelSession.ResponseStream<String>
                    if let data = prompt.image, #available(macOS 27, *), let picture = NSImage(data: data) {
                        let text = prompt.text
                        responses = session.streamResponse(options: generation) {
                            text
                            Attachment(picture)
                        }
                    } else {
                        responses = session.streamResponse(to: prompt.text, options: generation)
                    }
                    for try await snapshot in responses {
                        try Task.checkCancellation()
                        continuation.yield(snapshot.content)
                    }
                    // A stream may end quietly when it is cancelled.
                    try Task.checkCancellation()
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: AIFailure.from(error, engineName: ""))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension AIFailure {
    /// What the system's own errors are, by kind.
    static func from(_ error: any Error, engineName: String) -> AIFailure {
        if let failure = error as? AIFailure { return failure }
        if let error = error as? CompanionError, case .notInstalled(let name) = error {
            return .modelMissing(name)
        }
        if let error = error as? URLError { return AIFailure(urlError: error) }
        if #available(macOS 27, *), let error = error as? LanguageModelError {
            switch error {
            case .contextSizeExceeded: return .contextFull
            case .rateLimited: return .rateLimited
            case .guardrailViolation, .refusal: return .refused
            case .unsupportedLanguageOrLocale: return .unsupportedLanguage
            case .timeout: return .timeout
            default: return .other(error.localizedDescription)
            }
        }
        // macOS 26 reports the same things with the older type.
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .exceededContextWindowSize: return .contextFull
            case .rateLimited: return .rateLimited
            case .guardrailViolation, .refusal: return .refused
            case .unsupportedLanguageOrLocale: return .unsupportedLanguage
            default: return .other(error.localizedDescription)
            }
        }
        return .other(error.localizedDescription)
    }
}

/// An `AITool` as Foundation Models wants it: arguments read through a schema
/// built at run time, every parameter a string.
nonisolated struct FoundationTool: Tool {
    typealias Arguments = GeneratedContent
    typealias Output = String

    let name: String
    let description: String
    let parameters: GenerationSchema
    private let tool: AITool

    init?(_ tool: AITool) {
        let root = DynamicGenerationSchema(
            name: tool.name + "Arguments",
            properties: tool.parameters.map {
                DynamicGenerationSchema.Property(
                    name: $0.name,
                    description: $0.description,
                    schema: DynamicGenerationSchema(type: String.self)
                )
            }
        )
        guard let schema = try? GenerationSchema(root: root, dependencies: []) else { return nil }
        self.name = tool.name
        self.description = tool.description
        self.parameters = schema
        self.tool = tool
    }

    @concurrent
    func call(arguments: GeneratedContent) async throws -> String {
        var values: [String: String] = [:]
        for parameter in tool.parameters {
            values[parameter.name] = try arguments.value(String.self, forProperty: parameter.name)
        }
        return try await tool.call(values)
    }
}
