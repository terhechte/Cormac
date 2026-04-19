import AppKit

/// Document view inside the horizontal scroll view. Lays out entry containers
/// side-by-side, left-to-right, each at its own width.
@MainActor
final class EntryStripContentView: NSView {
    private(set) var containers: [EntryContainerView] = []
    var entryWidthLookup: (WorkspaceEntry.ID) -> CGFloat = { _ in WorkspaceEntry.defaultWidth }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.0).cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func addContainer(_ container: EntryContainerView, at index: Int? = nil) {
        let insertIndex = index ?? containers.count
        containers.insert(container, at: insertIndex)
        addSubview(container)
        relayout()
    }

    func removeContainer(_ container: EntryContainerView) {
        container.removeFromSuperview()
        containers.removeAll(where: { $0 === container })
        relayout()
    }

    func moveContainer(from oldIndex: Int, to newIndex: Int) {
        guard oldIndex != newIndex,
              containers.indices.contains(oldIndex),
              containers.indices.contains(newIndex) else { return }
        let moved = containers.remove(at: oldIndex)
        containers.insert(moved, at: newIndex)
        relayout()
    }

    func frame(forEntry id: WorkspaceEntry.ID) -> NSRect? {
        containers.first(where: { $0.entryIdentifier == id })?.frame
    }

    func viewportDidChange(_ visibleRect: NSRect) {
        let refreshRect = visibleRect.insetBy(dx: -48, dy: 0)
        for container in containers where container.frame.intersects(refreshRect) {
            container.viewportDidChange()
        }
    }

    func relayout() {
        guard let parent = superview else {
            layoutContainers()
            return
        }

        let height = parent.bounds.height
        var totalWidth: CGFloat = 0
        for container in containers {
            totalWidth += entryWidthLookup(container.entryIdentifier)
        }

        let minWidth = max(totalWidth, parent.bounds.width)
        let newFrame = NSRect(origin: .zero, size: NSSize(width: minWidth, height: height))
        if frame != newFrame {
            frame = newFrame
        }

        layoutContainers()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        layoutContainers()
    }

    private func layoutContainers() {
        var x: CGFloat = 0
        for container in containers {
            let width = entryWidthLookup(container.entryIdentifier)
            container.frame = NSRect(x: x, y: 0, width: width, height: bounds.height)
            container.needsLayout = true
            x += width
        }
    }
}
