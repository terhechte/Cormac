import AppKit
import GhosttyKit

@MainActor
final class TerminalContent: WorkspaceEntryContent {
    let surfaceView: GhosttySurfaceView

    var onTitleChange: ((String) -> Void)? {
        didSet { surfaceView.onTitleChange = onTitleChange }
    }

    var onBecomeActive: (() -> Void)? {
        didSet { surfaceView.onBecomeActive = onBecomeActive }
    }

    init(runtime: GhosttyRuntime, configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()) {
        self.surfaceView = GhosttySurfaceView(runtime: runtime, configuration: configuration)
        self.surfaceView.autoresizingMask = [.width, .height]
    }

    var view: NSView { surfaceView }

    var title: String {
        surfaceView.currentTitle
    }

    var isProcessAlive: Bool {
        guard let surface = surfaceView.surface else { return false }
        return ghostty_surface_needs_confirm_quit(surface)
    }

    func makeFirstResponder() {
        surfaceView.window?.makeFirstResponder(surfaceView)
    }

    func insertText(_ string: String) {
        surfaceView.insertText(string)
    }

    func focusThenInsertText(_ string: String) {
        surfaceView.focusThenInsertText(string)
    }

    func viewportDidChange() {
        surfaceView.refreshAfterViewportChange()
    }

    func willClose() {
        // GhosttySurfaceView's deinit frees the surface via the runtime.
    }
}
