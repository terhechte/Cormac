import AppKit

struct WorkspaceTabItem {
    let id: Workspace.ID
    let title: String
    let entryCount: Int
    let accentColor: NSColor
    let hasRunningProcess: Bool
    let isActive: Bool
}

@MainActor
final class WorkspaceTabBarView: NSView {
    var onSelectWorkspace: ((Workspace.ID) -> Void)?
    var onCloseWorkspace: ((Workspace.ID) -> Void)?
    var onCreateWorkspace: (() -> Void)?
    var onRenameWorkspace: ((Workspace.ID, String) -> Void)?
    var onReorderWorkspace: ((Workspace.ID, Int) -> Void)?

    private let stackView = NSStackView()
    private let addButton = NSButton(title: "+", target: nil, action: nil)
    private var tabViews: [WorkspaceTabView] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.72).cgColor
        layer?.cornerRadius = 10
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 6
        stackView.translatesAutoresizingMaskIntoConstraints = false

        addButton.bezelStyle = .texturedRounded
        addButton.font = .systemFont(ofSize: 16, weight: .semibold)
        addButton.target = self
        addButton.action = #selector(handleCreateWorkspace)
        addButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stackView)
        addSubview(addButton)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            addButton.leadingAnchor.constraint(equalTo: stackView.trailingAnchor, constant: 8),
            addButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            addButton.centerYAnchor.constraint(equalTo: centerYAnchor),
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
            tabView.onRename = { [weak self] newTitle in
                self?.onRenameWorkspace?(item.id, newTitle)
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
}

@MainActor
private final class WorkspaceTabView: NSView, NSTextFieldDelegate {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onRename: ((String) -> Void)?
    var onDragMove: ((CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?

    let workspaceID: Workspace.ID

    private let accentDot = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let runningDot = NSView()
    private let closeButton = NSButton(title: "×", target: nil, action: nil)
    private let contentStack = NSStackView()

    private var renameField: NSTextField?
    private let item: WorkspaceTabItem

    private var dragStartPoint: NSPoint?
    private var isDragging = false

    init(item: WorkspaceTabItem) {
        self.item = item
        self.workspaceID = item.id
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 6
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        setupViews()
        configure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        accentDot.wantsLayer = true
        accentDot.layer?.cornerRadius = 4
        accentDot.translatesAutoresizingMaskIntoConstraints = false

        runningDot.wantsLayer = true
        runningDot.layer?.cornerRadius = 3
        runningDot.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.isSelectable = false
        titleLabel.lineBreakMode = .byTruncatingTail

        countLabel.font = .systemFont(ofSize: 11, weight: .regular)
        countLabel.textColor = .tertiaryLabelColor

        closeButton.bezelStyle = .texturedRounded
        closeButton.isBordered = false
        closeButton.font = .systemFont(ofSize: 11, weight: .semibold)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(handleClose)
        closeButton.setButtonType(.momentaryChange)

        contentStack.orientation = .horizontal
        contentStack.alignment = .centerY
        contentStack.spacing = 6
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.edgeInsets = NSEdgeInsets(top: 2, left: 10, bottom: 2, right: 6)

        contentStack.addArrangedSubview(accentDot)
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
            accentDot.widthAnchor.constraint(equalToConstant: 8),
            accentDot.heightAnchor.constraint(equalToConstant: 8),
            runningDot.widthAnchor.constraint(equalToConstant: 6),
            runningDot.heightAnchor.constraint(equalToConstant: 6),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
            heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    private func configure() {
        titleLabel.stringValue = item.title
        titleLabel.textColor = item.isActive ? .labelColor : .secondaryLabelColor

        countLabel.stringValue = "\(item.entryCount)"
        countLabel.isHidden = item.entryCount == 0

        accentDot.layer?.backgroundColor = item.accentColor.cgColor
        runningDot.layer?.backgroundColor = item.accentColor.cgColor
        runningDot.isHidden = !item.hasRunningProcess

        let background: NSColor = item.isActive
            ? NSColor.controlBackgroundColor.withAlphaComponent(0.9)
            : .clear
        layer?.backgroundColor = background.cgColor
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            beginInlineRename()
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

    // MARK: - Rename

    private func beginInlineRename() {
        guard renameField == nil else { return }

        let field = NSTextField(string: item.title)
        field.font = .systemFont(ofSize: 12, weight: .medium)
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.focusRingType = .none
        field.translatesAutoresizingMaskIntoConstraints = false
        field.delegate = self
        field.target = self
        field.action = #selector(commitRename)

        titleLabel.isHidden = true
        countLabel.isHidden = true
        runningDot.isHidden = true
        closeButton.isHidden = true

        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.heightAnchor.constraint(equalToConstant: 18),
        ])

        renameField = field
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    @objc private func commitRename() {
        guard let field = renameField else { return }
        let newTitle = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        finishRename()
        if !newTitle.isEmpty, newTitle != item.title {
            onRename?(newTitle)
        }
    }

    private func finishRename() {
        renameField?.removeFromSuperview()
        renameField = nil
        titleLabel.isHidden = false
        countLabel.isHidden = item.entryCount == 0
        runningDot.isHidden = !item.hasRunningProcess
        closeButton.isHidden = false
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            finishRename()
            return true
        }
        if selector == #selector(NSResponder.insertNewline(_:)) {
            commitRename()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard renameField != nil else { return }
        commitRename()
    }

    @objc private func handleClose() {
        onClose?()
    }
}
