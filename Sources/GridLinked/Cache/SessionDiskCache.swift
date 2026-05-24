import Foundation

private struct SessionDiskCacheEntry: Codable, Sendable {
    var mtime: Date
    var conversation: Conversation
}

private struct SyncCacheSnapshot: Sendable {
    var updatedEntries: [String: SessionDiskCacheEntry]
    var stats: SessionDiskCache.Stats
}

private final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func set(_ newValue: Value) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// Disk-backed cache of parsed `Conversation`s, keyed by canonical source path.
///
/// The cache skips the per-file parse when a previously-cached entry exists and
/// its recorded mtime matches the file's current mtime on disk. Writes are
/// debounced (500ms after the last put/prune) so a cold scan over thousands of
/// sessions doesn't thrash disk; the startup task also calls ``persist()`` at
/// the end to force a flush.
///
/// The cache actor is only touched at scan boundaries. Connectors receive a
/// synchronous snapshot so cache hits and stores stay local while walking
/// thousands of session files, then the actor merges the changed entries.
public actor SessionDiskCache {
    /// Bump this any time `CacheFile` / `CacheEntry` shape changes. A version
    /// mismatch is treated as "empty cache" so stale entries are ignored and
    /// rewritten on the next successful scan.
    public static let currentVersion = 2

    public struct Stats: Sendable {
        public var hits: Int = 0
        public var misses: Int = 0
        public var puts: Int = 0
    }

    private struct CacheFile: Codable {
        var version: Int
        var entries: [String: SessionDiskCacheEntry]
    }

    private let fileURL: URL
    private var entries: [String: SessionDiskCacheEntry] = [:]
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
        entries[path] = SessionDiskCacheEntry(mtime: mtime, conversation: conversation)
        stats.puts += 1
        schedulePersist()
    }

    public func makeSyncHandle() -> SyncCacheHandle {
        SyncCacheHandle(entries: entries)
    }

    public func merge(_ handle: SyncCacheHandle) {
        let snapshot = handle.snapshot()
        guard !snapshot.updatedEntries.isEmpty
            || snapshot.stats.hits != 0
            || snapshot.stats.misses != 0
            || snapshot.stats.puts != 0
        else { return }

        for (path, entry) in snapshot.updatedEntries {
            entries[path] = entry
        }
        stats.hits += snapshot.stats.hits
        stats.misses += snapshot.stats.misses
        stats.puts += snapshot.stats.puts

        if !snapshot.updatedEntries.isEmpty {
            schedulePersist()
        }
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
/// code. It snapshots the actor's entries before a scan, records updates
/// locally, then merges them back into the actor after the scan. That keeps
/// connector parsing synchronous without blocking a high-QoS scan thread on
/// an actor hop for every cache hit or store.
public final class SyncCacheHandle: @unchecked Sendable {
    /// Paths visited during the current scan, used by `GridLinked` to
    /// compute a prune set. Connectors append every source path they
    /// considered (hit or miss) so missing-on-disk entries can be pruned.
    private let lock = NSLock()
    private let entries: [String: SessionDiskCacheEntry]
    private var updatedEntries: [String: SessionDiskCacheEntry] = [:]
    private var stats = SessionDiskCache.Stats()
    private var visited: Set<String> = []

    public convenience init(_ cache: SessionDiskCache) {
        self.init(entries: Self.loadEntries(from: cache))
    }

    fileprivate init(entries: [String: SessionDiskCacheEntry]) {
        self.entries = entries
    }

    public func lookup(path: String, mtime: Date) -> Conversation? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = updatedEntries[path] ?? entries[path] else {
            stats.misses += 1
            return nil
        }
        if abs(entry.mtime.timeIntervalSince(mtime)) < 1.0 {
            stats.hits += 1
            return entry.conversation
        }
        stats.misses += 1
        return nil
    }

    public func store(_ conversation: Conversation, path: String, mtime: Date) {
        lock.lock()
        updatedEntries[path] = SessionDiskCacheEntry(mtime: mtime, conversation: conversation)
        stats.puts += 1
        lock.unlock()
    }

    public func flush(to cache: SessionDiskCache) {
        let priority = Task.currentPriority
        let sem = DispatchSemaphore(value: 0)
        Task.detached(priority: priority) {
            await cache.merge(self)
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

    private static func loadEntries(from cache: SessionDiskCache) -> [String: SessionDiskCacheEntry] {
        let priority = Task.currentPriority
        let result = LockedValue<[String: SessionDiskCacheEntry]>([:])
        let sem = DispatchSemaphore(value: 0)
        Task.detached(priority: priority) {
            let handle = await cache.makeSyncHandle()
            result.set(handle.entries)
            sem.signal()
        }
        sem.wait()
        return result.get()
    }

    fileprivate func snapshot() -> SyncCacheSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return SyncCacheSnapshot(updatedEntries: updatedEntries, stats: stats)
    }
}
