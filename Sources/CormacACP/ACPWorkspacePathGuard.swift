import Foundation

/// Validates that agent-requested file system paths stay inside the workspace root.
///
/// Comparing raw path strings is not enough: a symlink inside the workspace can
/// point anywhere on disk, and `..` components can climb out of the root. Both
/// the root and every candidate path are therefore canonicalized (symlinks
/// resolved, `.`/`..` removed, `/private` normalization applied) before the
/// prefix check, and callers must use the returned canonical path for the
/// actual file access so the checked path and the accessed path are the same.
public struct ACPWorkspacePathGuard: Sendable {
    public let rootPath: String

    public init(rootPath: String) {
        self.rootPath = Self.canonicalize(rootPath)
    }

    /// Returns the canonical form of `path` if it lies inside the workspace
    /// root, or throws `CocoaError(.fileReadNoPermission)` if it escapes.
    public func validated(_ path: String) throws -> String {
        let canonical = Self.canonicalize(path)
        guard canonical == rootPath || canonical.hasPrefix(rootPath + "/") else {
            throw CocoaError(.fileReadNoPermission)
        }
        return canonical
    }

    /// `resolvingSymlinksInPath()` leaves dangling symlinks in place, but
    /// writing through a dangling symlink still creates the target file, so
    /// the final component is resolved manually until it is no longer a link.
    static func canonicalize(_ path: String) -> String {
        var url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        let fileManager = FileManager.default
        var hops = 0
        while hops < 32,
              let destination = try? fileManager.destinationOfSymbolicLink(atPath: url.path) {
            let resolved = destination.hasPrefix("/")
                ? URL(fileURLWithPath: destination)
                : url.deletingLastPathComponent().appendingPathComponent(destination)
            url = resolved.standardizedFileURL.resolvingSymlinksInPath()
            hops += 1
        }
        return url.path
    }
}
