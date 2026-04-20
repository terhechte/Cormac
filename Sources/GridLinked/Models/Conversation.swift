import Foundation

/// Identifier for a supported coding-agent session provider.
public enum Provider: String, Sendable, Hashable, CaseIterable, Codable {
    case claudeCode = "claude_code"
    case codex = "codex"
    case piAgent = "pi_agent"
    case openCode = "opencode"
}

/// A parsed agent conversation in a provider-agnostic shape.
public struct Conversation: Sendable, Hashable, Codable {
    public var provider: Provider
    public var externalID: String?
    public var title: String?
    /// Absolute path to the workspace/cwd the session was recorded in, if known.
    public var workspace: URL?
    /// File (or database row) the conversation was parsed from.
    public var sourcePath: URL
    public var startedAt: Date?
    public var endedAt: Date?
    public var metadata: [String: JSONValue]
    public var messages: [Message]

    public init(
        provider: Provider,
        externalID: String? = nil,
        title: String? = nil,
        workspace: URL? = nil,
        sourcePath: URL,
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        metadata: [String: JSONValue] = [:],
        messages: [Message] = []
    ) {
        self.provider = provider
        self.externalID = externalID
        self.title = title
        self.workspace = workspace
        self.sourcePath = sourcePath
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.metadata = metadata
        self.messages = messages
    }
}

public struct Message: Sendable, Hashable, Codable {
    public var idx: Int
    public var role: String
    public var author: String?
    public var createdAt: Date?
    public var content: String
    public var invocations: [Invocation]
    public var snippets: [Snippet]

    public init(
        idx: Int = 0,
        role: String,
        author: String? = nil,
        createdAt: Date? = nil,
        content: String,
        invocations: [Invocation] = [],
        snippets: [Snippet] = []
    ) {
        self.idx = idx
        self.role = role
        self.author = author
        self.createdAt = createdAt
        self.content = content
        self.invocations = invocations
        self.snippets = snippets
    }
}

public struct Invocation: Sendable, Hashable, Codable {
    public var kind: String
    public var name: String
    public var rawName: String?
    public var callID: String?
    public var arguments: JSONValue?

    public init(
        kind: String,
        name: String,
        rawName: String? = nil,
        callID: String? = nil,
        arguments: JSONValue? = nil
    ) {
        self.kind = kind
        self.name = name
        self.rawName = rawName
        self.callID = callID
        self.arguments = arguments
    }
}

public struct Snippet: Sendable, Hashable, Codable {
    public var filePath: URL?
    public var startLine: Int?
    public var endLine: Int?
    public var language: String?
    public var snippetText: String?

    public init(
        filePath: URL? = nil,
        startLine: Int? = nil,
        endLine: Int? = nil,
        language: String? = nil,
        snippetText: String? = nil
    ) {
        self.filePath = filePath
        self.startLine = startLine
        self.endLine = endLine
        self.language = language
        self.snippetText = snippetText
    }
}
