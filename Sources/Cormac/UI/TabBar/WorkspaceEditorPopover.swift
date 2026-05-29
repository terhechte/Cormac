import AppKit

@MainActor
final class WorkspaceEditorPopoverController: NSViewController, NSTextFieldDelegate {
    private let workspaceID: Workspace.ID
    private let store: WorkspaceStore
    private weak var hostWindow: NSWindow?

    private let titleField = NSTextField()
    private let folderPathLabel = NSTextField(labelWithString: "")
    private let tabDisplayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var colorSwatches: [ColorSwatchButton] = []

    init(workspaceID: Workspace.ID, store: WorkspaceStore, window: NSWindow?) {
        self.workspaceID = workspaceID
        self.store = store
        self.hostWindow = window
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = sectionLabel("Name")

        titleField.delegate = self
        titleField.target = self
        titleField.action = #selector(commitTitle)
        titleField.placeholderString = "Workspace"
        titleField.font = .systemFont(ofSize: 13)
        titleField.stringValue = store.workspace(with: workspaceID)?.title ?? ""
        titleField.translatesAutoresizingMaskIntoConstraints = false

        let folderLabel = sectionLabel("Folder")

        folderPathLabel.lineBreakMode = .byTruncatingMiddle
        folderPathLabel.font = .systemFont(ofSize: 12)
        folderPathLabel.translatesAutoresizingMaskIntoConstraints = false
        folderPathLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        folderPathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let chooseButton = NSButton(title: "Choose…", target: self, action: #selector(chooseFolder))
        chooseButton.bezelStyle = .rounded
        chooseButton.setContentHuggingPriority(.required, for: .horizontal)

        let folderRow = NSStackView(views: [folderPathLabel, chooseButton])
        folderRow.orientation = .horizontal
        folderRow.spacing = 8
        folderRow.alignment = .centerY
        folderRow.distribution = .fill
        folderRow.translatesAutoresizingMaskIntoConstraints = false

        let tabDisplayLabel = sectionLabel("Tab Shows")
        configureTabDisplayPopup()

        let colorLabel = sectionLabel("Color")

        let swatchStack = NSStackView()
        swatchStack.orientation = .horizontal
        swatchStack.spacing = 8
        swatchStack.translatesAutoresizingMaskIntoConstraints = false
        for color in WorkspaceAccentColor.palette {
            let swatch = ColorSwatchButton(color: color)
            swatch.onSelect = { [weak self] in self?.setColor(color) }
            colorSwatches.append(swatch)
            swatchStack.addArrangedSubview(swatch)
        }

        let stack = NSStackView(views: [
            nameLabel, titleField,
            folderLabel, folderRow,
            tabDisplayLabel, tabDisplayPopup,
            colorLabel, swatchStack,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(14, after: titleField)
        stack.setCustomSpacing(14, after: folderRow)
        stack.setCustomSpacing(14, after: tabDisplayPopup)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            titleField.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            titleField.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            folderRow.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            folderRow.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            tabDisplayPopup.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            tabDisplayPopup.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor),
            root.widthAnchor.constraint(equalToConstant: 340),
        ])

        self.view = root

        refreshFolderUI()
        refreshTabDisplaySelection()
        refreshColorSelection()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(titleField)
        titleField.currentEditor()?.selectAll(nil)
    }

    private func sectionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func configureTabDisplayPopup() {
        tabDisplayPopup.removeAllItems()
        for display in WorkspaceTabTitleDisplay.allCases {
            tabDisplayPopup.addItem(withTitle: display.title)
            tabDisplayPopup.lastItem?.representedObject = display.rawValue
        }
        tabDisplayPopup.target = self
        tabDisplayPopup.action = #selector(tabDisplayChanged(_:))
        tabDisplayPopup.translatesAutoresizingMaskIntoConstraints = false
    }

    @objc private func commitTitle() {
        let newTitle = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTitle.isEmpty else { return }
        guard store.workspace(with: workspaceID)?.title != newTitle else { return }
        store.update(workspaceID) { workspace in
            workspace.title = newTitle
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitTitle()
    }

    @objc private func tabDisplayChanged(_ sender: NSPopUpButton) {
        guard let rawValue = sender.selectedItem?.representedObject as? String,
              let display = WorkspaceTabTitleDisplay(rawValue: rawValue) else {
            return
        }
        store.update(workspaceID) { workspace in
            workspace.tabTitleDisplay = display
        }
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose Folder"

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            MainActor.assumeIsolated {
                RecentFolders.shared.record(url)
                self.store.update(self.workspaceID) { workspace in
                    workspace.rootFolder = url
                }
                self.refreshFolderUI()
            }
        }

        if let hostWindow {
            panel.beginSheetModal(for: hostWindow, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    private func setColor(_ color: WorkspaceAccentColor) {
        store.update(workspaceID) { workspace in
            workspace.accentColor = color
        }
        refreshColorSelection()
    }

    private func refreshFolderUI() {
        let url = store.workspace(with: workspaceID)?.rootFolder
        if let url {
            folderPathLabel.stringValue = url.path
            folderPathLabel.textColor = .labelColor
        } else {
            folderPathLabel.stringValue = "No folder"
            folderPathLabel.textColor = .tertiaryLabelColor
        }
    }

    private func refreshTabDisplaySelection() {
        let current = effectiveTabTitleDisplay()
        for (index, item) in tabDisplayPopup.itemArray.enumerated() {
            guard let rawValue = item.representedObject as? String,
                  WorkspaceTabTitleDisplay(rawValue: rawValue) == current else {
                continue
            }
            tabDisplayPopup.selectItem(at: index)
            return
        }
    }

    private func effectiveTabTitleDisplay() -> WorkspaceTabTitleDisplay {
        if let display = store.workspace(with: workspaceID)?.tabTitleDisplay {
            return display
        }
        return AppPreferences.shared.showGitBranchInWorkspaceTabs ? .folderAndBranch : .folderName
    }

    private func refreshColorSelection() {
        let current = store.workspace(with: workspaceID)?.accentColor
        for swatch in colorSwatches {
            swatch.isSelected = swatch.color == current
        }
    }
}

@MainActor
private final class ColorSwatchButton: NSView {
    let color: WorkspaceAccentColor
    var onSelect: (() -> Void)?
    var isSelected: Bool = false {
        didSet { needsDisplay = true }
    }

    init(color: WorkspaceAccentColor) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let diameter: CGFloat = 20
        let origin = NSPoint(
            x: (bounds.width - diameter) / 2,
            y: (bounds.height - diameter) / 2
        )
        let fillRect = NSRect(origin: origin, size: NSSize(width: diameter, height: diameter))
        color.nsColor.setFill()
        NSBezierPath(ovalIn: fillRect).fill()

        if isSelected {
            let ringRect = bounds.insetBy(dx: 2, dy: 2)
            let ringPath = NSBezierPath(ovalIn: ringRect)
            ringPath.lineWidth = 2
            NSColor.labelColor.setStroke()
            ringPath.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
