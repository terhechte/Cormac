import AppKit
import CormacDesignSystem

struct WorkspaceTabItem: Equatable {
    let id: Workspace.ID
    let title: String
    let entryCount: Int
    let accentColor: NSColor
    let hasRunningProcess: Bool
    let hasAgentAttention: Bool
    let isActive: Bool
}

@MainActor
final class WorkspaceTabBarView: NSView {
    var onSelectWorkspace: ((Workspace.ID) -> Void)?
    var onCloseWorkspace: ((Workspace.ID) -> Void)?
    var onCreateWorkspace: (() -> Void)?
    var onCreateCardMenu: ((NSView) -> Void)?
    var onEditWorkspace: ((Workspace.ID, NSView) -> Void)?
    var onReorderWorkspace: ((Workspace.ID, Int) -> Void)?
    var showsChromeBackground = true {
        didSet { applyTheme() }
    }

    private let stackView = NSStackView()
    private let addButton = NSButton(title: "+", target: nil, action: nil)
    private let newCardButton = NSButton(title: "", target: nil, action: nil)
    private var tabViews: [WorkspaceTabView] = []
    private var currentItems: [WorkspaceTabItem] = []
    private var pressedTabID: Workspace.ID?
    private var pressedTabStartPoint: NSPoint?
    private var pressedTabTranslationX: CGFloat = 0
    private var isDraggingPressedTab = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyCormacLayer(
            backgroundColor: CormacDesign.Color.floatingChromeBackground,
            cornerRadius: CormacDesign.Radius.medium
        )
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = CormacDesign.Spacing.small
        stackView.translatesAutoresizingMaskIntoConstraints = false

        addButton.bezelStyle = .texturedRounded
        addButton.font = .systemFont(ofSize: 16, weight: .semibold)
        addButton.focusRingType = .none
        addButton.target = self
        addButton.action = #selector(handleCreateWorkspace)
        addButton.toolTip = "New Workspace"
        addButton.setAccessibilityLabel("New Workspace")
        addButton.translatesAutoresizingMaskIntoConstraints = false

