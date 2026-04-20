import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Reads OpenCode sessions from either SQLite (v1.2+) or the legacy JSON
/// storage tree. Mirrors `franken_agent_detection::connectors::opencode`.
///
/// SQLite schema (v1.2+):
/// - `session(id, title, directory, project_id, time_created, time_updated)`
/// - `message(id, session_id, data JSON, time_created)`
/// - `part(id, message_id, session_id, data JSON, time_created)`
///
/// Legacy layout (`~/.local/share/opencode/storage/`):
/// - `session/<projectID>/<sessionID>.json`
/// - `message/<sessionID>/<messageID>.json`
/// - `part/<messageID>/<partID>.json`
public struct OpenCodeConnector: SessionConnector {
    public let provider: Provider = .openCode
    public init() {}

    public func scan(_ ctx: ScanContext) throws -> [Conversation] {
        var convs: [Conversation] = []
        var seenIDs = Set<String>()
        var scannedDBs = Set<String>()
        let workspaceTarget = ctx.workspaceFilter.map {
            $0.resolvingSymlinksInPath().standardizedFileURL.path
        }

        // Phase 1: SQLite databases.
        for db in sqliteCandidates(ctx: ctx) {
            guard FileUtils.isFile(db) else { continue }
            let canonical = db.standardizedFileURL.path
            if !scannedDBs.insert(canonical).inserted { continue }
            do {
                let found = try extractFromSQLite(
                    db: db,
                    since: ctx.sinceTimestampMS,
                    workspaceTarget: workspaceTarget,
                    cache: ctx.cache
                )
                for conv in found {
                    if let ext = conv.externalID { seenIDs.insert(ext) }
                    convs.append(conv)
                }
            } catch {
                // Corrupt DB? Skip and continue.
            }
        }

        // Phase 2: Legacy JSON storage.
        let storageRoots = storageCandidates(ctx: ctx)
        var seenFiles = Set<String>()
        for root in storageRoots {
            let sessionDir = root.appendingPathComponent("session")
            let messageDir = root.appendingPathComponent("message")
            let partDir = root.appendingPathComponent("part")
            guard FileUtils.exists(sessionDir) else { continue }
            let sessionFiles = FileUtils.findFiles(under: sessionDir) { $0.pathExtension == "json" }
            for sf in sessionFiles {
                if !seenFiles.insert(sf.standardizedFileURL.path).inserted { continue }
                guard FileUtils.fileModified(sf, since: ctx.since) else { continue }
                let cacheKey = SessionDiskCache.key(for: sf)
                ctx.cache?.markVisited(cacheKey)
                if let cache = ctx.cache,
                   let mtime = CacheMTime.of(sf),
                   let cached = cache.lookup(path: cacheKey, mtime: mtime)
                {
                    if let ext = cached.externalID, !seenIDs.insert(ext).inserted { continue }
                    convs.append(cached)
                    continue
                }
                guard let session = parseSessionFile(sf) else { continue }
                if let target = workspaceTarget,
                   !Self.directoryMatches(session.directory, target: target)
                {
                    continue
                }
                if !seenIDs.insert(session.id).inserted { continue }
                let sessionMsgDir = messageDir.appendingPathComponent(session.id)
                let messages = FileUtils.exists(sessionMsgDir)
                    ? loadLegacyMessages(sessionMsgDir: sessionMsgDir, partDir: partDir)
                    : []
                if messages.isEmpty { continue }
                let msgStart = messages.compactMap { $0.createdAt }.min()
                let msgEnd = messages.compactMap { $0.createdAt }.max()
                let sessionStart = session.timeCreated.flatMap(normalizeOpenCodeTSMillis).map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) }
                let sessionEnd = session.timeUpdated.flatMap(normalizeOpenCodeTSMillis).map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) }
                let startedAt = sessionStart ?? msgStart
                let endedAt = sessionEnd ?? msgEnd ?? startedAt
                let workspace = session.directory.map { URL(fileURLWithPath: $0) }
                let title = session.title ?? messages.first.flatMap { $0.content.split(whereSeparator: \.isNewline).first.map { String($0.prefix(100)) } }
                var metadata: [String: JSONValue] = [
                    "source": .string("json_storage"),
                    "session_id": .string(session.id),
                ]
                if let p = session.projectID { metadata["project_id"] = .string(p) }
                let legacyConv = Conversation(
                    provider: provider,
                    externalID: session.id,
                    title: title,
                    workspace: workspace,
                    sourcePath: sf,
                    startedAt: startedAt,
                    endedAt: endedAt,
                    metadata: metadata,
                    messages: messages
                )
                if let cache = ctx.cache, let mtime = CacheMTime.of(sf) {
                    cache.store(legacyConv, path: cacheKey, mtime: mtime)
                }
                convs.append(legacyConv)
            }
        }
        return convs
    }

    // MARK: - Path discovery

    private func sqliteCandidates(ctx: ScanContext) -> [URL] {
        var out: [URL] = []
        let hasExplicit = !ctx.dataDir.path.isEmpty || !ctx.scanRoots.isEmpty

        if !ctx.dataDir.path.isEmpty {
            if ctx.dataDir.pathExtension == "db" {
                out.append(ctx.dataDir)
            } else {
                out.append(ctx.dataDir.appendingPathComponent("opencode.db"))
            }
        }
        if !ctx.useDefaultDetection {
            for r in ctx.scanRoots { appendExplicitDBCandidates(&out, base: r.path) }
        }
        if let override = ProcessInfo.processInfo.environment["OPENCODE_SQLITE_DB"], !override.isEmpty {
            out.append(URL(fileURLWithPath: override))
        }
        // Only consult system-default locations when the caller didn't pin
        // an explicit path. This keeps tests hermetic and prevents surprise
        // scans of real user data when the caller is looking at a sandboxed
        // directory.
        if !hasExplicit {
            let home = FileUtils.home
            out.append(home.appendingPathComponent(".local/share/opencode/opencode.db"))
            out.append(home.appendingPathComponent(".config/opencode/opencode.db"))
            out.append(home.appendingPathComponent("Library/Application Support/opencode/opencode.db"))
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private func appendExplicitDBCandidates(_ out: inout [URL], base: URL) {
        if base.pathExtension == "db" {
            out.append(base)
        } else {
            out.append(base.appendingPathComponent("opencode.db"))
        }
        out.append(base.appendingPathComponent("opencode/opencode.db"))
    }

    private func storageCandidates(ctx: ScanContext) -> [URL] {
        var out: [URL] = []
        if let override = ProcessInfo.processInfo.environment["OPENCODE_STORAGE_ROOT"], !override.isEmpty {
            let url = URL(fileURLWithPath: override)
            if FileUtils.isDirectory(url) { out.append(url) }
        }
        if ctx.useDefaultDetection {
            if FileUtils.exists(ctx.dataDir), looksLikeOpenCodeStorage(ctx.dataDir) {
                out.append(ctx.dataDir)
            } else if let root = defaultStorageRoot() {
                out.append(root)
            }
        } else {
            if FileUtils.exists(ctx.dataDir), looksLikeOpenCodeStorage(ctx.dataDir) {
                out.append(ctx.dataDir)
            }
            for r in ctx.scanRoots {
                let candidates: [URL] = [
                    r.path,
                    r.path.appendingPathComponent("opencode/storage"),
                    r.path.appendingPathComponent(".local/share/opencode/storage"),
                    r.path.appendingPathComponent(".config/opencode/storage"),
                    r.path.appendingPathComponent("Library/Application Support/opencode/storage"),
                ]
                for c in candidates where FileUtils.exists(c) && looksLikeOpenCodeStorage(c) {
                    out.append(c)
                }
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private func defaultStorageRoot() -> URL? {
        let home = FileUtils.home
        let candidates = [
            home.appendingPathComponent(".local/share/opencode/storage"),
            home.appendingPathComponent(".config/opencode/storage"),
            home.appendingPathComponent("Library/Application Support/opencode/storage"),
        ]
        return candidates.first(where: { FileUtils.isDirectory($0) })
    }

    private func looksLikeOpenCodeStorage(_ path: URL) -> Bool {
        FileUtils.exists(path.appendingPathComponent("session"))
            && FileUtils.exists(path.appendingPathComponent("message"))
    }

    // MARK: - SQLite

    static func directoryMatches(_ directory: String?, target: String) -> Bool {
        guard let directory else { return false }
        let canonical = URL(fileURLWithPath: directory)
            .resolvingSymlinksInPath().standardizedFileURL.path
        return canonical == target || canonical.hasPrefix(target + "/")
    }

    private func extractFromSQLite(
        db dbURL: URL,
        since: Int64?,
        workspaceTarget: String?,
        cache: SyncCacheHandle? = nil
    ) throws -> [Conversation] {
        // Use the DB's mtime as the staleness signal for every session in it.
        // Any write to the DB (new message, title change, new session) bumps
        // the file mtime, so we invalidate in coarse strokes — correct, if
        // not precise. The per-row cache key incorporates the session id so
        // different sessions don't collide.
        let dbMTime = CacheMTime.of(dbURL)
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            throw NSError(domain: "GridLinked.OpenCode", code: Int(rc))
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 5_000)

        struct Row {
            var id: String
            var title: String?
            var directory: String?
            var projectID: String?
            var timeCreatedMS: Int64?
            var timeUpdatedMS: Int64?
        }

        var rows: [Row] = []
        var stmt: OpaquePointer?
        let q = "SELECT id, title, directory, project_id, time_created, time_updated FROM session"
        guard sqlite3_prepare_v2(db, q, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqliteString(stmt, 0) ?? ""
            if id.isEmpty { continue }
            let directory = sqliteString(stmt, 2)
            // Filter before loading messages/parts — those lookups are where
            // the per-session cost lives, so skipping non-matching rows here
            // is the actual win.
            if let target = workspaceTarget,
               !Self.directoryMatches(directory, target: target)
            {
                continue
            }
            rows.append(Row(
                id: id,
                title: sqliteString(stmt, 1),
                directory: directory,
                projectID: sqliteString(stmt, 3),
                timeCreatedMS: sqliteTimestampMillis(stmt, 4),
                timeUpdatedMS: sqliteTimestampMillis(stmt, 5)
            ))
        }
        sqlite3_finalize(stmt)

        var out: [Conversation] = []
        var seen = Set<String>()
        for row in rows {
            if !seen.insert(row.id).inserted { continue }
            let sessionSource = dbURL.appendingPathComponent(row.id)
            let cacheKey = SessionDiskCache.key(for: sessionSource)
            cache?.markVisited(cacheKey)
            if let cache, let mtime = dbMTime,
               let cached = cache.lookup(path: cacheKey, mtime: mtime)
            {
                out.append(cached)
                continue
            }
            let messages = loadMessagesFromSQLite(db: db, sessionID: row.id)
            if messages.isEmpty { continue }
            let msgStart = messages.compactMap { $0.createdAt }.min()
            let msgEnd = messages.compactMap { $0.createdAt }.max()
            let startedAt = row.timeCreatedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) } ?? msgStart
            let endedAt = row.timeUpdatedMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) } ?? msgEnd ?? startedAt

            if let since {
                let latest = endedAt ?? startedAt
                if let l = latest, Int64((l.timeIntervalSince1970 * 1000).rounded()) < since {
                    continue
                }
            }

            let workspace = row.directory.map { URL(fileURLWithPath: $0) }
            let title = row.title ?? messages.first.flatMap { $0.content.split(whereSeparator: \.isNewline).first.map { String($0.prefix(100)) } }
            var metadata: [String: JSONValue] = [
                "source": .string("sqlite"),
                "session_id": .string(row.id),
            ]
            if let p = row.projectID { metadata["project_id"] = .string(p) }

            let conv = Conversation(
                provider: provider,
                externalID: row.id,
                title: title,
                workspace: workspace,
                sourcePath: sessionSource,
                startedAt: startedAt,
                endedAt: endedAt,
                metadata: metadata,
                messages: messages
            )
            if let cache, let mtime = dbMTime {
                cache.store(conv, path: cacheKey, mtime: mtime)
            }
            out.append(conv)
        }
        return out
    }

    private func loadMessagesFromSQLite(db: OpaquePointer, sessionID: String) -> [Message] {
        var stmt: OpaquePointer?
        let q = "SELECT id, data, time_created FROM message WHERE session_id = ? ORDER BY time_created ASC"
        guard sqlite3_prepare_v2(db, q, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, sessionID, -1, SQLITE_TRANSIENT)

        var pending: [(ts: Int64?, id: String, msg: Message)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqliteString(stmt, 0) ?? ""
            let dataJSON = sqliteString(stmt, 1) ?? ""
            let colTSMS = sqliteTimestampMillis(stmt, 2)
            guard let msgData = JSONHelpers.parse(dataJSON) else { continue }

            let parts = loadPartsFromSQLite(db: db, messageID: id)
            let content = assembleContentFromParts(parts)
            if content.trimmingCharacters(in: .whitespaces).isEmpty { continue }

            let role = msgData["role"].asString ?? "assistant"
            let jsonTSMS = msgData.path("time", "created").asInt.flatMap(normalizeOpenCodeTSMillis)
            let createdMS = jsonTSMS ?? colTSMS
            let author: String? = role == "assistant"
                ? msgData["modelID"].asString
                : "user"

            let msg = Message(
                idx: 0,
                role: role,
                author: author,
                createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                content: content
            )
            pending.append((createdMS, id, msg))
        }
        pending.sort { a, b in
            let at = a.ts ?? .max
            let bt = b.ts ?? .max
            if at != bt { return at < bt }
            return a.id < b.id
        }
        var result = pending.map(\.msg)
        reindex(&result)
        return result
    }

    private func loadPartsFromSQLite(db: OpaquePointer, messageID: String) -> [PartInfo] {
        var stmt: OpaquePointer?
        let q = "SELECT data FROM part WHERE message_id = ? ORDER BY time_created ASC"
        guard sqlite3_prepare_v2(db, q, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, messageID, -1, SQLITE_TRANSIENT)

        var parts: [PartInfo] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let js = sqliteString(stmt, 0),
                  let val = JSONHelpers.parse(js)
            else { continue }
            parts.append(PartInfo.from(val))
        }
        sortPartsForMessage(&parts)
        return parts
    }

    private func sqliteString(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        if sqlite3_column_type(stmt, col) == SQLITE_NULL { return nil }
        guard let c = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: c)
    }

    private func sqliteTimestampMillis(_ stmt: OpaquePointer?, _ col: Int32) -> Int64? {
        switch sqlite3_column_type(stmt, col) {
        case SQLITE_NULL:
            return nil
        case SQLITE_INTEGER:
            return normalizeOpenCodeTSMillis(sqlite3_column_int64(stmt, col))
        case SQLITE_FLOAT:
            return normalizeOpenCodeTSMillis(Int64(sqlite3_column_double(stmt, col)))
        case SQLITE_TEXT:
            guard let c = sqlite3_column_text(stmt, col) else { return nil }
            let s = String(cString: c)
            return JSONHelpers.parseTimestampMillis(.string(s))
        default:
            return nil
        }
    }

    // MARK: - Legacy JSON storage

    private struct LegacySession {
        var id: String
        var title: String?
        var directory: String?
        var projectID: String?
        var timeCreated: Int64?
        var timeUpdated: Int64?
    }

    private func parseSessionFile(_ url: URL) -> LegacySession? {
        guard let data = try? Data(contentsOf: url),
              let val = JSONHelpers.parse(data),
              let id = val["id"].asString
        else { return nil }
        return LegacySession(
            id: id,
            title: val["title"].asString,
            directory: val["directory"].asString,
            projectID: val["projectID"].asString,
            timeCreated: val.path("time", "created").asInt,
            timeUpdated: val.path("time", "updated").asInt
        )
    }

    private func loadLegacyMessages(sessionMsgDir: URL, partDir: URL) -> [Message] {
        guard let items = try? FileManager.default.contentsOfDirectory(at: sessionMsgDir, includingPropertiesForKeys: nil) else {
            return []
        }
        var pending: [(ts: Int64?, id: String, msg: Message)] = []
        for msgFile in items where msgFile.pathExtension == "json" {
            guard let data = try? Data(contentsOf: msgFile),
                  let info = JSONHelpers.parse(data),
                  let msgID = info["id"].asString
            else { continue }
            let role = info["role"].asString ?? "assistant"
            let createdMS = info.path("time", "created").asInt.flatMap(normalizeOpenCodeTSMillis)

            var parts: [PartInfo] = []
            let msgPartDir = partDir.appendingPathComponent(msgID)
            if FileUtils.exists(msgPartDir),
               let partFiles = try? FileManager.default.contentsOfDirectory(at: msgPartDir, includingPropertiesForKeys: nil)
            {
                for pf in partFiles where pf.pathExtension == "json" {
                    if let pd = try? Data(contentsOf: pf),
                       let pv = JSONHelpers.parse(pd) {
                        parts.append(PartInfo.from(pv))
                    }
                }
            }
            sortPartsForMessage(&parts)
            let content = assembleContentFromParts(parts)
            if content.trimmingCharacters(in: .whitespaces).isEmpty { continue }

            let author: String? = role == "assistant"
                ? info["modelID"].asString
                : "user"
            let msg = Message(
                idx: 0,
                role: role,
                author: author,
                createdAt: createdMS.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) },
                content: content
            )
            pending.append((createdMS, msgID, msg))
        }
        pending.sort { a, b in
            let at = a.ts ?? .max
            let bt = b.ts ?? .max
            if at != bt { return at < bt }
            return a.id < b.id
        }
        var result = pending.map(\.msg)
        reindex(&result)
        return result
    }
}

