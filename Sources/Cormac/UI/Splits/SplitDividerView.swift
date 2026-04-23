import AppKit

@MainActor
final class SplitDividerView: HoverableView {
    static let thickness: CGFloat = 6

    let axis: SplitAxis
    var onDrag: ((CGFloat) -> Void)?

    private let handleLine = NSView()
    private var dragStart: NSPoint?
    private var isDragging = false

    init(axis: SplitAxis) {
        self.axis = axis
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = Theme.surface.cgColor
        handleLine.wantsLayer = true
        handleLine.layer?.backgroundColor = Theme.borderQuiet.cgColor
        addSubview(handleLine)
        onHoverChange = { [weak self] hovering in
            self?.updateAppearance(hovering: hovering || self?.isDragging == true)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let mid: CGFloat = 2
        switch axis {
        case .horizontal:
            handleLine.frame = NSRect(
                x: (bounds.width - mid) / 2,
                y: 10,
                width: mid,
                height: max(0, bounds.height - 20)
            )
        case .vertical:
            handleLine.frame = NSRect(
                x: 10,
                y: (bounds.height - mid) / 2,
                width: max(0, bounds.width - 20),
                height: mid
            )
        }
    }

    override func resetCursorRects() {
        let cursor: NSCursor = axis == .horizontal ? .resizeLeftRight : .resizeUpDown
        addCursorRect(bounds, cursor: cursor)
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
        isDragging = true
        updateAppearance(hovering: true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        let delta: CGFloat = axis == .horizontal ? (point.x - start.x) : (start.y - point.y)
        onDrag?(delta)
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        isDragging = false
        updateAppearance(hovering: isHovering)
    }

    private func updateAppearance(hovering: Bool) {
        if hovering {
            layer?.backgroundColor = Theme.surfaceHover.cgColor
            handleLine.layer?.backgroundColor = Theme.accent(.terminal).withAlphaComponent(0.7).cgColor
        } else {
            layer?.backgroundColor = Theme.surface.cgColor
            handleLine.layer?.backgroundColor = Theme.borderQuiet.cgColor
        }
    }
}
