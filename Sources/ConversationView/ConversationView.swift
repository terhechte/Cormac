import AppKit
import CormacDesignSystem
import SwiftUI
import UniformTypeIdentifiers
import VikerKit

public struct ConversationView: View {
    @Binding private var state: ConversationViewState
    private let actions: ConversationViewActions

    @Environment(\.conversationDesignTokens) private var tokens
    @State private var composerFocusRequestID: UUID?
    @State private var isDropTargeted = false
    @State private var guardrailDetails: ConversationGuardrailNotice?

    public init(state: Binding<ConversationViewState>, actions: ConversationViewActions = ConversationViewActions()) {
        _state = state
        self.actions = actions
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !state.isProjectTrusted {
                ProjectTrustBanner {
                    if let notice = state.guardrailNotice {
                        actions.openGuardrailSettings(notice)
                    }
                }
                .padding(.horizontal, tokens.spacing.medium)
                .padding(.top, tokens.spacing.small)
            }

            conversationSurface
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 8) {
                if let approval = state.pendingApproval {
                    InlineApprovalRequestView(
                        request: approval,
                        isDecisionInProgress: state.isBusy,
                        actions: actions
                    )
                    .padding(.horizontal, tokens.spacing.medium)
                    .padding(.vertical, tokens.spacing.small)
                } else {
                    composerSurface
                }

                if let notice = state.guardrailNotice, state.pendingApproval == nil {
                    GuardrailNoticeBanner(
                        notice: notice,
                        onDetails: { guardrailDetails = notice },
                        onOpenSettings: { actions.openGuardrailSettings(notice) },
                        onDismiss: { actions.dismissGuardrail(notice) }
                    )
                    .padding(.horizontal, tokens.spacing.medium)
                }

                if let status = state.statusMessage?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, tokens.spacing.medium)
                }
            }
        }
        .navigationTitle("")
        .background(Color(conversationHex: tokens.palette.backgroundHex))
        .sheet(item: $guardrailDetails) { notice in
            GuardrailDetailsSheet(
                notice: notice,
                onOpenSettings: { actions.openGuardrailSettings(notice) }
            )
        }
        .onAppear {
            if state.composerFocusRequestID != nil {
                focusComposer()
            }
        }
        .onChange(of: state.composerFocusRequestID) { _, _ in
            focusComposer()
        }
    }

    @ViewBuilder
    private var conversationSurface: some View {
        switch state.surface {
        case .idle:
            conversationWithExtensionRail {
                ConversationEmptyStateView()
            }
        case .loading:
            conversationWithExtensionRail {
                ConversationLoadingStateView(title: "Preparing conversation...")
            }
        case let .failed(message):
            conversationWithExtensionRail {
                ConversationErrorStateView(message: message, retry: actions.retryLoad)
            }
        case let .loaded(rows) where rows.isEmpty:
            conversationWithExtensionRail {
                ConversationEmptyStateView()
            }
        case let .loaded(rows):
            conversationWithExtensionRail {
                ScrollViewReader { proxy in
                    List(rows, id: \.id) { row in
                        transcriptRow(row)
                            .padding(.vertical, tokens.spacing.small)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(
                                EdgeInsets(
                                    top: 0,
                                    leading: tokens.spacing.medium,
                                    bottom: 0,
                                    trailing: tokens.spacing.medium
                                )
                            )
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onAppear {
                        scrollToBottom(rows: rows, proxy: proxy, animated: false)
                    }
                    .onChange(of: rows) { _, newRows in
                        scrollToBottom(rows: newRows, proxy: proxy, animated: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func transcriptRow(_ row: ConversationTranscriptRow) -> some View {
        switch row {
        case let .message(message):
            MessageRow(
                message: message,
                allowsExternalMarkdownContent: state.allowsExternalMarkdownContent,
                projectPath: state.projectPath
            )
        case let .action(card):
            if state.transcriptDetailLevel == .detailed {
                ActionCardRow(card: card)
            } else {
                InlineActionNoticeRow(card: card)
            }
        case let .liveActivity(activity):
            LiveTurnActivityRow(activity: activity, detailLevel: state.transcriptDetailLevel)
        case let .turnSummary(summary):
            TurnSummaryRow(summary: summary, detailLevel: state.transcriptDetailLevel)
        }
    }

    @ViewBuilder
    private func conversationWithExtensionRail(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        if state.isExtensionRailVisible || !state.extensionItems.isEmpty {
            GeometryReader { proxy in
                HStack(alignment: .top, spacing: tokens.spacing.small) {
                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)

                    if state.isExtensionRailVisible {
                        ExtensionRailView(
                            items: state.extensionItems,
                            canReviewChanges: !state.reviewChanges.isEmpty,
                            onSelect: actions.selectExtensionItem,
                            onReviewChanges: actions.openReviewChanges,
                            onRevealTranscript: actions.revealTranscript,
                            onClose: actions.toggleExtensionRail
                        )
                        .frame(width: min(304, max(56, proxy.size.width * 0.30)))
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: tokens.transitionDuration), value: state.isExtensionRailVisible)
            }
        } else {
            content()
        }
    }

    private var composerSurface: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !state.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(state.attachments) { attachment in
                            attachmentChip(attachment)
                        }
                    }
                    .padding(.top, 2)
                }
            }

            HStack(alignment: .center, spacing: 10) {
                ConversationComposerTextInput(
                    text: $state.composerText,
                    placeholder: state.composerPlaceholder,
                    fontSize: tokens.typography.bodySize + 1,
                    vimEnabled: state.isComposerVimEnabled,
                    focusRequestID: composerFocusRequestID,
                    onSubmit: actions.submit
                )
                    .frame(minHeight: 34)
                    .onChange(of: state.composerText) { _, newText in
                        actions.composerTextChanged(newText)
                    }
                    .accessibilityLabel("Message input")

                if state.memoryMode != .off {
                    composerIconButton(
                        systemImage: "brain",
                        accessibilityLabel: "Insert memory snippet",
                        help: "Insert memory snippet",
                        action: actions.insertMemory
                    )
                }

                composerIconButton(
                    systemImage: "paperclip",
                    accessibilityLabel: "Attach files or images",
                    help: "Attach files or images",
                    action: actions.attachFiles
                )

                if !state.extensionItems.isEmpty {
                    composerIconButton(
                        systemImage: "square.grid.2x2",
                        accessibilityLabel: "Open skills and extensions",
                        help: "Skills and extensions",
                        action: actions.openSkillsAndExtensions
                    )
                }

                Button(action: actions.submit) {
                    ZStack {
                        Circle()
                            .fill(canSubmit ? Color.primary.opacity(0.88) : Color.primary.opacity(0.08))
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(canSubmit ? Color.white.opacity(0.96) : Color.primary.opacity(0.4))
                            .offset(y: -0.5)
                    }
                    .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send message")
                .help("Send")
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(!canSubmit)
            }

            if state.isMentionAutocompleteActive {
                mentionAutocompleteList
            } else if state.isSkillAutocompleteActive {
                skillAutocompleteList
            }

            if state.hasVisibleComposerControls {
                ComposerControlBar(state: $state, actions: actions)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(conversationHex: tokens.palette.panelHex).opacity(0.95))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color(conversationHex: tokens.palette.accentHex), lineWidth: 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(conversationHex: tokens.palette.accentHex).opacity(0.08))
                    )
            }
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { _ in
            actions.attachFiles()
            return true
        }
        .padding(.horizontal, tokens.spacing.medium)
        .padding(.vertical, tokens.spacing.small)
    }

    private func focusComposer() {
        composerFocusRequestID = UUID()
    }

    private var canSubmit: Bool {
        !state.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.isBusy
    }

    private func attachmentChip(_ attachment: ConversationAttachment) -> some View {
        HStack(spacing: 6) {
            Image(systemName: attachment.kind == .image ? "photo" : "doc")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(attachment.name)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Button {
                actions.removeAttachment(attachment.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(attachment.name)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(tokens.hairlineOpacity)))
        .help(attachment.path)
    }

    private func composerIconButton(systemImage: String, accessibilityLabel: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .help(help)
    }

    private var mentionAutocompleteList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Files")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            if state.mentionSuggestions.isEmpty {
                Text("No matching files")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(state.mentionSuggestions) { suggestion in
                            Button {
                                actions.selectMentionSuggestion(suggestion)
                                focusComposer()
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: suggestion.kind == .directory ? "folder" : "doc")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 14, height: 14)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(suggestion.name)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(suggestion.displayPath)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Insert file \(suggestion.name)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 180)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
        )
    }

    private var skillAutocompleteList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Skills")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            if state.skillSuggestions.isEmpty {
                Text("No matching skills")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(state.skillSuggestions) { skill in
                            Button {
                                actions.selectSkillSuggestion(skill)
                                focusComposer()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("$\(skill.name)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(skill.description)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Insert skill \(skill.name)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 180)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
        )
    }

    private func scrollToBottom(rows: [ConversationTranscriptRow], proxy: ScrollViewProxy, animated: Bool) {
        guard let lastID = rows.last?.id else { return }
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: tokens.transitionDuration)) {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(lastID, anchor: .bottom)
            }
        }
    }
}

