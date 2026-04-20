import Foundation

/// Captured scrollback text for a single terminal pane, preserved across
/// quits so the user can look back at last session's output. Populated only
/// on `applicationWillTerminate` (never during in-session debounced saves
/// — we don't want a fresh-but-empty new session to clobber meaningful
/// history before the user has a chance to interact with it).
struct PaneHistory: Codable, Sendable, Equatable {
    let paneID: PaneID
    let text: String
}
