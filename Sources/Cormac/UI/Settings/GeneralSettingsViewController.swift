import AppKit

@MainActor
final class GeneralSettingsViewController: NSViewController {
    private let widthField = NSTextField()
    private let widthStepper = NSStepper()
    private let heightField = NSTextField()
    private let heightStepper = NSStepper()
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

        let note = NSTextField(labelWithString: "Width applies to newly created entries. Height applies the next time the quick terminal is opened in a workspace. Vim bindings use ⌃; to switch between Insert and Normal mode, and never apply to terminal cards.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.maximumNumberOfLines = 4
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
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        label.font = .systemFont(ofSize: 13)
        return label
    }

    private func makeUnitLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func makeResetButton(action: Selector) -> NSButton {
        let button = NSButton(title: "Reset", target: self, action: action)
        button.bezelStyle = .inline
        button.controlSize = .small
        return button
    }

    private func horizontalStack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .firstBaseline
        return stack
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
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = min as NSNumber
        formatter.maximum = max as NSNumber
        formatter.allowsFloats = false
        field.formatter = formatter
        field.alignment = .right
        field.doubleValue = value
        field.target = self
        field.action = action
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 70).isActive = true

        stepper.minValue = min
        stepper.maxValue = max
        stepper.increment = increment
        stepper.valueWraps = false
        stepper.doubleValue = value
        stepper.target = self
        stepper.action = action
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
}
