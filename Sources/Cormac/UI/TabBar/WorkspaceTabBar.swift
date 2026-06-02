import AppKit
import CormacDesignSystem

struct WorkspaceTabItem: Equatable {
    let id: Workspace.ID
    let title: String
    let entryCount: Int
    let branchName: String?
    let accentColor: NSColor
    let hasAgentAttention: Bool
    let isActive: Bool
}

@MainActor
private enum WorkspaceToolbarChromeMetrics {
    static var usesLiquidGlass: Bool {
        if #available(macOS 26.0, *) {
            return true
        }
        return false
    }

    static var tabBarHeight: CGFloat {
        usesLiquidGlass ? 36 : CormacDesign.Margin.WindowChrome.tabBarHeight
    }

    static var tabHeight: CGFloat {
        usesLiquidGlass ? 28 : CormacDesign.Size.workspaceTabHeight
    }

    static var tabCornerRadius: CGFloat {
        usesLiquidGlass ? tabHeight / 2 : CormacDesign.CornerRadius.workspaceTab
    }

    static var tabMaxWidth: CGFloat {
        usesLiquidGlass ? 220 : 200
    }

    static var tabContentInsets: NSEdgeInsets {
        if usesLiquidGlass {
            return NSEdgeInsets(top: 3, left: 12, bottom: 3, right: 8)
        }
        return CormacDesign.Padding.WorkspaceTab.content.nsEdgeInsets
    }

    static var tabItemSpacing: CGFloat {
        usesLiquidGlass ? 7 : CormacDesign.Padding.WorkspaceTab.itemSpacing
    }

    static var tabStackSpacing: CGFloat {
        usesLiquidGlass ? 7 : CormacDesign.Spacing.small
    }

    static var stackLeading: CGFloat {
        usesLiquidGlass ? 4 : 10
    }

    static var stackTop: CGFloat {
        usesLiquidGlass ? 4 : 4
    }

    static var stackBottom: CGFloat {
        usesLiquidGlass ? 4 : 4
    }

    static var addButtonGap: CGFloat {
        usesLiquidGlass ? 7 : CormacDesign.Spacing.medium
    }

    static var trailingInset: CGFloat {
        usesLiquidGlass ? 5 : 10
    }

    static var addButtonSize: CGFloat {
        usesLiquidGlass ? tabHeight : 0
    }

    static var overflowButtonWidth: CGFloat {
        usesLiquidGlass ? 24 : 20
    }

    static var overflowButtonHeight: CGFloat {
        usesLiquidGlass ? tabHeight : 22
    }

    static var overflowButtonSpacing: CGFloat {
        usesLiquidGlass ? 4 : 3
    }

    static var overflowButtonReservedWidth: CGFloat {
        (overflowButtonWidth * 2) + (overflowButtonSpacing * 2)
    }
}

private enum WorkspaceTabGlassStyle {
    case regular
    case clear
}

