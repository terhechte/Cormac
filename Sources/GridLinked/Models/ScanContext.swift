import Foundation

/// A directory the user explicitly pointed the scanner at.
public struct ScanRoot: Sendable, Hashable {
    public var path: URL
    public init(path: URL) { self.path = path }
}

/// Inputs passed to every ``SessionConnector`` scan call.
///
/// Mirrors `franken_agent_detection::ScanContext`, with one simplification:
/// we only model local scans (no SSH) since Swift callers will want to bring
/// their own remote transport.
public struct ScanContext: Sendable {
    /// Hint about where this provider's data lives. When empty the connector
    /// falls back to its built-in default location (e.g. `~/.claude/projects`).
    public var dataDir: URL
    /// Caller-supplied additional roots. Takes precedence over ``dataDir``
    /// defaults when non-empty.
    public var scanRoots: [ScanRoot]
    /// Only emit conversations modified at or after this date. `nil` = all.
    public var since: Date?
    /// When set, connectors should skip conversations whose workspace is
    /// neither equal to nor inside this folder. Connectors that can honor the
    /// filter at the filesystem layer (Claude Code slug directory, OpenCode
    /// SQL WHERE) do so for speed; others fall back to parsing and filtering.
    public var workspaceFilter: URL?

    public init(
        dataDir: URL = URL(fileURLWithPath: ""),
        scanRoots: [ScanRoot] = [],
        since: Date? = nil,
        workspaceFilter: URL? = nil
    ) {
        self.dataDir = dataDir
        self.scanRoots = scanRoots
        self.since = since
        self.workspaceFilter = workspaceFilter
    }

    /// Matches the Rust helper of the same name: defaults kick in when the
    /// caller didn't supply explicit scan roots.
    public var useDefaultDetection: Bool { scanRoots.isEmpty }

    /// `since` converted to epoch milliseconds, matching the Rust API shape.
    public var sinceTimestampMS: Int64? {
        guard let since else { return nil }
        return Int64((since.timeIntervalSince1970 * 1000).rounded())
    }
}
