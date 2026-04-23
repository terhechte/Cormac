import AppKit

@MainActor
final class GeneralSettingsViewController: NSViewController {
    private let widthField = NSTextField()
    private let widthStepper = NSStepper()
    private let heightField = NSTextField()
    private let heightStepper = NSStepper()

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 440))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = Theme.canvas.cgColor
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

        let note = NSTextField(labelWithString: "Width applies to newly created entries. Height applies the next time the quick terminal is opened in a workspace.")
        note.font = Typography.secondary(Typography.secondarySize, weight: .regular)
        note.textColor = Theme.textTertiary
        note.maximumNumberOfLines = 3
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
        label.font = Typography.body(Typography.bodySize, weight: .regular)
        label.textColor = Theme.textPrimary
        return label
    }

    private func makeUnitLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Typography.mono(Typography.monoSize, weight: .regular)
        label.textColor = Theme.textTertiary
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
}
