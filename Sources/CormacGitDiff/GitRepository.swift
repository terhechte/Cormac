import Foundation
import VikerKit

public struct GitCommandError: Error, LocalizedError, Sendable {
    public let command: String
    public let stderr: String

    public var errorDescription: String? {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Git command failed: \(command)" : trimmed
    }
}

public final class GitRepository: @unchecked Sendable {
    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public static func discover(from url: URL) async throws -> URL {
        let output = try await runGit(["rev-parse", "--show-toplevel"], in: url)
        return URL(fileURLWithPath: output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public func diff() async throws -> VikerGitDiff {
        try await diff(mode: .worktree, contextLines: 3, pathspecs: [])
    }

    public func diff(
        mode: VikerGitDiffMode,
        contextLines: UInt64 = 3,
        pathspecs: [String] = []
    ) async throws -> VikerGitDiff {
        let path = rootURL.path
        return try await Task.detached(priority: .userInitiated) {
            try vikerGitDiff(path: path, mode: mode, contextLines: contextLines, pathspecs: pathspecs)
        }.value
    }

    public func status() async throws -> VikerGitStatus {
        let path = rootURL.path
        return try await Task.detached(priority: .userInitiated) {
            try vikerGitStatus(path: path)
        }.value
    }

    public func stageFile(_ path: String) async throws {
        try await runVikerOperation {
            try vikerGitStageFiles(path: self.rootURL.path, paths: [path])
        }
    }

    public func unstageFile(_ path: String) async throws {
        try await runVikerOperation {
            try vikerGitUnstageFiles(path: self.rootURL.path, paths: [path])
        }
    }

    public func stageHunk(filePath: String, hunkID: String) async throws {
        try await runVikerOperation {
            try vikerGitStageHunk(path: self.rootURL.path, filePath: filePath, hunkId: hunkID)
        }
    }

    public func unstageHunk(filePath: String, hunkID: String) async throws {
        try await runVikerOperation {
            try vikerGitUnstageHunk(path: self.rootURL.path, filePath: filePath, hunkId: hunkID)
        }
    }

    public func resetFile(_ path: String) async throws {
        _ = try await Self.runGit(["restore", "--worktree", "--", path], in: rootURL)
    }

    public func stashFile(_ path: String) async throws {
        _ = try await Self.runGit(["stash", "push", "-m", "Cormac diff card: \(path)", "--", path], in: rootURL)
    }

    public func stagePatch(_ patch: String) async throws {
        try await applyPatch(patch, arguments: ["apply", "--cached", "--unidiff-zero", "--whitespace=nowarn", "-"])
    }

    public func unstagePatch(_ patch: String) async throws {
        try await applyPatch(patch, arguments: ["apply", "-R", "--cached", "--unidiff-zero", "--whitespace=nowarn", "-"])
    }

    public func dropPatch(_ patch: String) async throws {
        try await applyPatch(patch, arguments: ["apply", "-R", "--unidiff-zero", "--whitespace=nowarn", "-"])
    }

    public func stashPatch(_ patch: String, message: String) async throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CormacGitDiff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }

        let patchURL = tempDirectory.appendingPathComponent("selection.patch")
        try patch.write(to: patchURL, atomically: true, encoding: .utf8)
        let indexURL = tempDirectory.appendingPathComponent("index")

        let head = try await Self.runGit(["rev-parse", "--verify", "HEAD"], in: rootURL)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let headTree = try await Self.runGit(["rev-parse", "--verify", "HEAD^{tree}"], in: rootURL)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        _ = try await Self.runGit(["read-tree", "HEAD"], in: rootURL, environment: ["GIT_INDEX_FILE": indexURL.path])
        _ = try await Self.runGit(
            ["apply", "--cached", "--unidiff-zero", "--whitespace=nowarn", patchURL.path],
            in: rootURL,
            environment: ["GIT_INDEX_FILE": indexURL.path]
        )
        let selectedTree = try await Self.runGit(["write-tree"], in: rootURL, environment: ["GIT_INDEX_FILE": indexURL.path])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let indexCommit = try await Self.runGit(
            ["commit-tree", headTree, "-p", head, "-m", "index on \(head.prefix(12))"],
            in: rootURL
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        let stashCommit = try await Self.runGit(
            ["commit-tree", selectedTree, "-p", head, "-p", indexCommit, "-m", message],
            in: rootURL
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try await Self.runGit(["stash", "store", "-m", message, stashCommit], in: rootURL)

        try await dropPatch(patch)
    }

    private func applyPatch(_ patch: String, arguments: [String]) async throws {
        _ = try await Self.runGit(arguments, in: rootURL, standardInput: patch)
    }

    private func runVikerOperation(_ operation: @escaping @Sendable () throws -> VikerGitOperationReport) async throws {
        _ = try await Task.detached(priority: .userInitiated) {
            try operation()
        }.value
    }

    @discardableResult
    private static func runGit(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String] = [:],
        standardInput: String? = nil
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git"] + arguments
            process.currentDirectoryURL = directory
            if !environment.isEmpty {
                var merged = ProcessInfo.processInfo.environment
                for (key, value) in environment {
                    merged[key] = value
                }
                process.environment = merged
            }

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe
            let outputBuffer = PipeBuffer()
            let errorBuffer = PipeBuffer()

            outputPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                outputBuffer.append(data)
            }
            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { return }
                errorBuffer.append(data)
            }

            let inputPipe: Pipe?
            if standardInput != nil {
                inputPipe = Pipe()
                process.standardInput = inputPipe
            } else {
                inputPipe = nil
            }

            process.terminationHandler = { process in
                outputPipe.fileHandleForReading.readabilityHandler = nil
                errorPipe.fileHandleForReading.readabilityHandler = nil
                outputBuffer.append(outputPipe.fileHandleForReading.readDataToEndOfFile())
                errorBuffer.append(errorPipe.fileHandleForReading.readDataToEndOfFile())
                let stdout = outputBuffer.string()
                let stderr = errorBuffer.string()
                if process.terminationStatus == 0 {
                    continuation.resume(returning: stdout)
                } else {
                    continuation.resume(throwing: GitCommandError(command: "git \(arguments.joined(separator: " "))", stderr: stderr))
                }
            }

            do {
                try process.run()
                if let standardInput, let inputPipe {
                    DispatchQueue.global(qos: .userInitiated).async {
                        inputPipe.fileHandleForWriting.write(Data(standardInput.utf8))
                        try? inputPipe.fileHandleForWriting.close()
                    }
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

private final class PipeBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func string() -> String {
        lock.lock()
        let snapshot = data
        lock.unlock()
        return String(data: snapshot, encoding: .utf8) ?? ""
    }
}
