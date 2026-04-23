import AppKit

/// Narrow right-edge handle. Dragging draws a guide line in the enclosing
/// strip; the resize commits on mouse-up via `onCommit`.
@MainActor
final class EntryResizeHandle: NSView {
    private static let handleWidth: CGFloat = 10

    var onCommit: ((CGFloat) -> Void)?
    var currentWidth: () -> CGFloat = { 0 }
    var guideContainerProvider: () -> NSView? = { nil }

    private var guideLayer: CAShapeLayer?
    private var dragStartLocationX: CGFloat = 0
    private var lastCommittedDelta: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let container = guideContainerProvider() else { return }
        dragStartLocationX = event.locationInWindow.x
        lastCommittedDelta = 0

        debugLog("mouseDown startX=\(format(dragStartLocationX)) currentWidth=\(format(currentWidth()))")

        let guide = CAShapeLayer()
        guide.strokeColor = NSColor.controlAccentColor.cgColor
        guide.fillColor = NSColor.clear.cgColor
        guide.lineWidth = 2
        guide.lineDashPattern = [4, 4]
        container.wantsLayer = true
        container.layer?.addSublayer(guide)
        guideLayer = guide
        drawGuide(atOffset: 0, in: container)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let container = guideContainerProvider(), guideLayer != nil else { return }
        let rawDelta = event.locationInWindow.x - dragStartLocationX
        let clamped = clampDelta(rawDelta)
        lastCommittedDelta = clamped
        drawGuide(atOffset: clamped, in: container)
        debugLog(
            "mouseDragged currentX=\(format(event.locationInWindow.x)) rawDelta=\(format(rawDelta)) " +
            "clampedDelta=\(format(clamped)) currentWidth=\(format(currentWidth()))"
        )
    }

    override func mouseUp(with event: NSEvent) {
        let delta = lastCommittedDelta
        guideLayer?.removeFromSuperlayer()
        guideLayer = nil
        lastCommittedDelta = 0

        debugLog("mouseUp endX=\(format(event.locationInWindow.x)) committedDelta=\(format(delta))")

        if abs(delta) > 0.5 {
            onCommit?(delta)
        }
    }

    private func clampDelta(_ delta: CGFloat) -> CGFloat {
        let current = currentWidth()
        let minDelta = WorkspaceEntry.minimumWidth - current
        let maxDelta = WorkspaceEntry.maximumWidth - current
        return max(minDelta, min(maxDelta, delta))
    }

    private func drawGuide(atOffset delta: CGFloat, in container: NSView) {
        guard let guideLayer else { return }

        let rightEdgeInContainer = convert(NSPoint(x: bounds.maxX, y: 0), to: container)
        let x = rightEdgeInContainer.x + delta
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: container.bounds.height))
        guideLayer.path = path
    }

    static var handleThickness: CGFloat { handleWidth }

    private func debugLog(_ message: String) {
#if DEBUG
        print("[EntryResizeHandle] \(message)")
#endif
    }

    private func format(_ value: CGFloat) -> String {
        String(format: "%.1f", value)
    }
}
