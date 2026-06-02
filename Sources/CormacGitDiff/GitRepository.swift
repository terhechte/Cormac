import Foundation
import VikerKit

public final class GitRepository: @unchecked Sendable {
    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public static func discover(from url: URL) async throws -> URL {
        let path = url.standardizedFileURL.path
        let root = try await runVikerValue {
            try vikerGitDiscoverRepositoryRoot(path: path)
        }
        return URL(fileURLWithPath: root, isDirectory: true).standardizedFileURL
    }

    public func diff() async throws -> VikerGitDiff {
        try await diff(mode: .worktree, contextLines: 3, pathspecs: [])
    }

    public func diff(
        mode: VikerGitDiffMode,
        contextLines: UInt64 = 3,
        pathspecs: [String] = []
    ) async throws -> VikerGitDiff {
        let rootPath = rootURL.path
        return try await Self.runVikerValue {
            try vikerGitDiff(path: rootPath, mode: mode, contextLines: contextLines, pathspecs: pathspecs)
        }
    }

    public func diffReference(
        _ reference: String,
        contextLines: UInt64 = 3,
        pathspecs: [String] = [],
        findRenames: Bool = true
    ) async throws -> VikerGitDiff {
        let rootPath = rootURL.path
        return try await Self.runVikerValue {
            try vikerGitDiffReference(
                path: rootPath,
                reference: reference,
                contextLines: contextLines,
                pathspecs: pathspecs,
                findRenames: findRenames
            )
        }
    }

    public func status() async throws -> VikerGitStatus {
        let rootPath = rootURL.path
        return try await Self.runVikerValue {
            try vikerGitStatus(path: rootPath)
        }
    }

    public func changeSnapshot() async throws -> VikerGitChangeSnapshot {
        let rootPath = rootURL.path
        return try await Self.runVikerValue {
            try vikerGitChangeSnapshot(path: rootPath)
        }
    }

    public func listCommits(limit: UInt64 = 60, refName: String? = nil) async throws -> [VikerGitCommitSummary] {
        let rootPath = rootURL.path
        return try await Self.runVikerValue {
            try vikerGitListCommits(path: rootPath, limit: limit, refName: refName)
        }
    }

    public func stageFile(_ path: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitStageFiles(path: rootPath, paths: [path])
        }
    }

    public func unstageFile(_ path: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitUnstageFiles(path: rootPath, paths: [path])
        }
    }

    public func stageHunk(filePath: String, hunkID: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitStageHunk(path: rootPath, filePath: filePath, hunkId: hunkID)
        }
    }

    public func unstageHunk(filePath: String, hunkID: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitUnstageHunk(path: rootPath, filePath: filePath, hunkId: hunkID)
        }
    }

    public func discardHunk(filePath: String, hunkID: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitDiscardHunk(path: rootPath, filePath: filePath, hunkId: hunkID)
        }
    }

    public func stageLine(filePath: String, lineID: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitStageLine(path: rootPath, filePath: filePath, lineId: lineID)
        }
    }

    public func unstageLine(filePath: String, lineID: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitUnstageLine(path: rootPath, filePath: filePath, lineId: lineID)
        }
    }

    public func discardLine(filePath: String, lineID: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitDiscardLine(path: rootPath, filePath: filePath, lineId: lineID)
        }
    }

    public func resetFile(_ path: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitDiscardFile(path: rootPath, filePath: path)
        }
    }

    public func stashFile(_ path: String, message: String? = nil) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitStashFile(path: rootPath, filePath: path, message: message ?? "Cormac diff card: \(path)")
        }
    }

    public func stagePatch(_ patch: String) async throws {
        try await applyPatch(patch, mode: .stageToIndex)
    }

    public func unstagePatch(_ patch: String) async throws {
        try await applyPatch(patch, mode: .unstageFromIndex)
    }

    public func dropPatch(_ patch: String) async throws {
        try await applyPatch(patch, mode: .discardFromWorktree)
    }

    public func stashPatch(_ patch: String, message: String) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitStashPatch(path: rootPath, patch: patch, message: message)
        }
    }

    public func applyReferenceFile(
        reference: String,
        fileID: String,
        intent: VikerGitReviewDiffIntent,
        destination: VikerGitReviewDiffDestination
    ) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitApplyReferenceFile(
                path: rootPath,
                reference: reference,
                fileId: fileID,
                intent: intent,
                destination: destination
            )
        }
    }

    public func applyReferenceHunk(
        reference: String,
        fileID: String,
        hunkID: String,
        intent: VikerGitReviewDiffIntent,
        destination: VikerGitReviewDiffDestination
    ) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitApplyReferenceHunk(
                path: rootPath,
                reference: reference,
                fileId: fileID,
                hunkId: hunkID,
                intent: intent,
                destination: destination
            )
        }
    }

    public func applyReferenceLines(
        reference: String,
        fileID: String,
        hunkID: String,
        lineIDs: [String],
        intent: VikerGitReviewDiffIntent,
        destination: VikerGitReviewDiffDestination
    ) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitApplyReferenceLines(
                path: rootPath,
                reference: reference,
                fileId: fileID,
                hunkId: hunkID,
                lineIds: lineIDs,
                intent: intent,
                destination: destination
            )
        }
    }

    private func applyPatch(_ patch: String, mode: VikerGitApplyPatchMode) async throws {
        let rootPath = rootURL.path
        try await Self.runVikerOperation {
            try vikerGitApplyPatch(path: rootPath, patch: patch, mode: mode)
        }
    }

    private static func runVikerOperation(_ operation: @escaping @Sendable () throws -> VikerGitOperationReport) async throws {
        _ = try await runVikerValue(operation)
    }

    private static func runVikerValue<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) {
            try operation()
        }.value
    }
}