        newCardButton.bezelStyle = .texturedRounded
        newCardButton.image = NSImage(
            systemSymbolName: "rectangle.portrait.badge.plus",
            accessibilityDescription: "New Card"
        )
        newCardButton.imagePosition = .imageOnly
        newCardButton.imageScaling = .scaleProportionallyDown
        newCardButton.contentTintColor = .secondaryLabelColor
        newCardButton.focusRingType = .none
        newCardButton.target = self
        newCardButton.action = #selector(handleCreateCard)
        newCardButton.toolTip = "New Card"
        newCardButton.setAccessibilityLabel("New Card")
        newCardButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stackView)
        addSubview(addButton)
        addSubview(newCardButton)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            addButton.leadingAnchor.constraint(equalTo: stackView.trailingAnchor, constant: CormacDesign.Spacing.medium),
            addButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            newCardButton.leadingAnchor.constraint(greaterThanOrEqualTo: addButton.trailingAnchor, constant: CormacDesign.Spacing.medium),
            newCardButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            newCardButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            newCardButton.widthAnchor.constraint(equalToConstant: 28),
            newCardButton.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    func updateTabs(_ items: [WorkspaceTabItem]) {
        guard items != currentItems else {
            newCardButton.isEnabled = !items.isEmpty
            return
        }
        currentItems = items

        for arrangedSubview in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(arrangedSubview)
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
            tabView.onDragMove = { [weak tabView] translationX in
                tabView?.setDragTranslation(translationX)
            }
            tabView.onDragEnd = { [weak self] translationX in
                self?.handleDragEnd(for: item.id, translationX: translationX)
            }
            stackView.addArrangedSubview(tabView)
            tabViews.append(tabView)
        }

        newCardButton.isEnabled = !items.isEmpty
    }

    func applyTheme() {
        layer?.backgroundColor = showsChromeBackground
            ? CormacDesign.Color.floatingChromeBackground.cgColor
            : NSColor.clear.cgColor
        layer?.cornerRadius = showsChromeBackground ? CormacDesign.Radius.medium : 0
        stackView.spacing = CormacDesign.Spacing.small
        newCardButton.contentTintColor = CormacDesign.Color.sidebarControlInactive
        tabViews.forEach { $0.applyTheme() }
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else { return nil }

        for button in [addButton, newCardButton] {
            guard !button.isHidden, button.isEnabled else { continue }
            let buttonPoint = button.convert(point, from: self)
            if button.bounds.contains(buttonPoint) {
                return button
            }
        }

        for tab in tabViews.reversed() {
            let tabPoint = tab.convert(point, from: self)
            if tab.bounds.contains(tabPoint) {
                let target = tab.chromeMouseTarget(at: tabPoint)
                return target is NSButton ? target : self
            }
        }

        return nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let tab = tabView(at: point) else {
            super.mouseDown(with: event)
            return
        }

        if event.clickCount == 2 {
            tab.onEdit?()
            return
        }

        pressedTabID = tab.workspaceID
        pressedTabStartPoint = point
        pressedTabTranslationX = 0
        isDraggingPressedTab = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let id = pressedTabID,
              let start = pressedTabStartPoint,
              let tab = tabViews.first(where: { $0.workspaceID == id }) else {
            super.mouseDragged(with: event)
            return
        }

        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - start.x
        pressedTabTranslationX = dx

        if !isDraggingPressedTab, abs(dx) > 4 {
            isDraggingPressedTab = true
        }
        if isDraggingPressedTab {
            tab.setDragTranslation(dx)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let id = pressedTabID,
              let tab = tabViews.first(where: { $0.workspaceID == id }) else {
            resetPressedTab()
            super.mouseUp(with: event)
            return
        }

        if isDraggingPressedTab {
            handleDragEnd(for: id, translationX: pressedTabTranslationX)
        } else {
            let point = convert(event.locationInWindow, from: nil)
            if tabView(at: point)?.workspaceID == id {
                tab.onSelect?()
            }
        }

        resetPressedTab()
    }

    private func tabView(at point: NSPoint) -> WorkspaceTabView? {
        tabViews.reversed().first { tab in
            let tabPoint = tab.convert(point, from: self)
            return tab.bounds.contains(tabPoint)
        }
    }

    private func resetPressedTab() {
        pressedTabID = nil
        pressedTabStartPoint = nil
        pressedTabTranslationX = 0
        isDraggingPressedTab = false
    }

    private func handleDragEnd(for id: Workspace.ID, translationX: CGFloat) {
        defer {
            for tab in tabViews {
                tab.resetDragTranslation()
            }
        }

        guard let targetIndex = reorderTargetIndex(for: id, translationX: translationX),
              let draggedIndex = tabViews.firstIndex(where: { $0.workspaceID == id }),
              targetIndex != draggedIndex else {
            return
        }
        onReorderWorkspace?(id, targetIndex)
    }

    private func reorderTargetIndex(for id: Workspace.ID, translationX: CGFloat) -> Int? {
        guard let draggedIndex = tabViews.firstIndex(where: { $0.workspaceID == id }) else { return nil }
        let draggedTab = tabViews[draggedIndex]
        let draggedCenterX = draggedTab.frame.midX + translationX
        return tabViews.enumerated().reduce(0) { targetIndex, pair in
            let (index, tab) = pair
            guard index != draggedIndex else { return targetIndex }
            return draggedCenterX > tab.frame.midX ? targetIndex + 1 : targetIndex
        }
    }

    @objc private func handleCreateWorkspace() {
        onCreateWorkspace?()
    }

    @objc private func handleCreateCard() {
        onCreateCardMenu?(newCardButton)
    }
}

@MainActor
private final class WorkspaceTabView: NSView {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onEdit: (() -> Void)?
    var onDragMove: ((CGFloat) -> Void)?
    var onDragEnd: ((CGFloat) -> Void)?

    let workspaceID: Workspace.ID

    private let accentDot = NSView()
    private let attentionIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let runningDot = NSView()
    private let closeButton = NSButton(title: "×", target: nil, action: nil)
    private let contentStack = NSStackView()

    private let item: WorkspaceTabItem

    private var dragStartPoint: NSPoint?
    private var dragTranslationX: CGFloat = 0
    private var isDragging = false

