import AppKit

/// NSWindow subclass that notifies on first-responder changes so that the
/// controller can keep `Workspace.activeEntryID` in sync when the user clicks
/// into a pane. Also gives the controller a chance to handle window-level
/// key and modifier events before they reach the normal responder path.
@MainActor
final class WorkspaceWindow: NSWindow {
    var firstResponderDidChange: ((NSResponder?) -> Void)?

    /// Controller sets this so the window can route key and modifier events
    /// to transient overlays before they bubble up to the main menu. Returning
    /// false from the closure means "let the event flow normally."
    var overlayKeyInterceptor: ((NSEvent) -> Bool)?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let previousResponder = firstResponder
        let result = super.makeFirstResponder(responder)
        let currentResponder = firstResponder
        if result, currentResponder !== previousResponder {
            firstResponderDidChange?(currentResponder)
        }
        return result
    }

    override func sendEvent(_ event: NSEvent) {
        if Self.interceptableEventTypes.contains(event.type),
           let interceptor = overlayKeyInterceptor,
           interceptor(event) {
            return
        }
        super.sendEvent(event)
    }

    private static let interceptableEventTypes: Set<NSEvent.EventType> = [
        .keyDown,
        .keyUp,
        .flagsChanged,
    ]
}
