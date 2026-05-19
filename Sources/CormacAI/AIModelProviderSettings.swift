import Foundation

public enum AIModelProvider: String, CaseIterable, Codable, Sendable {
    case local
    case appleFoundation
    case openAICompatible
    case agent

    public var displayName: String {
        switch self {
        case .local:
            return "Local SwiftLM"
        case .appleFoundation:
            return "Apple Foundation Models"
        case .openAICompatible:
            return "OpenAI-compatible API"
        case .agent:
            return "Agent"
        }
    }
}

public struct OpenAICompatibleProviderPreset: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let baseURL: String
    public let defaultModel: String

    public init(id: String, displayName: String, baseURL: String, defaultModel: String) {
        self.id = id
        self.displayName = displayName
        self.baseURL = baseURL
        self.defaultModel = defaultModel
    }

    public static let supported: [OpenAICompatibleProviderPreset] = [
        OpenAICompatibleProviderPreset(
            id: "openrouter",
            displayName: "OpenRouter",
            baseURL: "https://openrouter.ai/api/v1",
            defaultModel: "openai/gpt-4.1-mini"
        ),
        OpenAICompatibleProviderPreset(
            id: "openai",
            displayName: "OpenAI",
            baseURL: "https://api.openai.com/v1",
            defaultModel: "gpt-4.1-mini"
        ),
        OpenAICompatibleProviderPreset(
            id: "custom",
            displayName: "Custom",
            baseURL: "",
            defaultModel: ""
        ),
    ]

    public static func preset(id: String?) -> OpenAICompatibleProviderPreset? {
        guard let id else { return nil }
        return supported.first { $0.id == id }
    }
}

public struct OpenAICompatibleConfiguration: Equatable, Sendable {
    public let baseURL: URL
    public let apiKey: String
    public let model: String

    public init(baseURL: URL, apiKey: String, model: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
    }
}

public enum AIModelConfiguration: Equatable, Sendable {
    case local(LocalAIModelLocation)
    case appleFoundation
    case openAICompatible(OpenAICompatibleConfiguration)
    case agent(CommandLineAgentConfiguration)
}