// MARK: - Shared part assembly

private struct PartInfo {
    var id: String?
    var index: Int64?
    var partType: String?
    var text: String?
    var stateOutput: String?

    static func from(_ val: JSONValue) -> PartInfo {
        PartInfo(
            id: val["id"].asString,
            index: val["index"].asInt ?? val["order"].asInt ?? val["sequence"].asInt,
            partType: val["type"].asString,
            text: val["text"].asString,
            stateOutput: val.path("state", "output").asString
        )
    }
}

private func sortPartsForMessage(_ parts: inout [PartInfo]) {
    parts.sort { a, b in
        let ai = a.index ?? .max
        let bi = b.index ?? .max
        if ai != bi { return ai < bi }
        let aid = a.id ?? ""
        let bid = b.id ?? ""
        if aid != bid { return aid < bid }
        let at = a.partType ?? ""
        let bt = b.partType ?? ""
        if at != bt { return at < bt }
        return (a.text ?? "") < (b.text ?? "")
    }
}

private func assembleContentFromParts(_ parts: [PartInfo]) -> String {
    var pieces: [String] = []
    for part in parts {
        switch part.partType {
        case "text":
            if let t = part.text, !t.trimmingCharacters(in: .whitespaces).isEmpty {
                pieces.append(t)
            }
        case "tool":
            if let o = part.stateOutput, !o.trimmingCharacters(in: .whitespaces).isEmpty {
                pieces.append("[Tool Output]\n\(o)")
            }
        case "reasoning":
            if let t = part.text, !t.trimmingCharacters(in: .whitespaces).isEmpty {
                pieces.append("[Reasoning]\n\(t)")
            }
        case "patch":
            if let t = part.text, !t.trimmingCharacters(in: .whitespaces).isEmpty {
                pieces.append("[Patch]\n\(t)")
            }
        default:
            break
        }
    }
    return pieces.joined(separator: "\n\n")
}

/// OpenCode stores timestamps as either seconds or milliseconds epoch values.
/// Anything in the 10-digit range (roughly the years 2001–2286) is assumed to
/// be seconds and promoted to ms.
private func normalizeOpenCodeTSMillis(_ raw: Int64) -> Int64 {
    if (1_000_000_000..<10_000_000_000).contains(raw) { return raw.multipliedReportingOverflow(by: 1000).partialValue }
    return raw
}
