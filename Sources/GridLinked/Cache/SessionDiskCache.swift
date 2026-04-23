import Foundation

/// Disk-backed cache of parsed `Conversation`s, keyed by canonical source path.
///
/// The cache skips the per-file parse when a previously-cached entry exists and
/// its recorded mtime matches the file's current mtime on disk. Writes are
/// debounced (500ms after the last put/prune) so a cold scan over thousands of
/// sessions doesn't thrash disk; the startup task also calls ``persist()`` at
/// the end to force a flush.
///
/// Connectors run on a detached userInitiated Task and iterate files serially,
/// but the public API is shaped around an `actor` so callers always go through
/// `await`. The hot path (`entry`/`put`) is still cheap — one actor hop per
/// file is negligible compared to a JSONL parse.
public actor SessionDiskCache {
    /// Bump this any time `CacheFile` / `CacheEntry` shape changes. A version
    /// mismatch is treated as "empty cache" so stale entries are ignored and
    /// rewritten on the next successful scan.
    public static let currentVersion = 1

    public struct Stats: Sendable {
        public var hits: Int = 0
        public var misses: Int = 0
        public var puts: Int = 0
    }

    private struct CacheEntry: Codable {
        var mtime: Date
        var conversation: Conversation
    }

    private struct CacheFile: Codable {
        var version: Int
        var entries: [String: CacheEntry]
    }

    private let fileURL: URL
    private var entries: [String: CacheEntry] = [:]
    private var dirty: Bool = false
    private var pendingWrite: Task<Void, Never>?
    private var loaded: Bool = false
    private var stats = Stats()

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Default location: `~/Library/Caches/Cormac/gridlinked/sessions.json`.
    /// Parent directories are created if missing.
    public nonisolated static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let base: URL = {
            if let caches = try? fm.url(
                for: .cachesDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ) {
                return caches
            }
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches")
        }()
        return base
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("gridlinked", isDirectory: true)
            .appendingPathComponent("sessions.json")
    }

    /// Canonical cache key. Matches the canonicalization used across
    /// connectors (`resolvingSymlinksInPath().standardizedFileURL.path`).
    public nonisolated static func key(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Load any existing cache file. Missing file, decode failure, or version
    /// mismatch are silently treated as "empty" — the cache will rebuild on
    /// the next scan. Safe to call multiple times; subsequent loads are
    /// no-ops.
    public func load() {
        if loaded { return }
        loaded = true
        ensureDirectoryExists()
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let file = try? dec.decode(CacheFile.self, from: data) else { return }
        guard file.version == Self.currentVersion else { return }
        entries = file.entries
    }

    /// Returns the cached `Conversation` for `path` if present and its stored
    /// mtime matches the supplied `mtime` (within one second — file systems
    /// may round sub-second precision). Otherwise returns `nil`; the caller
    /// should parse and `put`.
    public func entry(for path: String, mtime: Date) -> Conversation? {
        guard let e = entries[path] else {
            stats.misses += 1
            return nil
        }
        if abs(e.mtime.timeIntervalSince(mtime)) < 1.0 {
            stats.hits += 1
            return e.conversation
        }
        stats.misses += 1
        return nil
    }

    /// Insert or replace the cache entry for `path`. Schedules a debounced
    /// persist.
    public func put(_ conversation: Conversation, path: String, mtime: Date) {
        entries[path] = CacheEntry(mtime: mtime, conversation: conversation)
        stats.puts += 1
        schedulePersist()
    }

    /// Drop any cache entries whose key is not in `validPaths`. Call this at
    /// the end of a full scan so deleted files are removed from disk.
    public func prune(validPaths: Set<String>) {
        let before = entries.count
        entries = entries.filter { validPaths.contains($0.key) }
        if entries.count != before {
            schedulePersist()
        }
    }

    /// Force an immediate write. Cancels the debounce task.
    public func persist() {
        pendingWrite?.cancel()
        pendingWrite = nil
        writeNow()
    }

    public func snapshotStats() -> Stats { stats }

    // MARK: - Internals

    private func schedulePersist() {
        dirty = true
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await self?.writeNow()
        }
    }

    private func writeNow() {
        guard dirty else { return }
        ensureDirectoryExists()
        let file = CacheFile(version: Self.currentVersion, entries: entries)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(file) else { return }
        let tmp = fileURL.appendingPathExtension("tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try? FileManager.default.removeItem(at: fileURL)
            }
            try FileManager.default.moveItem(at: tmp, to: fileURL)
            dirty = false
        } catch {
            // Swallow: cache is an optimization — failing to persist just
            // means the next cold launch re-parses, same as today.
        }
    }

    private func ensureDirectoryExists() {
        let dir = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}

/// Small helper the connectors and `GridLinked` use to read a file's mtime
/// in the same way the cache stores it.
enum CacheMTime {
    static func of(_ url: URL) -> Date? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mod = attrs[.modificationDate] as? Date
        else { return nil }
        return mod
    }
}

/// Synchronous view over a `SessionDiskCache` for use from sync connector
/// code. `DispatchSemaphore` bridges the actor hops so each file's
/// `lookup`/`store` runs off a single blocking call — the connectors already
/// execute on a detached userInitiated Task, so blocking that task is fine.
///
/// This keeps the connector signatures synchronous (they don't need to adopt
/// async all the way down) while still letting the actor serialize all cache
/// mutations.
public final class SyncCacheHandle: @unchecked Sendable {
    public let cache: SessionDiskCache
    /// Paths visited during the current scan, used by `GridLinked` to
    /// compute a prune set. Connectors append every source path they
    /// considered (hit or miss) so missing-on-disk entries can be pruned.
    private let lock = NSLock()
    private var visited: Set<String> = []

    public init(_ cache: SessionDiskCache) {
        self.cache = cache
    }

    public func lookup(path: String, mtime: Date) -> Conversation? {
        nonisolated(unsafe) var out: Conversation?
        let sem = DispatchSemaphore(value: 0)
        Task.detached { [cache] in
            out = await cache.entry(for: path, mtime: mtime)
            sem.signal()
        }
        sem.wait()
        return out
    }

    public func store(_ conversation: Conversation, path: String, mtime: Date) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached { [cache] in
            await cache.put(conversation, path: path, mtime: mtime)
            sem.signal()
        }
        sem.wait()
    }

    public func markVisited(_ path: String) {
        lock.lock()
        visited.insert(path)
        lock.unlock()
    }

    public func visitedPaths() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return visited
    }
}
