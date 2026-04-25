import CormacDesignSystem
import SwiftUI

public struct ApprovalRequestSheet: View {
    private let request: ConversationApprovalRequest
    private let isDecisionInProgress: Bool
    private let actions: ConversationViewActions

    public init(
        request: ConversationApprovalRequest,
        isDecisionInProgress: Bool = false,
        actions: ConversationViewActions = ConversationViewActions()
    ) {
        self.request = request
        self.isDecisionInProgress = isDecisionInProgress
        self.actions = actions
    }

    public var body: some View {
        ApprovalRequestDialogContent(
            request: request,
            isInline: false,
            isDecisionInProgress: isDecisionInProgress,
            actions: actions
        )
        .padding(18)
        .frame(minWidth: 620, minHeight: 360)
    }
}

struct InlineApprovalRequestView: View {
    let request: ConversationApprovalRequest
    let isDecisionInProgress: Bool
    let actions: ConversationViewActions

    @Environment(\.conversationDesignTokens) private var tokens

    var body: some View {
        ApprovalRequestDialogContent(
            request: request,
            isInline: true,
            isDecisionInProgress: isDecisionInProgress,
            actions: actions
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Color(conversationHex: tokens.palette.panelHex).opacity(0.95),
            in: RoundedRectangle(cornerRadius: tokens.radius.large, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: tokens.radius.large, style: .continuous)
                .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
        )
    }
}

private struct ApprovalRequestDialogContent: View {
    let request: ConversationApprovalRequest
    let isInline: Bool
    let isDecisionInProgress: Bool
    let actions: ConversationViewActions

    private var commandText: String {
        request.command.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.title)
                .font(.title3.weight(.semibold))

            if let risk = request.risk?.trimmingCharacters(in: .whitespacesAndNewlines), !risk.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(risk)
                        .font(.callout)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            if let provider = request.providerDisplayName {
                Text(provider)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Reason")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(primaryReasonText)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .top, spacing: 14) {
                labeledMeta("Type", request.kind.rawValue)
                if let cwd = request.cwd, !cwd.isEmpty {
                    labeledMeta("Working dir", cwd, monospaced: true)
                }
            }

            if !commandText.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Command")
                        .font(.subheadline.weight(.semibold))
                    ScrollView(.horizontal) {
                        Text(commandText)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.035))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06))
                    )
                }
            }

            if !request.changes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("File changes")
                        .font(.subheadline.weight(.semibold))
                    ForEach(request.changes.prefix(6)) { change in
                        Text("\(change.kind): \(change.path)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if request.changes.count > 6 {
                        Text("+\(request.changes.count - 6) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 10) {
                Button("Decline") {
                    actions.declineApproval(request)
                }
                .buttonStyle(.bordered)

                Button(request.confirmLabel) {
                    actions.approveOnce(request)
                }
                .buttonStyle(.borderedProminent)

                if request.allowSessionApproval {
                    Button("Approve for Session") {
                        actions.approveForSession(request)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .disabled(isDecisionInProgress)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(isInline ? 0 : 4)
        .accessibilityElement(children: .contain)
    }

    private var primaryReasonText: String {
        let reason = request.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reason.isEmpty {
            return reason
        }
        let detail = request.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return detail.isEmpty ? "The agent requested permission before continuing." : detail
    }

    private func labeledMeta(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(monospaced ? .system(.caption, design: .monospaced) : .callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}

struct GuardrailNoticeBanner: View {
    let notice: ConversationGuardrailNotice
    let onDetails: () -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title)
                        .font(.caption.weight(.semibold))
                    Text(notice.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button("Open Settings", action: onOpenSettings)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                if !notice.remediationSteps.isEmpty {
                    Button("Details", action: onDetails)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }
            .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.35))
        )
    }

    private var tint: Color {
        switch notice.tone {
        case .info:
            .secondary
        case .warning:
            .orange
        case .danger:
            .red
        }
    }

    private var symbolName: String {
        switch notice.tone {
        case .info:
            "info.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .danger:
            "xmark.octagon.fill"
        }
    }
}

struct GuardrailDetailsSheet: View {
    let notice: ConversationGuardrailNotice
    let onOpenSettings: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(notice.message)
                        .font(.body)
                        .textSelection(.enabled)

                    if !notice.remediationSteps.isEmpty {
                        Divider()
                        Text("How to fix")
                            .font(.headline)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(notice.remediationSteps.enumerated()), id: \.offset) { index, step in
                                Text("\(index + 1). \(step)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle(notice.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open Settings", action: onOpenSettings)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 320)
    }
}

public struct DangerConfirmationSheet: View {
    private let phrase: String
    private let subtitle: String
    @Binding private var input: String
    private let errorText: String?
    private let onCancel: () -> Void
    private let onConfirm: () -> Void

    @FocusState private var isFocused: Bool
    @Environment(\.conversationDesignTokens) private var tokens

    public init(
        phrase: String,
        subtitle: String = "Type the confirmation phrase to enable dangerous settings.",
        input: Binding<String>,
        errorText: String?,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.phrase = phrase
        self.subtitle = subtitle
        _input = input
        self.errorText = errorText
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TokenPanel {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Confirm Dangerous Settings")
                        .font(.headline)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(phrase)
                        .font(.system(.body, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: tokens.radius.small, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                        .textSelection(.enabled)
                    TextField("Type phrase exactly", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .focused($isFocused)
                        .accessibilityHint("Enter the exact phrase shown above.")
                    if let errorText {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Confirm", action: onConfirm)
            }
            .buttonStyle(.bordered)
        }
        .padding(20)
        .frame(minWidth: 500)
        .background(Color(conversationHex: tokens.palette.backgroundHex))
        .onAppear {
            isFocused = true
        }
    }

    public nonisolated static func isPhraseMatch(input: String, phrase: String) -> Bool {
        input.trimmingCharacters(in: .whitespacesAndNewlines) == phrase
    }
}

public struct UntrustedShellWarningSheet: View {
    private let projectName: String
    private let onCancel: () -> Void
    private let onContinue: () -> Void

    public init(projectName: String, onCancel: @escaping () -> Void, onContinue: @escaping () -> Void) {
        self.projectName = projectName
        self.onCancel = onCancel
        self.onContinue = onContinue
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Untrusted Project Shell Access")
                .font(.title3.weight(.semibold))
            Text("Project: \(projectName)")
                .font(.subheadline.weight(.semibold))
            Text("Shell panes run local commands directly on your machine and are not restricted by project runtime safety settings. Continue only if you trust this project folder.")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Continue", action: onContinue)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(minWidth: 520)
    }
}
