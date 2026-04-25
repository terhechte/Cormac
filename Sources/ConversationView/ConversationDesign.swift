import SwiftUI

public struct ConversationDesignTokens: Hashable, Sendable {
    public struct Typography: Hashable, Sendable {
        public var bodySize: CGFloat
        public var captionSize: CGFloat

        public init(bodySize: CGFloat = 14, captionSize: CGFloat = 12) {
            self.bodySize = bodySize
            self.captionSize = captionSize
        }
    }

    public struct Spacing: Hashable, Sendable {
        public var small: CGFloat
        public var medium: CGFloat
        public var large: CGFloat

        public init(small: CGFloat = 8, medium: CGFloat = 16, large: CGFloat = 24) {
            self.small = small
            self.medium = medium
            self.large = large
        }
    }

    public struct Radius: Hashable, Sendable {
        public var small: CGFloat
        public var medium: CGFloat
        public var large: CGFloat

        public init(small: CGFloat = 6, medium: CGFloat = 14, large: CGFloat = 22) {
            self.small = small
            self.medium = medium
            self.large = large
        }
    }

    public struct Palette: Hashable, Sendable {
        public var accentHex: String
        public var backgroundHex: String
        public var panelHex: String
        public var userBubbleHex: String

        public init(
            accentHex: String = "#111111",
            backgroundHex: String = "#F9F9F9",
            panelHex: String = "#FFFFFF",
            userBubbleHex: String = "#111111"
        ) {
            self.accentHex = accentHex
            self.backgroundHex = backgroundHex
            self.panelHex = panelHex
            self.userBubbleHex = userBubbleHex
        }
    }

    public var typography: Typography
    public var spacing: Spacing
    public var radius: Radius
    public var palette: Palette
    public var hairlineOpacity: Double
    public var transitionDuration: Double

    public init(
        typography: Typography = Typography(),
        spacing: Spacing = Spacing(),
        radius: Radius = Radius(),
        palette: Palette = Palette(),
        hairlineOpacity: Double = 0.10,
        transitionDuration: Double = 0.22
    ) {
        self.typography = typography
        self.spacing = spacing
        self.radius = radius
        self.palette = palette
        self.hairlineOpacity = hairlineOpacity
        self.transitionDuration = transitionDuration
    }

    public static let systemLight = ConversationDesignTokens()
    public static let systemDark = ConversationDesignTokens(
        palette: Palette(
            accentHex: "#F5F5F5",
            backgroundHex: "#000000",
            panelHex: "#121212",
            userBubbleHex: "#1A1A1A"
        )
    )
}

private struct ConversationDesignTokensKey: EnvironmentKey {
    static let defaultValue = ConversationDesignTokens.systemLight
}

public extension EnvironmentValues {
    var conversationDesignTokens: ConversationDesignTokens {
        get { self[ConversationDesignTokensKey.self] }
        set { self[ConversationDesignTokensKey.self] = newValue }
    }
}

public extension View {
    func conversationDesignTokens(_ tokens: ConversationDesignTokens) -> some View {
        environment(\.conversationDesignTokens, tokens)
    }

    func conversationAdaptiveDesignTokens() -> some View {
        modifier(AdaptiveConversationDesignTokensModifier())
    }
}

private struct AdaptiveConversationDesignTokensModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .environment(
                \.conversationDesignTokens,
                colorScheme == .dark ? .systemDark : .systemLight
            )
    }
}

extension Color {
    init(conversationHex hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let alpha, red, green, blue: UInt64
        switch hex.count {
        case 3:
            (alpha, red, green, blue) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (alpha, red, green, blue) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (alpha, red, green, blue) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (alpha, red, green, blue) = (255, 0, 0, 0)
        }

        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: Double(alpha) / 255
        )
    }
}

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
