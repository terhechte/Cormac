import SwiftUI

/// Public file-scope alias so the inner `CormacDesign.SwiftUI.Colors`
/// enum can refer to the framework `SwiftUI.Color` type without the
/// outer namespace shadowing the lookup.
public typealias CormacUIColor = SwiftUI.Color

public extension CormacDesign {
    /// SwiftUI-side mirror of the AppKit tokens. Each accessor returns the
    /// SwiftUI-native type (`Color`, `CGFloat`, `Font`) so SwiftUI consumers
    /// don't need to bridge from `NSColor`. Values are sourced from the
    /// AppKit tokens; the two namespaces are guaranteed to stay in sync.
    ///
    /// Inner namespaces use plural names (`Colors`, `Radii`, etc.) so they
    /// don't shadow framework type names while we are nested under the
    /// outer `SwiftUI` enum.
    enum SwiftUI {
        public enum Colors {
            public static var appBackground: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.appBackground) }
            public static var stripBackground: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.stripBackground) }
            public static var cardBackground: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.cardBackground) }
            public static var headerBackground: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.headerBackground) }
            public static var floatingChromeBackground: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.floatingChromeBackground) }
            public static var overlayScrim: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.overlayScrim) }
            public static var conversationBackground: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.cardBackground) }
            public static var conversationPanel: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.composerResponseBackground) }
            public static var conversationUserBubble: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.activeCardHeaderBackground) }
            public static var conversationAccent: CormacUIColor { CormacUIColor(nsColor: CormacDesign.Color.composerPrimaryText) }
        }

        public enum Spacings {
            public static var small: CGFloat { CormacDesign.Spacing.medium }
            public static var medium: CGFloat { CormacDesign.Spacing.panelInset }
            public static var large: CGFloat { CormacDesign.Spacing.settingsInset }
        }

        public enum Radii {
            public static var small: CGFloat { CormacDesign.Radius.small }
            public static var medium: CGFloat { CormacDesign.Radius.bubble }
            public static var large: CGFloat { CormacDesign.Radius.largeBubble }
        }

        public enum CornerRadii {
            public static var control: CGFloat { CormacDesign.CornerRadius.control }
            public static var card: CGFloat { CormacDesign.CornerRadius.card }
            public static var cardHeader: CGFloat { CormacDesign.CornerRadius.cardHeader }
            public static var workspaceTab: CGFloat { CormacDesign.CornerRadius.workspaceTab }
            public static var sidebarRow: CGFloat { CormacDesign.CornerRadius.sidebarRow }
            public static var overlay: CGFloat { CormacDesign.CornerRadius.overlay }
            public static var pill: CGFloat { CormacDesign.CornerRadius.pill }
        }

        public enum Paddings {
            public static var xsmall: CGFloat { CormacDesign.Padding.xsmall }
            public static var small: CGFloat { CormacDesign.Padding.small }
            public static var medium: CGFloat { CormacDesign.Padding.medium }
            public static var large: CGFloat { CormacDesign.Padding.large }
            public static var panel: CGFloat { CormacDesign.Padding.panel }
            public static var settings: CGFloat { CormacDesign.Padding.settings }
        }

        public enum Margins {
            public static var small: CGFloat { CormacDesign.Spacing.small }
            public static var medium: CGFloat { CormacDesign.Spacing.medium }
            public static var large: CGFloat { CormacDesign.Spacing.large }
            public static var panel: CGFloat { CormacDesign.Spacing.panelInset }
            public static var settings: CGFloat { CormacDesign.Spacing.settingsInset }
        }

        public enum TypographySizes {
            public static var body: CGFloat { CormacDesign.Typography.body }
            public static var caption: CGFloat { CormacDesign.Typography.caption }
        }

        public static let hairlineOpacity: Double = CormacDesign.Opacity.hairline
        public static let transitionDuration: Double = CormacDesign.Duration.transition
    }
}

public extension CormacLayoutInsets {
    var swiftUIEdgeInsets: EdgeInsets {
        EdgeInsets(top: top, leading: left, bottom: bottom, trailing: right)
    }
}

