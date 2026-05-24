import Foundation

/// Reads Claude Code session files from `~/.claude/projects/**`.
///
/// Two on-disk formats are supported: modern `.jsonl` (one JSON object per
/// line, appended as the session streams) and legacy `.json` / `.claude`
/// (single document with a `messages` array). This mirrors
/// `franken_agent_detection::connectors::claude_code`.
public struct ClaudeCodeConnector: SessionConnector {
    public let provider: Provider = .claudeCode
    public init() {}

    public static var defaultProjectsRoot: URL {
        FileUtils.home.appendingPathComponent(".claude/projects", isDirectory: true)
    }

    public func scan(_ ctx: ScanContext) throws -> [Conversation] {
        let roots = resolveRoots(ctx)
        var out: [Conversation] = []
        for root in roots {
            let explicitFile = FileUtils.isFile(root)
            let scanTarget = root
            guard FileUtils.exists(scanTarget) else { continue }

            let files: [URL] = explicitFile ? [scanTarget] : sessionFiles(under: scanTarget)
            for path in files {
                guard FileUtils.fileModified(path, since: ctx.since) else { continue }
                let cacheKey = SessionDiskCache.key(for: path)
                ctx.cache?.markVisited(cacheKey)
                if let cache = ctx.cache,
                   let mtime = CacheMTime.of(path),
                   let cached = cache.lookup(path: cacheKey, mtime: mtime)
                {
                    out.append(cached)
                    continue
                }
                if let conv = parse(path: path) {
                    if let cache = ctx.cache, let mtime = CacheMTime.of(path) {
                        cache.store(conv, path: cacheKey, mtime: mtime)
                    }
                    out.append(conv)
                }
            }
        }
        return out
    }

    private func resolveRoots(_ ctx: ScanContext) -> [URL] {
        if ctx.useDefaultDetection {
            let projectsRoot: URL = {
                if !ctx.dataDir.path.isEmpty,
                   FileUtils.exists(ctx.dataDir.appendingPathComponent("projects"))
                {
                    return ctx.dataDir.appendingPathComponent("projects", isDirectory: true)
                }
                return Self.defaultProjectsRoot
            }()

            // When the caller is scoping to a workspace, Claude Code's on-disk
            // layout lets us skip straight to the matching slug directory
            // (`projects/<slug>/*.jsonl`, where `<slug>` is the workspace path
            // with each `/` replaced by `-`). If the slug directory doesn't
            // exist, fall back to the full projects root — correctness first.
            if let workspace = ctx.workspaceFilter {
                let slug = Self.projectSlug(for: workspace)
                let slugDir = projectsRoot.appendingPathComponent(slug, isDirectory: true)
                if FileUtils.isDirectory(slugDir) {
                    return [slugDir]
                }
            }
            return [projectsRoot]
        }
        return ctx.scanRoots.map(\.path)
    }

    /// Claude Code encodes the workspace path into a directory name by
    /// replacing every `/` with `-`. So `/Users/jane/proj` becomes
    /// `-Users-jane-proj`. The encoding is lossy (any literal `-` in the path
    /// collides with separators) — callers must fall back if the derived
    /// directory doesn't exist.
    static func projectSlug(for workspace: URL) -> String {
        let path = workspace.resolvingSymlinksInPath().standardizedFileURL.path
        return path.replacingOccurrences(of: "/", with: "-")
    }

    private func sessionFiles(under root: URL) -> [URL] {
        FileUtils.findFiles(under: root) { url in
            let ext = url.pathExtension.lowercased()
            return ext == "jsonl" || ext == "json" || ext == "claude"
        }
    }

    private func parse(path: URL) -> Conversation? {
        let ext = path.pathExtension.lowercased()
        if ext == "jsonl" {
            return parseJSONL(path: path)
        } else {
            return parseJSON(path: path)
        }
    }

    private func parseJSONL(path: URL) -> Conversation? {
        var messages: [Message] = []
        var startedMS: Int64?
        var endedMS: Int64?
        var workspace: URL?
        var sessionID: String?
        var gitBranch: String?

        do {
            try FileUtils.readLines(path) { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return }
                guard let val = JSONHelpers.parse(line) else { return }

                if workspace == nil, let cwd = val["cwd"].asString {
                    workspace = URL(fileURLWithPath: cwd)
                }
                if sessionID == nil, let id = nonEmptyTrimmed(val["sessionId"].asString) {
                    sessionID = id
                }
                if gitBranch == nil { gitBranch = val["gitBranch"].asString }

                let entryType = val["type"].asString
                let roleHint = val.path("message", "role").asString ?? val["role"].asString
                let isUserAssistant = (entryType == "user" || entryType == "assistant")
                    || (entryType == "message" && (roleHint == "user" || roleHint == "assistant"))
                guard isUserAssistant else { return }

                let createdMS = JSONHelpers.parseTimestampMillis(val["timestamp"])
                updateBounds(&startedMS, &endedMS, createdMS)

                let role = roleHint ?? entryType ?? "agent"
                let contentVal: JSONValue = {
                    let m = val.path("message", "content")
                    if !m.isNull { return m }
                    return val["content"]
                }()
                let contentStr = JSONHelpers.flattenContent(contentVal)
                if contentStr.trimmingCharacters(in: .whitespaces).isEmpty { return }

                let author = val.path("message", "model").asString
                let invocations = JSONHelpers.extractInvocationsFromContentBlocks(contentVal)

                messages.append(Message(
                    idx: 0,
                    role: role,
                    author: author,
                    createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                    content: contentStr,
                    invocations: invocations
                ))
            }
        } catch {
            return nil
        }

