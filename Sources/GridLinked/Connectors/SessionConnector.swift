import Foundation

/// A provider-specific session parser.
///
/// Implementations walk the filesystem (or a database) under the locations
/// defined by `ctx`, convert each session into a ``Conversation``, and return
/// them. Errors on individual files are logged and skipped so one malformed
/// session never breaks an entire scan.
public protocol SessionConnector: Sendable {
    var provider: Provider { get }
    func scan(_ ctx: ScanContext) throws -> [Conversation]
}

public extension SessionConnector {
    /// Convenience: scan with the connector's default locations.
    func scan() throws -> [Conversation] {
        try scan(ScanContext())
    }
}
