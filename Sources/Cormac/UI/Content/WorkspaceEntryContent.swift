import AppKit

@MainActor
protocol WorkspaceEntryContent: AnyObject {
    var view: NSView { get }
    var title: String { get }
    var isProcessAlive: Bool { get }
    var onTitleChange: ((String) -> Void)? { get set }
    var onBecomeActive: (() -> Void)? { get set }
    func makeFirstResponder()
    func viewportDidChange()
    func willClose()
}

extension WorkspaceEntryContent {
    func viewportDidChange() {}
}