        return finalize(
            path: path,
            messages: &messages,
            startedMS: startedMS,
            endedMS: endedMS,
            workspace: workspace,
            titleOverride: nil,
            parsedSessionID: sessionID,
            metadata: [
                "source": .string("claude_code"),
                "sessionId": sessionID.map(JSONValue.string) ?? .null,
                "gitBranch": gitBranch.map(JSONValue.string) ?? .null,
            ]
        )
    }

    private func parseJSON(path: URL) -> Conversation? {
        if let size = FileUtils.fileSize(path), size > 100 * 1024 * 1024 {
            return nil
        }
        guard let data = try? Data(contentsOf: path),
              let val = JSONHelpers.parse(data)
        else { return nil }

        let jsonTitle = val["title"].asString
        let sessionID = nonEmptyTrimmed(val["sessionId"].asString ?? val["session_id"].asString)
        var messages: [Message] = []
        var startedMS: Int64?
        var endedMS: Int64?
        var workspace: URL?

        if let arr = val["messages"].asArray {
            for item in arr {
                let role = item["role"].asString ?? item["type"].asString ?? "agent"
                let createdMS = JSONHelpers.parseTimestampMillis(item["timestamp"])
                    ?? JSONHelpers.parseTimestampMillis(item["time"])
                updateBounds(&startedMS, &endedMS, createdMS)

                let contentVal: JSONValue = {
                    let c = item["content"]
                    if !c.isNull { return c }
                    return item["text"]
                }()
                let contentStr = JSONHelpers.flattenContent(contentVal)
                if contentStr.trimmingCharacters(in: .whitespaces).isEmpty { continue }

                if workspace == nil, let cwd = item["cwd"].asString {
                    workspace = URL(fileURLWithPath: cwd)
                }

                messages.append(Message(
                    idx: 0,
                    role: role,
                    createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                    content: contentStr,
                    invocations: JSONHelpers.extractInvocationsFromContentBlocks(contentVal)
                ))
            }
        }

        return finalize(
            path: path,
            messages: &messages,
            startedMS: startedMS,
            endedMS: endedMS,
            workspace: workspace,
            titleOverride: jsonTitle,
            parsedSessionID: sessionID,
            metadata: ["source": .string("claude_code")]
        )
    }

    private func finalize(
        path: URL,
        messages: inout [Message],
        startedMS: Int64?,
        endedMS: Int64?,
        workspace: URL?,
        titleOverride: String?,
        parsedSessionID: String?,
        metadata: [String: JSONValue]
    ) -> Conversation? {
        guard !messages.isEmpty else { return nil }
        reindex(&messages)

        let title = titleOverride
            ?? messages.first(where: { $0.role == "user" })
                .map { titleFrom($0.content) }
            ?? workspace?.lastPathComponent

        let externalID = Self.resumeID(path: path, parsedSessionID: parsedSessionID)

        return Conversation(
            provider: provider,
            externalID: externalID,
            title: title,
            workspace: workspace,
            sourcePath: path,
            startedAt: startedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
            endedAt: endedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
            metadata: metadata,
            messages: messages
        )
    }

    private static func resumeID(path: URL, parsedSessionID: String?) -> String {
        if let parsed = nonEmptyTrimmed(parsedSessionID) {
            return parsed
        }

        let stem = path.deletingPathExtension().lastPathComponent
        var candidates = [stem]
        var parent = path.deletingLastPathComponent()
        for _ in 0..<2 {
            let name = parent.lastPathComponent
            if !name.isEmpty { candidates.append(name) }
            parent.deleteLastPathComponent()
        }
        return candidates.compactMap(firstUUIDString(in:)).first ?? stem
    }
}

// MARK: - Shared helpers used by every connector

func reindex(_ messages: inout [Message]) {
    for i in messages.indices { messages[i].idx = i }
}

func updateBounds(_ started: inout Int64?, _ ended: inout Int64?, _ ts: Int64?) {
    guard let ts else { return }
    started = min(started ?? ts, ts)
    ended = max(ended ?? ts, ts)
}

func titleFrom(_ content: String) -> String {
    let firstLine = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? content
    return String(firstLine.prefix(100))
}

func nonEmptyTrimmed(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

func firstUUIDString(in value: String) -> String? {
    let pattern = #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#
    guard let range = value.range(of: pattern, options: .regularExpression) else {
        return nil
    }
    return String(value[range])
}

/// Returns a path of `target` relative to `base`, using POSIX separators.
/// Returns `nil` if `target` is not inside `base`.
func relativePath(from base: URL, to target: URL) -> String? {
    let baseComps = base.standardizedFileURL.pathComponents
    let targetComps = target.standardizedFileURL.pathComponents
    guard targetComps.count >= baseComps.count else { return nil }
    for (i, c) in baseComps.enumerated() {
        if targetComps[i] != c { return nil }
    }
    let rel = targetComps.dropFirst(baseComps.count)
    if rel.isEmpty { return nil }
    return rel.joined(separator: "/")
}
