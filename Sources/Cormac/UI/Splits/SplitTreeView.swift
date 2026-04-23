import AppKit

/// Renders a `SplitTree` recursively: leaves host pane content views, splits
/// draw draggable dividers. The view preserves pane views across relayouts so
/// terminal state is not dropped when dividers move.
@MainActor
final class SplitTreeView: NSView {
    /// Provider that returns (and if needed creates) the content view for a
    /// given pane id. The returned NSView is added as a subview of this tree.
    var paneViewProvider: ((PaneID) -> NSView?)?

    /// Called when a divider is dragged. `path` locates the parent split
    /// (sequence of child indices from the root), `dividerIndex` is the gap
    /// between child index `dividerIndex` and `dividerIndex + 1`. `delta` is
    /// in points along the split axis (positive grows children[dividerIndex]).
    /// `pairLength` is the total on-axis length of the two children being
    /// adjusted, so the caller can translate a point-delta into a ratio shift.
    var onDividerDrag: ((_ path: [Int], _ dividerIndex: Int, _ delta: CGFloat, _ pairLength: CGFloat) -> Void)?

    /// Active pane ID for the enclosing entry. Drives the leading accent bar
    /// on each leaf wrapper.
    var activePaneID: PaneID? {
        didSet { refreshLeafActivations() }
    }

    /// Called when the user presses the mini-header close control for a leaf.
    var onClosePane: ((PaneID) -> Void)?
    /// Called when the mini-header pane area is clicked so the owner can make
    /// that pane the active pane in the store.
    var onActivatePane: ((PaneID) -> Void)?
    /// Called when the mini-header split affordance is pressed for a leaf.
    var onRequestSplit: ((PaneID) -> Void)?

    private(set) var tree: SplitTree = .leaf(UUID())

    /// Wrapper views per leaf — keyed by pane id so they survive relayouts.
    private var leafWrappers: [PaneID: SplitLeafView] = [:]

    override var isFlipped: Bool { false }

    func setTree(_ newTree: SplitTree) {
        tree = newTree
        needsLayout = true
        layoutSubtreeIfNeeded()
        applyLayout()
    }

    override func layout() {
        super.layout()
        applyLayout()
    }

    private func applyLayout() {
        for view in subviews where view is SplitDividerView {
            view.removeFromSuperview()
        }

        let activePaneIDs = tree.allPaneIDs()
        let showMiniHeaders = activePaneIDs.count > 1
        var touched: Set<ObjectIdentifier> = []

        // Prune wrappers for panes that no longer exist in the tree.
        let active = Set(activePaneIDs)
        for id in leafWrappers.keys where !active.contains(id) {
            leafWrappers.removeValue(forKey: id)?.removeFromSuperview()
        }

        recursiveLayout(
            tree: tree,
            path: [],
            rect: bounds,
            showMiniHeaders: showMiniHeaders,
            touched: &touched
        )

        for view in subviews where !(view is SplitDividerView) {
            if !touched.contains(ObjectIdentifier(view)) {
                view.removeFromSuperview()
            }
        }
        refreshLeafActivations()
    }

    private func refreshLeafActivations() {
        for (id, wrapper) in leafWrappers {
            wrapper.setActive(id == activePaneID)
        }
    }

    private func recursiveLayout(
        tree: SplitTree,
        path: [Int],
        rect: NSRect,
        showMiniHeaders: Bool,
        touched: inout Set<ObjectIdentifier>
    ) {
        switch tree {
        case .leaf(let paneID):
            guard let content = paneViewProvider?(paneID) else { return }
            if showMiniHeaders {
                let wrapper = leafWrappers[paneID] ?? {
                    let w = SplitLeafView(paneID: paneID)
                    leafWrappers[paneID] = w
                    return w
                }()
                if wrapper.superview !== self {
                    wrapper.removeFromSuperview()
                    addSubview(wrapper)
                }
                wrapper.attachContent(content)
                wrapper.frame = rect
                wrapper.onClose = { [weak self] in self?.onClosePane?(paneID) }
                wrapper.onActivate = { [weak self] in self?.onActivatePane?(paneID) }
                wrapper.onSplit = { [weak self] in self?.onRequestSplit?(paneID) }
                touched.insert(ObjectIdentifier(wrapper))
            } else {
                // Single-pane: drop any wrapper and host the content directly.
                if let stale = leafWrappers.removeValue(forKey: paneID) {
                    stale.detachContent()
                    stale.removeFromSuperview()
                }
                if content.superview !== self {
                    content.removeFromSuperview()
                    addSubview(content)
                }
                content.autoresizingMask = []
                content.frame = rect
                touched.insert(ObjectIdentifier(content))
            }

        case .split(let axis, let children):
            let totalRatio = max(children.reduce(0.0) { $0 + $1.ratio }, 0.0001)
            let dividerThickness = SplitDividerView.thickness
            let axisLength = axis == .horizontal ? rect.width : rect.height
            let availableLength = max(0, axisLength - CGFloat(children.count - 1) * dividerThickness)

            var offset: CGFloat = 0
            for (index, child) in children.enumerated() {
                let fraction = CGFloat(child.ratio / totalRatio)
                let childLength = availableLength * fraction
                let childRect: NSRect
                switch axis {
                case .horizontal:
                    childRect = NSRect(
                        x: rect.minX + offset,
                        y: rect.minY,
                        width: childLength,
                        height: rect.height
                    )
                case .vertical:
                    let topY = rect.maxY - offset - childLength
                    childRect = NSRect(
                        x: rect.minX,
                        y: topY,
                        width: rect.width,
                        height: childLength
                    )
                }

                recursiveLayout(
                    tree: child.tree,
                    path: path + [index],
                    rect: childRect,
                    showMiniHeaders: showMiniHeaders,
                    touched: &touched
                )
                offset += childLength

                if index < children.count - 1 {
                    let dividerRect: NSRect
                    switch axis {
                    case .horizontal:
                        dividerRect = NSRect(
                            x: rect.minX + offset,
                            y: rect.minY,
                            width: dividerThickness,
                            height: rect.height
                        )
                    case .vertical:
                        let topY = rect.maxY - offset - dividerThickness
                        dividerRect = NSRect(
                            x: rect.minX,
                            y: topY,
                            width: rect.width,
                            height: dividerThickness
                        )
                    }

                    let divider = SplitDividerView(axis: axis)
                    divider.frame = dividerRect
                    let capturedPath = path
                    let capturedIndex = index
                    let pairLength = (CGFloat(children[index].ratio + children[index + 1].ratio) / totalRatio) * availableLength
                    divider.onDrag = { [weak self] delta in
                        self?.onDividerDrag?(capturedPath, capturedIndex, delta, pairLength)
                    }
                    addSubview(divider)
                    offset += dividerThickness
                }
            }
        }
    }
}