@MainActor
private final class WorkspaceNewWorkspaceButton: NSButton {
    private var glassEffectView: NSView?
    private let glassContentView = NSView()
    private let plusImageView = NSImageView()
    private var glassConstraintsInstalled = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, isEnabled, bounds.contains(point) else { return nil }
        return self
    }

    override var isHighlighted: Bool {
        didSet {
            guard #available(macOS 26.0, *) else { return }
            glassEffectView?.alphaValue = isHighlighted ? 0.82 : 1
        }
    }

    func applyLiquidGlassCircleStyle(diameter: CGFloat) {
        if #available(macOS 26.0, *) {
            title = ""
            image = nil
            imagePosition = .noImage
            bezelStyle = .glass
            isBordered = false
            controlSize = .small
            focusRingType = .none
            wantsLayer = true
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.cornerRadius = diameter / 2
            layer?.masksToBounds = false

            let glassEffectView = ensureGlassEffectView()
            glassEffectView.cornerRadius = diameter / 2
            glassEffectView.style = .regular
            glassEffectView.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.18)

            plusImageView.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Workspace")
            plusImageView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            plusImageView.contentTintColor = .secondaryLabelColor
            plusImageView.imageScaling = .scaleProportionallyDown
        }
    }

    func applyLegacyPlusStyle() {
        glassEffectView?.removeFromSuperview()
        glassEffectView = nil
        glassConstraintsInstalled = false

        title = "+"
        image = nil
        imagePosition = .noImage
        bezelStyle = .texturedRounded
        isBordered = true
        focusRingType = .none
        font = .systemFont(ofSize: 16, weight: .semibold)
    }

    @available(macOS 26.0, *)
    private func ensureGlassEffectView() -> NSGlassEffectView {
        if let glassEffectView = glassEffectView as? NSGlassEffectView {
            return glassEffectView
        }

        let glassEffectView = NSGlassEffectView()
        glassEffectView.translatesAutoresizingMaskIntoConstraints = false
        glassEffectView.contentView = glassContentView
        addSubview(glassEffectView)
        self.glassEffectView = glassEffectView

        glassContentView.translatesAutoresizingMaskIntoConstraints = false
        plusImageView.translatesAutoresizingMaskIntoConstraints = false
        glassContentView.addSubview(plusImageView)

        if !glassConstraintsInstalled {
            glassConstraintsInstalled = true
            NSLayoutConstraint.activate([
                glassEffectView.leadingAnchor.constraint(equalTo: leadingAnchor),
                glassEffectView.trailingAnchor.constraint(equalTo: trailingAnchor),
                glassEffectView.topAnchor.constraint(equalTo: topAnchor),
                glassEffectView.bottomAnchor.constraint(equalTo: bottomAnchor),

                glassContentView.leadingAnchor.constraint(equalTo: glassEffectView.leadingAnchor),
                glassContentView.trailingAnchor.constraint(equalTo: glassEffectView.trailingAnchor),
                glassContentView.topAnchor.constraint(equalTo: glassEffectView.topAnchor),
                glassContentView.bottomAnchor.constraint(equalTo: glassEffectView.bottomAnchor),

                plusImageView.centerXAnchor.constraint(equalTo: glassContentView.centerXAnchor),
                plusImageView.centerYAnchor.constraint(equalTo: glassContentView.centerYAnchor),
                plusImageView.widthAnchor.constraint(equalToConstant: 13),
                plusImageView.heightAnchor.constraint(equalToConstant: 13),
            ])
        }

        return glassEffectView
    }
}

@MainActor
private final class WorkspaceTabScrollDocumentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class WorkspaceTabBarView: NSView {
    static var preferredToolbarHeight: CGFloat {
        WorkspaceToolbarChromeMetrics.tabBarHeight
    }

    var onSelectWorkspace: ((Workspace.ID) -> Void)?
    var onCloseWorkspace: ((Workspace.ID) -> Void)?
    var onCreateWorkspace: (() -> Void)?
    var onEditWorkspace: ((Workspace.ID, NSView) -> Void)?
    var onReorderWorkspace: ((Workspace.ID, Int) -> Void)?
    var showsChromeBackground = true {
        didSet { applyTheme() }
    }

