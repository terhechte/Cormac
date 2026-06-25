import ACPModel
import AppKit
import ConversationView
import CormacVimBindings
import CormacWorkspaceUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class ACPAgentContent: NSObject, WorkspaceEntryContent {
    public let rootView = ACPAgentRootView()

    public var onTitleChange: ((String) -> Void)?
    public var onBecomeActive: (() -> Void)?
    public var onSessionIDChange: ((String) -> Void)?
    public var onPermissionRequest: ((ACPAgentPermissionRequest) -> Void)?
    public var onPermissionResolved: ((String) -> Void)?
    public var onAgentResponse: ((ACPAgentResponseAlert) -> Void)?

    private let configuration: ACPAgentEntryConfiguration
    private let workingDirectory: String
    private let session: ACPAgentSessionController
    private let store: ACPConversationStore
    private let mentionCompleter: ConversationPathMentionCompleter
    private var hostingView: NSHostingView<AnyView>?

    private var rows: [ConversationTranscriptRow] = []
    private var lastCoalescedMessage: (role: ConversationRole, id: UUID)?
    private var toolPresentations: [String: ACPToolPresentation] = [:]
    private var actionIDsByToolID: [String: UUID] = [:]
    private var pendingPermissions: [String: ACPAgentPermissionRequest] = [:]
    private var silentlyResolvedPermissionIDs: Set<String> = []
    private var availableModes: [ModeInfo] = []
    private var currentModeID: String?
    private var availableModels: [ModelInfo] = []
    private var availableCommands: [AvailableCommand] = []
    private var configOptions: [SessionConfigOption] = []
    private var busy = false
    private var hasStarted = false
    private var currentSessionID: String?
    private var pendingAgentResponseText = ""

    public init(
        configuration: ACPAgentEntryConfiguration,
        workingDirectory: String,
        isVimBindingsEnabled: Bool = false
    ) {
        self.configuration = configuration
        self.workingDirectory = workingDirectory
        self.mentionCompleter = ConversationPathMentionCompleter(
            baseDirectory: URL(fileURLWithPath: workingDirectory, isDirectory: true)
        )
        self.store = ACPConversationStore(
            state: ConversationViewState(
                surface: .loading,
                composerPlaceholder: "Message \(configuration.client.name)...",
                isComposerVimEnabled: isVimBindingsEnabled,
                selectedModelID: "",
                selectedModelDisplayName: "",
                featuredModelIDs: [],
                overflowModelIDs: [],
                availableReasoningEfforts: [],
                availableWebSearchModes: [],
                memoryMode: .off,
                safetySettings: ConversationSafetySettings(
                    sandboxMode: .workspaceWrite,
                    approvalPolicy: .onRequest,
                    networkAccess: false,
                    webSearch: .off
                ),
                transcriptDetailLevel: .balanced,
                statusMessage: "Starting \(configuration.client.name)...",
                isBusy: false,
                allowsExternalMarkdownContent: false,
                projectPath: workingDirectory,
                isProjectTrusted: true
            )
        )

        var controller: ACPAgentSessionController!
        let eventRelay = ACPAgentEventRelay()
        controller = ACPAgentSessionController(
            configuration: configuration,
            workingDirectory: workingDirectory,
            eventSink: { event in
                Task { @MainActor in
                    eventRelay.handle(event)
                }
            }
        )
        self.session = controller

        super.init()
        eventRelay.owner = self
        setupViews()
        startIfNeeded()
    }

    public var view: NSView { rootView }
    public var title: String { configuration.client.name }
    public var isProcessAlive: Bool { busy }

    public func makeFirstResponder() {
        rootView.window?.makeFirstResponder(rootView)
        store.state.composerFocusRequestID = UUID()
    }

    public func setComposerVimBindingsEnabled(_ enabled: Bool) {
        store.state.isComposerVimEnabled = enabled
    }

    public func containsResponder(_ responder: NSResponder?) -> Bool {
        rootView.containsResponder(responder)
    }

    public func willClose() {
        Task { await session.close() }
    }

    /// Awaitable teardown for app termination: shuts the agent subprocess down
    /// cleanly (closing its session and terminating the process) instead of
    /// letting it be killed abruptly when the app exits. An abrupt kill can
    /// interrupt the agent mid-write to its shared credential store, which is
    /// the suspected cause of being logged out of the CLI on quit.
    public func gracefulShutdown() async {
        await session.close()
    }

    public func viewportDidChange() {}

    public func listPastConversations() async throws -> [ACPAgentPastConversation] {
        try await session.listPastConversations()
    }

    public func resolvePermissionRequest(id: String, optionID: String?) {
        guard pendingPermissions[id] != nil else { return }
        pendingPermissions.removeValue(forKey: id)
        if store.state.pendingApproval?.id == id {
            store.state.pendingApproval = nil
        }
        Task { await session.resolvePermission(id: id, optionID: optionID) }
    }

    public func sendPrompt(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.state.composerText = trimmed
        submitPrompt()
    }

    private func setupViews() {
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        rootView.onActivate = { [weak self] in
            self?.onBecomeActive?()
        }

        let view = ACPAgentConversationContainer(
            store: store,
            actions: makeActions(),
            setAutoAcceptPermissions: { [weak self] enabled in
                self?.setAutoAcceptPermissions(enabled)
            }
        )
            .conversationAdaptiveDesignTokens()
        let hostingView = NSHostingView(rootView: AnyView(view))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: rootView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
        ])
        self.hostingView = hostingView
    }

    private func makeActions() -> ConversationViewActions {
        ConversationViewActions(
            submit: { [weak self] in self?.submitPrompt() },
            composerTextChanged: { [weak self] _ in
                self?.store.state.isMentionAutocompleteActive = false
                self?.store.state.mentionSuggestions = []
                self?.store.state.isSkillAutocompleteActive = false
            },
            retryLoad: { [weak self] in self?.startIfNeeded() },
            attachFiles: { [weak self] in self?.presentAttachmentPicker() },
            insertMemory: { [weak self] in self?.toggleExtensionRail() },
            removeAttachment: { [weak self] id in self?.removeAttachment(id) },
            selectMentionSuggestion: { [weak self] suggestion in self?.selectMentionSuggestion(suggestion) },
            setModel: { [weak self] modelID in self?.setModel(modelID) },
            setCustomModel: { [weak self] modelID in self?.setModel(modelID) },
            setReasoningEffort: { [weak self] effort in self?.setReasoningEffort(effort) },
            setWebSearchMode: { [weak self] mode in self?.setWebSearchMode(mode) },
            setMemoryMode: { [weak self] mode in self?.store.state.memoryMode = mode },
            setSafetySettings: { [weak self] settings in self?.store.state.safetySettings = settings },
            declineApproval: { [weak self] approval in self?.resolveApproval(approval, decision: .decline) },
            approveOnce: { [weak self] approval in self?.resolveApproval(approval, decision: .approveOnce) },
            approveForSession: { [weak self] approval in self?.resolveApproval(approval, decision: .approveForSession) },
            dismissGuardrail: { [weak self] notice in
                if self?.store.state.guardrailNotice?.id == notice.id {
                    self?.store.state.guardrailNotice = nil
                }
            },
            openReviewChanges: { [weak self] in self?.showReviewSummary() },
            acceptReviewChanges: { [weak self] in self?.store.state.reviewChanges.removeAll() },
            revertReviewChanges: { [weak self] in self?.store.state.reviewChanges.removeAll() },
            closeReviewChanges: { [weak self] in self?.store.state.reviewChanges.removeAll() },
            openSkillsAndExtensions: { [weak self] in self?.toggleExtensionRail(forceVisible: true) },
            selectExtensionItem: { [weak self] item in self?.selectExtensionItem(item) },
            toggleExtensionRail: { [weak self] in self?.toggleExtensionRail() },
            revealTranscript: { [weak self] in self?.store.state.isExtensionRailVisible = false }
        )
    }

    private func startIfNeeded() {
        guard !hasStarted else {
            if case .failed = store.state.surface {
                store.state.surface = rows.isEmpty ? .loading : .loaded(rows)
            }
            return
        }
        hasStarted = true
        store.state.surface = rows.isEmpty ? .loading : .loaded(rows)
        Task { await session.start() }
    }

    private func submitPrompt() {
        let text = store.state.composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = store.state.attachments.map {
            ACPAgentPromptAttachment(name: $0.name, path: $0.path, isImage: $0.kind == .image)
        }
        guard !text.isEmpty || !attachments.isEmpty else { return }
        store.state.composerText = ""
        store.state.attachments.removeAll()
        store.state.isMentionAutocompleteActive = false
        store.state.mentionSuggestions = []
        store.state.isSkillAutocompleteActive = false
        Task { await session.send(text, attachments: attachments) }
    }

    private func updateMentionAutocomplete(for text: String) {
        guard let token = ConversationPathMentionCompleter.trailingToken(in: text) else {
            store.state.isMentionAutocompleteActive = false
            store.state.mentionSuggestions = []
            return
        }

        store.state.mentionSuggestions = mentionCompleter.suggestions(for: token.text)
        store.state.isMentionAutocompleteActive = true
    }

    private func selectMentionSuggestion(_ suggestion: ConversationPathMentionSuggestion) {
        guard let token = ConversationPathMentionCompleter.trailingToken(in: store.state.composerText) else {
            updateMentionAutocomplete(for: store.state.composerText)
            return
        }

        let completesDirectory = suggestion.kind == .directory
        let replacement = suggestion.replacementText + (completesDirectory ? "" : " ")
        store.state.composerText.replaceSubrange(token.range, with: replacement)

        if completesDirectory {
            updateMentionAutocomplete(for: store.state.composerText)
        } else {
            addMentionAttachment(for: suggestion)
            store.state.isMentionAutocompleteActive = false
            store.state.mentionSuggestions = []
        }

        store.state.composerFocusRequestID = UUID()
    }

    private func addMentionAttachment(for suggestion: ConversationPathMentionSuggestion) {
        guard !store.state.attachments.contains(where: { $0.path == suggestion.path }) else { return }

        let url = URL(fileURLWithPath: suggestion.path)
        let values = try? url.resourceValues(forKeys: [.contentTypeKey])
        let kind: ConversationAttachment.Kind = values?.contentType?.conforms(to: .image) == true
            ? .image
            : .file

        store.state.attachments.append(
            ConversationAttachment(
                name: suggestion.name,
                path: suggestion.path,
                kind: kind
            )
        )
    }

    private func presentAttachmentPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor in
                self?.addAttachments(panel.urls)
            }
        }
    }

    private func addAttachments(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        var attachments = store.state.attachments
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.contentTypeKey])
            let isImage = values?.contentType?.conforms(to: .image) == true
            attachments.append(
                ConversationAttachment(
                    name: url.lastPathComponent,
                    path: url.path,
                    kind: isImage ? .image : .file
                )
            )
        }
        store.state.attachments = attachments
    }

    private func removeAttachment(_ id: ConversationAttachment.ID) {
        store.state.attachments.removeAll { $0.id == id }
    }

    private func setModel(_ modelID: String) {
        let trimmed = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.state.selectedModelID = trimmed
        store.state.selectedModelDisplayName = displayName(forModelID: trimmed)
        Task { await session.setModel(trimmed) }
    }

    private func setReasoningEffort(_ effort: ConversationReasoningEffort) {
        guard let option = reasoningConfigOption(),
              let value = valueID(in: option, matching: effort.rawValue)
        else {
            store.state.reasoningEffort = effort
            return
        }
        store.state.reasoningEffort = effort
        Task { await session.setConfigOption(id: option.id, value: .select(value)) }
    }

    private func setWebSearchMode(_ mode: ConversationWebSearchMode) {
        guard let option = webSearchConfigOption() else {
            store.state.webSearchMode = mode
            return
        }
        store.state.webSearchMode = mode
        switch option.kind {
        case .boolean:
            Task { await session.setConfigOption(id: option.id, value: .boolean(mode != .off)) }
        case .select:
            if let value = valueID(in: option, matching: mode.rawValue) {
                Task { await session.setConfigOption(id: option.id, value: .select(value)) }
            }
        }
    }

    private func resolveApproval(_ approval: ConversationApprovalRequest, decision: ACPApprovalDecision) {
        guard let permission = pendingPermissions[approval.id] else { return }
        let optionID: String?
        switch decision {
        case .approveOnce:
            optionID = allowOption(in: permission, preferSession: false)?.optionID
        case .approveForSession:
            optionID = allowOption(in: permission, preferSession: true)?.optionID
        case .decline:
            optionID = rejectOption(in: permission)?.optionID
        }
        resolvePermissionRequest(id: approval.id, optionID: optionID)
    }

    private func setAutoAcceptPermissions(_ enabled: Bool) {
        guard store.autoAcceptPermissions != enabled else { return }
        store.autoAcceptPermissions = enabled
        Task { await session.setAutoAcceptPermissions(enabled) }
        if enabled {
            autoAcceptPendingPermissions()
        }
    }

    private func autoAcceptPendingPermissions() {
        for request in pendingPermissions.values {
            autoAcceptPermissionRequest(request)
        }
    }

    private func autoAcceptPermissionRequest(_ request: ACPAgentPermissionRequest) {
        silentlyResolvedPermissionIDs.insert(request.id)
        resolvePermissionRequest(id: request.id, optionID: allowOption(in: request, preferSession: false)?.optionID)
    }

    private func toggleExtensionRail(forceVisible: Bool? = nil) {
        guard !store.state.extensionItems.isEmpty else { return }
        store.state.isExtensionRailVisible = forceVisible ?? !store.state.isExtensionRailVisible
    }

    private func selectExtensionItem(_ item: ConversationExtensionItem) {
        if let modeID = item.id.removingPrefix("mode:") {
            currentModeID = modeID
            refreshExtensionItems()
            Task { await session.setMode(modeID) }
            return
        }
        if let commandName = item.id.removingPrefix("command:") {
            insertCommand(commandName)
            return
        }
        if let configID = item.id.removingPrefix("config:"),
           let option = configOptions.first(where: { $0.id.value == configID }) {
            cycleConfigOption(option)
        }
    }

    private func insertCommand(_ commandName: String) {
        var text = store.state.composerText
        let command = commandName.hasPrefix("/") ? commandName : "/\(commandName)"
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = command + " "
        } else if text.hasSuffix(" ") || text.hasSuffix("\n") {
            text += command + " "
        } else {
            text += " " + command + " "
        }
        store.state.composerText = text
        store.state.isExtensionRailVisible = false
    }

    private func cycleConfigOption(_ option: SessionConfigOption) {
        switch option.kind {
        case .boolean(let boolean):
            Task { await session.setConfigOption(id: option.id, value: .boolean(!boolean.currentValue)) }
        case .select(let select):
            let values = select.options.flattened
            guard !values.isEmpty else { return }
            let currentIndex = values.firstIndex { $0.value.value == select.currentValue.value } ?? -1
            let next = values[(currentIndex + 1) % values.count]
            Task { await session.setConfigOption(id: option.id, value: .select(next.value)) }
        }
    }

    private func showReviewSummary() {
        guard !store.state.reviewChanges.isEmpty else { return }
        let summary = store.state.reviewChanges
            .map { "- \($0.kind): \($0.path)" }
            .joined(separator: "\n")
        appendAction(
            ConversationActionCard(
                method: "turn/diff/updated",
                title: "File changes",
                detail: summary,
                itemType: "fileChange"
            )
        )
        store.state.isExtensionRailVisible = false
    }

    fileprivate func handle(_ event: ACPAgentEvent) {
        switch event {
        case .status(let text):
            store.state.statusMessage = text
        case .userText(let text):
            appendMessage(.user, text)
        case .agentText(let text):
            appendMessage(.assistant, text, coalesces: true)
            recordAgentResponseChunk(text)
        case .thoughtText(let text):
            appendThought(text)
        case .toolCall(let call):
            upsertToolPresentation(ACPToolPresentation(call: call))
        case .toolUpdate(let details):
            mergeToolUpdate(details)
        case .plan(let entries):
            appendAction(
                ConversationActionCard(
                    method: "turn/plan/updated",
                    title: "Plan updated",
                    detail: entries.joined(separator: "\n"),
                    itemType: "plan"
                )
            )
        case .availableCommands(let commands):
            availableCommands = commands
            refreshExtensionItems()
            store.state.statusMessage = nil
        case .modes(let modes):
            availableModes = modes.availableModes
            currentModeID = modes.currentModeId
            refreshExtensionItems()
        case .models(let models):
            availableModels = models.availableModels
            applyModelSelection(models.currentModelId)
        case .configOptions(let options):
            configOptions = options
            applyConfigOptions()
            refreshExtensionItems()
        case .mode(let mode):
            currentModeID = mode
            refreshExtensionItems()
            store.state.statusMessage = "Mode: \(displayName(forModeID: mode))"
        case .model(let model):
            applyModelSelection(model)
        case .agentInfo:
            break
        case .sessionTitle(let title):
            onTitleChange?(title)
            store.state.statusMessage = title
        case .permissionRequest(let request):
            presentPermissionRequest(request)
        case .permissionResolved(let id):
            pendingPermissions.removeValue(forKey: id)
            if store.state.pendingApproval?.id == id {
                store.state.pendingApproval = nil
            }
            onPermissionResolved?(id)
            if silentlyResolvedPermissionIDs.remove(id) != nil {
                return
            }
            appendAction(
                ConversationActionCard(
                    method: "approval/reset",
                    title: "Approval resolved",
                    detail: id,
                    itemID: id,
                    itemType: "approval"
                )
            )
        case .error(let message):
            store.state.surface = rows.isEmpty ? .failed(message) : .loaded(rows)
            appendAction(
                ConversationActionCard(
                    method: "turn/error",
                    title: "Runtime issue",
                    detail: message,
                    itemType: "error"
                )
            )
        case .busy(let isBusy):
            let wasBusy = busy
            busy = isBusy
            store.state.isBusy = isBusy
            if isBusy {
                pendingAgentResponseText = ""
                store.state.statusMessage = "Working..."
            } else if wasBusy {
                emitAgentResponseAlertIfNeeded()
            }
        case .sessionID(let id):
            currentSessionID = id
            onSessionIDChange?(id)
            // The session is now established. Leave the loading spinner even if
            // the transcript is still empty so a ready conversation shows its
            // empty state instead of "Preparing conversation…" forever.
            if case .loading = store.state.surface {
                store.state.surface = .loaded(rows)
            }
        }
    }

    private func recordAgentResponseChunk(_ text: String) {
        guard busy else { return }
        pendingAgentResponseText += text
    }

    private func emitAgentResponseAlertIfNeeded() {
        let text = pendingAgentResponseText.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingAgentResponseText = ""
        guard !text.isEmpty else { return }

        onAgentResponse?(
            ACPAgentResponseAlert(
                agentName: configuration.client.name,
                title: "\(configuration.client.name) replied",
                message: Self.notificationExcerpt(from: text),
                detail: text,
                workingDirectory: workingDirectory,
                sessionID: currentSessionID
            )
        )
    }

    private static func notificationExcerpt(from text: String) -> String {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard collapsed.count > 180 else { return collapsed }
        return String(collapsed.prefix(177)) + "..."
    }

    private func appendMessage(_ role: ConversationRole, _ text: String, coalesces: Bool = false) {
        guard !text.isEmpty else { return }
        if coalesces,
           let lastCoalescedMessage,
           lastCoalescedMessage.role == role,
           let index = rows.firstIndex(where: { $0.id == "message:\(lastCoalescedMessage.id.uuidString)" }),
           case var .message(message) = rows[index] {
            message.text += text
            rows[index] = .message(message)
        } else {
            let message = ConversationMessage(role: role, text: text)
            rows.append(.message(message))
            lastCoalescedMessage = coalesces ? (role, message.id) : nil
        }
        syncRows()
    }

    private func appendThought(_ text: String) {
        guard !text.isEmpty else { return }
        // Coalesce consecutive thought chunks into a single "Thinking" card
        // so the reasoning trace renders as one bubble instead of one per token.
        if case var .action(card) = rows.last,
           card.itemType == "reasoning",
           card.method == "agent/thought" {
            card.detail += text
            rows[rows.count - 1] = .action(card)
            lastCoalescedMessage = nil
            syncRows()
            return
        }
        appendAction(
            ConversationActionCard(
                method: "agent/thought",
                title: "Thinking",
                detail: text,
                itemType: "reasoning"
            )
        )
    }

    private func appendAction(_ action: ConversationActionCard) {
        rows.append(.action(action))
        lastCoalescedMessage = nil
        syncRows()
    }

    private func upsertToolPresentation(_ presentation: ACPToolPresentation) {
        toolPresentations[presentation.id] = presentation
        let actionID = actionIDsByToolID[presentation.id] ?? UUID()
        actionIDsByToolID[presentation.id] = actionID
        let card = presentation.actionCard(id: actionID)
        if let index = rows.firstIndex(where: { $0.id == "action:\(actionID.uuidString)" }) {
            rows[index] = .action(card)
        } else {
            rows.append(.action(card))
        }
        mergeReviewChanges(from: presentation)
        lastCoalescedMessage = nil
        syncRows()
    }

    private func mergeToolUpdate(_ details: ToolCallUpdateDetails) {
        var presentation = toolPresentations[details.toolCallId] ?? ACPToolPresentation(id: details.toolCallId)
        presentation.merge(details)
        upsertToolPresentation(presentation)
    }

    private func mergeReviewChanges(from presentation: ACPToolPresentation) {
        let changes = presentation.fileChanges()
        guard !changes.isEmpty else { return }
        var current = store.state.reviewChanges
        for change in changes {
            current.removeAll { $0.path == change.path }
            current.append(change)
        }
        store.state.reviewChanges = current
    }

    private func syncRows() {
        store.state.surface = .loaded(rows)
    }

    private func presentPermissionRequest(_ request: ACPAgentPermissionRequest) {
        pendingPermissions[request.id] = request
        if store.autoAcceptPermissions {
            autoAcceptPermissionRequest(request)
            return
        }
        onPermissionRequest?(request)
        let allowOnce = allowOption(in: request, preferSession: false)
        let allowSession = allowOption(in: request, preferSession: true)
        store.state.pendingApproval = ConversationApprovalRequest(
            id: request.id,
            kind: approvalKind(for: request),
            title: request.title,
            reason: "The ACP agent is requesting permission.",
            detail: request.detail,
            risk: request.risk,
            cwd: request.cwd,
            command: request.command,
            providerDisplayName: configuration.client.name,
            confirmLabel: allowOnce?.name ?? "Approve Once",
            allowSessionApproval: allowSession != nil && allowSession?.optionID != allowOnce?.optionID
        )
        appendAction(
            ConversationActionCard(
                method: "approval/requested",
                title: request.title,
                detail: request.detail,
                itemID: request.id,
                itemType: "approval"
            )
        )
    }

    private func approvalKind(for request: ACPAgentPermissionRequest) -> ConversationApprovalKind {
        let haystack = ([request.title, request.detail] + request.command).joined(separator: " ").lowercased()
        if haystack.contains("terminal") || haystack.contains("command") || haystack.contains("shell") {
            return .command
        }
        if haystack.contains("write") || haystack.contains("edit") || haystack.contains("file") {
            return .fileChange
        }
        if haystack.contains("network") || haystack.contains("fetch") || haystack.contains("web") {
            return .network
        }
        return .tool
    }

    private func allowOption(in request: ACPAgentPermissionRequest, preferSession: Bool) -> ACPAgentPermissionOption? {
        let allowing = request.options.filter { option in
            let text = "\(option.kind) \(option.name)".lowercased()
            return text.contains("allow")
                || text.contains("approve")
                || text.contains("accept")
                || text.contains("permit")
                || text.contains("continue")
                || text.contains("proceed")
                || text.contains("confirm")
                || text.contains("yes")
                || text.contains("ok")
        }
        guard !allowing.isEmpty else {
            return request.options.first { option in
                !isRejectingOption(option)
            }
        }
        if preferSession {
            return allowing.first { option in
                let text = "\(option.kind) \(option.name)".lowercased()
                return text.contains("always") || text.contains("session") || text.contains("all")
            } ?? allowing.first
        }
        return allowing.first { option in
            let text = "\(option.kind) \(option.name)".lowercased()
            return !text.contains("always") && !text.contains("session")
        } ?? allowing.first
    }

    private func isRejectingOption(_ option: ACPAgentPermissionOption) -> Bool {
        let text = "\(option.kind) \(option.name)".lowercased()
        return text.contains("reject") || text.contains("deny") || text.contains("cancel") || text.contains("no")
    }

    private func rejectOption(in request: ACPAgentPermissionRequest) -> ACPAgentPermissionOption? {
        request.options.first { option in
            isRejectingOption(option)
        }
    }

    private func applyModelSelection(_ modelID: String) {
        store.state.selectedModelID = modelID
        store.state.selectedModelDisplayName = displayName(forModelID: modelID)
        let modelIDs = availableModels.map(\.modelId)
        store.state.featuredModelIDs = Array(modelIDs.prefix(5))
        store.state.overflowModelIDs = Array(modelIDs.dropFirst(5))
    }

    private func applyConfigOptions() {
        if let option = reasoningConfigOption(),
           case .select(let select) = option.kind {
            let efforts = select.options.flattened.compactMap { ConversationReasoningEffort(rawValue: normalized($0.value.value)) }
            store.state.availableReasoningEfforts = efforts
            if let current = ConversationReasoningEffort(rawValue: normalized(select.currentValue.value)) {
                store.state.reasoningEffort = current
            }
        } else {
            store.state.availableReasoningEfforts = []
        }

        if let option = webSearchConfigOption() {
            switch option.kind {
            case .boolean(let boolean):
                store.state.availableWebSearchModes = [.standard, .off]
                store.state.webSearchMode = boolean.currentValue ? .standard : .off
            case .select(let select):
                let modes = select.options.flattened.compactMap { ConversationWebSearchMode(rawValue: normalized($0.value.value)) }
                store.state.availableWebSearchModes = modes
                if let current = ConversationWebSearchMode(rawValue: normalized(select.currentValue.value)) {
                    store.state.webSearchMode = current
                }
            }
        } else {
            store.state.availableWebSearchModes = []
            store.state.webSearchMode = .off
        }
    }

    private func refreshExtensionItems() {
        var items: [ConversationExtensionItem] = []
        for mode in availableModes {
            let selected = mode.id == currentModeID
            items.append(
                ConversationExtensionItem(
                    id: "mode:\(mode.id)",
                    title: mode.name,
                    subtitle: selected ? "Current mode" : mode.description,
                    symbolName: selected ? "checkmark.circle.fill" : "arrow.left.arrow.right",
                    isSelected: selected
                )
            )
        }
        for option in configOptions {
            items.append(
                ConversationExtensionItem(
                    id: "config:\(option.id.value)",
                    title: option.name,
                    subtitle: option.subtitle,
                    symbolName: option.symbolName
                )
            )
        }
        for command in availableCommands {
            items.append(
                ConversationExtensionItem(
                    id: "command:\(command.name)",
                    title: command.name.hasPrefix("/") ? command.name : "/\(command.name)",
                    subtitle: command.description,
                    symbolName: "command"
                )
            )
        }
        store.state.extensionItems = items
        if items.isEmpty {
            store.state.isExtensionRailVisible = false
        }
    }

    private func reasoningConfigOption() -> SessionConfigOption? {
        configOptions.first { option in
            let text = "\(option.id.value) \(option.name)".lowercased()
            return text.contains("reasoning") || text.contains("effort")
        }
    }

    private func webSearchConfigOption() -> SessionConfigOption? {
        configOptions.first { option in
            let text = "\(option.id.value) \(option.name)".lowercased()
            return text.contains("web") || text.contains("search")
        }
    }

    private func valueID(in option: SessionConfigOption, matching rawValue: String) -> SessionConfigValueId? {
        guard case .select(let select) = option.kind else { return nil }
        let normalizedRawValue = normalized(rawValue)
        return select.options.flattened.first { candidate in
            normalized(candidate.value.value) == normalizedRawValue || normalized(candidate.name) == normalizedRawValue
        }?.value
    }

    private func displayName(forModeID modeID: String) -> String {
        availableModes.first { $0.id == modeID }?.name ?? modeID
    }

    private func displayName(forModelID modelID: String) -> String {
        availableModels.first { $0.modelId == modelID }?.name ?? modelID
    }

    private func normalized(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "[^a-z0-9-]", with: "", options: .regularExpression)
    }
}

