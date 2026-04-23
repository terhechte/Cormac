import AppKit

struct WorkspaceTabItem {
    let id: Workspace.ID
    let title: String
    let subtitle: String
    let entryCount: Int
    let accentColor: NSColor
    let hasRunningProcess: Bool
    let runningCount: Int
    let isActive: Bool
    let index: Int
}

/// Status block rendered on the right side of the tab bar when a workspace is
/// active. Driven from `WorkspaceWindowController.tabBarStatusText`.
struct WorkspaceStatusLine {
    let primary: String
    let detail: String?
}

@MainActor
final class WorkspaceTabBarView: NSView {
    var onSelectWorkspace: ((Workspace.ID) -> Void)?
    var onCloseWorkspace: ((Workspace.ID) -> Void)?
    var onCreateWorkspace: (() -> Void)?
    var onEditWorkspace: ((Workspace.ID, NSView) -> Void)?
    var onReorderWorkspace: ((Workspace.ID, Int) -> Void)?

    /// Trailing icon cluster action callbacks.
    var onSearchTapped: (() -> Void)?
    var onPaletteTapped: (() -> Void)?
    var onSettingsTapped: (() -> Void)?
    var onMinimapTapped: (() -> Void)?

    private let tabsStack = NSStackView()
    private let tabsScrollClip = NSView()
    private let addTabButton = IconButton(iconName: "plus", size: 28)
    private let statusPanel = StatusPanelView()
    private let iconCluster = TopBarIconClusterView()
    private let divider = HairlineDivider(color: Theme.borderQuiet)

    private var tabViews: [WorkspaceTabView] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.surface.cgColor
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        translatesAutoresizingMaskIntoConstraints = false

        tabsStack.orientation = .horizontal
        tabsStack.alignment = .centerY
        tabsStack.spacing = 6
        tabsStack.translatesAutoresizingMaskIntoConstraints = false

        tabsScrollClip.translatesAutoresizingMaskIntoConstraints = false
        tabsScrollClip.addSubview(tabsStack)

        addTabButton.tooltip = "New workspace (⌘T)"
        addTabButton.action = { [weak self] in self?.onCreateWorkspace?() }
        addTabButton.translatesAutoresizingMaskIntoConstraints = false

        iconCluster.onSearch = { [weak self] in self?.onSearchTapped?() }
        iconCluster.onPalette = { [weak self] in self?.onPaletteTapped?() }
        iconCluster.onSettings = { [weak self] in self?.onSettingsTapped?() }
        iconCluster.onMinimap = { [weak self] in self?.onMinimapTapped?() }
        iconCluster.translatesAutoresizingMaskIntoConstraints = false

        statusPanel.translatesAutoresizingMaskIntoConstraints = false
        divider.translatesAutoresizingMaskIntoConstraints = false

        addSubview(tabsScrollClip)
        addSubview(addTabButton)
        addSubview(statusPanel)
        addSubview(iconCluster)
        addSubview(divider)

