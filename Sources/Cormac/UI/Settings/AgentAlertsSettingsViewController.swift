import AppKit
import CormacDesignSystem

@MainActor
final class AgentAlertsSettingsViewController: NSViewController {
    private let hooksCheckbox = NSButton(
        checkboxWithTitle: "Enable CLI notification hooks",
        target: nil,
        action: nil
    )
    private let testButton = NSButton(title: "Show Test Prompt", target: nil, action: nil)
    private let testStatusLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 500))
        root.autoresizingMask = [.width, .height]
        view = root

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
        ])

        let title = NSTextField.cormacLabel("Notification Hooks", style: .titleSmall)
        stack.addArrangedSubview(title)

        hooksCheckbox.state = AppPreferences.shared.cliAgentNotificationHooksEnabled ? .on : .off
        hooksCheckbox.target = self
        hooksCheckbox.action = #selector(hooksCheckboxChanged(_:))
        stack.addArrangedSubview(hooksCheckbox)

        let note = CormacSettingsControls.noteLabel(
            "When enabled, Cormac prepares Codex and Claude Code hooks for terminals opened in Cormac.",
            maxWidth: 520
        )
        stack.addArrangedSubview(note)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(divider)

        let testTitle = NSTextField.cormacLabel("Test Notifications", style: .titleSmall)
        stack.addArrangedSubview(testTitle)

        testButton.target = self
        testButton.action = #selector(showTestPrompt(_:))
        stack.addArrangedSubview(testButton)

        testStatusLabel.maximumNumberOfLines = 2
        testStatusLabel.lineBreakMode = .byWordWrapping
        stack.addArrangedSubview(testStatusLabel)

        let testNote = CormacSettingsControls.noteLabel(
            "Opens the same floating prompt used when an agent needs input, even while Cormac is active.",
            maxWidth: 520
        )
        stack.addArrangedSubview(testNote)
    }

    @objc private func hooksCheckboxChanged(_ sender: NSButton) {
        AppPreferences.shared.cliAgentNotificationHooksEnabled = sender.state == .on
    }

    @objc private func showTestPrompt(_ sender: NSButton) {
        let event = AgentAttentionEvent(
            source: .acp,
            agent: "Cormac Test Agent",
            eventName: "settings/test_notification",
            kind: .question,
            title: "Test agent needs input",
            message: """
            I have a plan ready for review.

            1. Update a focused piece of code.
            2. Run the relevant checks.
            3. Report back with the result.

            Should I continue?
            """,
            detail: "This is a synthetic notification from Settings > Agent Alerts.",
            cwd: FileManager.default.currentDirectoryPath,
            actions: [
                AgentAttentionAction(id: "approve", label: "Approve", style: .primary),
                AgentAttentionAction(id: "revise", label: "Revise", style: .secondary),
                AgentAttentionAction(id: "cancel", label: "Cancel", style: .destructive),
            ],
            allowsTextResponse: true,
            textResponsePlaceholder: "Optional response:"
        )
        testStatusLabel.stringValue = "Waiting for a response from the test prompt..."
        AgentAttentionCenter.shared.submit(
            event,
            responseHandler: { [weak self] response in
                let text = response.text.map { ": \($0)" } ?? ""
                self?.testStatusLabel.stringValue = "Test response: \(response.actionID)\(text)"
            },
            forceFloatingWindow: true
        )
    }
}
