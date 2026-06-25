import AppKit
import CormacDesignSystem
import SwiftUI

/// Builds the full, copyable text representation of an action card.
func cardCopyText(for card: ConversationActionCard) -> String {
    var lines: [String] = []
    let title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty { lines.append(title) }
    let method = card.method.trimmingCharacters(in: .whitespacesAndNewlines)
    if !method.isEmpty { lines.append(method) }
    let detail = card.detail.trimmingCharacters(in: .whitespacesAndNewlines)
    if !detail.isEmpty {
        if !lines.isEmpty { lines.append("") }
        lines.append(detail)
    }
    return lines.joined(separator: "\n")
}

/// Small "Copy" affordance shown in the bottom-right corner of cards.
struct CardCopyButton: View {
    let text: String
    var size: CGFloat = 11

    @State private var didCopy = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            withAnimation(.easeOut(duration: 0.12)) { didCopy = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeOut(duration: 0.2)) { didCopy = false }
            }
        } label: {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(didCopy ? Color.green : Color.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(didCopy ? "Copied" : "Copy card contents")
        .help("Copy card contents")
    }
}

struct MessageRow: View {
    let message: ConversationMessage
    let allowsExternalMarkdownContent: Bool
    let projectPath: String?

    @Environment(\.conversationDesignTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        let isUser = message.role == .user
        let isProgress = message.role == .system

        if isUser {
            HStack(alignment: .top, spacing: 0) {
                Spacer(minLength: 44)
                messageText
                    .font(.system(size: tokens.typography.bodySize))
                    .foregroundStyle(.white.opacity(0.96))
                    .textSelection(.enabled)
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: 560, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: tokens.radius.medium, style: .continuous)
                            .fill(Color(conversationHex: tokens.palette.userBubbleHex))
                    )
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomTrailing) { copyButton }
            .onHover { isHovered = $0 }
        } else if isProgress {
            messageText
                .font(.system(size: max(tokens.typography.bodySize - 2, 13)))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            messageText
                .font(.system(size: tokens.typography.bodySize))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottomTrailing) { copyButton }
                .onHover { isHovered = $0 }
        }
    }

    @ViewBuilder
    private var copyButton: some View {
        if isHovered {
            CardCopyButton(text: message.text)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var messageText: some View {
        if message.role == .assistant {
            MarkdownMessageView(
                text: message.text,
                allowsExternalContent: allowsExternalMarkdownContent,
                projectPath: projectPath
            )
        } else {
            Text(message.text)
        }
    }
}

struct ActionCardRow: View {
    let card: ConversationActionCard
    @State private var isExpanded = false
    @Environment(\.conversationDesignTokens) private var tokens
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let state = RuntimeVisualStateClassifier.classify(card)
        let tint = toneColor(state.tone)
        let shape = RoundedRectangle(cornerRadius: tokens.radius.medium, style: .continuous)

        DisclosureGroup(isExpanded: $isExpanded) {
            Text(RuntimeVisualStateClassifier.detailPreview(for: card, maxLength: 800))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary.opacity(0.94))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: state.iconName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 14)
                    .accessibilityLabel(state.label)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(RuntimeVisualStateClassifier.conciseTitle(for: card))
                            .font(.callout.weight(.semibold))
                        Text(state.label)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(tint.opacity(0.88))
                    }
                    Text(card.method)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary.opacity(0.8))
                }
            }
            .accessibilityLabel("\(card.title). \(card.method)")
        }
        .padding(12)
        .background(
            LinearGradient(
                colors: [
                    tint.opacity(state.tone == .error ? 0.08 : 0.045),
                    Color(conversationHex: tokens.palette.panelHex).opacity(colorScheme == .dark ? 0.92 : 0.97),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .overlay(shape.strokeBorder(tint.opacity(state.tone == .error ? 0.18 : 0.1)))
        .overlay(alignment: .bottomTrailing) {
            CardCopyButton(text: cardCopyText(for: card))
                .padding(.trailing, 6)
                .padding(.bottom, 4)
        }
    }
}

struct InlineActionNoticeRow: View {
    let card: ConversationActionCard
    @State private var isExpanded = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let state = RuntimeVisualStateClassifier.classify(card)
        let tint = toneColor(state.tone)

        DisclosureGroup(isExpanded: $isExpanded) {
            Text(RuntimeVisualStateClassifier.detailPreview(for: card, maxLength: 360))
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: state.iconName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 12)

                VStack(alignment: .leading, spacing: 2) {
                    Text(RuntimeVisualStateClassifier.conciseTitle(for: card))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.92))
                        .lineLimit(1)
                    Text(state.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(tint.opacity(0.88))
                }

                Spacer(minLength: 8)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(state.tone == .error ? 0.075 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(state.tone == .error ? 0.16 : 0.08))
        )
        .overlay(alignment: .bottomTrailing) {
            CardCopyButton(text: cardCopyText(for: card), size: 10)
                .padding(.trailing, 6)
                .padding(.bottom, 2)
        }
    }
}