        NSLayoutConstraint.activate([
            tabsScrollClip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Space.xl),
            tabsScrollClip.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            tabsScrollClip.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            tabsStack.leadingAnchor.constraint(equalTo: tabsScrollClip.leadingAnchor),
            tabsStack.topAnchor.constraint(equalTo: tabsScrollClip.topAnchor),
            tabsStack.bottomAnchor.constraint(equalTo: tabsScrollClip.bottomAnchor),
            tabsStack.trailingAnchor.constraint(lessThanOrEqualTo: tabsScrollClip.trailingAnchor),

            addTabButton.leadingAnchor.constraint(equalTo: tabsScrollClip.trailingAnchor, constant: 6),
            addTabButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            statusPanel.leadingAnchor.constraint(greaterThanOrEqualTo: addTabButton.trailingAnchor, constant: 12),
            statusPanel.trailingAnchor.constraint(equalTo: iconCluster.leadingAnchor, constant: -12),
            statusPanel.centerYAnchor.constraint(equalTo: centerYAnchor),

            iconCluster.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Space.xl),
            iconCluster.centerYAnchor.constraint(equalTo: centerYAnchor),

            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // Give the tab scroll area remaining horizontal space.
        let trailing = tabsScrollClip.trailingAnchor.constraint(lessThanOrEqualTo: addTabButton.leadingAnchor, constant: -6)
        trailing.priority = .defaultHigh
        trailing.isActive = true
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = Theme.surface.cgColor
    }

    func updateTabs(_ items: [WorkspaceTabItem]) {
        for arrangedSubview in tabsStack.arrangedSubviews {
            tabsStack.removeArrangedSubview(arrangedSubview)
            arrangedSubview.removeFromSuperview()
        }
        tabViews.removeAll()

        for item in items {
            let tabView = WorkspaceTabView(item: item)
            tabView.onSelect = { [weak self] in
                self?.onSelectWorkspace?(item.id)
            }
            tabView.onClose = { [weak self] in
                self?.onCloseWorkspace?(item.id)
            }
            tabView.onEdit = { [weak self, weak tabView] in
                guard let tabView else { return }
                self?.onEditWorkspace?(item.id, tabView)
            }
            tabView.onDragMove = { [weak self] translationX in
                self?.handleDragMove(for: item.id, translationX: translationX)
            }
            tabView.onDragEnd = { [weak self] in
                self?.handleDragEnd(for: item.id)
            }
            tabsStack.addArrangedSubview(tabView)
            tabViews.append(tabView)
        }
    }

    /// Update the right-side status panel. Pass nil to hide it.
    func updateStatus(_ status: WorkspaceStatusLine?) {
        statusPanel.update(status)
    }

    /// Show/hide and update indexing spinner text.
    func setIndexing(active: Bool, message: String) {
        statusPanel.setIndexing(active: active, message: message)
    }

    private func handleDragMove(for id: Workspace.ID, translationX: CGFloat) {
        guard let draggedIndex = tabViews.firstIndex(where: { $0.workspaceID == id }) else { return }
        let draggedTab = tabViews[draggedIndex]
        let draggedCenterX = draggedTab.frame.midX + translationX

        var targetIndex = draggedIndex
        for (index, tab) in tabViews.enumerated() where index != draggedIndex {
            if draggedCenterX > tab.frame.midX {
                targetIndex = max(targetIndex, index)
            } else {
                targetIndex = min(targetIndex, index)
            }
        }

        guard targetIndex != draggedIndex else { return }
        onReorderWorkspace?(id, targetIndex)
    }

    private func handleDragEnd(for id: Workspace.ID) {
        for tab in tabViews {
            tab.resetDragTranslation()
        }
    }
}

// MARK: - WorkspaceTabView

