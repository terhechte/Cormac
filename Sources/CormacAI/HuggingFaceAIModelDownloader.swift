import Foundation
@preconcurrency import Hub

public struct AIModelDownloadProgress: Equatable, Sendable {
    public let fractionCompleted: Double
    public let completedUnitCount: Int64
    public let totalUnitCount: Int64
    public let throughputBytesPerSecond: Double?

    public init(
        fractionCompleted: Double,
        completedUnitCount: Int64,
        totalUnitCount: Int64,
        throughputBytesPerSecond: Double?
    ) {
        self.fractionCompleted = fractionCompleted
        self.completedUnitCount = completedUnitCount
        self.totalUnitCount = totalUnitCount
        self.throughputBytesPerSecond = throughputBytesPerSecond
    }
}

public protocol AIModelDownloading: Sendable {
    func download(
        _ model: LocalAIModel,
        to modelStorageDirectory: URL,
        progressHandler: @Sendable @escaping (AIModelDownloadProgress) -> Void
    ) async throws -> URL
}

public extension AIModelDownloading {
    func download(
        _ model: LocalAIModel,
        to modelStorageDirectory: URL
    ) async throws -> URL {
        try await download(model, to: modelStorageDirectory, progressHandler: { _ in })
    }
}

public struct HuggingFaceAIModelDownloader: AIModelDownloading {
    public init() {}

    @discardableResult
    public func download(
        _ model: LocalAIModel,
        to modelStorageDirectory: URL,
        progressHandler: @Sendable @escaping (AIModelDownloadProgress) -> Void
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: modelStorageDirectory, withIntermediateDirectories: true)
        let hub = HubApi(downloadBase: modelStorageDirectory)
        return try await hub.snapshot(
            from: Hub.Repo(id: model.repositoryID),
            matching: []
        ) { progress, speed in
            progressHandler(
                AIModelDownloadProgress(
                    fractionCompleted: progress.fractionCompleted,
                    completedUnitCount: progress.completedUnitCount,
                    totalUnitCount: progress.totalUnitCount,
                    throughputBytesPerSecond: speed
                )
            )
        }
    }
}
