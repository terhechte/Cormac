import AppKit

/// Document view inside the horizontal scroll view. Lays out entry containers
/// side-by-side, left-to-right, each at its own width.
@MainActor
final class EntryStripContentView: NSView {
    private(set) var containers: [EntryContainerView] = []
    var entryWidthLookup: (WorkspaceEntry.ID) -> CGFloat = { _ in WorkspaceEntry.defaultWidth }
    private var insertionPreview: InsertionPreview?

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
        let requestedIndex = index ?? containers.count
        let insertIndex = min(max(0, requestedIndex), containers.count)
        containers.insert(container, at: insertIndex)
        addSubview(container)
        relayout()
    }

    func removeContainer(_ container: EntryContainerView) {
        if insertionPreview?.draggedEntryID == container.entryIdentifier {
            insertionPreview = nil
        }
        container.removeFromSuperview()
        containers.removeAll(where: { $0 === container })
        relayout()
    }

    func moveContainer(from oldIndex: Int, to newIndex: Int, animated: Bool = false) {
        guard oldIndex != newIndex,
              containers.indices.contains(oldIndex),
              containers.indices.contains(newIndex) else { return }
        insertionPreview = nil
        let moved = containers.remove(at: oldIndex)
        containers.insert(moved, at: newIndex)
        relayout(animated: animated)
    }

    func reorderTargetIndex(for draggedEntryID: WorkspaceEntry.ID, translationX: CGFloat) -> Int? {
        guard containers.contains(where: { $0.entryIdentifier == draggedEntryID }) else { return nil }

        let frames = normalFrames(height: bounds.height)
        guard let draggedFrame = frames[draggedEntryID] else { return nil }

        let draggedCenterX = draggedFrame.midX + translationX
        let remainingContainers = containers.filter { $0.entryIdentifier != draggedEntryID }
        var targetIndex = 0

        for (index, container) in remainingContainers.enumerated() {
            guard let frame = frames[container.entryIdentifier] else { continue }
            if draggedCenterX > frame.midX {
                targetIndex = index + 1
            }
        }

        return targetIndex
    }

    func updateInsertionPreview(draggedEntryID: WorkspaceEntry.ID, targetIndex: Int?) {
        guard let targetIndex else {
            clearInsertionPreview(animated: true)
            return
        }

        let remainingCount = containers.filter { $0.entryIdentifier != draggedEntryID }.count
        guard remainingCount > 0 else {
            clearInsertionPreview(animated: true)
            return
        }

        let preview = InsertionPreview(
            draggedEntryID: draggedEntryID,
            targetIndex: min(max(0, targetIndex), remainingCount),
            gapWidth: insertionGapWidth(for: draggedEntryID)
        )
        guard insertionPreview != preview else { return }

        insertionPreview = preview
        relayout(animated: true)
    }

    func clearInsertionPreview(animated: Bool = true) {
        guard insertionPreview != nil else { return }
        insertionPreview = nil
        relayout(animated: animated)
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

    func relayout(animated: Bool = false) {
        guard let parent = superview else {
            layoutContainers(animated: animated)
            return
        }

        let height = parent.bounds.height
        var totalWidth: CGFloat = 0
        for container in containers {
            totalWidth += entryWidthLookup(container.entryIdentifier)
        }
        if let insertionPreview {
            totalWidth += insertionPreview.gapWidth
        }

        let minWidth = max(totalWidth, parent.bounds.width)
        let newFrame = NSRect(origin: .zero, size: NSSize(width: minWidth, height: height))
        if frame != newFrame {
            frame = newFrame
        }

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.allowsImplicitAnimation = true
                layoutContainers(animated: true)
            }
        } else {
            layoutContainers(animated: false)
        }
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        layoutContainers()
    }

    private func layoutContainers(animated: Bool = false) {
        let frames = normalFrames(height: bounds.height)

        guard let insertionPreview,
              containers.contains(where: { $0.entryIdentifier == insertionPreview.draggedEntryID }) else {
            for container in containers {
                guard let frame = frames[container.entryIdentifier] else { continue }
                setFrame(frame, for: container, animated: animated)
            }
            return
        }

        let remainingContainers = containers.filter { $0.entryIdentifier != insertionPreview.draggedEntryID }
        let targetIndex = min(max(0, insertionPreview.targetIndex), remainingContainers.count)
        var x: CGFloat = 0

        for (index, container) in remainingContainers.enumerated() {
            if index == targetIndex {
                x += insertionPreview.gapWidth
            }
            let width = entryWidthLookup(container.entryIdentifier)
            setFrame(NSRect(x: x, y: 0, width: width, height: bounds.height), for: container, animated: animated)
            x += width
        }

        if let draggedContainer = containers.first(where: { $0.entryIdentifier == insertionPreview.draggedEntryID }),
           let draggedFrame = frames[insertionPreview.draggedEntryID] {
            setFrame(draggedFrame, for: draggedContainer, animated: false)
        }
    }

    private func normalFrames(height: CGFloat) -> [WorkspaceEntry.ID: NSRect] {
        var frames: [WorkspaceEntry.ID: NSRect] = [:]
        var x: CGFloat = 0
        for container in containers {
            let width = entryWidthLookup(container.entryIdentifier)
            frames[container.entryIdentifier] = NSRect(x: x, y: 0, width: width, height: height)
            x += width
        }
        return frames
    }

    private func setFrame(_ frame: NSRect, for container: EntryContainerView, animated: Bool) {
        if animated {
            container.animator().frame = frame
        } else {
            container.frame = frame
        }
        container.needsLayout = true
    }

    private func insertionGapWidth(for entryID: WorkspaceEntry.ID) -> CGFloat {
        let entryWidth = entryWidthLookup(entryID)
        return min(96, max(48, entryWidth * 0.14))
    }
}

private struct InsertionPreview: Equatable {
    let draggedEntryID: WorkspaceEntry.ID
    let targetIndex: Int
    let gapWidth: CGFloat
}
