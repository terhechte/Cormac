import AppKit
import CormacDesignSystem

@MainActor
final class GeneralSettingsViewController: NSViewController {
    private let onboardingWizard = OnboardingWizardController()
    private let widthField = NSTextField()
    private let widthStepper = NSStepper()
    private let heightField = NSTextField()
    private let heightStepper = NSStepper()
    private let folderWorkspaceInitialCardPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let skipConfirmCheckbox = NSButton(
        checkboxWithTitle: "Close cards and terminals without confirming",
        target: nil,
        action: nil
    )
    private let vimBindingsCheckbox = NSButton(
        checkboxWithTitle: "Enable Vim bindings for non-terminal cards",
        target: nil,
        action: nil
    )
    private let workspaceTabBranchCheckbox = NSButton(
        checkboxWithTitle: "Show Git branch names in workspace tabs by default",
        target: nil,
        action: nil
    )

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 440))
        root.autoresizingMask = [.width, .height]
        self.view = root

        let grid = NSGridView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 14
        grid.columnSpacing = 14
        grid.yPlacement = .center
        grid.xPlacement = .leading
        root.addSubview(grid)

        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            grid.topAnchor.constraint(equalTo: root.topAnchor, constant: 24)
        ])

        // Entry default width
        configureNumberField(
            widthField,
            stepper: widthStepper,
            min: WorkspaceEntry.minimumWidth,
            max: WorkspaceEntry.maximumWidth,
            increment: 20,
            value: AppPreferences.shared.entryDefaultWidth,
            action: #selector(widthChanged(_:))
        )
        let widthReset = makeResetButton(action: #selector(resetWidth(_:)))
        grid.addRow(with: [
            makeLabel("Entry default width:"),
            horizontalStack([widthField, widthStepper, makeUnitLabel("pt"), widthReset])
        ])

        // Quick terminal default height
        configureNumberField(
            heightField,
            stepper: heightStepper,
            min: QuickTerminalState.minimumHeight,
            max: QuickTerminalState.maximumHeight,
            increment: 20,
            value: AppPreferences.shared.quickTerminalDefaultHeight,
            action: #selector(heightChanged(_:))
        )
        let heightReset = makeResetButton(action: #selector(resetHeight(_:)))
        grid.addRow(with: [
            makeLabel("Quick terminal height:"),
            horizontalStack([heightField, heightStepper, makeUnitLabel("pt"), heightReset])
        ])

        configureFolderWorkspaceInitialCardPopup()
        grid.addRow(with: [
            makeLabel("Folder workspaces:"),
            folderWorkspaceInitialCardPopup
        ])

        skipConfirmCheckbox.state = AppPreferences.shared.skipCloseConfirmation ? .on : .off
        skipConfirmCheckbox.target = self
        skipConfirmCheckbox.action = #selector(skipConfirmChanged(_:))
        grid.addRow(with: [
            makeLabel("Closing:"),
            skipConfirmCheckbox
        ])

        vimBindingsCheckbox.state = AppPreferences.shared.vimBindingsEnabled ? .on : .off
        vimBindingsCheckbox.target = self
        vimBindingsCheckbox.action = #selector(vimBindingsChanged(_:))
        grid.addRow(with: [
            makeLabel("Keyboard:"),
            vimBindingsCheckbox
        ])

        workspaceTabBranchCheckbox.state = AppPreferences.shared.showGitBranchInWorkspaceTabs ? .on : .off
        workspaceTabBranchCheckbox.target = self
        workspaceTabBranchCheckbox.action = #selector(workspaceTabBranchChanged(_:))
        grid.addRow(with: [
            makeLabel("Workspace tabs:"),
            workspaceTabBranchCheckbox
        ])

        let setupButton = CormacSettingsControls.resetButton(
            title: "Run Setup Again",
            target: self,
            action: #selector(runSetupAgain(_:))
        )
        grid.addRow(with: [
            makeLabel("Setup:"),
            setupButton
        ])

        let note = NSTextField(labelWithString: "Width applies to newly created entries. Height applies the next time the quick terminal is opened in a workspace. Folder workspaces use the selected first card when created from a folder. Vim bindings use ⌃; to switch between Insert and Normal mode, and never apply to terminal cards.")
        note.applyCormacLabelStyle(.caption, color: .secondaryLabelColor)
        note.maximumNumberOfLines = 0
        note.lineBreakMode = .byWordWrapping
        note.preferredMaxLayoutWidth = 480
        note.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(note)
        NSLayoutConstraint.activate([
            note.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            note.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            note.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 20)
        ])
    }

    // MARK: - Helpers

    private func makeLabel(_ text: String) -> NSTextField {
        CormacSettingsControls.label(text, alignment: .right)
    }

    private func makeUnitLabel(_ text: String) -> NSTextField {
        CormacSettingsControls.unitLabel(text)
    }

    private func makeResetButton(action: Selector) -> NSButton {
        CormacSettingsControls.resetButton(target: self, action: action)
    }

    private func horizontalStack(_ views: [NSView]) -> NSStackView {
        CormacSettingsControls.horizontalStack(views)
    }

    private func configureNumberField(
        _ field: NSTextField,
        stepper: NSStepper,
        min: Double,
        max: Double,
        increment: Double,
        value: Double,
        action: Selector
    ) {
        CormacSettingsControls.configureIntegerField(
            field,
            stepper: stepper,
            min: min,
            max: max,
            increment: increment,
            value: value,
            target: self,
            action: action,
            width: 70
        )
    }

    private func configureFolderWorkspaceInitialCardPopup() {
        folderWorkspaceInitialCardPopup.removeAllItems()
        for option in AppPreferences.FolderWorkspaceInitialCard.allCases {
            folderWorkspaceInitialCardPopup.addItem(withTitle: option.title)
            folderWorkspaceInitialCardPopup.menu?.items.last?.representedObject = option.rawValue
        }
        folderWorkspaceInitialCardPopup.applyCormacPopupStyle()
        folderWorkspaceInitialCardPopup.translatesAutoresizingMaskIntoConstraints = false
        folderWorkspaceInitialCardPopup.widthAnchor.constraint(equalToConstant: 180).isActive = true
        folderWorkspaceInitialCardPopup.target = self
        folderWorkspaceInitialCardPopup.action = #selector(folderWorkspaceInitialCardChanged(_:))
        selectFolderWorkspaceInitialCard(AppPreferences.shared.folderWorkspaceInitialCard)
    }

    private func selectFolderWorkspaceInitialCard(_ option: AppPreferences.FolderWorkspaceInitialCard) {
        guard let item = folderWorkspaceInitialCardPopup.menu?.items.first(where: {
            ($0.representedObject as? String) == option.rawValue
        }) else {
            return
        }
        folderWorkspaceInitialCardPopup.select(item)
    }

    // MARK: - Actions

    @objc private func widthChanged(_ sender: Any?) {
        let value: Double
        if let stepper = sender as? NSStepper {
            value = stepper.doubleValue
            widthField.doubleValue = value
        } else {
            value = widthField.doubleValue
            widthStepper.doubleValue = value
        }
        AppPreferences.shared.entryDefaultWidth = value
    }

    @objc private func heightChanged(_ sender: Any?) {
        let value: Double
        if let stepper = sender as? NSStepper {
            value = stepper.doubleValue
            heightField.doubleValue = value
        } else {
            value = heightField.doubleValue
            heightStepper.doubleValue = value
        }
        AppPreferences.shared.quickTerminalDefaultHeight = value
    }

    @objc private func folderWorkspaceInitialCardChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let option = AppPreferences.FolderWorkspaceInitialCard(rawValue: raw) else {
            selectFolderWorkspaceInitialCard(AppPreferences.shared.folderWorkspaceInitialCard)
            return
        }
        AppPreferences.shared.folderWorkspaceInitialCard = option
    }

    @objc private func resetWidth(_ sender: Any?) {
        AppPreferences.shared.entryDefaultWidth = WorkspaceEntry.defaultWidth
        widthField.doubleValue = WorkspaceEntry.defaultWidth
        widthStepper.doubleValue = WorkspaceEntry.defaultWidth
    }

    @objc private func resetHeight(_ sender: Any?) {
        AppPreferences.shared.quickTerminalDefaultHeight = QuickTerminalState.defaultHeight
        heightField.doubleValue = QuickTerminalState.defaultHeight
        heightStepper.doubleValue = QuickTerminalState.defaultHeight
    }

    @objc private func skipConfirmChanged(_ sender: NSButton) {
        AppPreferences.shared.skipCloseConfirmation = sender.state == .on
    }

    @objc private func vimBindingsChanged(_ sender: NSButton) {
        AppPreferences.shared.vimBindingsEnabled = sender.state == .on
    }

    @objc private func workspaceTabBranchChanged(_ sender: NSButton) {
        AppPreferences.shared.showGitBranchInWorkspaceTabs = sender.state == .on
    }

    @objc private func runSetupAgain(_ sender: Any?) {
        onboardingWizard.present(attachedTo: view.window, allowRerun: true)
    }
}