extension ACPAgentContent: VimCommandHandling {
    public var vimCapabilities: VimCapabilities {
        [
            .primaryInput,
            .activation,
        ]
    }

    public func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .focusPrimaryInput, .activate:
            makeFirstResponder()
            return .handled
        default:
            return .ignored
        }
    }

    public func vimModeDidChange(to mode: VimMode) {
        if mode == .insert {
            makeFirstResponder()
        }
    }
}

@MainActor
private final class ACPAgentEventRelay {
    weak var owner: ACPAgentContent?

    func handle(_ event: ACPAgentEvent) {
        owner?.handle(event)
    }
}

@MainActor
public final class ACPAgentRootView: NSView {
    var onActivate: (() -> Void)?

    public override var acceptsFirstResponder: Bool { true }

    public func containsResponder(_ responder: NSResponder?) -> Bool {
        var view = responder as? NSView
        while let current = view {
            if current === self { return true }
            view = current.superview
        }
        return false
    }

    public override func becomeFirstResponder() -> Bool {
        onActivate?()
        return true
    }

    public override func mouseDown(with event: NSEvent) {
        onActivate?()
        super.mouseDown(with: event)
    }
}

@MainActor
private final class ACPConversationStore: ObservableObject {
    @Published var state: ConversationViewState
    @Published var autoAcceptPermissions = false