    private let dragRegionView = WorkspaceToolbarDragRegionView()
    private let scrollView = NSScrollView()
    private let scrollContentView = WorkspaceTabScrollDocumentView()
    private let stackView = NSStackView()
    private let controlsStack = NSStackView()
    private let scrollLeftButton = NSButton(title: "<", target: nil, action: nil)
    private let scrollRightButton = NSButton(title: ">", target: nil, action: nil)
    private let addButton = WorkspaceNewWorkspaceButton(title: "+", target: nil, action: nil)
    private var tabViews: [WorkspaceTabView] = []
    private var currentItems: [WorkspaceTabItem] = []
    private var hasScrollableOverflow = false
    private var stackLeadingConstraint: NSLayoutConstraint?
    private var stackTopConstraint: NSLayoutConstraint?
    private var stackBottomConstraint: NSLayoutConstraint?
    private var controlsGapConstraint: NSLayoutConstraint?
    private var controlsTrailingConstraint: NSLayoutConstraint?
    private var scrollLeftButtonWidthConstraint: NSLayoutConstraint?
    private var scrollLeftButtonHeightConstraint: NSLayoutConstraint?
    private var scrollRightButtonWidthConstraint: NSLayoutConstraint?
    private var scrollRightButtonHeightConstraint: NSLayoutConstraint?
    private var addButtonWidthConstraint: NSLayoutConstraint?
    private var addButtonHeightConstraint: NSLayoutConstraint?
    private var pendingManualSelectionID: Workspace.ID?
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
        dragRegionView.translatesAutoresizingMaskIntoConstraints = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.usesPredominantAxisScrolling = false
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = scrollContentView

        scrollContentView.addSubview(stackView)

        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = WorkspaceToolbarChromeMetrics.tabStackSpacing
        stackView.translatesAutoresizingMaskIntoConstraints = true

        configureScrollButton(
            scrollLeftButton,
            title: "<",
            toolTip: "Scroll Workspaces Left",
            action: #selector(handleScrollLeft)
        )
        configureScrollButton(
            scrollRightButton,
            title: ">",
            toolTip: "Scroll Workspaces Right",
            action: #selector(handleScrollRight)
        )

        configureAddButton()
        addButton.focusRingType = .none
        addButton.target = self
        addButton.action = #selector(handleCreateWorkspace)
        addButton.toolTip = "New Workspace"
        addButton.setAccessibilityLabel("New Workspace")
        addButton.translatesAutoresizingMaskIntoConstraints = false

        controlsStack.orientation = .horizontal
        controlsStack.alignment = .centerY
        controlsStack.distribution = .fill
        controlsStack.spacing = WorkspaceToolbarChromeMetrics.overflowButtonSpacing
        controlsStack.detachesHiddenViews = true
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        controlsStack.addArrangedSubview(scrollLeftButton)
        controlsStack.addArrangedSubview(scrollRightButton)
        controlsStack.addArrangedSubview(addButton)

        scrollLeftButton.isHidden = true
        scrollRightButton.isHidden = true

        addSubview(dragRegionView)
        addSubview(scrollView)
        addSubview(controlsStack)

        stackLeadingConstraint = scrollView.leadingAnchor.constraint(
            equalTo: leadingAnchor,
            constant: WorkspaceToolbarChromeMetrics.stackLeading
        )
        stackTopConstraint = scrollView.topAnchor.constraint(
            equalTo: topAnchor,
            constant: WorkspaceToolbarChromeMetrics.stackTop
        )
        stackBottomConstraint = scrollView.bottomAnchor.constraint(
            equalTo: bottomAnchor,
            constant: -WorkspaceToolbarChromeMetrics.stackBottom
        )
        controlsGapConstraint = controlsStack.leadingAnchor.constraint(
            equalTo: scrollView.trailingAnchor,
            constant: WorkspaceToolbarChromeMetrics.addButtonGap
        )
        controlsTrailingConstraint = controlsStack.trailingAnchor.constraint(
            equalTo: trailingAnchor,
            constant: -WorkspaceToolbarChromeMetrics.trailingInset
        )
        scrollLeftButtonWidthConstraint = scrollLeftButton.widthAnchor.constraint(
            equalToConstant: WorkspaceToolbarChromeMetrics.overflowButtonWidth
        )
        scrollLeftButtonHeightConstraint = scrollLeftButton.heightAnchor.constraint(
            equalToConstant: WorkspaceToolbarChromeMetrics.overflowButtonHeight
        )
        scrollRightButtonWidthConstraint = scrollRightButton.widthAnchor.constraint(
            equalToConstant: WorkspaceToolbarChromeMetrics.overflowButtonWidth
        )
        scrollRightButtonHeightConstraint = scrollRightButton.heightAnchor.constraint(
            equalToConstant: WorkspaceToolbarChromeMetrics.overflowButtonHeight
        )

