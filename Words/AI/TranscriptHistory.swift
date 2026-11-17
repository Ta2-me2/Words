import Foundation
import FoundationModels

/// A conversation kept earlier, as a Foundation Models transcript to start a
/// session from (DECISIONS п. 135).
enum TranscriptHistory {
    static func transcript(instructions: String, tools: [FoundationTool], history: [AIHistoryEntry]) -> Transcript {
        var entries: [Transcript.Entry] = [
            .instructions(Transcript.Instructions(
                segments: [.text(.init(content: instructions))],
                toolDefinitions: tools.map { Transcript.ToolDefinition(tool: $0) }
            ))
        ]
        for item in history {
            let segments: [Transcript.Segment] = [.text(.init(content: item.text))]
            switch item.role {
            case .user: entries.append(.prompt(Transcript.Prompt(segments: segments)))
            case .assistant: entries.append(.response(Transcript.Response(assetIDs: [], segments: segments)))
            }
        }
        return Transcript(entries: entries)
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
            name: tool.name + "Arguments", // not UI: a schema name for the model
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
