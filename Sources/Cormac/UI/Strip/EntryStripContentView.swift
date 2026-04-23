import AppKit

/// Document view inside the horizontal scroll view. Lays out entry containers
/// side-by-side, left-to-right, each at its own width.
@MainActor
final class EntryStripContentView: NSView {
    private(set) var containers: [EntryContainerView] = []
    var entryWidthLookup: (WorkspaceEntry.ID) -> CGFloat = { _ in WorkspaceEntry.defaultWidth }

    /// Ghost "add entry" tile drawn after the last container. Appears on
    /// hover; fires when clicked.
    var onAppendEntry: (() -> Void)? {
        didSet { appendTile.action = onAppendEntry }
    }

    private let appendTile = AppendEntryTileView()

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(appendTile)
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
        // Reserve room for the ghost append tile so the strip can always
        // scroll a bit past the last card to reveal it.
        let appendTileWidth: CGFloat = 120
        let minWidth = max(totalWidth + appendTileWidth + 16, parent.bounds.width)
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
        let tileWidth: CGFloat = 140
        let tileHeight: CGFloat = max(0, bounds.height - 2 * EntryContainerView.cardInset)
        appendTile.frame = NSRect(
            x: x + 4,
            y: EntryContainerView.cardInset,
            width: tileWidth,
            height: tileHeight
        )
    }
}

/// Ghosted "+" tile rendered after the last entry card. Purely a shortcut to
/// `newEntryAtEnd` — the same action is available via menu and palette.
@MainActor
private final class AppendEntryTileView: HoverableView {
    var action: (() -> Void)?
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "New entry")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.card
        layer?.cornerCurve = .continuous
        layer?.borderColor = Theme.borderQuiet.cgColor
        layer?.borderWidth = 1
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        iconView.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.contentTintColor = Theme.textTertiary
        iconView.translatesAutoresizingMaskIntoConstraints = false
        label.font = Typography.secondary(Typography.secondarySize, weight: .medium)
        label.textColor = Theme.textTertiary
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        addSubview(label)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -10),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 6),
        ])
        onHoverChange = { [weak self] hovering in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                self.animator().alphaValue = hovering ? 1.0 : 0.6
                self.layer?.backgroundColor = (hovering ? Theme.surfaceHover : .clear).cgColor
                self.layer?.borderColor = (hovering ? Theme.border : Theme.borderQuiet).cgColor
            }
            self.iconView.contentTintColor = hovering ? Theme.textPrimary : Theme.textTertiary
            self.label.textColor = hovering ? Theme.textPrimary : Theme.textTertiary
        }
        alphaValue = 0.6
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { action?() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Only intercept hits that actually land on the tile itself.
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }
}