        var constraints = [
            dragRegionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            dragRegionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            dragRegionView.topAnchor.constraint(equalTo: topAnchor),
            dragRegionView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackLeadingConstraint,
            stackTopConstraint,
            stackBottomConstraint,

            controlsGapConstraint,
            controlsTrailingConstraint,
            controlsStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            scrollLeftButtonWidthConstraint,
            scrollLeftButtonHeightConstraint,
            scrollRightButtonWidthConstraint,
            scrollRightButtonHeightConstraint,
        ].compactMap { $0 }

        if WorkspaceToolbarChromeMetrics.usesLiquidGlass {
            let size = WorkspaceToolbarChromeMetrics.addButtonSize
            addButtonWidthConstraint = addButton.widthAnchor.constraint(equalToConstant: size)
            addButtonHeightConstraint = addButton.heightAnchor.constraint(equalToConstant: size)
            constraints.append(contentsOf: [addButtonWidthConstraint, addButtonHeightConstraint].compactMap { $0 })
        }

        NSLayoutConstraint.activate(constraints)
    }

    private func configureScrollButton(
        _ button: NSButton,
        title: String,
        toolTip: String,
        action: Selector
    ) {
        button.title = title
        button.applyCormacButtonStyle(.chrome)
        button.font = .systemFont(ofSize: 11, weight: .semibold)
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = action
        button.setButtonType(.momentaryChange)
        button.focusRingType = .none
        button.toolTip = toolTip
        button.setAccessibilityLabel(toolTip)
        button.translatesAutoresizingMaskIntoConstraints = false
    }

    private func configureAddButton() {
        addButton.font = .systemFont(ofSize: 16, weight: .semibold)

        if #available(macOS 26.0, *) {
            addButton.applyLiquidGlassCircleStyle(diameter: WorkspaceToolbarChromeMetrics.addButtonSize)
        } else {
            addButton.applyLegacyPlusStyle()
        }
    }

    func updateTabs(_ items: [WorkspaceTabItem]) {
        let previousActiveID = currentItems.first(where: \.isActive)?.id
        let activeID = items.first(where: \.isActive)?.id
        guard items != currentItems else { return }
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

        updateScrollDocumentLayout()
        updateOverflowState()

        if let activeID {
            let behavior: TabScrollBehavior
            if pendingManualSelectionID == activeID {
                behavior = .centerIfScrollable
            } else if previousActiveID != activeID || previousActiveID == nil {
                behavior = .revealIfNeeded
            } else {
                return
            }
            pendingManualSelectionID = nil
            DispatchQueue.main.async { [weak self] in
                self?.scrollToTab(with: activeID, behavior: behavior)
            }
        }
    }

    func applyTheme() {
        layer?.backgroundColor = showsChromeBackground
            ? CormacDesign.Color.floatingChromeBackground.cgColor
            : NSColor.clear.cgColor
        layer?.cornerRadius = showsChromeBackground ? CormacDesign.Radius.medium : 0
        stackView.spacing = WorkspaceToolbarChromeMetrics.tabStackSpacing
        stackLeadingConstraint?.constant = WorkspaceToolbarChromeMetrics.stackLeading
        stackTopConstraint?.constant = WorkspaceToolbarChromeMetrics.stackTop
        stackBottomConstraint?.constant = -WorkspaceToolbarChromeMetrics.stackBottom
        controlsGapConstraint?.constant = WorkspaceToolbarChromeMetrics.addButtonGap
        controlsTrailingConstraint?.constant = -WorkspaceToolbarChromeMetrics.trailingInset
        controlsStack.spacing = WorkspaceToolbarChromeMetrics.overflowButtonSpacing
        scrollLeftButtonWidthConstraint?.constant = WorkspaceToolbarChromeMetrics.overflowButtonWidth
        scrollLeftButtonHeightConstraint?.constant = WorkspaceToolbarChromeMetrics.overflowButtonHeight
        scrollRightButtonWidthConstraint?.constant = WorkspaceToolbarChromeMetrics.overflowButtonWidth
        scrollRightButtonHeightConstraint?.constant = WorkspaceToolbarChromeMetrics.overflowButtonHeight
        addButtonWidthConstraint?.constant = WorkspaceToolbarChromeMetrics.addButtonSize
        addButtonHeightConstraint?.constant = WorkspaceToolbarChromeMetrics.addButtonSize
        configureScrollButton(
            scrollLeftButton,
            title: "<",
            toolTip: "Scroll Workspaces Left",
            action: #selector(handleScrollLeft)
        )
        configureScrollButton(
            scrollRightButton,
            title: ">",
            toolTip: "Scroll Workspaces Right",
            action: #selector(handleScrollRight)
        )
        configureAddButton()
        tabViews.forEach { $0.applyTheme() }
        updateScrollDocumentLayout()
        updateOverflowState()
    }

    override func layout() {
        super.layout()
        updateScrollDocumentLayout()
        updateOverflowState()
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else { return nil }

        for button in [scrollLeftButton, scrollRightButton, addButton] where !button.isHidden && button.isEnabled {
            let buttonPoint = button.convert(point, from: self)
            if button.bounds.contains(buttonPoint) { return button }
        }

        for tab in tabViews.reversed() {
            let tabPoint = tab.convert(point, from: self)
            if tab.bounds.contains(tabPoint) {
                let target = tab.chromeMouseTarget(at: tabPoint)
                return target is NSButton ? target : self
            }
        }

        return self
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let tab = tabView(at: point) else {
            window?.performDrag(with: event)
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
                pendingManualSelectionID = id
                scrollToTab(with: id, behavior: .centerIfScrollable)
                tab.onSelect?()
                DispatchQueue.main.async { [weak self] in
                    if self?.pendingManualSelectionID == id {
                        self?.pendingManualSelectionID = nil
                    }
                }
            }
        }

        resetPressedTab()
    }

    override func scrollWheel(with event: NSEvent) {
        guard hasScrollableOverflow else {
            super.scrollWheel(with: event)
            return
        }

        let horizontalDelta = event.scrollingDeltaX
        let verticalDelta = event.scrollingDeltaY
        let dominantDelta = abs(horizontalDelta) > 0.1 ? horizontalDelta : verticalDelta
        let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
        scrollTabs(by: dominantDelta * multiplier)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let tab = tabView(at: point) else {
            super.rightMouseDown(with: event)
            return
        }

        let menu = NSMenu()
        let editItem = NSMenuItem(
            title: "Edit",
            action: #selector(handleEditWorkspaceMenuItem(_:)),
            keyEquivalent: ""
        )
        editItem.target = self
        editItem.representedObject = tab.workspaceID
        menu.addItem(editItem)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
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

    private enum TabScrollBehavior {
        case revealIfNeeded
        case centerIfScrollable
    }

    private func updateScrollDocumentLayout() {
        guard scrollView.documentView === scrollContentView else { return }

        let viewportSize = scrollView.contentView.bounds.size
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }

        let fittingSize = stackView.fittingSize
        let stackWidth = ceil(max(0, fittingSize.width))
        let stackHeight = min(viewportSize.height, max(WorkspaceToolbarChromeMetrics.tabHeight, fittingSize.height))
        let documentWidth = max(viewportSize.width, stackWidth)

        scrollContentView.frame = NSRect(
            x: 0,
            y: 0,
            width: documentWidth,
            height: viewportSize.height
        )
        stackView.frame = NSRect(
            x: 0,
            y: max(0, (viewportSize.height - stackHeight) / 2),
            width: stackWidth,
            height: stackHeight
        )
        stackView.layoutSubtreeIfNeeded()
        clampScrollOriginIfNeeded()
    }

    private func updateOverflowState() {
        let contentWidth = stackView.frame.width
        let viewportWidth = scrollView.contentView.bounds.width
        let visibleWidthWithoutOverflowButtons = viewportWidth
            + (hasScrollableOverflow ? WorkspaceToolbarChromeMetrics.overflowButtonReservedWidth : 0)
        let shouldShowOverflowButtons = contentWidth > visibleWidthWithoutOverflowButtons + 1

        if hasScrollableOverflow != shouldShowOverflowButtons {
            hasScrollableOverflow = shouldShowOverflowButtons
            scrollLeftButton.isHidden = !shouldShowOverflowButtons
            scrollRightButton.isHidden = !shouldShowOverflowButtons
            scrollView.horizontalScrollElasticity = shouldShowOverflowButtons ? .automatic : .none
            needsLayout = true
        }

        if !shouldShowOverflowButtons {
            setScrollOriginX(0)
        }
        updateScrollButtonEnabledState()
    }

    private func updateScrollButtonEnabledState() {
        guard hasScrollableOverflow else {
            scrollLeftButton.isEnabled = false
            scrollRightButton.isEnabled = false
            return
        }

        let originX = scrollView.contentView.bounds.origin.x
        let maxX = maxScrollOriginX()
        scrollLeftButton.isEnabled = originX > 0.5
        scrollRightButton.isEnabled = originX < maxX - 0.5
    }

    private func clampScrollOriginIfNeeded() {
        let currentX = scrollView.contentView.bounds.origin.x
        let clampedX = currentX.clamped(to: 0...maxScrollOriginX())
        if abs(currentX - clampedX) > 0.5 {
            setScrollOriginX(clampedX)
        }
    }

    private func maxScrollOriginX() -> CGFloat {
        max(0, scrollContentView.bounds.width - scrollView.contentView.bounds.width)
    }

    private func scrollTabs(by delta: CGFloat) {
        guard hasScrollableOverflow else { return }
        let currentX = scrollView.contentView.bounds.origin.x
        setScrollOriginX((currentX - delta).clamped(to: 0...maxScrollOriginX()))
    }

    private func scrollToTab(with id: Workspace.ID, behavior: TabScrollBehavior) {
        guard let tab = tabViews.first(where: { $0.workspaceID == id }) else { return }
        updateScrollDocumentLayout()
        updateOverflowState()
        guard hasScrollableOverflow else { return }

        let tabRect = tab.convert(tab.bounds, to: scrollContentView)
        let visibleRect = scrollContentView.visibleRect
        let targetX: CGFloat?

        switch behavior {
        case .centerIfScrollable:
            targetX = tabRect.midX - (visibleRect.width / 2)
        case .revealIfNeeded:
            let margin: CGFloat = 8
            if tabRect.minX < visibleRect.minX + margin {
                targetX = tabRect.minX - margin
            } else if tabRect.maxX > visibleRect.maxX - margin {
                targetX = tabRect.maxX - visibleRect.width + margin
            } else {
                targetX = nil
            }
        }

        guard let targetX else {
            updateScrollButtonEnabledState()
            return
        }
        setScrollOriginX(targetX.clamped(to: 0...maxScrollOriginX()))
    }

    private func setScrollOriginX(_ x: CGFloat) {
        let point = NSPoint(x: x.clamped(to: 0...maxScrollOriginX()), y: 0)
        scrollView.contentView.scroll(to: point)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        updateScrollButtonEnabledState()
    }

    @objc private func handleScrollLeft() {
        scrollTabs(by: scrollView.contentView.bounds.width * 0.72)
    }

    @objc private func handleScrollRight() {
        scrollTabs(by: -(scrollView.contentView.bounds.width * 0.72))
    }

    @objc private func handleCreateWorkspace() {
        onCreateWorkspace?()
    }

    @objc private func handleEditWorkspaceMenuItem(_ sender: NSMenuItem) {
        guard let workspaceID = sender.representedObject as? Workspace.ID,
              let tab = tabViews.first(where: { $0.workspaceID == workspaceID }) else {
            return
        }
        onEditWorkspace?(workspaceID, tab)
    }
}

