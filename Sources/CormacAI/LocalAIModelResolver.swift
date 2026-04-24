import Foundation

public struct LocalAIModelLocation: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case downloaded
        case external
    }

    public let model: LocalAIModel
    public let url: URL
    public let source: Source
}

public struct LocalAIModelResolver {
    public init() {}

    public func resolvedLocation(
        for model: LocalAIModel,
        modelStorageDirectory: URL,
        externalModelDirectory: URL? = nil
    ) -> LocalAIModelLocation? {
        for candidate in candidateDirectories(
            for: model,
            modelStorageDirectory: modelStorageDirectory,
            externalModelDirectory: externalModelDirectory
        ) where containsModelFiles(in: candidate.url) {
            return LocalAIModelLocation(model: model, url: candidate.url, source: candidate.source)
        }
        return nil
    }

    public func candidateDirectories(
        for model: LocalAIModel,
        modelStorageDirectory: URL,
        externalModelDirectory: URL? = nil
    ) -> [LocalAIModelLocation] {
        var locations: [LocalAIModelLocation] = []
        if let externalModelDirectory {
            appendCandidates(
                to: &locations,
                model: model,
                baseDirectory: externalModelDirectory,
                source: .external
            )
        }
        appendCandidates(
            to: &locations,
            model: model,
            baseDirectory: modelStorageDirectory,
            source: .downloaded
        )
        return locations
    }

    public func containsModelFiles(in directory: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }

        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }

        var hasConfig = false
        var hasTokenizer = false
        var hasWeights = false

        for fileURL in contents {
            let name = fileURL.lastPathComponent.lowercased()
            switch name {
            case "config.json":
                hasConfig = true
            case "tokenizer.json", "tokenizer.model", "tokenizer_config.json":
                hasTokenizer = true
            default:
                if name.hasSuffix(".safetensors")
                    || name.hasSuffix(".bin")
                    || name.hasSuffix(".mlmodelc") {
                    hasWeights = true
                }
            }

            if hasWeights && (hasConfig || hasTokenizer) {
                return true
            }
        }

        return false
    }

    private func appendCandidates(
        to locations: inout [LocalAIModelLocation],
        model: LocalAIModel,
        baseDirectory: URL,
        source: LocalAIModelLocation.Source
    ) {
        let repoPath = model.repositoryID.split(separator: "/").map(String.init)
        let repoDirectory = repoPath.reduce(baseDirectory) { partial, component in
            partial.appendingPathComponent(component, isDirectory: true)
        }
        let hubDirectory = repoPath.reduce(baseDirectory.appendingPathComponent("models", isDirectory: true)) { partial, component in
            partial.appendingPathComponent(component, isDirectory: true)
        }

        for url in [baseDirectory, hubDirectory, repoDirectory] {
            let location = LocalAIModelLocation(model: model, url: url, source: source)
            if !locations.contains(location) {
                locations.append(location)
            }
        }
    }
}
