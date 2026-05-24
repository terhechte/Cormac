import Foundation

/// High-level entry point for discovering and searching coding-agent sessions.
///
/// ```swift
/// // All Claude Code / Codex / Pi / OpenCode sessions recorded for this folder:
/// let sessions = try GridLinked.sessions(forWorkspace: URL(fileURLWithPath: "/Users/me/Projects/app"))
///
/// // Search within them:
/// let hits = GridLinked.search("refactor login", in: sessions)
/// ```
public enum GridLinked {
    /// Registry of connectors, keyed by provider. Override entries or insert
    /// new ones to swap in a custom parser.
    public static let connectors: [Provider: any SessionConnector] = [
        .claudeCode: ClaudeCodeConnector(),
        .codex: CodexConnector(),
        .piAgent: PiAgentConnector(),
        .openCode: OpenCodeConnector(),
    ]

    /// Scan every registered provider, applying a single ``ScanContext`` to
    /// all of them. Errors from one provider do not halt the others — they
    /// simply return no conversations.
    public static func scanConversations(
        providers: Set<Provider> = Set(Provider.allCases),
        context: ScanContext = ScanContext()
    ) -> [Conversation] {
        var out: [Conversation] = []
        for provider in providers {
            guard let connector = connectors[provider] else { continue }
            do {
                out.append(contentsOf: try connector.scan(context))
            } catch {
                // Intentionally swallow: one bad provider shouldn't blank the
                // whole result. Individual connectors already log / skip
                // malformed files internally.
            }
        }
        return out
    }

    /// Return every session recorded against `workspace`. A conversation
    /// matches when its recorded `workspace` (or `cwd`) is equal to or inside
    /// `workspace`. When `workspace` is `nil` this is equivalent to
    /// ``scanConversations(providers:context:)``.
    ///
    /// When a `cache` is supplied, connectors consult it per file and skip
    /// the parse step for unchanged inputs. Passing a cache is always safe;
    /// the connectors otherwise behave the same. Callers are responsible
    /// for pruning the cache themselves — they can rebuild the valid-path
    /// set from `Conversation.sourcePath` on the returned sessions and feed
    /// that to `SessionDiskCache.prune(validPaths:)`.
    public static func sessions(
        forWorkspace workspace: URL? = nil,
        providers: Set<Provider> = Set(Provider.allCases),
        since: Date? = nil,
        cache: SessionDiskCache? = nil
    ) -> [Conversation] {
        let handle = cache.map(SyncCacheHandle.init)
        let ctx = ScanContext(since: since, workspaceFilter: workspace, cache: handle)
        let all = scanConversations(providers: providers, context: ctx)
        if let cache, let handle {
            handle.flush(to: cache)
        }
        return filterAndSort(all, workspace: workspace)
    }

    /// Async cache-aware variant for app code already running in a task.
    /// It avoids blocking the scan thread on actor hops by snapshotting the
    /// disk cache before parsing and merging cache updates after parsing.
    public static func sessionsAsync(
        forWorkspace workspace: URL? = nil,
        providers: Set<Provider> = Set(Provider.allCases),
        since: Date? = nil,
        cache: SessionDiskCache? = nil
    ) async -> [Conversation] {
        let handle = await cache?.makeSyncHandle()
        let ctx = ScanContext(since: since, workspaceFilter: workspace, cache: handle)
        let all = scanConversations(providers: providers, context: ctx)
        if let cache, let handle {
            await cache.merge(handle)
        }
        return filterAndSort(all, workspace: workspace)
    }

    private static func filterAndSort(_ conversations: [Conversation], workspace: URL?) -> [Conversation] {
        guard let workspace else { return conversations.sorted(by: conversationOrder) }
        // Connectors honor `workspaceFilter` at the filesystem level where
        // possible, but apply a uniform in-memory filter here too so any
        // provider that can't pre-scope still produces correctly scoped
        // results. Symlinks are resolved so `/tmp` vs `/private/tmp` etc.
        // don't break the match.
        let target = workspace.resolvingSymlinksInPath().standardizedFileURL.path
        return conversations.filter { conv in
            guard let ws = conv.workspace?.resolvingSymlinksInPath().standardizedFileURL.path else { return false }
            return ws == target || ws.hasPrefix(target + "/")
        }.sorted(by: conversationOrder)
    }

    /// Thin wrapper around ``Search/search(in:query:options:)`` for callers
    /// that don't need the free-function form.
    public static func search(
        _ query: String,
        in conversations: [Conversation],
        options: SearchOptions = SearchOptions()
    ) -> [SearchMatch] {
        Search.search(in: conversations, query: query, options: options)
    }

    /// Convenience: one-shot search across all providers, optionally scoped
    /// to a workspace.
    public static func search(
        _ query: String,
        workspace: URL? = nil,
        providers: Set<Provider> = Set(Provider.allCases),
        options: SearchOptions = SearchOptions()
    ) -> [SearchMatch] {
        let sessions = sessions(forWorkspace: workspace, providers: providers)
        return Search.search(in: sessions, query: query, options: options)
    }
}

// Most-recent session first, falling back to start date then title so
// callers with no timestamp still see stable ordering.
private func conversationOrder(_ a: Conversation, _ b: Conversation) -> Bool {
    let aTS = a.endedAt ?? a.startedAt ?? .distantPast
    let bTS = b.endedAt ?? b.startedAt ?? .distantPast
    if aTS != bTS { return aTS > bTS }
    return (a.title ?? "") < (b.title ?? "")
}

private func pathIsInside(_ child: URL, _ parent: URL) -> Bool {
    let c = child.pathComponents
    let p = parent.pathComponents
    guard c.count > p.count else { return false }
    for (i, comp) in p.enumerated() where c[i] != comp { return false }
    return true
}
