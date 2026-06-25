import AppKit

@MainActor
public protocol WorkspaceEntryContent: AnyObject {
    var view: NSView { get }
    var title: String { get }
    var isProcessAlive: Bool { get }
    var onTitleChange: ((String) -> Void)? { get set }
    var onBecomeActive: (() -> Void)? { get set }
    func makeFirstResponder()
    func viewportDidChange()
    func willClose()

    /// Performs an awaitable, orderly teardown before the app terminates.
    ///
    /// `willClose()` is fire-and-forget, which is fine for normal pane removal
    /// but not at app-quit time: the process can exit before the detached work
    /// runs. Content that owns an external process (e.g. an ACP agent) should
    /// override this so termination can wait for it to shut down cleanly.
    /// The default is a no-op for content with nothing to flush.
    func gracefulShutdown() async
}

public extension WorkspaceEntryContent {
    func viewportDidChange() {}
    func gracefulShutdown() async {}
}