/// SwiftUI hex initializer for designer-provided palette colors. Accepts
/// 3-, 6-, or 8-digit hex strings (with or without a leading `#`).
public extension Color {
    init(cormacHex hex: String) {
        let trimmed = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: trimmed).scanHexInt64(&int)

        let alpha, red, green, blue: UInt64
        switch trimmed.count {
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

// MARK: - Conversation token bridge

/// Token bag for the ConversationView surface. Backed by
/// `CormacDesign.SwiftUI`; exists so the conversation-shaped UI keeps the
/// `tokens.typography.bodySize` / `tokens.palette.panelHex` shape it has
/// today while consuming a single source of truth.
public struct ConversationDesignTokens: Hashable, Sendable {
    public struct Typography: Hashable, Sendable {
        public var bodySize: CGFloat
        public var captionSize: CGFloat

        public init(
            bodySize: CGFloat = CormacDesign.SwiftUI.TypographySizes.body,
            captionSize: CGFloat = CormacDesign.SwiftUI.TypographySizes.caption
        ) {
            self.bodySize = bodySize
            self.captionSize = captionSize
        }
    }

    public struct Spacing: Hashable, Sendable {
        public var small: CGFloat
        public var medium: CGFloat
        public var large: CGFloat

        public init(
            small: CGFloat = CormacDesign.SwiftUI.Spacings.small,
            medium: CGFloat = CormacDesign.SwiftUI.Spacings.medium,
            large: CGFloat = CormacDesign.SwiftUI.Spacings.large
        ) {
            self.small = small
            self.medium = medium
            self.large = large
        }
    }

    public struct Radius: Hashable, Sendable {
        public var small: CGFloat
        public var medium: CGFloat
        public var large: CGFloat

        public init(
            small: CGFloat = CormacDesign.SwiftUI.Radii.small,
            medium: CGFloat = CormacDesign.SwiftUI.Radii.medium,
            large: CGFloat = CormacDesign.SwiftUI.Radii.large
        ) {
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
            accentHex: String = CormacDesign.Color.composerPrimaryText.cormacHexString,
            backgroundHex: String = CormacDesign.Color.cardBackground.cormacHexString,
            panelHex: String = CormacDesign.Color.composerResponseBackground.cormacHexString,
            userBubbleHex: String = CormacDesign.Color.activeCardHeaderBackground.cormacHexString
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
        hairlineOpacity: Double = CormacDesign.SwiftUI.hairlineOpacity,
        transitionDuration: Double = CormacDesign.SwiftUI.transitionDuration
    ) {
        self.typography = typography
        self.spacing = spacing
        self.radius = radius
        self.palette = palette
        self.hairlineOpacity = hairlineOpacity
        self.transitionDuration = transitionDuration
    }

    public static let systemLight = ConversationDesignTokens(
        palette: Palette(
            accentHex: "#111111",
            backgroundHex: "#F9F9F9",
            panelHex: "#FFFFFF",
            userBubbleHex: "#111111"
        )
    )

    public static var systemDark: ConversationDesignTokens {
        ConversationDesignTokens()
    }
}

private struct ConversationDesignTokensKey: EnvironmentKey {
    static let defaultValue = ConversationDesignTokens.systemDark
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
    @State private var themeRevision = 0

    func body(content: Content) -> some View {
        content
            .environment(
                \.conversationDesignTokens,
                adaptiveTokens(themeRevision: themeRevision)
            )
            .onReceive(NotificationCenter.default.publisher(for: CormacThemeManager.didChange)) { _ in
                themeRevision += 1
            }
    }

    private func adaptiveTokens(themeRevision: Int) -> ConversationDesignTokens {
        _ = themeRevision
        return colorScheme == .dark ? ConversationDesignTokens.systemDark : ConversationDesignTokens.systemLight
    }
}

/// Backwards-compatible alias used by the conversation surface for hex
/// palette colors. Bridges to the unified `Color(cormacHex:)` initializer.
public extension Color {
    init(conversationHex hex: String) {
        self.init(cormacHex: hex)
    }
}
