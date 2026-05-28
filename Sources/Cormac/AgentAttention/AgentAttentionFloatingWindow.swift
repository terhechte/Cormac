import AppKit
import CormacDesignSystem
import ConversationView
import SwiftUI

@MainActor
final class AgentAttentionFloatingWindowManager {
    static let shared = AgentAttentionFloatingWindowManager()

    private var controllers: [String: AgentAttentionFloatingWindowController] = [:]
    private var preferredWindowSize = NSSize(width: 520, height: 520)

    private init() {}

    func present(_ event: AgentAttentionEvent) {
        guard controllers[event.id] == nil else { return }
        let controller = AgentAttentionFloatingWindowController(event: event)
        controller.onAction = { eventID, actionID, text in
            AgentAttentionCenter.shared.resolve(eventID: eventID, actionID: actionID, text: text)
        }
        controller.onOpen = { eventID in
            AgentAttentionCenter.shared.openNotification(eventID: eventID)
        }
        controller.onDismiss = { eventID in
            AgentAttentionCenter.shared.dismissFloatingWindow(eventID: eventID)
        }
        controller.onResize = { [weak self] size in
            self?.preferredWindowSize = size
        }
        controllers[event.id] = controller
        controller.show(at: frame(forIndex: controllers.count - 1, size: preferredWindowSize))
    }

    func dismiss(eventID: String) {
        guard let controller = controllers.removeValue(forKey: eventID) else { return }
        controller.closeSilently()
        repositionWindows()
    }

    private func repositionWindows() {
        for (index, controller) in controllers.values.enumerated() {
            let size = controller.window?.frame.size ?? preferredWindowSize
            controller.window?.setFrame(frame(forIndex: index, size: size), display: true, animate: true)
        }
    }

    private func frame(forIndex index: Int, size: NSSize) -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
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
    var onOpen: ((String) -> Void)?
    var onDismiss: ((String) -> Void)?
    var onResize: ((NSSize) -> Void)?

    private let event: AgentAttentionEvent
    private var closingSilently = false

    init(event: AgentAttentionEvent) {
        self.event = event
        let panel = AgentAttentionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 520),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView],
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
        panel.minSize = NSSize(width: 420, height: 320)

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

    func windowDidResize(_ notification: Notification) {
        guard let size = window?.frame.size else { return }
        onResize?(size)
    }

    private func makeContentView() -> NSView {
        NSHostingView(
            rootView: AgentAttentionFloatingContentView(
                event: event,
                onAction: { [weak self] eventID, actionID, text in
                    self?.onAction?(eventID, actionID, text)
                },
                onOpen: { [weak self] eventID in
                    self?.onOpen?(eventID)
                },
                onDismiss: { [weak self] eventID in
                    self?.onDismiss?(eventID)
                }
            )
        )
    }
}

private struct AgentAttentionFloatingContentView: View {
    let event: AgentAttentionEvent
    let onAction: (String, String, String?) -> Void
    let onOpen: (String) -> Void
    let onDismiss: (String) -> Void

    @State private var responseText = ""
    @FocusState private var responseFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            titleRow
            promptPanel

            if event.allowsTextResponse == true {
                replyPanel
            }

