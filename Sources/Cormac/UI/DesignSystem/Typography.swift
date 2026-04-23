import AppKit

/// Typography helpers. `Inconsolata` ships in `Resources/fonts/Inconsolata.ttf`
/// and is registered into the process at first access via `register()` — we
/// don't bundle the app in every context (e.g. `swift run`), so registration
/// from the package resource bundle is the reliable path.
enum Typography {

    /// Name the font file exposes once registered. Matches the PostScript name
    /// of the shipped TTF.
    static let monoFontName = "Inconsolata"

    // MARK: Sizes

    static let titleSize: CGFloat = 15
    static let bodySize: CGFloat = 13
    static let secondarySize: CGFloat = 11
    static let monoSize: CGFloat = 11
    static let technicalSize: CGFloat = 10

    // MARK: Sans (UI) — we stay on the system font for sans and only override mono

    static func title(_ size: CGFloat = titleSize, weight: NSFont.Weight = .semibold) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func body(_ size: CGFloat = bodySize, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func secondary(_ size: CGFloat = secondarySize, weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    // MARK: Mono

    static func mono(_ size: CGFloat = monoSize, weight: NSFont.Weight = .regular) -> NSFont {
        if let font = NSFont(name: monoFontName, size: size) {
            if weight != .regular,
               let heavier = NSFontManager.shared.font(withFamily: font.familyName ?? monoFontName,
                                                        traits: [],
                                                        weight: weightToAppKit(weight),
                                                        size: size)
            {
                return heavier
            }
            return font
        }
        return .monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func monoBold(_ size: CGFloat = monoSize) -> NSFont {
        mono(size, weight: .semibold)
    }

    // MARK: Registration

    @MainActor private static var didRegister = false

    /// Load `Inconsolata.ttf` from the package resource bundle and register it
    /// with the font manager. No-op after the first successful call.
    @MainActor static func register() {
        guard !didRegister else { return }
        guard let url = Bundle.module.url(forResource: "Inconsolata", withExtension: "ttf")
                ?? Bundle.main.url(forResource: "Inconsolata", withExtension: "ttf")
        else {
            // No font file to register; callers will fall back to system mono.
            didRegister = true
            return
        }
        var error: Unmanaged<CFError>?
        if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
            // Registration can fail if we're relaunched with the font already
            // in the process graph; treat that as success.
            _ = error?.takeRetainedValue()
        }
        didRegister = true
    }

    // NSFontManager uses a 0…15 integer weight scale. Collapse our rough needs
    // to two values (regular ≈ 5, semibold ≈ 8) — more granularity would be
    // theatre since Inconsolata has only a couple of weights.
    private static func weightToAppKit(_ weight: NSFont.Weight) -> Int {
        switch weight {
        case .bold, .heavy, .black: return 9
        case .semibold, .medium: return 8
        default: return 5
        }
    }
}

extension NSAttributedString {
    /// Convenience: build an attributed string with a designed colour/font.
    static func styled(_ string: String,
                       font: NSFont,
                       color: NSColor,
                       tracking: CGFloat? = nil) -> NSAttributedString {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
        ]
        if let tracking {
            attrs[.kern] = tracking
        }
        return NSAttributedString(string: string, attributes: attrs)
    }
}
