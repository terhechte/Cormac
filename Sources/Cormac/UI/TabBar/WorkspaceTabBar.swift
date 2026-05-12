import AppKit
import CormacDesignSystem

struct WorkspaceTabItem {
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

    private let stackView = NSStackView()
    private let addButton = NSButton(title: "+", target: nil, action: nil)
    private let newCardButton = NSButton(title: "", target: nil, action: nil)
    private var tabViews: [WorkspaceTabView] = []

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
            tabView.onDragMove = { [weak self] translationX in
                self?.handleDragMove(for: item.id, translationX: translationX)
            }
            tabView.onDragEnd = { [weak self] in
                self?.handleDragEnd(for: item.id)
            }
            stackView.addArrangedSubview(tabView)
            tabViews.append(tabView)
        }

        newCardButton.isEnabled = !items.isEmpty
    }

    func applyTheme() {
        layer?.backgroundColor = CormacDesign.Color.floatingChromeBackground.cgColor
        layer?.cornerRadius = CormacDesign.Radius.medium
        stackView.spacing = CormacDesign.Spacing.small
        newCardButton.contentTintColor = CormacDesign.Color.sidebarControlInactive
        tabViews.forEach { $0.applyTheme() }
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
    var onDragEnd: (() -> Void)?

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
            layer?.borderColor = NSColor.clear.cgColor
            layer?.borderWidth = 0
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

        if !isDragging, abs(dx) > 4 {
            isDragging = true
        }
        if isDragging {
            onDragMove?(dx)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            onDragEnd?()
        }
        dragStartPoint = nil
        isDragging = false
    }

    func resetDragTranslation() {
        // Placeholder — future: animate into new slot. For now, stack re-layout after reorder handles it.
    }

    @objc private func handleClose() {
        onClose?()
    }
}