    init(state: ConversationViewState) {
        self.state = state
    }
}

private struct ACPAgentConversationContainer: View {
    @ObservedObject var store: ACPConversationStore
    let actions: ConversationViewActions
    let setAutoAcceptPermissions: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ConversationView(state: $store.state, actions: actions)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            autoAcceptFooter
        }
    }

    private var autoAcceptFooter: some View {
        HStack(spacing: 8) {
            Toggle("Auto-accept permissions", isOn: autoAcceptBinding)
                .toggleStyle(.checkbox)
                .font(.caption)
                .help("Silently approve ACP permission requests while enabled.")

            Text("Silently approves ACP permission requests while enabled.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
        }
    }

    private var autoAcceptBinding: Binding<Bool> {
        Binding(
            get: { store.autoAcceptPermissions },
            set: { setAutoAcceptPermissions($0) }
        )
    }
}

private enum ACPApprovalDecision {
    case approveOnce
    case approveForSession
    case decline
}

private struct ACPToolPresentation {
    var id: String
    var title: String
    var kind: ToolKind?
    var status: ToolStatus?
    var content: [ToolCallContent]
    var locations: [ToolLocation]?
    var rawInput: AnyCodable?
    var rawOutput: AnyCodable?

    init(id: String) {
        self.id = id
        self.title = "Tool call"
        self.kind = nil
        self.status = nil
        self.content = []
        self.locations = nil
        self.rawInput = nil
        self.rawOutput = nil
    }