private struct ComposerControlBar: View {
    @Binding var state: ConversationViewState
    let actions: ConversationViewActions

    @Environment(\.conversationDesignTokens) private var tokens
    @State private var isCustomModelSheetVisible = false
    @State private var customModelDraft = ""
    @State private var isControlPopoverVisible = false
    @State private var isExecutionPermissionsPanelVisible = false
    @State private var executionDraft = ConversationSafetySettings()

    var body: some View {
        HStack(spacing: 8) {
            if showsControlPopover {
                controlsPopoverButton
            }

            if showsModelPicker {
                Menu {
                    if state.runtimeDefaultModelDisplayName != nil {
                        Button {
                            actions.setModel("")
                        } label: {
                            menuOptionLabel(
                                title: "Runtime default",
                                subtitle: state.runtimeDefaultModelDisplayName,
                                isSelected: state.selectedModelID.isEmpty,
                                leadingSymbol: "gearshape.2"
                            )
                        }
                        if !state.featuredModelIDs.isEmpty || !state.overflowModelIDs.isEmpty {
                            Divider()
                        }
                    }

                    ForEach(state.featuredModelIDs, id: \.self) { modelID in
                        Button {
                            actions.setModel(modelID)
                        } label: {
                            menuOptionLabel(
                                title: modelID,
                                isSelected: state.selectedModelID.caseInsensitiveCompare(modelID) == .orderedSame,
                                leadingSymbol: "circle.grid.2x2"
                            )
                        }
                    }

                    if !state.overflowModelIDs.isEmpty {
                        Divider()
                        Menu("More...") {
                            ForEach(state.overflowModelIDs, id: \.self) { modelID in
                                Button {
                                    actions.setModel(modelID)
                                } label: {
                                    menuOptionLabel(
                                        title: modelID,
                                        isSelected: state.selectedModelID.caseInsensitiveCompare(modelID) == .orderedSame,
                                        leadingSymbol: "circle.grid.2x2"
                                    )
                                }
                            }
                        }
                    }

                    Divider()
                    Button("Custom...") {
                        customModelDraft = state.selectedModelID
                        isCustomModelSheetVisible = true
                    }
                } label: {
                    controlChip(value: state.selectedModelDisplayName, minWidth: 148)
                }
                .menuStyle(.borderlessButton)
                .accessibilityLabel("Model")
                .accessibilityValue(state.selectedModelDisplayName)
            }

            if !state.availableReasoningEfforts.isEmpty {
                Menu {
                    ForEach(state.availableReasoningEfforts, id: \.self) { effort in
                        Button {
                            actions.setReasoningEffort(effort)
                        } label: {
                            menuOptionLabel(
                                title: effort.title,
                                isSelected: effort == state.reasoningEffort,
                                leadingSymbol: "brain"
                            )
                        }
                    }
                } label: {
                    controlChip(value: state.reasoningEffort.title, minWidth: 118)
                }
                .menuStyle(.borderlessButton)
                .accessibilityLabel("Reasoning")
                .accessibilityValue(state.reasoningEffort.title)
            }

            Spacer()
        }
        .sheet(isPresented: $isCustomModelSheetVisible) {
            CustomModelSheet(
                modelID: $customModelDraft,
                onCancel: { isCustomModelSheetVisible = false },
                onSave: {
                    actions.setCustomModel(customModelDraft)
                    isCustomModelSheetVisible = false
                }
            )
        }
        .onAppear {
            executionDraft = state.safetySettings
        }
        .onChange(of: state.safetySettings) { _, newValue in
            executionDraft = newValue
        }
    }