            actionRow
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: CormacDesign.Color.agentAttentionWindowBackground))
        .task {
            if event.allowsTextResponse == true {
                responseFocused = true
            }
        }
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: CormacDesign.AgentAttention.workspaceTabIconSymbolName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionIcon))
                .frame(width: 22, height: 22)

            Text(event.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionTitleText))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var promptPanel: some View {
        ScrollView {
            MarkdownMessageView(
                text: fullPromptText,
                allowsExternalContent: false,
                projectPath: event.cwd
            )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionTitleText))
                .tint(Color(nsColor: CormacDesign.Color.agentAttentionPrimaryActionBackground))
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: promptHeight, maxHeight: .infinity)
        .scrollIndicators(.hidden)
        .background(Color(nsColor: CormacDesign.Color.agentAttentionPanelBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8.0))
        .overlay(
            RoundedRectangle(cornerRadius: 8.0)
                .stroke(Color(nsColor: CormacDesign.Color.agentAttentionPanelBorder), lineWidth: 1)
        )
    }

    private var replyPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(event.textResponsePlaceholder ?? "Reply:")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionTitleText))

            TextEditor(text: $responseText)
                .font(.system(size: 13))
                .focused($responseFocused)
                .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionTitleText))
                .tint(Color(nsColor: CormacDesign.Color.agentAttentionPrimaryActionBackground))
                .frame(height: 88)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .background(Color(nsColor: CormacDesign.Color.agentAttentionPanelBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8.0))
                .overlay(
                    RoundedRectangle(cornerRadius: 8.0)
                        .stroke(Color(nsColor: CormacDesign.Color.agentAttentionPanelBorder), lineWidth: 1)
                )
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            ForEach(resolvedActions) { action in
                actionButton(action)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func actionButton(_ action: AgentAttentionAction) -> some View {
        switch action.style {
        case .primary:
            Button {
                handleAction(action)
            } label: {
                Text(action.label)
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionPrimaryActionForeground))
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(nsColor: CormacDesign.Color.agentAttentionPrimaryActionBackground))
            .keyboardShortcut(.defaultAction)
        case .destructive:
            Button {
                handleAction(action)
            } label: {
                Text(action.label)
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionDestructiveActionForeground))
            }
            .buttonStyle(.bordered)
            .tint(Color(nsColor: CormacDesign.Color.agentAttentionDestructiveActionBackground))
        case .secondary:
            Button(action.label) {
                handleAction(action)
            }
            .buttonStyle(.bordered)
            .tint(Color(nsColor: CormacDesign.Color.agentAttentionSecondaryText))
        }
    }

    private var promptHeight: CGFloat {
        if event.allowsTextResponse == true {
            return 230
        }
        return event.isActionable ? 310 : 340
    }

    private var resolvedActions: [AgentAttentionAction] {
        let actions = event.actions ?? []
        if !actions.isEmpty {
            if isHookNotificationActionPair {
                return actions.map { action in
                    let lowercasedID = action.id.lowercased()
                    if lowercasedID == "ok" || lowercasedID == "open" {
                        return AgentAttentionAction(id: action.id, label: action.label, style: .secondary)
                    }
                    return action
                }
            }
            return actions
        }
        if event.allowsTextResponse == true {
            return [AgentAttentionAction(id: "submit", label: "Submit", style: .primary)]
        }
        return [
            AgentAttentionAction(id: Self.okActionID, label: "OK", style: .secondary),
            AgentAttentionAction(id: Self.openActionID, label: "Open", style: .secondary),
        ]
    }

    private var fullPromptText: String {
        if !event.isActionable {
            return notificationPromptText
        }
        var parts = [event.message]
        if let detail = event.detail, !detail.isEmpty {
            parts.append(detail)
        }
        if let command = event.command, !command.isEmpty {
            parts.append(command)
        }
        if let folderName = folderNameForDisplay {
            parts.append("Folder: \(folderName)")
        }
        return parts.joined(separator: "\n\n")
    }

    private var notificationPromptText: String {
        let primaryText: String?
        switch event.source {
        case .acp:
            primaryText = event.detail?.nilIfEmpty ?? event.message.nilIfEmpty
        case .hook, .terminal:
            primaryText = event.message.nilIfEmpty ?? event.detail?.nilIfEmpty
        }
        var parts = [
            primaryText ?? fallbackAttentionMessage,
        ]
        if let folderName = folderNameForDisplay {
            parts.append("Folder: \(folderName)")
        }
        return parts.joined(separator: "\n\n")
    }

    private var fallbackAttentionMessage: String {
        if let folderName = folderNameForDisplay {
            return "\(event.agent) in \(folderName) needs your attention."
        }
        return "\(event.agent) needs your attention."
    }

    private var folderNameForDisplay: String? {
        guard let cwd = event.cwd?.nilIfEmpty else { return nil }
        let url = URL(fileURLWithPath: cwd, isDirectory: true)
        let folderName = url.lastPathComponent
        if !folderName.isEmpty { return folderName }
        return cwd == "/" ? "/" : nil
    }

    private func handleAction(_ action: AgentAttentionAction) {
        if shouldOpenAndActivate(actionID: action.id) {
            onOpen(event.id)
            return
        }
        if shouldDismissOnly(actionID: action.id) {
            onDismiss(event.id)
            return
        }

        let text = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
        onAction(event.id, action.id, text.isEmpty ? nil : text)
    }

    private func shouldOpenAndActivate(actionID: String) -> Bool {
        if actionID == Self.openActionID { return true }
        return actionID == "open" && isHookNotificationActionPair
    }

    private func shouldDismissOnly(actionID: String) -> Bool {
        if actionID == Self.okActionID { return true }
        return actionID == "ok" && isHookNotificationActionPair
    }

    private var isHookNotificationActionPair: Bool {
        guard event.source == .hook,
              event.responseFilePath == nil,
              let actions = event.actions,
              actions.count == 2 else {
            return false
        }
        return Set(actions.map { $0.id.lowercased() }) == ["ok", "open"]
    }

    private static let okActionID = "__cormac_ok"
    private static let openActionID = "__cormac_open"
}

