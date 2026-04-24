import Foundation
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

public struct TerminalCommandSuggestion: Equatable, Sendable {
    public let command: String
    public let explanation: String

    public init(command: String, explanation: String) {
        self.command = command
        self.explanation = explanation
    }
}

public enum TerminalCommandComposerError: LocalizedError, Equatable {
    case emptyPrompt
    case noCommandGenerated

    public var errorDescription: String? {
        switch self {
        case .emptyPrompt:
            return "Describe the command you want first."
        case .noCommandGenerated:
            return "The model did not return a command."
        }
    }
}

public protocol TerminalCommandSuggesting: Sendable {
    func suggestCommand(
        request: String,
        terminalContext: String,
        modelLocation: LocalAIModelLocation
    ) async throws -> TerminalCommandSuggestion
}

public actor MLXTerminalCommandSuggester: TerminalCommandSuggesting {
    public static let shared = MLXTerminalCommandSuggester()

    private var loaded: [URL: ModelContainer] = [:]

    public init() {}

    public func suggestCommand(
        request: String,
        terminalContext: String,
        modelLocation: LocalAIModelLocation
    ) async throws -> TerminalCommandSuggestion {
        let trimmedRequest = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRequest.isEmpty else {
            throw TerminalCommandComposerError.emptyPrompt
        }

        let container = try await container(for: modelLocation.url)
        let session = ChatSession(
            container,
            instructions: Self.instructions,
            generateParameters: GenerateParameters(maxTokens: 180, temperature: 0.2)
        )
        let response = try await session.respond(
            to: Self.prompt(request: trimmedRequest, terminalContext: terminalContext)
        )
        return try Self.parseSuggestion(from: response)
    }

    private func container(for url: URL) async throws -> ModelContainer {
        if let container = loaded[url] {
            return container
        }
        try MLXMetalLibrarySupport.ensureDefaultLibraryAvailable()
        let container = try await loadModelContainer(
            from: url,
            using: #huggingFaceTokenizerLoader()
        )
        loaded[url] = container
        return container
    }

    static let instructions = """
You propose shell commands for a terminal user. Return exactly one safe command and a short explanation.
Do not include Markdown fences. Do not execute anything. Prefer portable commands. If a command may overwrite files, include a safe output filename or flag.
"""

    static func prompt(request: String, terminalContext: String) -> String {
        let context = terminalContext
            .split(separator: "\n", omittingEmptySubsequences: false)
            .suffix(80)
            .joined(separator: "\n")
        return """
Terminal context:
\(context)

User request:
\(request)

Respond using exactly this format:
COMMAND: <one shell command>
EXPLANATION: <one short sentence>
"""
    }

    public static func parseSuggestion(from response: String) throws -> TerminalCommandSuggestion {
        var command: String?
        var explanation: String?

        for rawLine in response.components(separatedBy: .newlines) {
            let line = clean(rawLine)
            if line.lowercased().hasPrefix("command:") {
                command = String(line.dropFirst("command:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if line.lowercased().hasPrefix("explanation:") {
                explanation = String(line.dropFirst("explanation:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if command == nil {
            command = firstCommandCandidate(from: response)
        }

        guard let resolvedCommand = command?.trimmingCharacters(in: .whitespacesAndNewlines),
              !resolvedCommand.isEmpty else {
            throw TerminalCommandComposerError.noCommandGenerated
        }

        return TerminalCommandSuggestion(
            command: resolvedCommand,
            explanation: explanation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }

    private static func firstCommandCandidate(from response: String) -> String? {
        for rawLine in response.components(separatedBy: .newlines) {
            let line = clean(rawLine)
            guard !line.isEmpty else { continue }
            guard !line.lowercased().hasPrefix("explanation:") else { continue }
            return line
        }
        return nil
    }

    private static func clean(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") {
            return ""
        }
        return trimmed
            .trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
