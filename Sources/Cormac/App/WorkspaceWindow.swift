import AppKit

/// NSWindow subclass that notifies on first-responder changes so that the
/// controller can keep `Workspace.activeEntryID` in sync when the user clicks
/// into a pane. Also intercepts Escape and ⌘W while the overlay host is
/// presenting, so those keys dismiss the overlay instead of reaching the
/// underlying entry's close-entry menu item.
@MainActor
final class WorkspaceWindow: NSWindow {
    var firstResponderDidChange: ((NSResponder?) -> Void)?

    /// Controller sets this so the window can route key events to the host
    /// before they bubble up to the main menu. Returning nil from the
    /// closure means "let the event flow normally."
    var overlayKeyInterceptor: ((NSEvent) -> Bool)?
    var chromeMouseInterceptor: ((NSEvent) -> Bool)?
    var shouldSuppressWindowDrag: ((NSEvent) -> Bool)?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        if result {
            firstResponderDidChange?(responder)
        }
        return result
    }

    override func sendEvent(_ event: NSEvent) {
        if Self.chromeMouseEventTypes.contains(event.type),
           let interceptor = chromeMouseInterceptor,
           interceptor(event) {
            return
        }
        if event.type == .keyDown, let interceptor = overlayKeyInterceptor, interceptor(event) {
            return
        }
        super.sendEvent(event)
    }

    override func performDrag(with event: NSEvent) {
        if shouldSuppressWindowDrag?(event) == true {
            return
        }
        super.performDrag(with: event)
    }

    private static let chromeMouseEventTypes: Set<NSEvent.EventType> = [
        .leftMouseDown,
        .leftMouseDragged,
        .leftMouseUp,
    ]
}
