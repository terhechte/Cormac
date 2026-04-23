import AppKit

@MainActor
final class TerminalSettingsViewController: NSViewController {
    private let fontSizeField = NSTextField()
    private let fontSizeStepper = NSStepper()
    private let defaultConfigToggle = NSButton(checkboxWithTitle: "Use default Ghostty config (~/.config/ghostty/config)", target: nil, action: nil)
    private let overridePathField = NSTextField()
    private let chooseButton = NSButton(title: "Choose…", target: nil, action: nil)
    private let clearButton = NSButton(title: "Clear", target: nil, action: nil)

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 440))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = Theme.canvas.cgColor
        self.view = root

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24)
        ])

        // Font size row
        let savedFontSize = AppPreferences.shared.terminalFontSize
        let initialFontSize: Double = savedFontSize > 0 ? Double(savedFontSize) : 13
        configureFontSizeField(initialValue: initialFontSize)
        let fontReset = NSButton(title: "Use Ghostty default", target: self, action: #selector(resetFontSize(_:)))
        fontReset.bezelStyle = .inline
        fontReset.controlSize = .small
        let fontRow = NSStackView(views: [
            makeLabel("Font size:"),
            fontSizeField,
            fontSizeStepper,
            makeUnitLabel("pt"),
            fontReset
        ])
        fontRow.orientation = .horizontal
        fontRow.spacing = 6
        fontRow.alignment = .firstBaseline
        stack.addArrangedSubview(fontRow)

        // Separator
        stack.addArrangedSubview(makeDivider(width: 500))

        // Ghostty config: default toggle
        defaultConfigToggle.state = AppPreferences.shared.useDefaultGhostyConfig ? .on : .off
        defaultConfigToggle.target = self
        defaultConfigToggle.action = #selector(defaultConfigToggled(_:))
        stack.addArrangedSubview(defaultConfigToggle)

        // Ghostty config: override path row
        let overrideLabel = NSTextField(labelWithString: "Custom config file (overrides default if set):")
        overrideLabel.font = .systemFont(ofSize: 13)
        stack.addArrangedSubview(overrideLabel)

        overridePathField.isEditable = false
        overridePathField.isBordered = true
        overridePathField.isBezeled = true
        overridePathField.bezelStyle = .roundedBezel
        overridePathField.drawsBackground = true
        overridePathField.stringValue = AppPreferences.shared.ghostyConfigOverridePath?.path ?? ""
        overridePathField.placeholderString = "No override — using default"
        overridePathField.translatesAutoresizingMaskIntoConstraints = false
        overridePathField.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true

        chooseButton.target = self
        chooseButton.action = #selector(chooseOverride(_:))
        clearButton.target = self
        clearButton.action = #selector(clearOverride(_:))
        updateClearButtonState()

        let overrideRow = NSStackView(views: [overridePathField, chooseButton, clearButton])
        overrideRow.orientation = .horizontal
        overrideRow.spacing = 8
        stack.addArrangedSubview(overrideRow)

        // Note
        let note = NSTextField(labelWithString: "Font size applies to all open terminals immediately. Ghostty config file changes take effect on next launch.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.maximumNumberOfLines = 3
        note.lineBreakMode = .byWordWrapping
        note.preferredMaxLayoutWidth = 480
        stack.addArrangedSubview(note)
    }

    // MARK: - Helpers

    private func makeLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13)
        return label
    }

    private func makeUnitLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func makeDivider(width: CGFloat) -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        return line
    }

    private func configureFontSizeField(initialValue: Double) {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = Double(AppPreferences.minimumFontSize) as NSNumber
        formatter.maximum = Double(AppPreferences.maximumFontSize) as NSNumber
        formatter.allowsFloats = false
        fontSizeField.formatter = formatter
        fontSizeField.alignment = .right
        fontSizeField.doubleValue = initialValue
        fontSizeField.target = self
        fontSizeField.action = #selector(fontSizeChanged(_:))
        fontSizeField.translatesAutoresizingMaskIntoConstraints = false
        fontSizeField.widthAnchor.constraint(equalToConstant: 60).isActive = true

        fontSizeStepper.minValue = Double(AppPreferences.minimumFontSize)
        fontSizeStepper.maxValue = Double(AppPreferences.maximumFontSize)
        fontSizeStepper.increment = 1
        fontSizeStepper.valueWraps = false
        fontSizeStepper.doubleValue = initialValue
        fontSizeStepper.target = self
        fontSizeStepper.action = #selector(fontSizeChanged(_:))
    }

    private func updateClearButtonState() {
        clearButton.isEnabled = !overridePathField.stringValue.isEmpty
    }

    // MARK: - Actions

    @objc private func fontSizeChanged(_ sender: Any?) {
        let value: Double
        if let stepper = sender as? NSStepper {
            value = stepper.doubleValue
            fontSizeField.doubleValue = value
        } else {
            value = fontSizeField.doubleValue
            fontSizeStepper.doubleValue = value
        }
        AppPreferences.shared.terminalFontSize = Float(value)
    }

    @objc private func resetFontSize(_ sender: Any?) {
        AppPreferences.shared.terminalFontSize = 0
        fontSizeField.doubleValue = 13
        fontSizeStepper.doubleValue = 13
    }

    @objc private func defaultConfigToggled(_ sender: NSButton) {
        AppPreferences.shared.useDefaultGhostyConfig = (sender.state == .on)
    }

    @objc private func chooseOverride(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Select a Ghostty configuration file to load on next launch."
        if panel.runModal() == .OK, let url = panel.url {
            AppPreferences.shared.ghostyConfigOverridePath = url
            overridePathField.stringValue = url.path
            updateClearButtonState()
        }
    }

    @objc private func clearOverride(_ sender: Any?) {
        AppPreferences.shared.ghostyConfigOverridePath = nil
        overridePathField.stringValue = ""
        updateClearButtonState()
    }
}
