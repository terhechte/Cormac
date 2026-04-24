import Foundation

public struct LocalAIModel: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let repositoryID: String

    public init(id: String, displayName: String, repositoryID: String) {
        self.id = id
        self.displayName = displayName
        self.repositoryID = repositoryID
    }

    public static let supported: [LocalAIModel] = [
        LocalAIModel(
            id: "gemma-4-e4b",
            displayName: "gemma-4-e4b",
            repositoryID: "mlx-community/gemma-4-e4b-it-4bit"
        ),
        LocalAIModel(
            id: "gemma-4-e2b",
            displayName: "gemma-4-e2b",
            repositoryID: "mlx-community/gemma-4-e2b-it-4bit"
        ),
        LocalAIModel(
            id: "LFM2-8B-A1B",
            displayName: "LFM2-8B-A1B",
            repositoryID: "mlx-community/LFM2-8B-A1B-4bit"
        ),
        LocalAIModel(
            id: "Qwen3-1.7B",
            displayName: "Qwen3-1.7B",
            repositoryID: "mlx-community/Qwen3-1.7B-4bit"
        ),
    ]

    public static func model(id: String?) -> LocalAIModel? {
        guard let id else { return nil }
        return supported.first { $0.id == id }
    }
}

