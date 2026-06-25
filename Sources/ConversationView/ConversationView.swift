import AppKit
import CormacDesignSystem
import SwiftUI
import UniformTypeIdentifiers

public struct ConversationView: View {
    @Binding private var state: ConversationViewState
    private let actions: ConversationViewActions

    @Environment(\.conversationDesignTokens) private var tokens
    @State private var composerFocusRequestID: UUID?
    @State private var isComposerExpanded = false
    @State private var isDropTargeted = false
    @State private var guardrailDetails: ConversationGuardrailNotice?
    @State private var isScrolledToBottom = true
    @State private var transcriptViewportHeight: CGFloat = 0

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
                transcriptScrollView(rows: rows)
            }
        }
    }

    @ViewBuilder
    private func transcriptScrollView(rows: [ConversationTranscriptRow]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows, id: \.id) { row in
                        transcriptRow(row)
                            .id(row.id)
                            .padding(.vertical, tokens.spacing.small)
                            .padding(.horizontal, tokens.spacing.medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .background(
                    GeometryReader { contentProxy in
                        Color.clear.preference(
                            key: TranscriptBottomOffsetKey.self,
                            value: contentProxy.frame(in: .named(transcriptScrollSpace)).maxY
                        )
                    }
                )
            }
            .coordinateSpace(name: transcriptScrollSpace)
            .scrollContentBackground(.hidden)
            .background(
                GeometryReader { viewportProxy in
                    Color.clear
                        .onAppear { transcriptViewportHeight = viewportProxy.size.height }
                        .onChange(of: viewportProxy.size.height) { _, newValue in
                            transcriptViewportHeight = newValue
                        }
                }
            )
            .onPreferenceChange(TranscriptBottomOffsetKey.self) { contentMaxY in
                // contentMaxY is the bottom edge of the content within the viewport's
                // coordinate space. At the very bottom it equals the viewport height.
                isScrolledToBottom = contentMaxY <= transcriptViewportHeight + 40
            }
            .overlay(alignment: .bottomTrailing) {
                if !isScrolledToBottom {
                    scrollToBottomButton {
                        scrollToBottom(rows: rows, proxy: proxy, animated: true)
                    }
                    .padding(.trailing, tokens.spacing.medium)
                    .padding(.bottom, tokens.spacing.small)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
            .animation(.easeOut(duration: tokens.transitionDuration), value: isScrolledToBottom)
            .onAppear {
                scrollToBottom(rows: rows, proxy: proxy, animated: false)
            }
            .onChange(of: rows) { _, newRows in
                guard isScrolledToBottom else { return }
                scrollToBottom(rows: newRows, proxy: proxy, animated: true)
            }
        }
    }

    private func scrollToBottomButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.primary.opacity(0.85))
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(Color(conversationHex: tokens.palette.panelHex).opacity(0.98))
                )
                .overlay(
                    Circle().strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
                )
                .shadow(color: Color.black.opacity(0.18), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Scroll to bottom")
        .help("Scroll to latest")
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
        VStack(alignment: .leading, spacing: 8) {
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

            ConversationComposerTextInput(
                text: $state.composerText,
                placeholder: state.composerPlaceholder,
                fontSize: tokens.typography.bodySize + 1,
                vimEnabled: state.isComposerVimEnabled,
                maximumHeight: composerInputMaxHeight,
                workspaceRootURL: composerWorkspaceRootURL,
                extensionItems: state.extensionItems,
                skills: state.skillSuggestions,
                focusRequestID: composerFocusRequestID,
                onExtensionSelected: actions.selectExtensionItem,
                onSubmit: actions.submit
            )
                .frame(
                    maxWidth: .infinity,
                    minHeight: composerInputMaxHeight,
                    idealHeight: composerInputMaxHeight,
                    maxHeight: composerInputMaxHeight,
                    alignment: .top
                )
                .onChange(of: state.composerText) { _, newText in
                    actions.composerTextChanged(newText)
                }
                .accessibilityLabel("Message input")

            if state.isMentionAutocompleteActive {
                mentionAutocompleteList
            } else if state.isSkillAutocompleteActive {
                skillAutocompleteList
            }

            ComposerControlBar(state: $state, actions: actions) {
                composerActionButtons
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

    private var composerInputMaxHeight: CGFloat {
        isComposerExpanded ? 260 : 72
    }

    private var composerExpansionSymbol: String {
        isComposerExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
    }

    private var composerExpansionLabel: String {
        isComposerExpanded ? "Shrink composer" : "Expand composer"
    }

    private var composerWorkspaceRootURL: URL? {
        guard let projectPath = state.projectPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !projectPath.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: projectPath, isDirectory: true)
    }

    private var composerActionButtons: some View {
        HStack(spacing: 8) {
            if state.memoryMode != .off {
                composerIconButton(
                    systemImage: "brain",
                    accessibilityLabel: "Insert memory snippet",
                    help: "Insert memory snippet",
                    action: actions.insertMemory
                )
            }

            composerIconButton(
                systemImage: composerExpansionSymbol,
                accessibilityLabel: composerExpansionLabel,
                help: composerExpansionLabel
            ) {
                withAnimation(.easeInOut(duration: tokens.transitionDuration)) {
                    isComposerExpanded.toggle()
                }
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

private let transcriptScrollSpace = "conversation.transcript.scroll"

private struct TranscriptBottomOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ComposerControlBar<TrailingContent: View>: View {
    @Binding var state: ConversationViewState
    let actions: ConversationViewActions
    let trailingContent: TrailingContent

    @Environment(\.conversationDesignTokens) private var tokens
    @State private var isCustomModelSheetVisible = false
    @State private var customModelDraft = ""
    @State private var isControlPopoverVisible = false
    @State private var isExecutionPermissionsPanelVisible = false
    @State private var executionDraft = ConversationSafetySettings()

    init(
        state: Binding<ConversationViewState>,
        actions: ConversationViewActions,
        @ViewBuilder trailingContent: () -> TrailingContent
    ) {
        _state = state
        self.actions = actions
        self.trailingContent = trailingContent()
    }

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

            trailingContent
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

private func clampedNetworkAccess(for sandboxMode: ConversationSandboxMode, networkAccess: Bool) -> Bool {
    sandboxMode == .workspaceWrite ? networkAccess : false
}

#if DEBUG
private struct ConversationComposerInputPreview: View {
    @Environment(\.conversationDesignTokens) private var tokens
    @State private var state = ConversationViewState(
        composerPlaceholder: "Message your agent...",
        isComposerVimEnabled: true,
        skillSuggestions: [
            ConversationSkill(id: "swift", name: "Swift", description: "Swift implementation guidance"),
            ConversationSkill(id: "review", name: "Review", description: "Find implementation risks"),
            ConversationSkill(id: "docs", name: "Docs", description: "Draft or update documentation"),
        ],
        selectedModelID: "gpt-5.5",
        selectedModelDisplayName: "GPT-5.5 (xhigh)",
        runtimeDefaultModelDisplayName: "GPT-5.5 (xhigh)",
        featuredModelIDs: ["gpt-5.5", "gpt-5.5-mini"],
        overflowModelIDs: ["local-preview"],
        reasoningEffort: .xhigh,
        availableReasoningEfforts: [.medium, .high, .xhigh],
        webSearchMode: .off,
        availableWebSearchModes: [],
        memoryMode: .off,
        extensionItems: [
            ConversationExtensionItem(id: "command:/init", title: "/init", subtitle: "Create project instructions", symbolName: "wand.and.stars"),
            ConversationExtensionItem(id: "command:/compact", title: "/compact", subtitle: "Summarize conversation context", symbolName: "arrow.down.doc"),
            ConversationExtensionItem(id: "command:/review", title: "/review", subtitle: "Review current changes", symbolName: "checklist"),
            ConversationExtensionItem(id: "mode:plan", title: "Plan mode", subtitle: "Ask before editing", symbolName: "list.bullet.rectangle"),
            ConversationExtensionItem(id: "config:sandbox", title: "Sandbox settings", subtitle: "Execution permissions", symbolName: "lock.shield"),
        ],
        projectPath: "/Users/terhechte/Developer/Swift/Cormac",
        isProjectTrusted: true
    )
    @State private var isExpanded = false
    @FocusState private var isPreviewEditorFocused: Bool

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            composerSurface
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(conversationHex: tokens.palette.backgroundHex))
        .conversationAdaptiveDesignTokens()
        .onAppear {
            state.projectPath = workspaceRootURL.path
            isPreviewEditorFocused = true
        }
    }

    private var composerSurface: some View {
        VStack(alignment: .leading, spacing: 8) {
            previewTextInput

            ComposerControlBar(state: $state, actions: previewActions) {
                previewActionButtons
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
        }
    }

    private var inputMaxHeight: CGFloat {
        isExpanded ? 260 : 72
    }

    private var canSubmit: Bool {
        !state.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var previewTextInput: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $state.composerText)
                .font(.system(size: tokens.typography.bodySize + 1))
                .foregroundStyle(.primary)
                .scrollContentBackground(.hidden)
                .focused($isPreviewEditorFocused)
                .padding(.horizontal, 2)
                .padding(.vertical, 0)

            if state.composerText.isEmpty {
                Text(state.composerPlaceholder)
                    .font(.system(size: tokens.typography.bodySize + 1))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: inputMaxHeight,
            idealHeight: inputMaxHeight,
            maxHeight: inputMaxHeight,
            alignment: .top
        )
        .accessibilityLabel("Preview message input")
    }

    private var previewActions: ConversationViewActions {
        ConversationViewActions(
            submit: submit,
            setModel: { modelID in
                state.selectedModelID = modelID
                state.selectedModelDisplayName = modelID.isEmpty
                    ? state.runtimeDefaultModelDisplayName ?? "Runtime default"
                    : modelID
            },
            setCustomModel: { modelID in
                state.selectedModelID = modelID
                state.selectedModelDisplayName = modelID
                if !state.overflowModelIDs.contains(modelID) {
                    state.overflowModelIDs.append(modelID)
                }
            },
            setReasoningEffort: { effort in
                state.reasoningEffort = effort
            },
            openSkillsAndExtensions: {
                state.isExtensionRailVisible.toggle()
            },
            selectExtensionItem: selectExtension
        )
    }

    private var previewActionButtons: some View {
        HStack(spacing: 8) {
            previewIconButton(
                systemImage: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                accessibilityLabel: isExpanded ? "Shrink composer" : "Expand composer",
                action: { isExpanded.toggle() }
            )

            previewIconButton(
                systemImage: "paperclip",
                accessibilityLabel: "Attach files or images",
                action: {}
            )

            previewIconButton(
                systemImage: "square.grid.2x2",
                accessibilityLabel: "Open skills and extensions",
                action: previewActions.openSkillsAndExtensions
            )

            Button(action: submit) {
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
            .disabled(!canSubmit)
        }
    }

    private var workspaceRootURL: URL {
        let cormacURL = URL(fileURLWithPath: "/Users/terhechte/Developer/Swift/Cormac", isDirectory: true)
        if FileManager.default.fileExists(atPath: cormacURL.appendingPathComponent("Package.swift").path) {
            return cormacURL
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    }

    private func previewIconButton(systemImage: String, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .help(accessibilityLabel)
    }

    private func selectExtension(_ selectedItem: ConversationExtensionItem) {
        state.extensionItems = state.extensionItems.map { item in
            var updated = item
            updated.isSelected = item.id == selectedItem.id
            return updated
        }
    }

    private func submit() {
        guard canSubmit else { return }
        state.composerText = ""
        isPreviewEditorFocused = true
    }
}

#Preview("Conversation Composer Input") {
    ConversationComposerInputPreview()
        .frame(width: 760, height: 240)
        .preferredColorScheme(.dark)
}
#endif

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