    private var showsModelPicker: Bool {
        state.runtimeDefaultModelDisplayName != nil
            || !state.featuredModelIDs.isEmpty
            || !state.overflowModelIDs.isEmpty
            || !state.selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showsControlPopover: Bool {
        !state.availableWebSearchModes.isEmpty || state.memoryMode != .off
    }

    private var controlsPopoverButton: some View {
        Button {
            isControlPopoverVisible = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More turn controls")
        .accessibilityHint("Opens web, memory, and execution controls for this thread.")
        .help("More turn controls")
        .popover(isPresented: $isControlPopoverVisible, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Thread Controls")
                    .font(.headline)

                if !state.availableWebSearchModes.isEmpty {
                    Picker(
                        "Web search",
                        selection: Binding(
                            get: { state.webSearchMode },
                            set: { actions.setWebSearchMode($0) }
                        )
                    ) {
                        ForEach(state.availableWebSearchModes, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                }

                if state.memoryMode != .off {
                    Picker(
                        "Memory mode",
                        selection: Binding(
                            get: { state.memoryMode },
                            set: { actions.setMemoryMode($0) }
                        )
                    ) {
                        ForEach(ConversationMemoryMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Button {
                    executionDraft = state.safetySettings
                    isExecutionPermissionsPanelVisible = true
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Execution & Permissions")
                                .font(.subheadline)
                            Text(executionSummaryText(state.safetySettings))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .popover(isPresented: $isExecutionPermissionsPanelVisible, arrowEdge: .trailing) {
                    executionPermissionsPanel
                }
            }
            .padding(14)
            .frame(minWidth: 312)
        }
    }

    private var executionPermissionsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Execution & Permissions")
                .font(.headline)

            Picker("Sandbox mode", selection: $executionDraft.sandboxMode) {
                ForEach(ConversationSandboxMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: executionDraft.sandboxMode) { _, newValue in
                executionDraft.networkAccess = clampedNetworkAccess(for: newValue, networkAccess: executionDraft.networkAccess)
                actions.setSafetySettings(executionDraft)
            }

            Picker("Approval policy", selection: $executionDraft.approvalPolicy) {
                ForEach(ConversationApprovalPolicy.allCases, id: \.self) { policy in
                    Text(policy.title).tag(policy)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: executionDraft.approvalPolicy) { _, _ in
                actions.setSafetySettings(executionDraft)
            }

            Toggle("Allow network access in workspace-write", isOn: $executionDraft.networkAccess)
                .disabled(executionDraft.sandboxMode != .workspaceWrite)
                .onChange(of: executionDraft.networkAccess) { _, _ in
                    executionDraft.networkAccess = clampedNetworkAccess(
                        for: executionDraft.sandboxMode,
                        networkAccess: executionDraft.networkAccess
                    )
                    actions.setSafetySettings(executionDraft)
                }
        }
        .padding(14)
        .frame(minWidth: 336)
    }

    private func controlChip(value: String, minWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
            Spacer(minLength: 2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minWidth: minWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(conversationHex: tokens.palette.panelHex).opacity(0.94))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
        )
    }

    private func menuOptionLabel(title: String, subtitle: String? = nil, isSelected: Bool, leadingSymbol: String? = nil) -> some View {
        HStack(spacing: 10) {
            if let leadingSymbol {
                Image(systemName: leadingSymbol)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .frame(minHeight: 22, alignment: .leading)
    }

    private func executionSummaryText(_ settings: ConversationSafetySettings) -> String {
        "\(settings.sandboxMode.title), \(settings.approvalPolicy.title), \(settings.networkAccess ? "network on" : "network off")"
    }
}

private extension ConversationViewState {
    var hasVisibleComposerControls: Bool {
        runtimeDefaultModelDisplayName != nil
            || !featuredModelIDs.isEmpty
            || !overflowModelIDs.isEmpty
            || !selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !availableReasoningEfforts.isEmpty
            || !availableWebSearchModes.isEmpty
            || memoryMode != .off
    }
}

private func clampedNetworkAccess(for sandboxMode: ConversationSandboxMode, networkAccess: Bool) -> Bool {
    sandboxMode == .workspaceWrite ? networkAccess : false
}

private struct ConversationComposerTextInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let vimEnabled: Bool
    let focusRequestID: UUID?
    let onSubmit: () -> Void

    func makeNSView(context: Context) -> ConversationComposerTextInputView {
        let view = ConversationComposerTextInputView()
        view.onTextChange = { text = $0 }
        return view
    }

    func updateNSView(_ view: ConversationComposerTextInputView, context: Context) {
        view.onTextChange = { text = $0 }
        view.configure(
            text: text,
            placeholder: placeholder,
            font: .systemFont(ofSize: fontSize),
            vimEnabled: vimEnabled,
            onSubmit: onSubmit
        )
        view.focusIfNeeded(requestID: focusRequestID)
    }
}

private final class ConversationComposerTextInputView: NSView, NSTextViewDelegate {
    let textView = ConversationComposerTextView()
    private let placeholderLabel = NSTextField(labelWithString: "")
    private var lastFocusRequestID: UUID?
    private var measuredWidth: CGFloat = 0

    var onTextChange: ((String) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        window?.makeFirstResponder(textView) ?? false
    }

    override var intrinsicContentSize: NSSize {
        let width = max(bounds.width, 120)
        textView.textContainer?.containerSize = NSSize(
            width: width,
            height: CGFloat.greatestFiniteMagnitude
        )
        if let layoutManager = textView.layoutManager,
           let textContainer = textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
            let usedHeight = layoutManager.usedRect(for: textContainer).height
            let height = ceil(usedHeight + textView.textContainerInset.height * 2)
            return NSSize(width: NSView.noIntrinsicMetric, height: min(max(34, height), 126))
        }
        return NSSize(width: NSView.noIntrinsicMetric, height: 34)
    }

    override func layout() {
        super.layout()
        if abs(bounds.width - measuredWidth) > 0.5 {
            measuredWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    func configure(text: String, placeholder: String, font: NSFont, vimEnabled: Bool, onSubmit: @escaping () -> Void) {
        textView.submit = onSubmit
        textView.isVimBindingsEnabled = vimEnabled
        textView.font = font
        placeholderLabel.font = font
        placeholderLabel.stringValue = placeholder
        if textView.string != text {
            textView.string = text
            textView.syncVimEditorTextIfNeeded()
            updatePlaceholderVisibility()
            invalidateIntrinsicContentSize()
        }
    }

    func focusIfNeeded(requestID: UUID?) {
        guard let requestID, requestID != lastFocusRequestID else { return }
        lastFocusRequestID = requestID
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.textView.prepareForFocusedEditing()
            self.window?.makeFirstResponder(self.textView)
        }
    }

    func textDidChange(_ notification: Notification) {
        textView.syncVimEditorTextIfNeeded()
        updatePlaceholderVisibility()
        invalidateIntrinsicContentSize()
        onTextChange?(textView.string)
    }

    private func setup() {
        textView.delegate = self
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.textContainerInset = NSSize(width: 0, height: 7)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        textView.translatesAutoresizingMaskIntoConstraints = false

        placeholderLabel.textColor = .placeholderTextColor
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(textView)
        addSubview(placeholderLabel)

        NSLayoutConstraint.activate([
            textView.leadingAnchor.constraint(equalTo: leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor),
            textView.topAnchor.constraint(equalTo: topAnchor),
            textView.bottomAnchor.constraint(equalTo: bottomAnchor),

            placeholderLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            placeholderLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
        ])

        updatePlaceholderVisibility()
    }

    private func updatePlaceholderVisibility() {
        placeholderLabel.isHidden = !textView.string.isEmpty
    }
}

private final class ConversationComposerTextView: NSTextView {
    var submit: (() -> Void)?

    var isVimBindingsEnabled = false {
        didSet {
            guard isVimBindingsEnabled != oldValue else { return }
            if isVimBindingsEnabled {
                resetVimEditor(text: string)
                enterVimInsertModeIfNeeded()
            } else {
                vimEditor = nil
            }
        }
    }

    private var vimEditor: VikerEditor?
    private var isApplyingVimSnapshot = false

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn {
            if event.modifierFlags.contains(.shift) {
                if isVimBindingsEnabled {
                    _ = processVimKey(event)
                } else {
                    insertNewlineIgnoringFieldEditor(self)
                }
                return
            }
            if event.modifierFlags.intersection([.control, .option]).isEmpty {
                submit?()
                return
            }
        }

        if event.modifierFlags.intersection([.command]).contains(.command) {
            super.keyDown(with: event)
            return
        }

        if isVimBindingsEnabled, processVimKey(event) {
            return
        }

        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        guard isVimBindingsEnabled,
              let text = NSPasteboard.general.string(forType: .string),
              !text.isEmpty else {
            super.paste(sender)
            return
        }
        syncVimEditorFromTextView()
        do {
            _ = try vimEditor?.inputText(text: text)
            applyVimSnapshot()
        } catch {
            super.paste(sender)
        }
    }

    func syncVimEditorTextIfNeeded() {
        guard isVimBindingsEnabled, !isApplyingVimSnapshot else { return }
        syncVimEditorFromTextView()
    }

    func prepareForFocusedEditing() {
        guard isVimBindingsEnabled else { return }
        syncVimEditorFromTextView()
        enterVimInsertModeIfNeeded()
    }

    private func processVimKey(_ event: NSEvent) -> Bool {
        syncVimEditorFromTextView()

        if isVimModeToggle(event) {
            processVimModeToggle()
            return true
        }

        guard let keyEvent = Self.vikerKeyEvent(from: event) else { return false }
        do {
            _ = try vimEditor?.processKey(event: keyEvent)
            applyVimSnapshot()
        } catch {
            return false
        }
        return true
    }

    private func syncVimEditorFromTextView() {
        if vimEditor == nil {
            resetVimEditor(text: string)
        }
        guard let vimEditor else { return }
        do {
            if (try? vimEditor.text()) != string {
                try vimEditor.setText(text: string)
            }
            let position = Self.position(in: string, forUTF16Offset: selectedRange().location)
            _ = try vimEditor.setCursor(row: position.row, column: position.column)
        } catch {
            resetVimEditor(text: string)
        }
    }

    private func resetVimEditor(text: String) {
        vimEditor = VikerEditor.fromText(text: text)
    }

    private func enterVimInsertModeIfNeeded() {
        guard let vimEditor,
              let snapshot = try? vimEditor.snapshot(),
              snapshot.mode != .insert,
              snapshot.mode != .replace else {
            return
        }
        if snapshot.mode != .normal {
            let escape = VikerKeyEvent(key: .escape, text: nil, ctrl: false, alt: false)
            _ = try? vimEditor.processKey(event: escape)
        }
        let insert = VikerKeyEvent(key: .character, text: "i", ctrl: false, alt: false)
        _ = try? vimEditor.processKey(event: insert)
        applyVimSnapshot()
    }

    private func processVimModeToggle() {
        guard let mode = try? vimEditor?.snapshot().mode else { return }
        switch mode {
        case .insert, .replace:
            let escape = VikerKeyEvent(key: .escape, text: nil, ctrl: false, alt: false)
            _ = try? vimEditor?.processKey(event: escape)
        case .normal:
            let insert = VikerKeyEvent(key: .character, text: "i", ctrl: false, alt: false)
            _ = try? vimEditor?.processKey(event: insert)
        default:
            let escape = VikerKeyEvent(key: .escape, text: nil, ctrl: false, alt: false)
            _ = try? vimEditor?.processKey(event: escape)
            let insert = VikerKeyEvent(key: .character, text: "i", ctrl: false, alt: false)
            _ = try? vimEditor?.processKey(event: insert)
        }
        applyVimSnapshot()
    }

    private func applyVimSnapshot() {
        guard let snapshot = try? vimEditor?.snapshot() else { return }
        isApplyingVimSnapshot = true
        if string != snapshot.text {
            string = snapshot.text
        }
        setSelectedRange(Self.selectedRange(in: snapshot.text, snapshot: snapshot))
        isApplyingVimSnapshot = false
        didChangeText()
    }

    private func isVimModeToggle(_ event: NSEvent) -> Bool {
        let relevantModifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        return relevantModifiers == [.control]
            && (event.charactersIgnoringModifiers == ";" || event.keyCode == 41)
    }

    private static func vikerKeyEvent(from event: NSEvent) -> VikerKeyEvent? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let ctrl = flags.contains(.control)
        let alt = flags.contains(.option)
        let shift = flags.contains(.shift)

        let key: VikerKey
        let text: String?

        switch event.keyCode {
        case 36, 76:
            key = .enter
            text = nil
        case 48:
            key = shift ? .backtab : .tab
            text = nil
        case 51:
            key = .backspace
            text = nil
        case 53:
            key = .escape
            text = nil
        case 123:
            key = .left
            text = nil
        case 124:
            key = .right
            text = nil
        case 125:
            key = .down
            text = nil
        case 126:
            key = .up
            text = nil
        default:
            let characters = (ctrl || alt) ? event.charactersIgnoringModifiers : event.characters
            guard let characters, !characters.isEmpty else { return nil }
            key = .character
            text = characters
        }

        return VikerKeyEvent(key: key, text: text, ctrl: ctrl, alt: alt)
    }

    private static func position(in text: String, forUTF16Offset offset: Int) -> VikerPosition {
        var row: UInt64 = 0
        var column: UInt64 = 0
        var currentOffset = 0

        for character in text {
            guard currentOffset < offset else { break }
            currentOffset += String(character).utf16.count
            if character == "\n" {
                row += 1
                column = 0
            } else {
                column += 1
            }
        }

        return VikerPosition(row: row, column: column)
    }

    private static func selectedRange(in text: String, snapshot: VikerSnapshot) -> NSRange {
        let cursorOffset = utf16Offset(in: text, row: snapshot.cursor.row, column: snapshot.cursor.column)
        guard let anchor = snapshot.visualAnchor else {
            return NSRange(location: cursorOffset, length: 0)
        }

        let anchorOffset = utf16Offset(in: text, row: anchor.row, column: anchor.column)
        let lower = min(anchorOffset, cursorOffset)
        let upper = max(anchorOffset, cursorOffset)
        return NSRange(location: lower, length: upper - lower)
    }

    private static func utf16Offset(in text: String, row targetRow: UInt64, column targetColumn: UInt64) -> Int {
        var row: UInt64 = 0
        var column: UInt64 = 0
        var offset = 0

        for character in text {
            if row == targetRow && column >= targetColumn {
                return offset
            }

            offset += String(character).utf16.count
            if character == "\n" {
                row += 1
                column = 0
                if row > targetRow {
                    return offset
                }
            } else {
                column += 1
            }
        }

        return offset
    }
}

private struct CustomModelSheet: View {
    @Binding var modelID: String
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom Model")
                .font(.title3.weight(.semibold))
            TextField("Model ID", text: $modelID)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .disabled(modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 420)
    }
}

private struct ProjectTrustBanner: View {
    let onSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Untrusted project")
                    .font(.caption.weight(.semibold))
                Text("External markdown content is blocked and stricter runtime approvals should be used.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Settings", action: onSettings)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35))
        )
    }
}

private struct ExtensionRailView: View {
    let items: [ConversationExtensionItem]
    let canReviewChanges: Bool
    let onSelect: (ConversationExtensionItem) -> Void
    let onReviewChanges: () -> Void
    let onRevealTranscript: () -> Void
    let onClose: () -> Void

    @Environment(\.conversationDesignTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Extensions")
                    .font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close extension panel")
            }

            if items.isEmpty {
                Text("No active skill or extension UI.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(items) { item in
                            Button {
                                onSelect(item)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: item.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        if let subtitle = item.subtitle {
                                            Text(subtitle)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(item.isSelected ? 0.12 : 0.04))
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open \(item.title)")
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            Button(action: onReviewChanges) {
                Label("Review changes", systemImage: "doc.text.magnifyingglass")
            }
            .disabled(!canReviewChanges)

            Button(action: onRevealTranscript) {
                Label("Reveal transcript", systemImage: "doc.text")
            }
        }
        .buttonStyle(.plain)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(conversationHex: tokens.palette.panelHex).opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Extension panel")
    }
}