    init(call: ToolCallUpdate) {
        self.id = call.toolCallId
        self.title = call.title ?? call.kind?.rawValue ?? "Tool call"
        self.kind = call.kind
        self.status = call.status
        self.content = call.content
        self.locations = call.locations
        self.rawInput = call.rawInput
        self.rawOutput = call.rawOutput
    }

    mutating func merge(_ details: ToolCallUpdateDetails) {
        if let title = details.title { self.title = title }
        if let kind = details.kind { self.kind = kind }
        if let status = details.status { self.status = status }
        if let content = details.content { self.content = content }
        if let locations = details.locations { self.locations = locations }
        if let rawInput = details.rawInput { self.rawInput = rawInput }
        if let rawOutput = details.rawOutput { self.rawOutput = rawOutput }
    }

    func actionCard(id actionID: UUID) -> ConversationActionCard {
        ConversationActionCard(
            id: actionID,
            method: method,
            title: title,
            detail: detail,
            itemID: id,
            itemType: itemType
        )
    }

    func fileChanges() -> [ConversationFileChange] {
        content.compactMap { block in
            guard case .diff(let diff) = block else { return nil }
            return ConversationFileChange(
                path: diff.path,
                kind: kind?.rawValue ?? "modified",
                diff: diff.preview
            )
        }
    }

