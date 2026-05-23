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
        workingDirectory: URL?,
        configuration: AIModelConfiguration
    ) async throws -> TerminalCommandSuggestion
}

public extension TerminalCommandSuggesting {
    func suggestCommand(
        request: String,
        terminalContext: String,
        configuration: AIModelConfiguration
    ) async throws -> TerminalCommandSuggestion {
        try await suggestCommand(
            request: request,
            terminalContext: terminalContext,
            workingDirectory: nil,
            configuration: configuration
        )
    }
}

public actor TerminalCommandSuggester: TerminalCommandSuggesting {
    public static let shared = TerminalCommandSuggester()

    private var loaded: [URL: ModelContainer] = [:]

    public init() {}

    public func suggestCommand(
        request: String,
        terminalContext: String,
        workingDirectory: URL?,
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
        case .agent(let configuration):
            return try await CommandLineAgentCommandSuggester(configuration: configuration).suggestCommand(
                request: trimmedRequest,
                terminalContext: terminalContext,
                workingDirectory: workingDirectory
            )
        }
    }

    public func generateText(
        prompt: String,
        systemPrompt: String,
        workingDirectory: URL?,
        configuration: AIModelConfiguration,
        maxTokens: Int = 240,
        temperature: Double = 0.2
    ) async throws -> String {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            throw TerminalCommandComposerError.emptyPrompt
        }
        let trimmedSystemPrompt = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSystemPrompt.isEmpty else {
            throw TerminalCommandComposerError.emptyPrompt
        }

        switch configuration {
        case .local(let modelLocation):
            return try await generateTextWithLocalModel(
                prompt: trimmedPrompt,
                systemPrompt: trimmedSystemPrompt,
                modelLocation: modelLocation,
                maxTokens: maxTokens,
                temperature: temperature
            )
        case .appleFoundation:
            return try await AppleFoundationCommandSuggester().generateText(
                prompt: trimmedPrompt,
                systemPrompt: trimmedSystemPrompt,
                temperature: temperature
            )
        case .openAICompatible(let configuration):
            return try await OpenAICompatibleCommandSuggester(configuration: configuration).generateText(
                prompt: trimmedPrompt,
                systemPrompt: trimmedSystemPrompt,
                maxTokens: maxTokens,
                temperature: temperature
            )
        case .agent(let configuration):
            return try await CommandLineAgentCommandSuggester(configuration: configuration).generateText(
                prompt: trimmedPrompt,
                systemPrompt: trimmedSystemPrompt,
                workingDirectory: workingDirectory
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

    private func generateTextWithLocalModel(
        prompt: String,
        systemPrompt: String,
        modelLocation: LocalAIModelLocation,
        maxTokens: Int,
        temperature: Double
    ) async throws -> String {
        let container = try await container(for: modelLocation.url)
        let session = ChatSession(
            container,
            instructions: systemPrompt,
            generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: Float(temperature))
        )
        let response = try await session.respond(to: prompt)
        return try Self.cleanGeneratedText(response)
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

    static func cleanGeneratedText(_ response: String) throws -> String {
        var lines = response
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)

        while let first = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              first.hasPrefix("```") {
            lines.removeFirst()
        }
        while let last = lines.last?.trimmingCharacters(in: .whitespacesAndNewlines),
              last.hasPrefix("```") {
            lines.removeLast()
        }

        let text = lines
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else {
            throw TerminalCommandComposerError.noCommandGenerated
        }
        return text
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

    func generateText(
        prompt: String,
        systemPrompt: String,
        maxTokens: Int,
        temperature: Double
    ) async throws -> String {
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
                    OpenAIChatMessage(role: "system", content: systemPrompt),
                    OpenAIChatMessage(role: "user", content: prompt),
                ],
                temperature: temperature,
                maxTokens: maxTokens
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
        return try TerminalCommandSuggester.cleanGeneratedText(content)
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

private struct CommandLineAgentCommandSuggester: Sendable {
    let configuration: CommandLineAgentConfiguration

    func suggestCommand(
        request: String,
        terminalContext: String,
        workingDirectory: URL?
    ) async throws -> TerminalCommandSuggestion {
        let prompt = Self.agentPrompt(request: request, terminalContext: terminalContext)
        let output = try await runAgent(prompt: prompt, workingDirectory: workingDirectory)
        return try TerminalCommandSuggester.parseSuggestion(from: output)
    }

    func generateText(
        prompt: String,
        systemPrompt: String,
        workingDirectory: URL?
    ) async throws -> String {
        let output = try await runAgent(
            prompt: Self.agentTextPrompt(prompt: prompt, systemPrompt: systemPrompt),
            workingDirectory: workingDirectory
        )
        return try TerminalCommandSuggester.cleanGeneratedText(output)
    }

    private func runAgent(prompt: String, workingDirectory: URL?) async throws -> String {
        try Task.checkCancellation()

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CormacAgentComposer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }

        let stdoutURL = tempDirectory.appendingPathComponent("stdout.txt")
        let stderrURL = tempDirectory.appendingPathComponent("stderr.txt")
        let finalOutputURL = tempDirectory.appendingPathComponent("final.txt")
        FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
        FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
        FileManager.default.createFile(atPath: finalOutputURL.path, contents: nil)

        let stdoutHandle = try FileHandle(forWritingTo: stdoutURL)
        let stderrHandle = try FileHandle(forWritingTo: stderrURL)
        defer {
            try? stdoutHandle.close()
            try? stderrHandle.close()
        }

        let invocation = invocation(prompt: prompt, finalOutputURL: finalOutputURL, workingDirectory: workingDirectory)
        let process = Process()
        process.executableURL = configuration.executableURL
        process.arguments = invocation.arguments
        process.standardOutput = stdoutHandle
        process.standardError = stderrHandle
        process.standardInput = Pipe()
        process.environment = sanitizedEnvironment()

        if let workingDirectory, Self.directoryExists(workingDirectory) {
            process.currentDirectoryURL = workingDirectory
        }

        do {
            try process.run()
        } catch {
            throw TerminalCommandComposerError.providerUnavailable(
                "\(configuration.client.displayName) is not available at \(configuration.executableURL.path)."
            )
        }

        if let stdin = process.standardInput as? Pipe {
            if let data = invocation.standardInput?.data(using: .utf8) {
                try? stdin.fileHandleForWriting.write(contentsOf: data)
            }
            try? stdin.fileHandleForWriting.close()
        }

        do {
            let deadline = Date().addingTimeInterval(configuration.timeoutSeconds)
            while process.isRunning {
                try Task.checkCancellation()
                if Date() >= deadline {
                    process.terminate()
                    process.waitUntilExit()
                    throw TerminalCommandComposerError.requestFailed(
                        "\(configuration.client.displayName) did not finish within \(Int(configuration.timeoutSeconds)) seconds."
                    )
                }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
        } catch {
            if process.isRunning {
                process.terminate()
                process.waitUntilExit()
            }
            throw error
        }

        try? stdoutHandle.close()
        try? stderrHandle.close()

        let stdout = (try? String(contentsOf: stdoutURL, encoding: .utf8)) ?? ""
        let stderr = (try? String(contentsOf: stderrURL, encoding: .utf8)) ?? ""
        let finalOutput = (try? String(contentsOf: finalOutputURL, encoding: .utf8)) ?? ""
        let selectedOutput = finalOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? stdout
            : finalOutput

        guard process.terminationStatus == 0 else {
            let detail = Self.truncated(
                (stderr.isEmpty ? stdout : stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            )
            throw TerminalCommandComposerError.requestFailed(
                "\(configuration.client.displayName) exited with status \(process.terminationStatus)"
                    + (detail.isEmpty ? "." : ": \(detail)")
            )
        }

        return selectedOutput
    }

    private func invocation(
        prompt: String,
        finalOutputURL: URL,
        workingDirectory: URL?
    ) -> CommandLineAgentInvocation {
        switch configuration.client {
        case .codex:
            var arguments = [
                "exec",
                "--sandbox", "read-only",
                "--skip-git-repo-check",
                "--ephemeral",
                "--ignore-rules",
                "--color", "never",
                "--output-last-message", finalOutputURL.path,
            ]
            if let workingDirectory, Self.directoryExists(workingDirectory) {
                arguments.append(contentsOf: ["-C", workingDirectory.path])
            }
            arguments.append("-")
            return CommandLineAgentInvocation(arguments: arguments, standardInput: prompt)
        case .claude:
            return CommandLineAgentInvocation(
                arguments: [
                    "-p",
                    "--output-format", "text",
                    "--no-session-persistence",
                    "--permission-mode", "dontAsk",
                    "--tools", "",
                ],
                standardInput: prompt
            )
        case .kimi:
            var arguments = [
                "--quiet",
                "--input-format", "text",
            ]
            if let workingDirectory, Self.directoryExists(workingDirectory) {
                arguments.append(contentsOf: ["--work-dir", workingDirectory.path])
            }
            return CommandLineAgentInvocation(arguments: arguments, standardInput: prompt)
        case .openCode:
            var arguments = [
                "run",
                "--title", "Cormac Command Composer",
            ]
            if let workingDirectory, Self.directoryExists(workingDirectory) {
                arguments.append(contentsOf: ["--dir", workingDirectory.path])
            }
            arguments.append(prompt)
            return CommandLineAgentInvocation(arguments: arguments, standardInput: nil)
        case .pi:
            return CommandLineAgentInvocation(
                arguments: ["-p", prompt],
                standardInput: nil
            )
        case .gemini:
            return CommandLineAgentInvocation(
                arguments: [
                    "--prompt", prompt,
                    "--approval-mode", "plan",
                    "--output-format", "text",
                ],
                standardInput: nil
            )
        case .cursorAgent:
            return CommandLineAgentInvocation(
                arguments: [
                    "--print", prompt,
                    "--output-format", "text",
                ],
                standardInput: nil
            )
        }
    }

    private func sanitizedEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        return environment
    }

    private static func agentPrompt(request: String, terminalContext: String) -> String {
        """
        \(TerminalCommandSuggester.instructions)

        You are being called non-interactively by Cormac's command composer. Do not use tools, do not inspect files, and do not execute commands.

        \(TerminalCommandSuggester.prompt(request: request, terminalContext: terminalContext))
        """
    }

    private static func agentTextPrompt(prompt: String, systemPrompt: String) -> String {
        """
        \(systemPrompt)

        You are being called non-interactively by Cormac. Do not use tools, do not inspect files, and do not execute commands.

        \(prompt)
        """
    }

    private static func directoryExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private static func truncated(_ string: String, limit: Int = 480) -> String {
        guard string.count > limit else { return string }
        let end = string.index(string.startIndex, offsetBy: limit)
        return String(string[..<end]) + "..."
    }
}

private struct CommandLineAgentInvocation {
    let arguments: [String]
    let standardInput: String?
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

    func generateText(
        prompt: String,
        systemPrompt: String,
        temperature: Double
    ) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            return try await generateTextWithFoundationModels(
                prompt: prompt,
                systemPrompt: systemPrompt,
                temperature: temperature
            )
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
    private func generateTextWithFoundationModels(
        prompt: String,
        systemPrompt: String,
        temperature: Double
    ) async throws -> String {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            throw TerminalCommandComposerError.providerUnavailable(
                "Apple Foundation Model is unavailable: \(description(for: model.availability))"
            )
        }
        let session = LanguageModelSession(
            model: model,
            instructions: systemPrompt
        )
        do {
            let response = try await session.respond(
                to: prompt,
                options: GenerationOptions(temperature: temperature)
            )
            return try TerminalCommandSuggester.cleanGeneratedText(response.content)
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