@MainActor
private final class WorkspaceToolbarDragRegionView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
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

    private let attentionIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let branchLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton(title: "×", target: nil, action: nil)
    private let contentStack = NSStackView()
    private let contentHostView = NSView()
    private var glassEffectView: NSView?
    private var heightConstraint: NSLayoutConstraint?
    private var maxWidthConstraint: NSLayoutConstraint?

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

        branchLabel.applyCormacLabelStyle(.caption)
        branchLabel.textColor = .tertiaryLabelColor
        branchLabel.isSelectable = false
        branchLabel.lineBreakMode = .byTruncatingMiddle
        branchLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        branchLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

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
        contentStack.spacing = WorkspaceToolbarChromeMetrics.tabItemSpacing
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.edgeInsets = WorkspaceToolbarChromeMetrics.tabContentInsets
        contentStack.setHuggingPriority(.required, for: .horizontal)

        contentStack.addArrangedSubview(attentionIcon)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(branchLabel)
        contentStack.addArrangedSubview(countLabel)
        contentStack.addArrangedSubview(closeButton)

        contentHostView.translatesAutoresizingMaskIntoConstraints = false
        contentHostView.addSubview(contentStack)

        var constraints = [
            contentStack.leadingAnchor.constraint(equalTo: contentHostView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: contentHostView.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: contentHostView.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: contentHostView.bottomAnchor),
        ]

        if #available(macOS 26.0, *) {
            let glassEffectView = NSGlassEffectView()
            glassEffectView.translatesAutoresizingMaskIntoConstraints = false
            glassEffectView.cornerRadius = WorkspaceToolbarChromeMetrics.tabCornerRadius
            glassEffectView.style = .regular
            glassEffectView.contentView = contentHostView
            addSubview(glassEffectView)
            self.glassEffectView = glassEffectView

            constraints.append(contentsOf: [
                glassEffectView.leadingAnchor.constraint(equalTo: leadingAnchor),
                glassEffectView.trailingAnchor.constraint(equalTo: trailingAnchor),
                glassEffectView.topAnchor.constraint(equalTo: topAnchor),
                glassEffectView.bottomAnchor.constraint(equalTo: bottomAnchor),
                contentHostView.leadingAnchor.constraint(equalTo: glassEffectView.leadingAnchor),
                contentHostView.trailingAnchor.constraint(equalTo: glassEffectView.trailingAnchor),
                contentHostView.topAnchor.constraint(equalTo: glassEffectView.topAnchor),
                contentHostView.bottomAnchor.constraint(equalTo: glassEffectView.bottomAnchor),
            ])
        } else {
            addSubview(contentHostView)
            constraints.append(contentsOf: [
                contentHostView.leadingAnchor.constraint(equalTo: leadingAnchor),
                contentHostView.trailingAnchor.constraint(equalTo: trailingAnchor),
                contentHostView.topAnchor.constraint(equalTo: topAnchor),
                contentHostView.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }

        heightConstraint = heightAnchor.constraint(equalToConstant: WorkspaceToolbarChromeMetrics.tabHeight)
        maxWidthConstraint = widthAnchor.constraint(lessThanOrEqualToConstant: WorkspaceToolbarChromeMetrics.tabMaxWidth)
        constraints.append(contentsOf: [heightConstraint, maxWidthConstraint].compactMap { $0 })

        NSLayoutConstraint.activate(constraints + [
            attentionIcon.widthAnchor.constraint(equalToConstant: CormacDesign.AgentAttention.workspaceTabIconSize.width),
            attentionIcon.heightAnchor.constraint(equalToConstant: CormacDesign.AgentAttention.workspaceTabIconSize.height),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
        ])
    }

    private func configure() {
        titleLabel.stringValue = String.sanitizedForAppKit(item.title)
        titleLabel.textColor = item.isActive ? .labelColor : .secondaryLabelColor

        let sanitizedBranchName = item.branchName.map { String.sanitizedForAppKit($0) }
        let branchName = sanitizedBranchName?.isEmpty == false ? sanitizedBranchName : nil
        branchLabel.stringValue = branchName ?? ""
        branchLabel.isHidden = branchName == nil

        countLabel.stringValue = "\(item.entryCount)"
        countLabel.isHidden = item.entryCount == 0

        attentionIcon.isHidden = !item.hasAgentAttention

        if item.hasAgentAttention {
            applyBackground(
                backgroundColor: CormacDesign.Color.agentAttentionBackground,
                borderColor: CormacDesign.Color.agentAttentionBorder,
                borderWidth: item.isActive ? max(2, CormacDesign.AgentAttention.workspaceTabBorderWidth) : CormacDesign.AgentAttention.workspaceTabBorderWidth,
                glassTintColor: CormacDesign.Color.agentAttentionBackground.withAlphaComponent(0.44),
                glassStyle: .regular
            )
            titleLabel.textColor = .labelColor
        } else {
            let backgroundAlpha: CGFloat = item.isActive ? 0.38 : 0.14
            let glassTintAlpha: CGFloat = item.isActive ? 0.30 : 0.08
            applyBackground(
                backgroundColor: item.accentColor.withAlphaComponent(backgroundAlpha),
                borderColor: item.isActive ? NSColor.white.withAlphaComponent(0.8) : .clear,
                borderWidth: item.isActive ? 2 : 0,
                glassTintColor: item.accentColor.withAlphaComponent(glassTintAlpha),
                glassStyle: item.isActive ? .regular : .clear
            )
        }
    }

    private func applyBackground(
        backgroundColor: NSColor,
        borderColor: NSColor,
        borderWidth: CGFloat,
        glassTintColor: NSColor,
        glassStyle: WorkspaceTabGlassStyle
    ) {
        layer?.cornerRadius = WorkspaceToolbarChromeMetrics.tabCornerRadius
        if #available(macOS 26.0, *),
           let glassEffectView = glassEffectView as? NSGlassEffectView {
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderColor = borderColor.withAlphaComponent(borderWidth > 0 ? 0.42 : 0).cgColor
            layer?.borderWidth = borderWidth
            glassEffectView.cornerRadius = WorkspaceToolbarChromeMetrics.tabCornerRadius
            glassEffectView.tintColor = glassTintColor
            glassEffectView.style = glassStyle == .regular ? .regular : .clear
        } else {
            layer?.backgroundColor = backgroundColor.cgColor
            layer?.borderColor = borderColor.cgColor
            layer?.borderWidth = borderWidth
        }
    }

    func applyTheme() {
        layer?.cornerRadius = WorkspaceToolbarChromeMetrics.tabCornerRadius
        attentionIcon.contentTintColor = CormacDesign.Color.agentAttentionIcon
        titleLabel.applyCormacLabelStyle(.captionMedium)
        branchLabel.applyCormacLabelStyle(.caption, color: .tertiaryLabelColor)
        countLabel.applyCormacLabelStyle(.caption, color: .tertiaryLabelColor)
        closeButton.applyCormacButtonStyle(.chrome)
        contentStack.spacing = WorkspaceToolbarChromeMetrics.tabItemSpacing
        contentStack.edgeInsets = WorkspaceToolbarChromeMetrics.tabContentInsets
        heightConstraint?.constant = WorkspaceToolbarChromeMetrics.tabHeight
        maxWidthConstraint?.constant = WorkspaceToolbarChromeMetrics.tabMaxWidth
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

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
