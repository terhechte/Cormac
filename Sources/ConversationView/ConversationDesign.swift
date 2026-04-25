import CormacDesignSystem
import SwiftUI

/// Conversation-specific layout helpers that consume tokens from
/// `CormacDesignSystem`. Token plumbing (`ConversationDesignTokens`,
/// `Color(conversationHex:)`, `\.conversationDesignTokens`) lives in
/// the shared design system; this file only retains the SwiftUI views
/// unique to the conversation surface.
struct TokenPanel<Content: View>: View {
    let radius: CGFloat
    let padding: CGFloat
    let content: Content

    @Environment(\.conversationDesignTokens) private var tokens

    init(radius: CGFloat? = nil, padding: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.radius = radius ?? 12
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(conversationHex: tokens.palette.panelHex).opacity(0.96))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(tokens.hairlineOpacity))
            )
    }
}

struct ConversationEmptyStateView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("Start a conversation")
                .font(.headline)
            Text("Messages, approvals, tool activity, and reviews appear here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct ConversationLoadingStateView: View {
    let title: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text(title)
                .foregroundStyle(.secondary)
                .opacity(reduceMotion || !isPulsing ? 1 : 0.55)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}

struct ConversationErrorStateView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28))
                .foregroundStyle(.orange)
            Text("Conversation unavailable")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Retry", action: retry)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
