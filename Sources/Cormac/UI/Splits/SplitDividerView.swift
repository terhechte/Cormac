import AppKit
import CormacDesignSystem

@MainActor
final class SplitDividerView: NSView {
    static var thickness: CGFloat { CormacDesign.Size.splitDividerThickness }

    let axis: SplitAxis
    var onDrag: ((CGFloat) -> Void)?

    private var dragStart: NSPoint?

    init(axis: SplitAxis) {
        self.axis = axis
        super.init(frame: .zero)
        applyCormacLayer(backgroundColor: CormacDesign.Color.splitDividerBackground)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resetCursorRects() {
        let cursor: NSCursor = axis == .horizontal ? .resizeLeftRight : .resizeUpDown
        addCursorRect(bounds, cursor: cursor)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        // Delta is positive when children[0] should grow: to the right for a
        // horizontal-axis split, downward for a vertical-axis split.
        let delta: CGFloat = axis == .horizontal ? (point.x - start.x) : (start.y - point.y)
        onDrag?(delta)
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }
}