struct LiveTurnActivityRow: View {
    let activity: ConversationLiveActivity
    let detailLevel: ConversationTranscriptDetailLevel

    @Environment(\.conversationDesignTokens) private var tokens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.primary.opacity(isPulsing && !reduceMotion ? 0.72 : 1))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)

                Text(RuntimeVisualStateClassifier.statusLabel(for: activity.actions, fallbackTitle: activity.latestActionTitle))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineLimit(1)

                Spacer(minLength: 8)

                if canExpandDetails {
                    Button(isExpanded ? "Hide details" : "Show details") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isExpanded.toggle()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }

            ForEach(activity.actions.suffix(3)) { action in
                let state = RuntimeVisualStateClassifier.classify(action)
                HStack(spacing: 8) {
                    Image(systemName: state.iconName)
                        .font(.caption2.weight(.semibold))
                        .frame(width: 14)
                        .foregroundStyle(toneColor(state.tone))
                    Text(RuntimeVisualStateClassifier.conciseTitle(for: action))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
            }

            if activity.actions.isEmpty, !activity.assistantPreview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(activity.assistantPreview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if isExpanded, activity.milestoneCounts.hasAny {
                TranscriptMilestoneChips(counts: activity.milestoneCounts)
            }

            if isExpanded, let preview = activity.commandOutputPreview {
                InlineTerminalPreview(preview: preview)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(conversationHex: tokens.palette.panelHex).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
        .onAppear {
            isExpanded = detailLevel == .detailed
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }

    private var canExpandDetails: Bool {
        detailLevel == .detailed || activity.commandOutputPreview != nil || activity.milestoneCounts.hasAny
    }
}

struct TurnSummaryRow: View {
    let summary: ConversationTurnSummary
    let detailLevel: ConversationTranscriptDetailLevel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 14) {
                    dividerLine
                    HStack(spacing: 6) {
                        Text(summaryLine)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(summary.isFailure ? .red : .secondary.opacity(0.92))
                            .lineLimit(1)
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary.opacity(0.58))
                    }
                    dividerLine
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Turn activity")
            .accessibilityValue(summaryLine)

            if isExpanded {
                if summary.hiddenActionCount > 0, detailLevel == .balanced {
                    Text("\(summary.hiddenActionCount) compacted")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if summary.milestoneCounts.hasAny {
                    TranscriptMilestoneChips(counts: summary.milestoneCounts)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(summary.actions) { action in
                        InlineActionNoticeRow(card: action)
                    }
                }
            }
        }
    }

    private var summaryLine: String {
        summary.isFailure ? "Worked for \(formatDuration(summary.duration)) - issue" : "Worked for \(formatDuration(summary.duration))"
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.1 : 0.07))
            .frame(height: 1)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(Int(duration.rounded()), 0)
        if totalSeconds < 1 { return "a moment" }
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return minutes > 0 ? "\(minutes)m \(seconds)s" : "\(seconds)s"
    }
}

private struct TranscriptMilestoneChips: View {
    let counts: ConversationMilestoneCounts

    var body: some View {
        HStack(spacing: 6) {
            if counts.reasoning > 0 { chip(title: "Reasoning", value: counts.reasoning, tint: .secondary) }
            if counts.commandExecution > 0 { chip(title: "Commands", value: counts.commandExecution, tint: .primary) }
            if counts.warnings > 0 { chip(title: "Warnings", value: counts.warnings, tint: .orange) }
            if counts.errors > 0 { chip(title: "Errors", value: counts.errors, tint: .red) }
        }
    }

    private func chip(title: String, value: Int, tint: Color) -> some View {
        Text("\(title) \(value)")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

private struct InlineTerminalPreview: View {
    let preview: ConversationCommandOutputPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("Terminal", systemImage: "terminal")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(preview.totalLineCount) lines")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(preview.lines) { line in
                        HStack(alignment: .top, spacing: 6) {
                            Circle()
                                .fill(levelColor(line.level))
                                .frame(width: 4, height: 4)
                                .padding(.top, 5)
                            Text(line.text)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .frame(minHeight: 66, idealHeight: 114, maxHeight: 180)

            if preview.isTruncated {
                Text("Showing latest output in chat.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
    }
}

func toneColor(_ tone: RuntimeVisualStateTone) -> Color {
    switch tone {
    case .neutral:
        .secondary
    case .accent:
        .primary
    case .success:
        .primary
    case .warning:
        .orange
    case .error:
        .red
    }
}

private func levelColor(_ level: ConversationLogLevel) -> Color {
    switch level {
    case .debug:
        .secondary
    case .info:
        .primary.opacity(0.82)
    case .warning:
        .orange
    case .error:
        .red
    }
}