private final class AgentAttentionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

#if DEBUG
private enum AgentAttentionFloatingPreviewData {
    static var event: AgentAttentionEvent {
        AgentAttentionEvent(
            id: "preview-test-notification",
            source: .terminal,
            agent: "Cormac Debug",
            eventName: "debug/test_notification",
            kind: .question,
            title: "Command Palette Question",
            message: """
            I wired it through the command router and scheduled it with a 3-second delay so you have time to switch apps.
            """,
            detail: """
            This synthetic `AgentAttentionEvent` uses the same floating-window layout as a live attention notification. The body is rendered through `MarkdownMessageView`, matching the ACP card markdown path.

            Relevant files:

            - `Sources/Cormac/AgentAttention/AgentAttentionFloatingWindow.swift`
            - `Sources/ConversationView/MarkdownMessageView.swift`
            """,
            workspaceID: "preview-workspace",
            entryID: "preview-entry",
            paneID: "preview-pane",
            cwd: FileManager.default.currentDirectoryPath,
            sessionID: "preview-session",
            toolName: "CommandPalette",
            command: """
            ```swift
            AgentAttentionCenter.shared.submit(
                AgentAttentionEvent(
                    source: .terminal,
                    agent: "Cormac Debug",
                    kind: .question,
                    title: "Test Notification: Command Palette",
                    message: conversationExcerpt,
                    detail: richDebugDetails,
                    command: swiftSnippet
                ),
                forceFloatingWindow: true
            )
            ```
            """,
            actions: [
                AgentAttentionAction(id: "looks_good", label: "Looks Good", style: .primary),
                AgentAttentionAction(id: "needs_more", label: "Needs More", style: .secondary),
                AgentAttentionAction(id: "dismiss", label: "Dismiss", style: .destructive),
            ],
            allowsTextResponse: true,
            textResponsePlaceholder: "Optional debug reply:",
            createdAt: Date(timeIntervalSince1970: 1_779_292_800)
        )
    }
}

#Preview("Attention Floating Window") {
    AgentAttentionFloatingContentView(
        event: AgentAttentionFloatingPreviewData.event,
        onAction: { _, _, _ in },
        onOpen: { _ in },
        onDismiss: { _ in }
    )
    .frame(width: 520, height: 520)
    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    .overlay {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .stroke(Color(nsColor: CormacDesign.Color.agentAttentionPanelBorder), lineWidth: 1)
    }
    .shadow(color: Color(nsColor: CormacDesign.Color.composerShadow), radius: 26, y: 12)
    .padding(40)
    .background(Color(nsColor: CormacDesign.Color.appBackground))
    .preferredColorScheme(.dark)
}
#endif

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
