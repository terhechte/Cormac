import AppKit

/// NSWindow subclass that notifies on first-responder changes so that the
/// controller can keep `Workspace.activeEntryID` in sync when the user clicks
/// into a pane.
@MainActor
final class WorkspaceWindow: NSWindow {
    var firstResponderDidChange: ((NSResponder?) -> Void)?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        if result {
            firstResponderDidChange?(responder)
        }
        return result
    }
}