    init(item: WorkspaceTabItem) {
        self.item = item
        self.workspaceID = item.id
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(cornerRadius: CormacDesign.Radius.small)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        setupViews()
        configure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        accentDot.applyCormacLayer(cornerRadius: CormacDesign.Size.kindDot / 2)
        accentDot.translatesAutoresizingMaskIntoConstraints = false

        runningDot.applyCormacLayer(cornerRadius: CormacDesign.Size.statusDot / 2)
        runningDot.translatesAutoresizingMaskIntoConstraints = false

        attentionIcon.translatesAutoresizingMaskIntoConstraints = false
        attentionIcon.imageScaling = .scaleProportionallyDown
        attentionIcon.contentTintColor = CormacDesign.Color.agentAttentionIcon
        if let image = NSImage(
            systemSymbolName: CormacDesign.AgentAttention.workspaceTabIconSymbolName,
            accessibilityDescription: "Agent needs attention"
        ) {
            attentionIcon.image = image
        }

        titleLabel.applyCormacLabelStyle(.captionMedium)
        titleLabel.isSelectable = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        countLabel.applyCormacLabelStyle(.caption)
        countLabel.textColor = .tertiaryLabelColor
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        closeButton.applyCormacButtonStyle(.chrome)
        closeButton.font = .systemFont(ofSize: 11, weight: .semibold)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(handleClose)
        closeButton.setButtonType(.momentaryChange)

        contentStack.orientation = .horizontal
        contentStack.alignment = .centerY
        contentStack.distribution = .fill
        contentStack.spacing = CormacDesign.Padding.WorkspaceTab.itemSpacing
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.edgeInsets = CormacDesign.Padding.WorkspaceTab.content.nsEdgeInsets
        contentStack.setHuggingPriority(.required, for: .horizontal)

        contentStack.addArrangedSubview(accentDot)
        contentStack.addArrangedSubview(attentionIcon)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(countLabel)
        contentStack.addArrangedSubview(runningDot)
        contentStack.addArrangedSubview(closeButton)

        addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            accentDot.widthAnchor.constraint(equalToConstant: CormacDesign.Size.kindDot),
            accentDot.heightAnchor.constraint(equalToConstant: CormacDesign.Size.kindDot),
            attentionIcon.widthAnchor.constraint(equalToConstant: CormacDesign.AgentAttention.workspaceTabIconSize.width),
            attentionIcon.heightAnchor.constraint(equalToConstant: CormacDesign.AgentAttention.workspaceTabIconSize.height),
            runningDot.widthAnchor.constraint(equalToConstant: CormacDesign.Size.statusDot),
            runningDot.heightAnchor.constraint(equalToConstant: CormacDesign.Size.statusDot),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.workspaceTabHeight),
            widthAnchor.constraint(lessThanOrEqualToConstant: 200),
        ])
    }

    private func configure() {
        titleLabel.stringValue = String.sanitizedForAppKit(item.title)
        titleLabel.textColor = item.isActive ? .labelColor : .secondaryLabelColor

        countLabel.stringValue = "\(item.entryCount)"
        countLabel.isHidden = item.entryCount == 0

        accentDot.layer?.backgroundColor = item.accentColor.cgColor
        runningDot.layer?.backgroundColor = item.accentColor.cgColor
        runningDot.isHidden = !item.hasRunningProcess
        attentionIcon.isHidden = !item.hasAgentAttention

        if item.hasAgentAttention {
            layer?.backgroundColor = CormacDesign.Color.agentAttentionBackground.cgColor
            layer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
            layer?.borderWidth = CormacDesign.AgentAttention.workspaceTabBorderWidth
            titleLabel.textColor = .labelColor
        } else {
            let backgroundAlpha: CGFloat = item.isActive ? 0.38 : 0.14
            layer?.backgroundColor = item.accentColor.withAlphaComponent(backgroundAlpha).cgColor
            layer?.borderColor = item.isActive
                ? NSColor.white.withAlphaComponent(0.8).cgColor
                : NSColor.clear.cgColor
            layer?.borderWidth = item.isActive ? 1 : 0
        }
    }

    func applyTheme() {
        layer?.cornerRadius = CormacDesign.Radius.small
        accentDot.layer?.cornerRadius = CormacDesign.Size.kindDot / 2
        runningDot.layer?.cornerRadius = CormacDesign.Size.statusDot / 2
        attentionIcon.contentTintColor = CormacDesign.Color.agentAttentionIcon
        titleLabel.applyCormacLabelStyle(.captionMedium)
        countLabel.applyCormacLabelStyle(.caption, color: .tertiaryLabelColor)
        closeButton.applyCormacButtonStyle(.chrome)
        contentStack.spacing = CormacDesign.Padding.WorkspaceTab.itemSpacing
        contentStack.edgeInsets = CormacDesign.Padding.WorkspaceTab.content.nsEdgeInsets
        configure()
    }

    // MARK: - Mouse

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else { return nil }
        return chromeMouseTarget(at: point)
    }

    func chromeMouseTarget(at point: NSPoint) -> NSView {
        let closePoint = closeButton.convert(point, from: self)
        if closeButton.bounds.insetBy(dx: -4, dy: -4).contains(closePoint) {
            return closeButton
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onEdit?()
            return
        }

        dragStartPoint = convert(event.locationInWindow, from: nil)
        dragTranslationX = 0
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - start.x
        dragTranslationX = dx

        if !isDragging, abs(dx) > 4 {
            isDragging = true
        }
        if isDragging {
            onDragMove?(dx)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            onDragEnd?(dragTranslationX)
        } else {
            let point = convert(event.locationInWindow, from: nil)
            if bounds.contains(point) {
                onSelect?()
            }
        }
        dragStartPoint = nil
        dragTranslationX = 0
        isDragging = false
    }

    func setDragTranslation(_ translationX: CGFloat) {
        layer?.zPosition = 1
        layer?.transform = CATransform3DMakeTranslation(translationX, 0, 0)
    }

    func resetDragTranslation() {
        layer?.zPosition = 0
        layer?.transform = CATransform3DIdentity
    }

    @objc private func handleClose() {
        onClose?()
    }
}