@MainActor
private final class WorkspaceTabView: NSView {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onEdit: (() -> Void)?
    var onDragMove: ((CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?

    let workspaceID: Workspace.ID
    private let item: WorkspaceTabItem

    private let accentEdge = NSView()
    private let statusDot = StatusDot()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let indexBadge = ChipView(style: .outline, mono: true)
    private let closeButton = IconButton(iconName: "xmark", size: 18)

    private var dragStartPoint: NSPoint?
    private var isDragging = false
    private var trackingArea: NSTrackingArea?
    private var isHovering = false { didSet { refreshHover() } }

    init(item: WorkspaceTabItem) {
        self.item = item
        self.workspaceID = item.id
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        setup()
        applyConfiguration()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        accentEdge.wantsLayer = true
        accentEdge.translatesAutoresizingMaskIntoConstraints = false
        accentEdge.layer?.cornerRadius = 1.5

        statusDot.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = Typography.body(Typography.bodySize, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        subtitleLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        subtitleLabel.textColor = Theme.textTertiary
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        indexBadge.text = "⌘\(item.index)"
        indexBadge.alphaValue = 0
        indexBadge.translatesAutoresizingMaskIntoConstraints = false

        closeButton.tooltip = "Close workspace"
        closeButton.symbolPointSize = 9
        closeButton.size = 18
        closeButton.tint = Theme.textTertiary
        closeButton.hoverTint = Theme.textPrimary
        closeButton.alphaValue = 0
        closeButton.action = { [weak self] in self?.onClose?() }

        addSubview(accentEdge)
        addSubview(statusDot)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(indexBadge)
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            // Left accent bar
            accentEdge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            accentEdge.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            accentEdge.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            accentEdge.widthAnchor.constraint(equalToConstant: 3),

            // Status dot on the leading side next to the accent bar
            statusDot.leadingAnchor.constraint(equalTo: accentEdge.trailingAnchor, constant: 8),
            statusDot.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),

            titleLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4),

            subtitleLabel.leadingAnchor.constraint(equalTo: statusDot.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: indexBadge.leadingAnchor, constant: -6),

            indexBadge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            indexBadge.centerYAnchor.constraint(equalTo: topAnchor, constant: 11),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: indexBadge.leadingAnchor, constant: -6),

            heightAnchor.constraint(equalToConstant: 42),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            widthAnchor.constraint(lessThanOrEqualToConstant: 240),
        ])
    }

    private func applyConfiguration() {
        titleLabel.stringValue = item.title

        // Subtitle pattern: `<count> entries[ · N running]`
        var components: [String] = ["\(item.entryCount) entr\(item.entryCount == 1 ? "y" : "ies")"]
        if item.runningCount > 0 {
            components.append("\(item.runningCount) running")
        }
        subtitleLabel.stringValue = components.joined(separator: " · ")

        statusDot.color = item.hasRunningProcess
            ? Theme.accent(.terminalRunning)
            : item.accentColor
        statusDot.diameter = 8
        statusDot.needsDisplay = true

        accentEdge.layer?.backgroundColor = item.accentColor.cgColor

        // Active tab: strong tint, visible border; inactive: quiet tint.
        if item.isActive {
            layer?.backgroundColor = item.accentColor.withAlphaComponent(0.18).cgColor
            layer?.borderColor = item.accentColor.withAlphaComponent(0.55).cgColor
            titleLabel.textColor = Theme.textPrimary
            subtitleLabel.textColor = Theme.textSecondary
            accentEdge.alphaValue = 1.0
            subtitleLabel.isHidden = false
        } else {
            layer?.backgroundColor = Theme.surfaceInset.cgColor
            layer?.borderColor = Theme.borderQuiet.cgColor
            titleLabel.textColor = Theme.textSecondary
            subtitleLabel.textColor = Theme.textMuted
            accentEdge.alphaValue = 0.4
            subtitleLabel.isHidden = false
        }
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    private func refreshHover() {
        let shouldShowBadges = isHovering || item.isActive
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.allowsImplicitAnimation = true
            indexBadge.animator().alphaValue = shouldShowBadges ? 1 : 0
            closeButton.animator().alphaValue = isHovering ? 1 : 0
        }
        if isHovering && !item.isActive {
            layer?.backgroundColor = Theme.surfaceHover.cgColor
        } else {
            applyConfiguration()
        }
    }

    // MARK: Mouse interactions

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onEdit?()
            return
        }
        dragStartPoint = convert(event.locationInWindow, from: nil)
        isDragging = false
        onSelect?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - start.x
        if !isDragging, abs(dx) > 4 { isDragging = true }
        if isDragging { onDragMove?(dx) }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging { onDragEnd?() }
        dragStartPoint = nil
        isDragging = false
    }

    func resetDragTranslation() {}
}

// MARK: - StatusPanelView

/// The right-aligned status text block. Shows workspace activity and folds in
/// the live indexing spinner when the global indexer is running.
@MainActor
private final class StatusPanelView: NSView {
    private let primaryLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let indexingSpinner = NSProgressIndicator()
    private let indexingLabel = NSTextField(labelWithString: "")
    private let verticalStack = NSStackView()
    private let rowStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false