    private var method: String {
        if status?.rawValue == "failed" { return "turn/error" }
        switch kind {
        case .plan:
            return "turn/plan/updated"
        case .edit, .delete, .move:
            return "turn/diff/updated"
        case .execute:
            return "command/execution"
        default:
            return "tool/call"
        }
    }

    private var itemType: String {
        switch kind {
        case .execute:
            return "commandExecution"
        case .edit, .delete, .move:
            return "fileChange"
        case .read, .search:
            return "fileRead"
        case .fetch:
            return "webSearch"
        case .think:
            return "reasoning"
        default:
            return "toolCall"
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let status {
            parts.append("Status: \(status.rawValue)")
        }
        if let kind {
            parts.append("Kind: \(kind.rawValue)")
        }
        if let locations, !locations.isEmpty {
            parts.append(
                locations.map { location in
                    if let path = location.path, let line = location.line {
                        return "\(path):\(line)"
                    }
                    return location.path ?? "unknown location"
                }
                .joined(separator: "\n")
            )
        }
        let contentText = content.compactMap(\.displayText).joined(separator: "\n")
        if !contentText.isEmpty {
            parts.append(contentText)
        }
        if let rawInput {
            parts.append("Input:\n\(String(describing: rawInput.value))")
        }
        if let rawOutput {
            parts.append("Output:\n\(String(describing: rawOutput.value))")
        }
        return parts.joined(separator: "\n\n")
    }
}

private extension ToolCallDiff {
    var preview: String {
        var text = "--- \(path)\n+++ \(path)\n"
        if let oldText {
            text += "- \(oldText)\n"
        }
        text += "+ \(newText)"
        return text
    }
}

private extension SessionConfigOption {
    var subtitle: String? {
        switch kind {
        case .boolean(let boolean):
            return boolean.currentValue ? "On" : "Off"
        case .select(let select):
            return select.options.flattened.first { $0.value.value == select.currentValue.value }?.name
                ?? select.currentValue.value
        }
    }

    var symbolName: String {
        switch kind {
        case .boolean:
            return "switch.2"
        case .select:
            return "slider.horizontal.3"
        }
    }
}

private extension SessionConfigSelectOptions {
    var flattened: [SessionConfigSelectOption] {
        switch self {
        case .ungrouped(let options):
            return options
        case .grouped(let groups):
            return groups.flatMap(\.options)
        }
    }
}

private extension String {
    func removingPrefix(_ prefix: String) -> String? {
        guard hasPrefix(prefix) else { return nil }
        return String(dropFirst(prefix.count))
    }
}
