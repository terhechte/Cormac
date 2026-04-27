import AppKit
import CormacDesignSystem

@MainActor
final class AgentAttentionFloatingWindowManager {
    static let shared = AgentAttentionFloatingWindowManager()

    private var controllers: [String: AgentAttentionFloatingWindowController] = [:]

    private init() {}

    func present(_ event: AgentAttentionEvent) {
        guard controllers[event.id] == nil else { return }
        let controller = AgentAttentionFloatingWindowController(event: event)
        controller.onAction = { eventID, actionID, text in
            AgentAttentionCenter.shared.resolve(eventID: eventID, actionID: actionID, text: text)
        }
        controller.onDismiss = { eventID in
            AgentAttentionCenter.shared.dismissFloatingWindow(eventID: eventID)
        }
        controllers[event.id] = controller
        controller.show(at: frame(forIndex: controllers.count - 1))
    }

    func dismiss(eventID: String) {
        guard let controller = controllers.removeValue(forKey: eventID) else { return }
        controller.closeSilently()
        repositionWindows()
    }

    private func repositionWindows() {
        for (index, controller) in controllers.values.enumerated() {
            controller.window?.setFrame(frame(forIndex: index), display: true, animate: true)
        }
    }

    private func frame(forIndex index: Int) -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: 520, height: 520)
        let margin: CGFloat = 18
        let stagger: CGFloat = 18
        return NSRect(
            x: visible.maxX - size.width - margin - CGFloat(index) * stagger,
            y: visible.maxY - size.height - margin - CGFloat(index) * stagger,
            width: size.width,
            height: size.height
        )
    }
}

@MainActor
private final class AgentAttentionFloatingWindowController: NSWindowController, NSWindowDelegate {
    var onAction: ((String, String, String?) -> Void)?
    var onDismiss: ((String) -> Void)?

    private let event: AgentAttentionEvent
    private let textView = NSTextView()
    private var closingSilently = false

    init(event: AgentAttentionEvent) {
        self.event = event
        let panel = AgentAttentionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 520),
            styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = event.title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovableByWindowBackground = true

        super.init(window: panel)
        panel.delegate = self
        panel.contentView = makeContentView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(at frame: NSRect) {
        window?.setFrame(frame, display: false)
        window?.orderFrontRegardless()
        if event.allowsTextResponse == true {
            window?.makeFirstResponder(textView)
        }
    }

    func closeSilently() {
        closingSilently = true
        close()
    }

    func windowWillClose(_ notification: Notification) {
        if !closingSilently {
            onDismiss?(event.id)
        }
    }

    private func makeContentView() -> NSView {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let titleRow = NSStackView()
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 8

        let icon = NSImageView()
        icon.image = NSImage(
            systemSymbolName: CormacDesign.AgentAttention.workspaceTabIconSymbolName,
            accessibilityDescription: nil
        )
        icon.contentTintColor = CormacDesign.Color.agentAttentionIcon
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 18).isActive = true
        titleRow.addArrangedSubview(icon)

        let title = NSTextField.cormacLabel(event.title, style: .titleSmall)
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byWordWrapping
        titleRow.addArrangedSubview(title)
        stack.addArrangedSubview(titleRow)

        let meta = NSTextField.cormacLabel(event.agent, style: .caption, color: .secondaryLabelColor)
        stack.addArrangedSubview(meta)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: event.allowsTextResponse == true ? 230 : 310).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 480).isActive = true

        let promptView = NSTextView()
        promptView.isEditable = false
        promptView.isSelectable = true
        promptView.drawsBackground = false
        promptView.textContainerInset = NSSize(width: 10, height: 10)
        promptView.font = .systemFont(ofSize: 12.5)
        promptView.string = fullPromptText()
        scroll.documentView = promptView
        stack.addArrangedSubview(scroll)

        if event.allowsTextResponse == true {
            let promptLabel = NSTextField.cormacLabel(
                event.textResponsePlaceholder ?? "Reply:",
                style: .captionMedium
            )
            stack.addArrangedSubview(promptLabel)

            let responseScroll = NSScrollView()
            responseScroll.hasVerticalScroller = true
            responseScroll.borderType = .bezelBorder
            responseScroll.translatesAutoresizingMaskIntoConstraints = false
            responseScroll.widthAnchor.constraint(equalToConstant: 480).isActive = true
            responseScroll.heightAnchor.constraint(equalToConstant: 88).isActive = true
            textView.font = .systemFont(ofSize: 13)
            textView.textContainerInset = NSSize(width: 8, height: 8)
            responseScroll.documentView = textView
            stack.addArrangedSubview(responseScroll)
        }

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 8
        buttons.setHuggingPriority(.required, for: .vertical)
        stack.addArrangedSubview(buttons)

        let actions = event.actions ?? []
        if actions.isEmpty, event.allowsTextResponse == true {
            buttons.addArrangedSubview(makeButton(action: AgentAttentionAction(id: "submit", label: "Submit", style: .primary)))
        } else {
            for action in actions {
                buttons.addArrangedSubview(makeButton(action: action))
            }
        }

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -18),
        ])

        return root
    }

    private func makeButton(action: AgentAttentionAction) -> NSButton {
        let button = AgentActionButton(title: action.label, target: self, action: #selector(actionButtonPressed(_:)))
        button.actionID = action.id
        button.bezelStyle = action.style == .primary ? .rounded : .texturedRounded
        button.contentTintColor = action.style == .destructive ? .systemRed : nil
        button.keyEquivalent = action.style == .primary ? "\r" : ""
        return button
    }

    private func fullPromptText() -> String {
        var parts = [event.message]
        if let detail = event.detail, !detail.isEmpty {
            parts.append(detail)
        }
        if let command = event.command, !command.isEmpty {
            parts.append(command)
        }
        if let cwd = event.cwd, !cwd.isEmpty {
            parts.append("cwd: \(cwd)")
        }
        return parts.joined(separator: "\n\n")
    }

    @objc private func actionButtonPressed(_ sender: AgentActionButton) {
        let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        onAction?(event.id, sender.actionID ?? "submit", text.isEmpty ? nil : text)
    }
}

private final class AgentAttentionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class AgentActionButton: NSButton {
    var actionID: String?
}