        primaryLabel.font = Typography.mono(Typography.secondarySize, weight: .medium)
        primaryLabel.textColor = Theme.textSecondary
        primaryLabel.alignment = .right
        primaryLabel.lineBreakMode = .byTruncatingTail

        detailLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        detailLabel.textColor = Theme.textMuted
        detailLabel.alignment = .right
        detailLabel.lineBreakMode = .byTruncatingTail

        indexingSpinner.style = .spinning
        indexingSpinner.controlSize = .small
        indexingSpinner.isIndeterminate = true
        indexingSpinner.isDisplayedWhenStopped = false
        indexingSpinner.translatesAutoresizingMaskIntoConstraints = false

        indexingLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        indexingLabel.textColor = Theme.accent(.terminalRunning)
        indexingLabel.alignment = .right
        indexingLabel.lineBreakMode = .byTruncatingTail

        verticalStack.orientation = .vertical
        verticalStack.alignment = .trailing
        verticalStack.spacing = 2
        verticalStack.translatesAutoresizingMaskIntoConstraints = false

        rowStack.orientation = .horizontal
        rowStack.alignment = .centerY
        rowStack.spacing = 6
        rowStack.translatesAutoresizingMaskIntoConstraints = false
        rowStack.addArrangedSubview(indexingSpinner)
        rowStack.addArrangedSubview(indexingLabel)
        rowStack.isHidden = true

        verticalStack.addArrangedSubview(primaryLabel)
        verticalStack.addArrangedSubview(detailLabel)
        verticalStack.addArrangedSubview(rowStack)
        addSubview(verticalStack)

        NSLayoutConstraint.activate([
            verticalStack.topAnchor.constraint(equalTo: topAnchor),
            verticalStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            verticalStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            verticalStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            indexingSpinner.widthAnchor.constraint(equalToConstant: 12),
            indexingSpinner.heightAnchor.constraint(equalToConstant: 12),
        ])
    }

    func update(_ status: WorkspaceStatusLine?) {
        if let status {
            primaryLabel.stringValue = status.primary
            primaryLabel.isHidden = false
            detailLabel.stringValue = status.detail ?? ""
            detailLabel.isHidden = status.detail?.isEmpty ?? true
        } else {
            primaryLabel.isHidden = true
            detailLabel.isHidden = true
        }
    }

    func setIndexing(active: Bool, message: String) {
        if active {
            rowStack.isHidden = false
            indexingLabel.stringValue = message
            indexingSpinner.startAnimation(nil)
        } else {
            rowStack.isHidden = true
            indexingSpinner.stopAnimation(nil)
        }
    }
}

// MARK: - TopBarIconClusterView

/// Compact trailing icon cluster — search, palette, settings, minimap toggle.
@MainActor
private final class TopBarIconClusterView: NSView {
    var onSearch: (() -> Void)?
    var onPalette: (() -> Void)?
    var onSettings: (() -> Void)?
    var onMinimap: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false
        let search = IconButton(iconName: "magnifyingglass", size: 26)
        search.tooltip = "Search (⌘F)"
        search.action = { [weak self] in self?.onSearch?() }

        let palette = IconButton(iconName: "command", size: 26)
        palette.tooltip = "Command palette (⌘K)"
        palette.action = { [weak self] in self?.onPalette?() }

        let minimap = IconButton(iconName: "rectangle.3.offgrid", size: 26)
        minimap.tooltip = "Toggle minimap"
        minimap.action = { [weak self] in self?.onMinimap?() }

        let settings = IconButton(iconName: "gearshape", size: 26)
        settings.tooltip = "Settings (⌘,)"
        settings.action = { [weak self] in self?.onSettings?() }

        let stack = NSStackView(views: [search, palette, minimap, settings])
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}
