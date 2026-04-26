import AppKit
import CormacDesignSystem

@MainActor
final class AgentAlertsSettingsViewController: NSViewController {
    private let hooksCheckbox = NSButton(
        checkboxWithTitle: "Enable CLI notification hooks",
        target: nil,
        action: nil
    )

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
    }

    @objc private func hooksCheckboxChanged(_ sender: NSButton) {
        AppPreferences.shared.cliAgentNotificationHooksEnabled = sender.state == .on
    }
}
