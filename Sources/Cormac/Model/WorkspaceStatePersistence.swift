import Foundation

/// On-disk snapshot of the whole `WorkspaceStore`. Keyed by a schema version
/// so we can evolve the layout without treating older files as corrupt.
struct WorkspaceStateSnapshot: Codable, Sendable {
    /// Bump whenever the shape of any nested model changes in a
    /// backwards-incompatible way. Loader rejects unknown versions.
    static let currentVersion = 1

    var version: Int
    var workspaces: [Workspace]
    var activeWorkspaceID: Workspace.ID?
}

/// Reads / writes the workspace state snapshot to
/// `~/Library/Application Support/Cormac/state.json`. Writes are atomic
/// (temp file + `replaceItemAt`) and coalesced through a short debounce so a
/// burst of store mutations only produces one disk hit.
@MainActor
final class WorkspaceStatePersistence {
    static let fileName = "state.json"
    static let debounceInterval: TimeInterval = 0.5

    let fileURL: URL
    private var pendingSave: DispatchWorkItem?

    init(fileURL: URL = WorkspaceStatePersistence.defaultFileURL()) {
        self.fileURL = fileURL
    }

    static func defaultFileURL() -> URL {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    /// Synchronous load. Returns nil if the file is missing, unreadable, or
    /// encoded by a schema version we don't recognize — the caller falls back
    /// to a fresh single-terminal workspace in any of those cases.
    func load() -> WorkspaceStateSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            let snapshot = try JSONDecoder().decode(WorkspaceStateSnapshot.self, from: data)
            guard snapshot.version == WorkspaceStateSnapshot.currentVersion else {
                return nil
            }
            return snapshot
        } catch {
            return nil
        }
    }

    /// Schedule a debounced save. Repeated calls within `debounceInterval`
    /// coalesce into one write.
    func scheduleSave(_ snapshot: WorkspaceStateSnapshot) {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.writeNow(snapshot)
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval, execute: work)
    }

    /// Cancel any pending debounced save and write immediately. Use at
    /// termination so we don't lose the final mutation.
    func flush(_ snapshot: WorkspaceStateSnapshot) {
        pendingSave?.cancel()
        pendingSave = nil
        writeNow(snapshot)
    }

    private func writeNow(_ snapshot: WorkspaceStateSnapshot) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshot)

            // Atomic replace: write alongside then swap. Avoids a torn file
            // if the process dies mid-write.
            let tempURL = fileURL
                .deletingLastPathComponent()
                .appendingPathComponent(".\(fileURL.lastPathComponent).tmp.\(UUID().uuidString)")
            try data.write(to: tempURL, options: .atomic)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tempURL)
            } else {
                try FileManager.default.moveItem(at: tempURL, to: fileURL)
            }
        } catch {
            // Swallow: persistence is best-effort. Next mutation reattempts.
        }
    }
}

extension WorkspaceStore {
    func snapshot() -> WorkspaceStateSnapshot {
        WorkspaceStateSnapshot(
            version: WorkspaceStateSnapshot.currentVersion,
            workspaces: workspaces,
            activeWorkspaceID: activeWorkspaceID
        )
    }
}
