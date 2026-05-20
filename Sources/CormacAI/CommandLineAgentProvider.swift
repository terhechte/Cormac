import Foundation

public enum CommandLineAgentClient: String, CaseIterable, Codable, Sendable {
    case codex
    case claude
    case kimi
    case openCode = "opencode"
    case pi
    case gemini
    case cursorAgent = "cursor-agent"

    public var displayName: String {
        switch self {
        case .codex:
            return "Codex"
        case .claude:
            return "Claude"
        case .kimi:
            return "Kimi"
        case .openCode:
            return "OpenCode"
        case .pi:
            return "Pi"
        case .gemini:
            return "Gemini"
        case .cursorAgent:
            return "Cursor Agent"
        }
    }

    public var executableName: String {
        rawValue
    }

    func preferredPaths(homeDirectory: URL) -> [URL] {
        let commonPaths = [
            URL(fileURLWithPath: "/opt/homebrew/bin/\(executableName)"),
            URL(fileURLWithPath: "/usr/local/bin/\(executableName)"),
            homeDirectory
                .appendingPathComponent(".local", isDirectory: true)
                .appendingPathComponent("bin", isDirectory: true)
                .appendingPathComponent(executableName),
            homeDirectory
                .appendingPathComponent(".bun", isDirectory: true)
                .appendingPathComponent("bin", isDirectory: true)
                .appendingPathComponent(executableName),
        ]

        switch self {
        case .codex:
            return [
                URL(fileURLWithPath: "/Applications/Codex.app/Contents/Resources/codex"),
            ] + commonPaths
        case .claude:
            return [
                homeDirectory
                    .appendingPathComponent(".claude", isDirectory: true)
                    .appendingPathComponent("local", isDirectory: true)
                    .appendingPathComponent("claude"),
            ] + commonPaths
        case .kimi, .openCode, .pi, .gemini, .cursorAgent:
            return commonPaths
        }
    }
}

public struct CommandLineAgentConfiguration: Equatable, Sendable {
    public let client: CommandLineAgentClient
    public let executableURL: URL
    public let timeoutSeconds: TimeInterval

    public init(
        client: CommandLineAgentClient,
        executableURL: URL,
        timeoutSeconds: TimeInterval = 90
    ) {
        self.client = client
        self.executableURL = executableURL
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct CommandLineAgentResolver {
    public static let supportedClients: [CommandLineAgentClient] = CommandLineAgentClient.allCases

    private let environment: [String: String]
    private let homeDirectory: URL
    private let includeCommonSearchPaths: Bool
    private let fileManager: FileManager

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeCommonSearchPaths: Bool = true,
        fileManager: FileManager = .default
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.includeCommonSearchPaths = includeCommonSearchPaths
        self.fileManager = fileManager
    }

    public func resolvedConfiguration() -> CommandLineAgentConfiguration? {
        resolvedConfigurations().first
    }

    public func resolvedConfiguration(preferredClient: CommandLineAgentClient?) -> CommandLineAgentConfiguration? {
        let configurations = resolvedConfigurations()
        if let preferredClient,
           let configuration = configurations.first(where: { $0.client == preferredClient }) {
            return configuration
        }
        return configurations.first
    }

    public func resolvedConfigurations() -> [CommandLineAgentConfiguration] {
        Self.supportedClients.compactMap { client in
            guard let executableURL = executableURL(for: client) else { return nil }
            return CommandLineAgentConfiguration(client: client, executableURL: executableURL)
        }
    }

    public func executableURL(for client: CommandLineAgentClient) -> URL? {
        for candidate in candidateURLs(for: client) where fileManager.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        return nil
    }

    private func candidateURLs(for client: CommandLineAgentClient) -> [URL] {
        var candidates = pathDirectories().map { $0.appendingPathComponent(client.executableName) }
        if includeCommonSearchPaths {
            candidates.append(contentsOf: client.preferredPaths(homeDirectory: homeDirectory))
        }
        return candidates.removingDuplicatesByPath()
    }

    private func pathDirectories() -> [URL] {
        let fallbackPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let rawPath = environment["PATH"] ?? fallbackPath
        return rawPath
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0), isDirectory: true) }
    }
}

private extension Array where Element == URL {
    func removingDuplicatesByPath() -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in self {
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            result.append(url)
        }
        return result
    }
}
