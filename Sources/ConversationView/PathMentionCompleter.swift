import Foundation

public struct ConversationPathMentionSuggestion: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Hashable, Sendable, Codable {
        case directory
        case file
    }

    public var id: String
    public var name: String
    public var displayPath: String
    public var path: String
    public var replacementText: String
    public var kind: Kind

    public init(
        id: String,
        name: String,
        displayPath: String,
        path: String,
        replacementText: String,
        kind: Kind
    ) {
        self.id = id
        self.name = name
        self.displayPath = displayPath
        self.path = path
        self.replacementText = replacementText
        self.kind = kind
    }
}

public struct ConversationPathMentionCompleter: Sendable {
    private static let maxCompletions = 80

    private let baseDirectory: URL?

    public init(baseDirectory: URL?) {
        self.baseDirectory = baseDirectory?.standardizedFileURL
    }

    public func completions(for token: String) -> [String] {
        suggestions(for: token).map(\.replacementText)
    }

    public func suggestions(for token: String) -> [ConversationPathMentionSuggestion] {
        guard token.hasPrefix("@") else { return [] }
        let query = String(token.dropFirst())
        let resolved = resolve(query: query)
        guard let directory = resolved.directory else { return [] }

        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        let showHidden = resolved.partialName.hasPrefix(".")
        let matches = contents.compactMap { url -> PathCompletionCandidate? in
            let name = url.lastPathComponent
            guard showHidden || !name.hasPrefix(".") else { return nil }
            guard resolved.partialName.isEmpty || name.localizedCaseInsensitiveContainsPrefix(resolved.partialName) else {
                return nil
            }
            let isDirectory = ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
            return PathCompletionCandidate(url: url.standardizedFileURL, name: name, isDirectory: isDirectory)
        }

        return matches
            .sorted()
            .prefix(Self.maxCompletions)
            .map { candidate in
                let replacementText = resolved.replacementPrefix
                    + candidate.name
                    + (candidate.isDirectory ? "/" : "")
                let displayPath = Self.displayPath(for: candidate.url, relativeTo: baseDirectory)
                return ConversationPathMentionSuggestion(
                    id: candidate.url.path,
                    name: candidate.name,
                    displayPath: displayPath,
                    path: candidate.url.path,
                    replacementText: replacementText,
                    kind: candidate.isDirectory ? .directory : .file
                )
            }
    }

    public static func trailingToken(in text: String) -> (range: Range<String.Index>, text: String)? {
        var start = text.endIndex
        while start > text.startIndex {
            let previous = text.index(before: start)
            if text[previous].unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
                break
            }
            start = previous
        }

        guard start < text.endIndex else { return nil }
        let token = String(text[start..<text.endIndex])
        guard token.hasPrefix("@") else { return nil }
        return (start..<text.endIndex, token)
    }

    private func resolve(query: String) -> PathCompletionQuery {
        if query.hasPrefix("/") {
            return resolveAbsolute(query)
        }
        if query.hasPrefix("~") {
            return resolveHome(query)
        }
        return resolveRelative(query)
    }

    private func resolveAbsolute(_ query: String) -> PathCompletionQuery {
        let split = splitPath(query)
        let directoryPath = split.parent.isEmpty ? "/" : split.parent
        return PathCompletionQuery(
            directory: URL(fileURLWithPath: directoryPath, isDirectory: true),
            partialName: split.partial,
            replacementPrefix: "@\(split.prefix)"
        )
    }

    private func resolveHome(_ query: String) -> PathCompletionQuery {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let rawRelative = String(query.dropFirst())
        let relative = rawRelative.hasPrefix("/") ? String(rawRelative.dropFirst()) : rawRelative
        let split = splitPath(relative)
        let directory = split.parent.isEmpty
            ? home
            : home.appendingPathComponent(split.parent, isDirectory: true)
        let replacementPrefix = rawRelative.hasPrefix("/")
            ? "@~/\(split.prefix)"
            : "@~\(split.prefix)"
        return PathCompletionQuery(
            directory: directory,
            partialName: split.partial,
            replacementPrefix: replacementPrefix
        )
    }

    private func resolveRelative(_ query: String) -> PathCompletionQuery {
        let base = baseDirectory ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let split = splitPath(query)
        let directory = split.parent.isEmpty
            ? base
            : base.appendingPathComponent(split.parent, isDirectory: true)
        return PathCompletionQuery(
            directory: directory,
            partialName: split.partial,
            replacementPrefix: "@\(split.prefix)"
        )
    }

    private func splitPath(_ path: String) -> (parent: String, partial: String, prefix: String) {
        guard !path.isEmpty else { return ("", "", "") }
        if path.hasSuffix("/") {
            return (String(path.dropLast()), "", path)
        }
        let nsPath = path as NSString
        let parent = nsPath.deletingLastPathComponent
        let partial = nsPath.lastPathComponent
        let normalizedParent = parent == "." ? "" : parent
        let prefix = normalizedParent.isEmpty ? "" : "\(normalizedParent)/"
        return (normalizedParent, partial, prefix)
    }

    private static func displayPath(for url: URL, relativeTo baseDirectory: URL?) -> String {
        let path = url.standardizedFileURL.path
        if let baseDirectory {
            let basePath = baseDirectory.standardizedFileURL.path
            if path == basePath {
                return "."
            }
            if path.hasPrefix(basePath + "/") {
                return String(path.dropFirst(basePath.count + 1))
            }
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~/" + String(path.dropFirst(home.count + 1))
        }
        return path
    }
}

private struct PathCompletionQuery {
    let directory: URL?
    let partialName: String
    let replacementPrefix: String
}

private struct PathCompletionCandidate: Comparable {
    let url: URL
    let name: String
    let isDirectory: Bool

    static func < (lhs: PathCompletionCandidate, rhs: PathCompletionCandidate) -> Bool {
        if lhs.isDirectory != rhs.isDirectory {
            return lhs.isDirectory && !rhs.isDirectory
        }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

private extension String {
    func localizedCaseInsensitiveContainsPrefix(_ prefix: String) -> Bool {
        range(of: prefix, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) != nil
    }
}
