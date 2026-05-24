import Foundation

/// Reads Codex (OpenAI CLI) rollouts from `~/.codex/sessions/**`.
///
/// Rollout files are named `rollout-<timestamp>-<uuid>.{jsonl,json}`. JSONL
/// rollouts are the modern format; legacy `.json` rollouts store an `items`
/// array under a top-level object. Mirrors
/// `franken_agent_detection::connectors::codex`.
public struct CodexConnector: SessionConnector {
    public let provider: Provider = .codex
    public init() {}

    public static var defaultHome: URL {
        if let override = ProcessInfo.processInfo.environment["CODEX_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileUtils.home.appendingPathComponent(".codex", isDirectory: true)
    }

    public func scan(_ ctx: ScanContext) throws -> [Conversation] {
        let roots = resolveRoots(ctx)
        var out: [Conversation] = []
        var seen: Set<String> = []
        let workspaceTarget = ctx.workspaceFilter.map { Self.canonicalPath($0) }

        for root in roots {
            let explicitFile: URL? = {
                guard FileUtils.isFile(root), Self.isRolloutFile(root) else { return nil }
                return root
            }()
            let home = explicitFile?.deletingLastPathComponent() ?? root
            guard FileUtils.exists(home) else { continue }

            let files: [URL] = explicitFile.map { [$0] } ?? Self.rolloutFiles(home: home)
            let sessionsDir: URL = {
                if let f = explicitFile, let s = Self.sessionsDirForExplicitFile(f) { return s }
                return Self.sessionsDir(home: home)
            }()

            for file in files {
                if !seen.insert(file.standardizedFileURL.path).inserted { continue }
                guard FileUtils.fileModified(file, since: ctx.since) else { continue }
                let cacheKey = SessionDiskCache.key(for: file)
                ctx.cache?.markVisited(cacheKey)
                // Codex rollouts are stored by date, not by workspace, so we
                // can't short-circuit at the path level. But every rollout's
                // `session_meta` entry carries `payload.cwd` — reading just
                // the first handful of lines lets us drop non-matching files
                // without mapping the whole transcript.
                if let target = workspaceTarget,
                   file.pathExtension.lowercased() == "jsonl",
                   let cwd = Self.peekSessionCWD(file: file),
                   !Self.path(cwd, isInsideOrEqualTo: target)
                {
                    continue
                }
                if let cache = ctx.cache,
                   let mtime = CacheMTime.of(file),
                   let cached = cache.lookup(path: cacheKey, mtime: mtime)
                {
                    out.append(cached)
                    continue
                }
                if let conv = parse(file: file, sessionsDir: sessionsDir) {
                    if let cache = ctx.cache, let mtime = CacheMTime.of(file) {
                        cache.store(conv, path: cacheKey, mtime: mtime)
                    }
                    out.append(conv)
                }
            }
        }
        return out
    }

    /// Read the first ~20 lines of a JSONL rollout looking for the
    /// `session_meta` entry. Returns its `payload.cwd` if found. A missing
    /// `session_meta` returns `nil`, which the caller treats as "don't
    /// short-circuit" — better to over-parse than to silently drop a session
    /// whose format drifted.
    private static func peekSessionCWD(file: URL) -> String? {
        guard let lines = try? FileUtils.readFirstLines(file, limit: 20) else { return nil }
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            guard let val = JSONHelpers.parse(line) else { continue }
            if val["type"].asString == "session_meta" {
                return val.path("payload", "cwd").asString
            }
        }
        return nil
    }

    static func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func path(_ cwd: String, isInsideOrEqualTo target: String) -> Bool {
        let c = URL(fileURLWithPath: cwd).resolvingSymlinksInPath().standardizedFileURL.path
        return c == target || c.hasPrefix(target + "/")
    }

