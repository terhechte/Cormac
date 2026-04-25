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
}

public extension WorkspaceEntryContent {
    func viewportDidChange() {}
}
