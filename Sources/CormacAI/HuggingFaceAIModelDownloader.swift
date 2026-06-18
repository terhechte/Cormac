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

public enum AIModelDownloadError: LocalizedError, Equatable {
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case incompleteDownload(directory: String)

    public var errorDescription: String? {
        switch self {
        case let .insufficientDiskSpace(required, available):
            let formatter = ByteCountFormatter()
            return "Not enough disk space for this model: it needs about "
                + "\(formatter.string(fromByteCount: required)) but only "
                + "\(formatter.string(fromByteCount: available)) is available."
        case let .incompleteDownload(directory):
            return "The model download at \(directory) is incomplete or corrupted. "
                + "Please try downloading again."
        }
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
        let repo = Hub.Repo(id: model.repositoryID)

        try await ensureDiskSpace(for: repo, hub: hub, destination: modelStorageDirectory)

        let snapshotURL = try await hub.snapshot(
            from: repo,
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

        try validateSnapshot(at: snapshotURL)
        return snapshotURL
    }

    /// Model snapshots run into multiple gigabytes; failing upfront with a
    /// clear message beats a half-written download that fills the disk.
    /// Skipped when the Hub does not report sizes — the download itself is
    /// the authority then.
    private func ensureDiskSpace(for repo: Hub.Repo, hub: HubApi, destination: URL) async throws {
        guard let metadata = try? await hub.getFileMetadata(from: repo, matching: []) else { return }
        let requiredBytes = metadata.compactMap(\.size).map(Int64.init).reduce(0, +)
        guard requiredBytes > 0 else { return }

        guard let values = try? destination.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let availableBytes = values.volumeAvailableCapacityForImportantUsage else { return }

        // Small margin for the Hub cache bookkeeping alongside the weights.
        let requiredWithMargin = requiredBytes + 256 * 1024 * 1024
        if availableBytes < requiredWithMargin {
            throw AIModelDownloadError.insufficientDiskSpace(
                requiredBytes: requiredWithMargin,
                availableBytes: availableBytes
            )
        }
    }

    /// The Hub library reports success as soon as its transfer loop ends; a
    /// snapshot missing config/tokenizer/weights (or with empty weight files)
    /// must not be treated as a usable model.
    func validateSnapshot(at url: URL) throws {
        guard LocalAIModelResolver().containsModelFiles(in: url) else {
            throw AIModelDownloadError.incompleteDownload(directory: url.path)
        }

        let contents = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        for fileURL in contents {
            let name = fileURL.lastPathComponent.lowercased()
            if name.hasSuffix(".incomplete") {
                throw AIModelDownloadError.incompleteDownload(directory: url.path)
            }
            if name.hasSuffix(".safetensors") || name.hasSuffix(".bin") {
                let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size == 0 {
                    throw AIModelDownloadError.incompleteDownload(directory: url.path)
                }
            }
        }
    }
}