// MARK: - SplitLeafView

/// A single pane wrapped in a thin mini-header. Rendered only when an entry
/// has more than one pane. The leading edge shows a 2pt accent bar when the
/// pane is active.
@MainActor
final class SplitLeafView: NSView {
    static let headerHeight: CGFloat = 22

    let paneID: PaneID

    var onClose: (() -> Void)?
    var onActivate: (() -> Void)?
    var onSplit: (() -> Void)?

    private var contentView: NSView?
    private let headerView = NSView()
    private let accentBar = NSView()
    private let statusDot = StatusDot(color: Theme.accent(.terminalIdle), diameter: 6)
    private let titleLabel = NSTextField(labelWithString: "")
    private let splitButton = IconButton(iconName: "rectangle.split.2x1", size: 18)
    private let closeButton = IconButton(iconName: "xmark", size: 18)
    private let headerDivider = HairlineDivider(color: Theme.borderQuiet)
    private var active = false

    init(paneID: PaneID) {
        self.paneID = paneID
        super.init(frame: .zero)
        wantsLayer = true
        setupHeader()
        setupAccentBar()
    }

    required init?(coder: NSCoder) { fatalError() }

    func attachContent(_ view: NSView) {
        if view !== contentView {
            contentView?.removeFromSuperview()
            addSubview(view, positioned: .below, relativeTo: headerView)
            contentView = view
        }
        view.autoresizingMask = []
        layoutContent()
    }

    func detachContent() {
        contentView?.removeFromSuperview()
        contentView = nil
    }

    func setActive(_ active: Bool) {
        self.active = active
        accentBar.layer?.backgroundColor = (active ? Theme.accent(.terminal) : .clear).cgColor
        titleLabel.textColor = active ? Theme.textPrimary : Theme.textSecondary
        accentBar.isHidden = !active
    }

    override func layout() {
        super.layout()
        headerView.frame = NSRect(
            x: 0,
            y: bounds.maxY - Self.headerHeight,
            width: bounds.width,
            height: Self.headerHeight
        )
        accentBar.frame = NSRect(x: 0, y: 0, width: 2, height: bounds.height)
        layoutContent()
    }

    private func layoutContent() {
        guard let contentView else { return }
        contentView.frame = NSRect(
            x: 2,  // leave space for accent bar
            y: 0,
            width: max(0, bounds.width - 2),
            height: max(0, bounds.height - Self.headerHeight)
        )
    }

    private func setupHeader() {
        headerView.wantsLayer = true
        headerView.layer?.backgroundColor = Theme.surface.cgColor
        addSubview(headerView)

        statusDot.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(statusDot)

        titleLabel.stringValue = "Pane"
        titleLabel.font = Typography.mono(Typography.technicalSize, weight: .medium)
        titleLabel.textColor = Theme.textSecondary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(titleLabel)

        splitButton.symbolPointSize = 9
        splitButton.action = { [weak self] in self?.onSplit?() }
        splitButton.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(splitButton)

        closeButton.symbolPointSize = 9
        closeButton.action = { [weak self] in self?.onClose?() }
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(closeButton)

        headerDivider.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerDivider)

        NSLayoutConstraint.activate([
            statusDot.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 8),
            statusDot.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 6),
            statusDot.heightAnchor.constraint(equalToConstant: 6),

            titleLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: splitButton.leadingAnchor, constant: -6),

            closeButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -4),
            closeButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            splitButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            splitButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            headerDivider.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            headerDivider.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),
        ])
    }

    private func setupAccentBar() {
        accentBar.wantsLayer = true
        accentBar.layer?.backgroundColor = NSColor.clear.cgColor
        accentBar.isHidden = true
        addSubview(accentBar, positioned: .above, relativeTo: nil)
    }

    override func mouseDown(with event: NSEvent) {
        // Clicking anywhere in the header/accent region makes this leaf active.
        let local = convert(event.locationInWindow, from: nil)
        if headerView.frame.contains(local) || accentBar.frame.contains(local) {
            onActivate?()
        }
        super.mouseDown(with: event)
    }
}