    private func resolveRoots(_ ctx: ScanContext) -> [URL] {
        if ctx.useDefaultDetection {
            let looksLikeCodex = ctx.dataDir.path.contains(".codex")
                || ctx.dataDir.lastPathComponent == "codex"
            if !ctx.dataDir.path.isEmpty, looksLikeCodex,
               FileUtils.exists(ctx.dataDir.appendingPathComponent("sessions"))
            {
                return [ctx.dataDir]
            }
            return [Self.defaultHome]
        }
        var explicit: [URL] = []
        for r in ctx.scanRoots {
            if FileUtils.isFile(r.path) {
                explicit.append(r.path)
                continue
            }
            explicit.append(r.path)
            if !Self.isUnderCodexDir(r.path) {
                explicit.append(r.path.appendingPathComponent(".codex"))
            }
        }
        // Dedup preserving order.
        var seen = Set<String>()
        return explicit.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    static func isUnderCodexDir(_ path: URL) -> Bool {
        path.pathComponents.contains(".codex")
    }

    static func sessionsDir(home: URL) -> URL {
        let sessions = home.appendingPathComponent("sessions")
        return FileUtils.exists(sessions) ? sessions : home
    }

    static func sessionsDirForExplicitFile(_ path: URL) -> URL? {
        var cur = path
        while cur.path != "/" {
            cur.deleteLastPathComponent()
            if cur.lastPathComponent == "sessions" { return cur }
            if cur.pathComponents.count <= 1 { break }
        }
        return nil
    }

    static func isRolloutFile(_ path: URL) -> Bool {
        let name = path.lastPathComponent
        guard name.hasPrefix("rollout-") else { return false }
        let ext = path.pathExtension.lowercased()
        return ext == "jsonl" || ext == "json"
    }

    static func rolloutFiles(home: URL) -> [URL] {
        let sessions = sessionsDir(home: home)
        guard FileUtils.exists(sessions) else { return [] }
        return FileUtils.findFiles(under: sessions) { url in
            isRolloutFile(url)
        }
    }

    private func parse(file: URL, sessionsDir: URL) -> Conversation? {
        let ext = file.pathExtension.lowercased()
        var messages: [Message] = []
        var startedMS: Int64?
        var endedMS: Int64?
        var sessionCWD: URL?
        var sessionID: String?

        if ext == "jsonl" {
            guard parseJSONL(
                file: file,
                messages: &messages,
                startedMS: &startedMS,
                endedMS: &endedMS,
                sessionCWD: &sessionCWD,
                sessionID: &sessionID
            ) else {
                return nil
            }
        } else if ext == "json" {
            guard parseJSON(
                file: file,
                messages: &messages,
                startedMS: &startedMS,
                endedMS: &endedMS,
                sessionCWD: &sessionCWD,
                sessionID: &sessionID
            ) else {
                return nil
            }
        }

        guard !messages.isEmpty else { return nil }
        reindex(&messages)

        let title = Self.title(from: messages)

        let externalID = Self.resumeID(file: file, parsedSessionID: sessionID, sessionsDir: sessionsDir)

        return Conversation(
            provider: provider,
            externalID: externalID,
            title: title,
            workspace: sessionCWD,
            sourcePath: file,
            startedAt: startedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
            endedAt: endedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
            metadata: [
                "source": .string(ext == "json" ? "rollout_json" : "rollout"),
                "session_id": sessionID.map(JSONValue.string) ?? .null,
            ],
            messages: messages
        )
    }

    private static func resumeID(file: URL, parsedSessionID: String?, sessionsDir: URL) -> String {
        if let parsed = nonEmptyTrimmed(parsedSessionID) {
            return parsed
        }
        let stem = file.deletingPathExtension().lastPathComponent
        if let uuid = firstUUIDString(in: stem) {
            return uuid
        }
        if let rel = relativePath(from: sessionsDir, to: file) {
            return (rel as NSString).deletingPathExtension
        }
        return stem
    }

    private static func title(from messages: [Message]) -> String? {
        if let userTitle = messages.lazy
            .filter({ $0.role == "user" })
            .compactMap({ titleCandidate(from: $0.content) })
            .first
        {
            return userTitle
        }
        return messages.lazy
            .compactMap({ titleCandidate(from: $0.content) })
            .first
            ?? messages.first.map { titleFrom($0.content) }
    }

    private static func titleCandidate(from content: String) -> String? {
        var trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<environment_context>"),
           let close = trimmed.range(of: "</environment_context>") {
            trimmed = String(trimmed[close.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return nil }
        return titleFrom(trimmed)
    }

    private func parseJSONL(
        file: URL,
        messages: inout [Message],
        startedMS: inout Int64?,
        endedMS: inout Int64?,
        sessionCWD: inout URL?,
        sessionID: inout String?
    ) -> Bool {
        do {
            try FileUtils.readLines(file) { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return }
                guard let val = JSONHelpers.parse(line) else { return }
                let entryType = val["type"].asString ?? ""
                let createdMS = JSONHelpers.parseTimestampMillis(val["timestamp"])

                switch entryType {
                case "session_meta":
                    if sessionID == nil, let id = nonEmptyTrimmed(val.path("payload", "id").asString) {
                        sessionID = id
                    }
                    if let cwd = val.path("payload", "cwd").asString {
                        sessionCWD = URL(fileURLWithPath: cwd)
                    }
                    updateBounds(&startedMS, &endedMS, createdMS)

                case "response_item":
                    let payload = val["payload"]
                    guard !payload.isNull else { return }
                    let role = payload["role"].asString ?? "agent"
                    let contentVal = payload["content"]
                    let contentStr = JSONHelpers.flattenContent(contentVal)
                    if contentStr.trimmingCharacters(in: .whitespaces).isEmpty { return }
                    updateBounds(&startedMS, &endedMS, createdMS)
                    messages.append(Message(
                        idx: 0,
                        role: role,
                        createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                        content: contentStr,
                        invocations: JSONHelpers.extractInvocationsFromContentBlocks(contentVal)
                    ))

                case "event_msg":
                    let payload = val["payload"]
                    guard !payload.isNull else { return }
                    let eventType = payload["type"].asString

                    switch eventType {
                    case "user_message":
                        if let text = payload["message"].asString, !text.isEmpty {
                            updateBounds(&startedMS, &endedMS, createdMS)
                            messages.append(Message(
                                idx: 0,
                                role: "user",
                                createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                                content: text
                            ))
                        }
                    case "agent_reasoning":
                        if let text = payload["text"].asString, !text.isEmpty {
                            updateBounds(&startedMS, &endedMS, createdMS)
                            messages.append(Message(
                                idx: 0,
                                role: "assistant",
                                author: "reasoning",
                                createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                                content: text
                            ))
                        }
                    case "tool_call":
                        let toolName = payload["name"].asString ?? "unknown"
                        let arguments: JSONValue? = {
                            let a = payload["input"]
                            if !a.isNull { return a }
                            let b = payload["arguments"]
                            return b.isNull ? nil : b
                        }()
                        let callID = payload["call_id"].asString ?? payload["id"].asString
                        updateBounds(&startedMS, &endedMS, createdMS)
                        messages.append(Message(
                            idx: 0,
                            role: "assistant",
                            createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                            content: "[Tool: \(toolName)]",
                            invocations: [Invocation(kind: "tool", name: toolName, callID: callID, arguments: arguments)]
                        ))
                    default:
                        break
                    }
                default:
                    break
                }
            }
        } catch {
            return false
        }
        return true
    }

    private func parseJSON(
        file: URL,
        messages: inout [Message],
        startedMS: inout Int64?,
        endedMS: inout Int64?,
        sessionCWD: inout URL?,
        sessionID: inout String?
    ) -> Bool {
        guard let data = try? Data(contentsOf: file),
              let val = JSONHelpers.parse(data)
        else { return false }
        sessionID = nonEmptyTrimmed(
            val.path("session", "id").asString
                ?? val["session_id"].asString
                ?? val["id"].asString
        )
        if let cwd = val.path("session", "cwd").asString {
            sessionCWD = URL(fileURLWithPath: cwd)
        }
        if let items = val["items"].asArray {
            for item in items {
                let role = item["role"].asString ?? "agent"
                let contentStr = JSONHelpers.flattenContent(item["content"])
                if contentStr.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                let createdMS = JSONHelpers.parseTimestampMillis(item["timestamp"])
                updateBounds(&startedMS, &endedMS, createdMS)
                messages.append(Message(
                    idx: 0,
                    role: role,
                    createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                    content: contentStr,
                    invocations: JSONHelpers.extractInvocationsFromContentBlocks(item["content"])
                ))
            }
        }
        return true
    }
}
