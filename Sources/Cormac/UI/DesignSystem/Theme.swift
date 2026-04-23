import AppKit

/// Centralised design tokens. Every surface should read colours, spacing,
/// radii, strokes and shadows through `Theme` rather than hardcoding literals,
/// so the visual language stays coherent when we tweak the palette.
enum Theme {

    // MARK: Surfaces (layered dark gray stack, never pure black)

    /// The outermost window canvas tone (`~ #1e1e1e`).
    static let canvas = NSColor(calibratedRed: 0.118, green: 0.118, blue: 0.122, alpha: 1.0)
    /// Panels that sit directly on the canvas (tab bar, strip body).
    static let surface = NSColor(calibratedRed: 0.145, green: 0.145, blue: 0.149, alpha: 1.0)
    /// Cards elevated above a surface (entry cards, drawers, overlay chrome).
    static let surfaceElevated = NSColor(calibratedRed: 0.172, green: 0.172, blue: 0.180, alpha: 1.0)
    /// Inner tile: rows inside a card, chip backgrounds, code wells.
    static let surfaceInset = NSColor(calibratedRed: 0.105, green: 0.105, blue: 0.110, alpha: 1.0)
    /// Hover state tint for rows and chips.
    static let surfaceHover = NSColor(calibratedRed: 0.215, green: 0.215, blue: 0.225, alpha: 1.0)
    /// Selected row background (palette, search, tables).
    static let surfaceSelected = NSColor(calibratedRed: 0.255, green: 0.255, blue: 0.270, alpha: 1.0)

    // MARK: Borders

    /// Quiet hairline used for dividers and inactive card borders.
    static let borderQuiet = NSColor(calibratedWhite: 1.0, alpha: 0.08)
    /// Default border colour — replaces default `separatorColor` in chromed places.
    static let border = NSColor(calibratedWhite: 1.0, alpha: 0.14)
    /// Stronger inactive border for cards, drawers, overlays.
    static let borderStrong = NSColor(calibratedWhite: 1.0, alpha: 0.22)

    // MARK: Text

    /// Primary text (titles, headings).
    static let textPrimary = NSColor(calibratedWhite: 0.96, alpha: 1.0)
    /// Secondary body text.
    static let textSecondary = NSColor(calibratedWhite: 0.78, alpha: 1.0)
    /// Tertiary / metadata text.
    static let textTertiary = NSColor(calibratedWhite: 0.56, alpha: 1.0)
    /// Muted labels, placeholder text.
    static let textMuted = NSColor(calibratedWhite: 0.42, alpha: 1.0)
    /// Text on a strongly tinted accent fill.
    static let textOnAccent = NSColor(calibratedWhite: 1.0, alpha: 1.0)

    // MARK: Accents (entry kinds & status)

    enum AccentRole {
        case terminal
        case terminalRunning
        case terminalIdle
        case agent
        case agentWaiting
        case web
        case image
        case fileList
        case search
        case palette
    }

    static func accent(_ role: AccentRole) -> NSColor {
        switch role {
        case .terminal, .terminalRunning:
            return NSColor(calibratedRed: 0.42, green: 0.87, blue: 0.52, alpha: 1.0)  // green
        case .terminalIdle:
            return NSColor(calibratedWhite: 0.58, alpha: 1.0)
        case .agent:
            return NSColor(calibratedRed: 0.99, green: 0.63, blue: 0.22, alpha: 1.0)  // orange
        case .agentWaiting:
            return NSColor(calibratedRed: 0.99, green: 0.80, blue: 0.34, alpha: 1.0)  // amber
        case .web:
            return NSColor(calibratedRed: 0.70, green: 0.53, blue: 0.99, alpha: 1.0)  // purple
        case .image:
            return NSColor(calibratedRed: 0.96, green: 0.52, blue: 0.85, alpha: 1.0)  // pink
        case .fileList:
            return NSColor(calibratedRed: 0.38, green: 0.82, blue: 0.82, alpha: 1.0)  // teal
        case .search:
            return NSColor(calibratedRed: 0.99, green: 0.63, blue: 0.22, alpha: 1.0)  // orange
        case .palette:
            return NSColor(calibratedRed: 0.70, green: 0.53, blue: 0.99, alpha: 1.0)  // purple
        }
    }

    /// Subtle tint used to wash a surface in an accent colour (~6 % alpha).
    static func tint(_ role: AccentRole, alpha: CGFloat = 0.10) -> NSColor {
        accent(role).withAlphaComponent(alpha)
    }

    // MARK: Spacing scale

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 12
        static let xl: CGFloat = 16
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
    }

    // MARK: Corner radius scale

    enum Radius {
        static let chip: CGFloat = 4
        static let tile: CGFloat = 6
        static let card: CGFloat = 8
        static let panel: CGFloat = 10
        static let overlay: CGFloat = 12
    }

    // MARK: Stroke widths

    enum Stroke {
        static let hairline: CGFloat = 1
        static let active: CGFloat = 2
    }

    // MARK: Shadows

    struct Shadow {
        let color: NSColor
        let blurRadius: CGFloat
        let offsetY: CGFloat
        let alpha: CGFloat

        func apply(to layer: CALayer) {
            layer.shadowColor = color.cgColor
            layer.shadowOpacity = Float(alpha)
            layer.shadowRadius = blurRadius
            layer.shadowOffset = CGSize(width: 0, height: offsetY)
            layer.masksToBounds = false
        }

        func makeNSShadow() -> NSShadow {
            let s = NSShadow()
            s.shadowBlurRadius = blurRadius
            s.shadowColor = color.withAlphaComponent(alpha)
            s.shadowOffset = NSSize(width: 0, height: offsetY)
            return s
        }
    }

    enum Shadows {
        static let card = Shadow(color: .black, blurRadius: 12, offsetY: -4, alpha: 0.25)
        static let overlay = Shadow(color: .black, blurRadius: 28, offsetY: -12, alpha: 0.45)
        static let drawer = Shadow(color: .black, blurRadius: 18, offsetY: -6, alpha: 0.30)
    }
}

extension NSColor {
    /// Mixes the receiver towards `other` by `fraction` (0 = self, 1 = other).
    func mixed(with other: NSColor, fraction: CGFloat) -> NSColor {
        let a = self.usingColorSpace(.deviceRGB) ?? self
        let b = other.usingColorSpace(.deviceRGB) ?? other
        let f = max(0, min(1, fraction))
        return NSColor(
            calibratedRed: a.redComponent * (1 - f) + b.redComponent * f,
            green: a.greenComponent * (1 - f) + b.greenComponent * f,
            blue: a.blueComponent * (1 - f) + b.blueComponent * f,
            alpha: a.alphaComponent * (1 - f) + b.alphaComponent * f
        )
    }
}
