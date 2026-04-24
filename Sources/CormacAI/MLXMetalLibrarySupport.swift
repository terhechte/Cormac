import Foundation

public enum MLXMetalLibrarySupport {
    public enum Error: LocalizedError {
        case missingKernelSources
        case failedCommand(String)

        public var errorDescription: String? {
            switch self {
            case .missingKernelSources:
                return "MLX Metal kernels were not found. Run SwiftPM dependency resolution first."
            case .failedCommand(let message):
                return "Failed to build MLX Metal library: \(message)"
            }
        }
    }

    public static func ensureDefaultLibraryAvailable() throws {
        let fileManager = FileManager.default
        let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent()
            ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let colocatedLibrary = executableDirectory.appendingPathComponent("mlx.metallib")
        if fileManager.fileExists(atPath: colocatedLibrary.path) {
            return
        }

        if let resourcesDirectory = Bundle.main.resourceURL {
            let bundledLibrary = resourcesDirectory.appendingPathComponent("mlx.metallib")
            if fileManager.fileExists(atPath: bundledLibrary.path) {
                return
            }
        }

        let kernelsDirectory = try findKernelsDirectory()
        try buildLibrary(kernelsDirectory: kernelsDirectory, outputURL: colocatedLibrary)
    }

    private static func findKernelsDirectory() throws -> URL {
        let fileManager = FileManager.default
        let candidates = searchRoots().map {
            $0
                .appendingPathComponent(".build/checkouts/mlx-swift/Source/Cmlx/mlx/mlx/backend/metal/kernels", isDirectory: true)
        }

        for candidate in candidates where fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }
        throw Error.missingKernelSources
    }

    private static func searchRoots() -> [URL] {
        var roots: [URL] = [URL(fileURLWithPath: fileManagerCurrentDirectory(), isDirectory: true)]
        if let executableURL = Bundle.main.executableURL {
            var cursor = executableURL.deletingLastPathComponent()
            for _ in 0..<8 {
                roots.append(cursor)
                cursor.deleteLastPathComponent()
            }
        }
        return Array(Set(roots.map(\.standardizedFileURL)))
    }

    private static func fileManagerCurrentDirectory() -> String {
        FileManager.default.currentDirectoryPath
    }

    private static func buildLibrary(kernelsDirectory: URL, outputURL: URL) throws {
        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("Cormac-MLXMetal-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempDirectory) }

        let sourceRoot = kernelsDirectory
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let sources = try metalSources(in: kernelsDirectory)
        var airFiles: [URL] = []
        for source in sources {
            let relativeName = source.path
                .replacingOccurrences(of: kernelsDirectory.path + "/", with: "")
                .replacingOccurrences(of: "/", with: "_")
            let airURL = tempDirectory.appendingPathComponent("\(relativeName).air")
            try run(
                "/usr/bin/xcrun",
                arguments: [
                    "-sdk", "macosx",
                    "metal",
                    "-x", "metal",
                    "-Wall",
                    "-Wextra",
                    "-fno-fast-math",
                    "-Wno-c++17-extensions",
                    "-Wno-c++20-extensions",
                    "-mmacosx-version-min=14.0",
                    "-c", source.path,
                    "-I\(sourceRoot.path)",
                    "-o", airURL.path,
                ]
            )
            airFiles.append(airURL)
        }

        try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try run(
            "/usr/bin/xcrun",
            arguments: ["-sdk", "macosx", "metallib"] + airFiles.map(\.path) + ["-o", outputURL.path]
        )
    }

    private static func metalSources(in kernelsDirectory: URL) throws -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: kernelsDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return enumerator
            .compactMap { $0 as? URL }
            .filter { url in
                guard url.pathExtension == "metal" else { return false }
                let relativePath = url.path.replacingOccurrences(of: kernelsDirectory.path + "/", with: "")
                return !relativePath.contains("_nax")
                    && relativePath != "fence.metal"
                    && relativePath != "steel/conv/kernels/steel_conv_3d.metal"
            }
            .sorted { $0.path < $1.path }
    }

    private static func run(_ launchPath: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "exit code \(process.terminationStatus)"
            throw Error.failedCommand(message)
        }
    }
}

