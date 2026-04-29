import CormacDesignSystem
import SwiftUI

private enum ConversationPreviewData {
    static let actions: [ConversationActionCard] = [
        ConversationActionCard(
            method: "agent/thought",
            title: "Reasoning",
            detail: "Reviewed the workspace model and identified where the empty-state branch should preserve user intent.",
            itemType: "reasoning"
        ),
        ConversationActionCard(
            method: "shell/exec",
            title: "Ran swift test",
            detail: "$ swift test\n22 tests passed in 0.02s",
            itemType: "command"
        ),
        ConversationActionCard(
            method: "turn/diff/updated",
            title: "Updated files",
            detail: "Sources/Cormac/App/WorkspaceWindowController.swift\nSources/ConversationView/ConversationUIPreviews.swift",
            itemType: "fileChange"
        ),
    ]

    static let rows: [ConversationTranscriptRow] = [
        .message(ConversationMessage(role: .system, text: "Session restored from /Users/terhechte/Developer/Swift/Cormac")),
        .message(ConversationMessage(role: .user, text: "Please evaluate the implementation and flag inconsistencies.")),
        .action(actions[0]),
        .liveActivity(ConversationLiveActivity(
            userPreview: "Evaluate implementation",
            assistantPreview: "Inspecting state persistence and overlay handling.",
            latestActionTitle: "Checking code paths",
            actions: actions,
            milestoneCounts: ConversationMilestoneCounts(reasoning: 2, commandExecution: 1, warnings: 1),
            commandOutputPreview: ConversationCommandOutputPreview(
                lines: [
                    .init(level: .info, text: "[0/1] Planning build"),
                    .init(level: .info, text: "Build complete!"),
                    .init(level: .warning, text: "README still describes single-surface mode"),
                ],
                totalLineCount: 58,
                isTruncated: true
            )
        )),
        .message(ConversationMessage(
            role: .assistant,
            text: """
            I found two behavioral issues:

            - empty workspace state is not restored on launch
            - overlay shortcut protection can be bypassed by the global shortcut monitor

            The build and test suite pass.
            """
        )),
        .turnSummary(ConversationTurnSummary(
            actions: actions,
            hiddenActionCount: 4,
            milestoneCounts: ConversationMilestoneCounts(reasoning: 3, commandExecution: 2, warnings: 1),
            isFailure: false,
            duration: 92
        )),
    ]

    static let approval = ConversationApprovalRequest(
        kind: .command,
        title: "Run build command?",
        reason: "The agent wants to verify that previews compile.",
        detail: "swift build",
        risk: "This reads source files and writes build artifacts under .build.",
        cwd: "/Users/terhechte/Developer/Swift/Cormac",
        command: ["swift", "build"],
        providerDisplayName: "Codex",
        confirmLabel: "Run build"
    )

    static let guardrail = ConversationGuardrailNotice(
        title: "Workspace trust required",
        message: "External links and executable suggestions are limited until this project is trusted.",
        remediationSteps: ["Review the repository root.", "Enable trusted workspace mode from settings."],
        tone: .warning
    )

    static let changes: [ConversationFileChange] = [
        ConversationFileChange(path: "Sources/ConversationView/ConversationUIPreviews.swift", kind: "added", diff: "+ #Preview(\"Conversation - Full\")"),
        ConversationFileChange(path: "Sources/Cormac/CardTypePreviews.swift", kind: "added", diff: "+ EntryContainerView preview shells"),
    ]

    static func fullState() -> ConversationViewState {
        ConversationViewState(
            surface: .loaded(rows),
            composerText: "Tighten the empty-state restore behavior and add a regression test.",
            attachments: [
                ConversationAttachment(name: "AGENT.md", path: "/Users/terhechte/Developer/Swift/Cormac/AGENT.md"),
                ConversationAttachment(name: "wireframe.png", path: "/tmp/wireframe.png", kind: .image),
            ],
            skillSuggestions: [
                ConversationSkill(id: "swift", name: "Swift", description: "Swift implementation guidance"),
                ConversationSkill(id: "review", name: "Review", description: "Find implementation risks"),
            ],
            selectedModelID: "gpt-5.2",
            selectedModelDisplayName: "GPT-5.2",
            runtimeDefaultModelDisplayName: "Runtime default",
            featuredModelIDs: ["gpt-5.2", "gpt-5.4", "gpt-5.4-mini"],
            overflowModelIDs: ["custom-model"],
            reasoningEffort: .high,
            webSearchMode: .off,
            memoryMode: .automatic,
            safetySettings: ConversationSafetySettings(sandboxMode: .workspaceWrite, approvalPolicy: .onRequest, networkAccess: false, webSearch: .off),
            reviewChanges: changes,
            pendingModReview: ConversationModReview(reason: "Preview generated changes", changes: changes),
            extensionItems: [
                ConversationExtensionItem(id: "plan", title: "Plan", subtitle: "3 steps", symbolName: "checklist", isSelected: true),
                ConversationExtensionItem(id: "files", title: "Files", subtitle: "2 changed", symbolName: "doc.text"),
                ConversationExtensionItem(id: "runtime", title: "Runtime", subtitle: "SwiftPM", symbolName: "terminal"),
            ],
            isExtensionRailVisible: true,
            transcriptDetailLevel: .detailed,
            statusMessage: "Ready for manual visual tuning",
            isBusy: false,
            allowsExternalMarkdownContent: false,
            projectPath: "/Users/terhechte/Developer/Swift/Cormac",
            isProjectTrusted: true
        )
    }
}

