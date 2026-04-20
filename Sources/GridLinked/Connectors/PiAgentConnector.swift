import Foundation

/// Reads pi-mono / Oh-My-Pi coding-agent sessions.
///
/// Sessions live under `~/.pi/agent/sessions/<safe-cwd>/<timestamp>_<uuid>.jsonl`
/// (or the `~/.omp/agent/...` variant). Each JSONL line is either a `session`
/// header, a `message`, a `model_change`, or an ignored control event.
/// Mirrors `franken_agent_detection::connectors::pi_agent`.
public struct PiAgentConnector: SessionConnector {
    public let provider: Provider = .piAgent
    public init() {}

    public static var defaultHomes: [URL] {
        if let explicit = ProcessInfo.processInfo.environment["PI_CODING_AGENT_DIR"], !explicit.isEmpty {
            return [URL(fileURLWithPath: explicit)]
        }
        let home = FileUtils.home
        return [
            home.appendingPathComponent(".pi/agent", isDirectory: true),
            home.appendingPathComponent(".omp/agent", isDirectory: true),
        ]
    }

    public func scan(_ ctx: ScanContext) throws -> [Conversation] {
        var homes: [URL] = []
        if ctx.useDefaultDetection {
            let path = ctx.dataDir.path
            let isPiLike = path.contains(".pi/agent") || path.contains(".omp/agent")
                || path.hasSuffix("/pi-agent")
            if isPiLike { homes.append(ctx.dataDir) }
            else { homes.append(contentsOf: Self.defaultHomes) }
        } else {
            if looksLikeRoot(ctx.dataDir) { homes.append(ctx.dataDir) }
            for r in ctx.scanRoots {
                let candidates: [URL] = [
                    r.path,
                    r.path.appendingPathComponent(".pi/agent"),
                    r.path.appendingPathComponent(".pi/agent/sessions"),
                    r.path.appendingPathComponent(".omp/agent"),
                    r.path.appendingPathComponent(".omp/agent/sessions"),
                ]
                for c in candidates where looksLikeRoot(c) { homes.append(c) }
            }
        }

        // Collapse file-shaped homes to their parent dir (matches Rust).
        homes = homes.map { FileUtils.isFile($0) ? $0.deletingLastPathComponent() : $0 }
        var seenHomes = Set<String>()
        homes = homes.filter { seenHomes.insert($0.standardizedFileURL.path).inserted }

        var out: [Conversation] = []
        var seenFiles = Set<String>()
        for home in homes {
            let sessionsDir = sessionsDir(home: home)
            let files = sessionFiles(under: home)
            for file in files {
                if !seenFiles.insert(file.standardizedFileURL.path).inserted { continue }
                guard FileUtils.fileModified(file, since: ctx.since) else { continue }
                let cacheKey = SessionDiskCache.key(for: file)
                ctx.cache?.markVisited(cacheKey)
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

    private func looksLikeRoot(_ path: URL) -> Bool {
        if FileUtils.exists(path.appendingPathComponent("sessions")) { return true }
        let name = path.lastPathComponent
        if name == "sessions" || name.contains("pi") { return true }
        let p = path.path
        return p.contains(".pi/agent") || p.contains(".omp/agent") || p.contains("pi-agent")
    }

    private func sessionsDir(home: URL) -> URL {
        let s = home.appendingPathComponent("sessions")
        return FileUtils.exists(s) ? s : home
    }

    private func sessionFiles(under home: URL) -> [URL] {
        let sessions = sessionsDir(home: home)
        guard FileUtils.exists(sessions) else { return [] }
        return FileUtils.findFiles(under: sessions) { url in
            guard url.pathExtension.lowercased() == "jsonl" else { return false }
            // Pi session files are `<timestamp>_<uuid>.jsonl` — require an
            // underscore so we skip unrelated jsonl in the tree.
            return url.lastPathComponent.contains("_")
        }
    }

    private func parse(file: URL, sessionsDir: URL) -> Conversation? {
        guard let content = try? String(contentsOf: file, encoding: .utf8) else { return nil }

        var messages: [Message] = []
        var startedMS: Int64?
        var endedMS: Int64?
        var sessionCWD: URL?
        var sessionID: String?
        var provider_: String?
        var modelID: String?

        for rawLine in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let val = JSONHelpers.parse(line) else { continue }
            let entryType = val["type"].asString ?? ""

            switch entryType {
            case "session":
                sessionID = val["id"].asString
                if let cwd = val["cwd"].asString { sessionCWD = URL(fileURLWithPath: cwd) }
                provider_ = val["provider"].asString
                modelID = val["modelId"].asString
                if let ts = JSONHelpers.parseTimestampMillis(val["timestamp"]) {
                    startedMS = ts
                }

            case "message":
                let createdMS = JSONHelpers.parseTimestampMillis(val["timestamp"])
                let msg = val["message"]
                guard !msg.isNull else { continue }
                let role = msg["role"].asString ?? "unknown"
                let normalizedRole: String = {
                    switch role {
                    case "user", "assistant": return role
                    case "toolResult": return "tool"
                    default: return role
                    }
                }()
                let contentStr = JSONHelpers.flattenPiAgentContent(msg["content"])
                if contentStr.trimmingCharacters(in: .whitespaces).isEmpty { continue }

                updateBounds(&startedMS, &endedMS, createdMS)

                let author: String? = {
                    guard normalizedRole == "assistant" else { return nil }
                    return msg["model"].asString ?? modelID
                }()

                var invocations: [Invocation] = []
                if let arr = msg["content"].asArray {
                    for item in arr where item["type"].asString == "toolCall" {
                        let name = item["name"].asString ?? "unknown"
                        let callID = item["id"].asString
                        let args = item["arguments"]
                        invocations.append(Invocation(
                            kind: "tool",
                            name: name,
                            callID: callID,
                            arguments: args.isNull ? nil : args
                        ))
                    }
                }

                messages.append(Message(
                    idx: messages.count,
                    role: normalizedRole,
                    author: author,
                    createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                    content: contentStr,
                    invocations: invocations
                ))

            case "model_change":
                provider_ = val["provider"].asString ?? provider_
                modelID = val["modelId"].asString ?? modelID

            default:
                continue
            }
        }

        guard !messages.isEmpty else { return nil }

        let title = messages.first(where: { $0.role == "user" })
            .map { titleFrom($0.content) }
            ?? messages.first.map { titleFrom($0.content) }

        let externalID: String = {
            if let rel = relativePath(from: sessionsDir, to: file) { return rel }
            return file.deletingPathExtension().lastPathComponent
        }()

        var metadata: [String: JSONValue] = ["source": .string("pi_agent")]
        metadata["session_id"] = sessionID.map(JSONValue.string) ?? .null
        metadata["provider"] = provider_.map(JSONValue.string) ?? .null
        metadata["model_id"] = modelID.map(JSONValue.string) ?? .null

        return Conversation(
            provider: provider,
            externalID: externalID,
            title: title,
            workspace: sessionCWD,
            sourcePath: file,
            startedAt: startedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
            endedAt: endedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
            metadata: metadata,
            messages: messages
        )
    }
}
