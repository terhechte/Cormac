import Foundation

public struct ACPClientConfiguration: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var executablePath: String
    public var arguments: [String]
    public var environment: [String: String]
    public var registryID: String?

    public init(
        id: UUID = UUID(),
        name: String,
        executablePath: String,
        arguments: [String] = [],
        environment: [String: String] = [:],
        registryID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.executablePath = executablePath
        self.arguments = arguments
        self.environment = environment
        self.registryID = registryID
    }

    public var displayCommand: String {
        ([executablePath] + arguments).joined(separator: " ")
    }
}

public struct ACPAgentEntryConfiguration: Codable, Sendable, Equatable {
    public var client: ACPClientConfiguration
    public var sessionID: String?

    public init(client: ACPClientConfiguration, sessionID: String? = nil) {
        self.client = client
        self.sessionID = sessionID
    }
}