private struct StatefulConversationPreview: View {
    @State private var state: ConversationViewState

    init(_ state: ConversationViewState) {
        _state = State(initialValue: state)
    }

    var body: some View {
        ConversationView(state: $state, actions: ConversationViewActions())
            .conversationAdaptiveDesignTokens()
    }
}

private struct ConversationElementCatalog: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Conversation UI Design System")
                    .font(.title2.weight(.semibold))

                previewGroup("Surface States") {
                    HStack(spacing: 14) {
                        panel("Idle") { ConversationEmptyStateView() }
                        panel("Loading") { ConversationLoadingStateView(title: "Preparing conversation...") }
                        panel("Error") { ConversationErrorStateView(message: "The agent runtime is unavailable.", retry: {}) }
                    }
                }

                previewGroup("Rows") {
                    MessageRow(
                        message: ConversationMessage(role: .user, text: "Can you make the cards easier to scan?"),
                        allowsExternalMarkdownContent: false,
                        projectPath: nil
                    )
                    MessageRow(
                        message: ConversationMessage(role: .assistant, text: "**Yes.** I would tighten spacing, reduce border contrast, and keep activity metadata secondary."),
                        allowsExternalMarkdownContent: false,
                        projectPath: nil
                    )
                    ActionCardRow(card: ConversationPreviewData.actions[1])
                    InlineActionNoticeRow(card: ConversationPreviewData.actions[2])
                    LiveTurnActivityRow(
                        activity: ConversationLiveActivity(
                            latestActionTitle: "Editing previews",
                            actions: ConversationPreviewData.actions,
                            milestoneCounts: ConversationMilestoneCounts(reasoning: 1, commandExecution: 2, warnings: 1),
                            commandOutputPreview: ConversationCommandOutputPreview(lines: [
                                .init(level: .info, text: "swift build"),
                                .init(level: .info, text: "Build complete"),
                            ])
                        ),
                        detailLevel: .detailed
                    )
                    TurnSummaryRow(
                        summary: ConversationTurnSummary(
                            actions: ConversationPreviewData.actions,
                            hiddenActionCount: 2,
                            milestoneCounts: ConversationMilestoneCounts(reasoning: 2, commandExecution: 1),
                            duration: 37
                        ),
                        detailLevel: .detailed
                    )
                }

                previewGroup("Approval + Safety") {
                    InlineApprovalRequestView(
                        request: ConversationPreviewData.approval,
                        isDecisionInProgress: false,
                        actions: ConversationViewActions()
                    )
                    GuardrailNoticeBanner(
                        notice: ConversationPreviewData.guardrail,
                        onDetails: {},
                        onOpenSettings: {},
                        onDismiss: {}
                    )
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .conversationAdaptiveDesignTokens()
        .background(Color(conversationHex: ConversationDesignTokens.systemDark.palette.backgroundHex))
    }

    private func previewGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            content()
                .frame(width: 220, height: 150)
                .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

#Preview("Conversation - Full") {
    StatefulConversationPreview(ConversationPreviewData.fullState())
        .frame(width: 980, height: 760)
        .preferredColorScheme(.dark)
}

#Preview("Conversation - Elements") {
    ConversationElementCatalog()
        .frame(width: 920, height: 900)
        .preferredColorScheme(.dark)
}

#Preview("Conversation - Pending Approval") {
    StatefulConversationPreview({
        var state = ConversationPreviewData.fullState()
        state.pendingApproval = ConversationPreviewData.approval
        state.statusMessage = "Waiting for approval"
        state.isBusy = false
        return state
    }())
    .frame(width: 840, height: 660)
    .preferredColorScheme(.dark)
}

