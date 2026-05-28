import AppKit
import CormacDesignSystem

@MainActor
final class AgentAlertsSettingsViewController: NSViewController {
    private let hooksCheckbox = NSButton(
        checkboxWithTitle: "Enable CLI notification hooks",
        target: nil,
        action: nil
    )
    private let autoInstallCheckbox = NSButton(
        checkboxWithTitle: "Automatically install hooks into Claude Code and Codex global config",
        target: nil,
        action: nil
    )
    private let agentBrowserSkillCheckbox = NSButton(
        checkboxWithTitle: "Install cormac remote-control skills for local CLI agents",
        target: nil,
        action: nil
    )
    private let deliveryPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let testButton = NSButton(title: "Show Test Prompt", target: nil, action: nil)
    private let testStatusLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)
    private let bannerStatusLabel = NSTextField.cormacLabel("Checking system banner permission…", style: .caption, color: .secondaryLabelColor)
    private let openSystemSettingsButton = NSButton(title: "Open System Settings…", target: nil, action: nil)

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 500))
        root.autoresizingMask = [.width, .height]
        view = root

        let scrollView = NSScrollView(frame: root.bounds)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        root.addSubview(scrollView)

        let documentView = AgentAlertsSettingsDocumentView(frame: NSRect(x: 0, y: 0, width: 640, height: 920))
        documentView.autoresizingMask = [.width]
        scrollView.documentView = documentView

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: documentView.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: documentView.bottomAnchor, constant: -24),
        ])

        let title = NSTextField.cormacLabel("Notification Hooks", style: .titleSmall)
        stack.addArrangedSubview(title)

        hooksCheckbox.state = AppPreferences.shared.cliAgentNotificationHooksEnabled ? .on : .off
        hooksCheckbox.target = self
        hooksCheckbox.action = #selector(hooksCheckboxChanged(_:))
        stack.addArrangedSubview(hooksCheckbox)

        let note = CormacSettingsControls.noteLabel(
            "When enabled, terminal-card agents (Claude Code, Codex) can route their permission prompts and idle alerts through Cormac. The hooks themselves still need to be installed — either automatically below, or by hand in your Claude/Codex config.",
            maxWidth: 520
        )
        stack.addArrangedSubview(note)

        autoInstallCheckbox.state = AppPreferences.shared.cliAgentNotificationHooksAutoInstall ? .on : .off
        autoInstallCheckbox.target = self
        autoInstallCheckbox.action = #selector(autoInstallCheckboxChanged(_:))
        stack.addArrangedSubview(indentedRow(view: autoInstallCheckbox))

        let autoInstallNote = CormacSettingsControls.noteLabel(
            "Off by default. When on, Cormac writes hook entries into ~/.claude/settings.json and ~/.codex/hooks.json on launch (and removes them when you turn it off). Leave off if you'd rather keep your global config untouched and install the hooks yourself.",
            maxWidth: 502
        )
        let autoInstallNoteRow = indentedRow(view: autoInstallNote)
        stack.addArrangedSubview(autoInstallNoteRow)

        let restartCaveat = CormacSettingsControls.noteLabel(
            "Already-running Claude or Codex sessions need to be restarted to pick up the hooks — they read this config at startup. New sessions inside existing terminal panes will pick them up automatically.",
            maxWidth: 502
        )
        restartCaveat.textColor = .tertiaryLabelColor
        let restartCaveatRow = indentedRow(view: restartCaveat)
        stack.addArrangedSubview(restartCaveatRow)

        updateAutoInstallEnabled()

        let browserDivider = NSBox()
        browserDivider.boxType = .separator
        browserDivider.translatesAutoresizingMaskIntoConstraints = false
        browserDivider.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(browserDivider)

        let browserTitle = NSTextField.cormacLabel("Cormac Tool Discovery", style: .titleSmall)
        stack.addArrangedSubview(browserTitle)

        agentBrowserSkillCheckbox.state = AppPreferences.shared.agentBrowserSkillAutoInstall ? .on : .off
        agentBrowserSkillCheckbox.target = self
        agentBrowserSkillCheckbox.action = #selector(agentBrowserSkillCheckboxChanged(_:))
        stack.addArrangedSubview(agentBrowserSkillCheckbox)

        let browserNote = CormacSettingsControls.noteLabel(
            "Off by default. ACP coding-agent cards receive cormac and cedit through Cormac's session environment and do not need this. When enabled, Cormac writes SKILL.md only under existing agent config directories: ~/.claude, ~/.codex, and ~/.config/opencode.",
            maxWidth: 520
        )
        stack.addArrangedSubview(browserNote)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(divider)

        let deliveryTitle = NSTextField.cormacLabel("Notification Delivery", style: .titleSmall)
        stack.addArrangedSubview(deliveryTitle)

        configureDeliveryPopup()
        stack.addArrangedSubview(deliveryPopup)

        let deliveryNote = CormacSettingsControls.noteLabel(
            "Controls whether terminal hooks and ACP coding-agent cards use macOS banners or Cormac's floating notification windows. Only one delivery path is used for each alert.",
            maxWidth: 520
        )
        stack.addArrangedSubview(deliveryNote)

        let deliveryDivider = NSBox()
        deliveryDivider.boxType = .separator
        deliveryDivider.translatesAutoresizingMaskIntoConstraints = false
        deliveryDivider.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(deliveryDivider)

        let bannerTitle = NSTextField.cormacLabel("System Banner Permission", style: .titleSmall)
        stack.addArrangedSubview(bannerTitle)

        bannerStatusLabel.maximumNumberOfLines = 0
        bannerStatusLabel.lineBreakMode = .byWordWrapping
        bannerStatusLabel.preferredMaxLayoutWidth = 520
        stack.addArrangedSubview(bannerStatusLabel)

        openSystemSettingsButton.target = self
        openSystemSettingsButton.action = #selector(openSystemNotificationSettings(_:))
        openSystemSettingsButton.bezelStyle = .rounded
        stack.addArrangedSubview(openSystemSettingsButton)

        let dividerTwo = NSBox()
        dividerTwo.boxType = .separator
        dividerTwo.translatesAutoresizingMaskIntoConstraints = false
        dividerTwo.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(dividerTwo)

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

        refreshBannerStatus()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        refreshBannerStatus()
    }

    private func refreshBannerStatus() {
        if AppPreferences.shared.agentNotificationDeliveryMode == .cormacFloatingWindows {
            bannerStatusLabel.stringValue = "System banners are not used while Cormac floating notifications are enabled."
            openSystemSettingsButton.isHidden = true
            return
        }
        Task { @MainActor [weak self] in
            let state = await AgentAttentionCenter.shared.notificationAuthorizationState()
            self?.bannerStatusLabel.stringValue = state.displaySummary
            self?.openSystemSettingsButton.isHidden = (state == .authorized || state == .provisional || state == .unsupported)
        }
    }

    @objc private func openSystemNotificationSettings(_ sender: NSButton) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications")
            ?? URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        if let url {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func hooksCheckboxChanged(_ sender: NSButton) {
        AppPreferences.shared.cliAgentNotificationHooksEnabled = sender.state == .on
        updateAutoInstallEnabled()
    }

    @objc private func autoInstallCheckboxChanged(_ sender: NSButton) {
        AppPreferences.shared.cliAgentNotificationHooksAutoInstall = sender.state == .on
    }

    @objc private func agentBrowserSkillCheckboxChanged(_ sender: NSButton) {
        AppPreferences.shared.agentBrowserSkillAutoInstall = sender.state == .on
    }

    @objc private func deliveryPopupChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let mode = AppPreferences.AgentNotificationDeliveryMode(rawValue: raw) else {
            selectDeliveryMode(AppPreferences.shared.agentNotificationDeliveryMode)
            return
        }
        AppPreferences.shared.agentNotificationDeliveryMode = mode
        refreshBannerStatus()
    }

    private func configureDeliveryPopup() {
        deliveryPopup.removeAllItems()
        for mode in AppPreferences.AgentNotificationDeliveryMode.allCases {
            deliveryPopup.addItem(withTitle: mode.title)
            deliveryPopup.menu?.items.last?.representedObject = mode.rawValue
        }
        deliveryPopup.applyCormacPopupStyle()
        deliveryPopup.translatesAutoresizingMaskIntoConstraints = false
        deliveryPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        deliveryPopup.target = self
        deliveryPopup.action = #selector(deliveryPopupChanged(_:))
        selectDeliveryMode(AppPreferences.shared.agentNotificationDeliveryMode)
    }

    private func selectDeliveryMode(_ mode: AppPreferences.AgentNotificationDeliveryMode) {
        guard let item = deliveryPopup.menu?.items.first(where: {
            ($0.representedObject as? String) == mode.rawValue
        }) else {
            return
        }
        deliveryPopup.select(item)
    }

    private func updateAutoInstallEnabled() {
        let masterOn = AppPreferences.shared.cliAgentNotificationHooksEnabled
        autoInstallCheckbox.isEnabled = masterOn
    }

    private func indentedRow(view: NSView, indent: CGFloat = 18) -> NSStackView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 0
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.widthAnchor.constraint(equalToConstant: indent).isActive = true
        row.addArrangedSubview(spacer)
        row.addArrangedSubview(view)
        return row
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

private final class AgentAlertsSettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}
