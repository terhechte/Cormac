import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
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
    case providerUnavailable(String)
    case requestFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPrompt:
            return "Describe the command you want first."
        case .noCommandGenerated:
            return "The model did not return a command."
        case .providerUnavailable(let reason):
            return reason
        case .requestFailed(let reason):
            return "AI request failed: \(reason)"
        }
    }
}

public protocol TerminalCommandSuggesting: Sendable {
    func suggestCommand(
        request: String,
        terminalContext: String,
        configuration: AIModelConfiguration
    ) async throws -> TerminalCommandSuggestion
}

public actor TerminalCommandSuggester: TerminalCommandSuggesting {
    public static let shared = TerminalCommandSuggester()

    private var loaded: [URL: ModelContainer] = [:]

    public init() {}

    public func suggestCommand(
        request: String,
        terminalContext: String,
        configuration: AIModelConfiguration
    ) async throws -> TerminalCommandSuggestion {
        let trimmedRequest = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRequest.isEmpty else {
            throw TerminalCommandComposerError.emptyPrompt
        }

        switch configuration {
        case .local(let modelLocation):
            return try await suggestWithLocalModel(
                request: trimmedRequest,
                terminalContext: terminalContext,
                modelLocation: modelLocation
            )
        case .appleFoundation:
            return try await AppleFoundationCommandSuggester().suggestCommand(
                request: trimmedRequest,
                terminalContext: terminalContext
            )
        case .openAICompatible(let configuration):
            return try await OpenAICompatibleCommandSuggester(configuration: configuration).suggestCommand(
                request: trimmedRequest,
                terminalContext: terminalContext
            )
        }
    }

    private func suggestWithLocalModel(
        request: String,
        terminalContext: String,
        modelLocation: LocalAIModelLocation
    ) async throws -> TerminalCommandSuggestion {
        let container = try await container(for: modelLocation.url)
        let session = ChatSession(
            container,
            instructions: Self.instructions,
            generateParameters: GenerateParameters(maxTokens: 180, temperature: 0.2)
        )
        let response = try await session.respond(
            to: Self.prompt(request: request, terminalContext: terminalContext)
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

public typealias MLXTerminalCommandSuggester = TerminalCommandSuggester

private struct OpenAICompatibleCommandSuggester: Sendable {
    let configuration: OpenAICompatibleConfiguration

    func suggestCommand(request: String, terminalContext: String) async throws -> TerminalCommandSuggestion {
        let endpoint = configuration.baseURL
            .appendingPathComponent("chat")
            .appendingPathComponent("completions")
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(
            OpenAIChatRequest(
                model: configuration.model,
                messages: [
                    OpenAIChatMessage(role: "system", content: TerminalCommandSuggester.instructions),
                    OpenAIChatMessage(
                        role: "user",
                        content: TerminalCommandSuggester.prompt(request: request, terminalContext: terminalContext)
                    ),
                ],
                temperature: 0.2,
                maxTokens: 180
            )
        )

        let (data, response) = try await URLSession.shared.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TerminalCommandComposerError.requestFailed("The server did not return an HTTP response.")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw TerminalCommandComposerError.requestFailed("HTTP \(httpResponse.statusCode): \(body)")
        }
        let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content else {
            throw TerminalCommandComposerError.noCommandGenerated
        }
        return try TerminalCommandSuggester.parseSuggestion(from: content)
    }
}

private struct OpenAIChatRequest: Encodable {
    let model: String
    let messages: [OpenAIChatMessage]
    let temperature: Double
    let maxTokens: Int

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case maxTokens = "max_tokens"
    }
}

private struct OpenAIChatMessage: Codable {
    let role: String
    let content: String
}

private struct OpenAIChatResponse: Decodable {
    struct Choice: Decodable {
        let message: OpenAIChatMessage
    }

    let choices: [Choice]
}

private struct AppleFoundationCommandSuggester: Sendable {
    func suggestCommand(request: String, terminalContext: String) async throws -> TerminalCommandSuggestion {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            return try await suggestWithFoundationModels(request: request, terminalContext: terminalContext)
        }
        #endif
        throw TerminalCommandComposerError.providerUnavailable("Apple Foundation Models require macOS 26 or newer.")
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    private func suggestWithFoundationModels(request: String, terminalContext: String) async throws -> TerminalCommandSuggestion {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            throw TerminalCommandComposerError.providerUnavailable(
                "Apple Foundation Model is unavailable: \(description(for: model.availability))"
            )
        }
        let session = LanguageModelSession(
            model: model,
            instructions: TerminalCommandSuggester.instructions
        )
        do {
            let response = try await session.respond(
                to: TerminalCommandSuggester.prompt(request: request, terminalContext: terminalContext),
                options: GenerationOptions(temperature: 0.2)
            )
            return try TerminalCommandSuggester.parseSuggestion(from: response.content)
        } catch {
            throw TerminalCommandComposerError.requestFailed(error.localizedDescription)
        }
    }

    @available(macOS 26, *)
    private func description(for availability: SystemLanguageModel.Availability) -> String {
        switch availability {
        case .available:
            return "Model is marked as available."
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "This Mac is not eligible to run Apple Intelligence models."
            case .appleIntelligenceNotEnabled:
                return "Apple Intelligence is not enabled in System Settings."
            case .modelNotReady:
                return "Model assets are not ready yet."
            @unknown default:
                return "Model availability is unknown."
            }
        }
    }
    #endif
}
