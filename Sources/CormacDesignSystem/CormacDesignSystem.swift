import AppKit

public enum CormacDesign {
    public enum Color {
        public static var appBackground: NSColor {
            NSColor(calibratedWhite: 0.07, alpha: 1.0)
        }

        public static var stripBackground: NSColor {
            NSColor(calibratedWhite: 0.08, alpha: 1.0)
        }

        public static var cardBackground: NSColor {
            .black
        }

        public static var headerBackground: NSColor {
            NSColor.black.withAlphaComponent(0.35)
        }

        public static var toolbarBackground: NSColor {
            NSColor.windowBackgroundColor.withAlphaComponent(0.6)
        }

        public static var floatingChromeBackground: NSColor {
            NSColor.windowBackgroundColor.withAlphaComponent(0.72)
        }

        public static var overlayScrim: NSColor {
            NSColor.black.withAlphaComponent(0.35)
        }

        public static var activeBorder: NSColor {
            NSColor.controlAccentColor.withAlphaComponent(0.9)
        }

        public static var inactiveBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.4)
        }

        public static var elevatedBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.65)
        }

        public static var helpBackground: NSColor {
            NSColor(calibratedWhite: 0.04, alpha: 0.92)
        }
    }

    public enum Radius {
        public static let control: CGFloat = 5
        public static let small: CGFloat = 6
        public static let medium: CGFloat = 10
        public static let overlay: CGFloat = 12
        public static let composer: CGFloat = 18
    }

    public enum Spacing {
        public static let xsmall: CGFloat = 4
        public static let small: CGFloat = 6
        public static let medium: CGFloat = 8
        public static let large: CGFloat = 10
        public static let xlarge: CGFloat = 12
        public static let panelInset: CGFloat = 16
        public static let settingsInset: CGFloat = 24
    }

    public enum Size {
        public static let headerButton = NSSize(width: 18, height: 18)
        public static let toolbarButtonWidth: CGFloat = 24
        public static let toolbarHeight: CGFloat = 30
        public static let overlaySearchHeight: CGFloat = 32
        public static let statusDot: CGFloat = 6
        public static let kindDot: CGFloat = 8
    }
}

public enum CormacLabelStyle {
    case largeTitle
    case title
    case titleSmall
    case body
    case bodyMedium
    case caption
    case captionMedium
    case captionSemibold
    case monospaceCaption
    case monospaceSmall
    case monospaceCaptionMedium
    case monospaceCaptionSemibold
    case monospaceBody

    public var font: NSFont {
        switch self {
        case .largeTitle:
            return .systemFont(ofSize: 24, weight: .semibold)
        case .title:
            return .systemFont(ofSize: 15, weight: .semibold)
        case .titleSmall:
            return .systemFont(ofSize: 14, weight: .semibold)
        case .body:
            return .systemFont(ofSize: 13, weight: .regular)
        case .bodyMedium:
            return .systemFont(ofSize: 13, weight: .medium)
        case .caption:
            return .systemFont(ofSize: 12, weight: .regular)
        case .captionMedium:
            return .systemFont(ofSize: 12, weight: .medium)
        case .captionSemibold:
            return .systemFont(ofSize: 11, weight: .semibold)
        case .monospaceCaption:
            return .monospacedSystemFont(ofSize: 10, weight: .regular)
        case .monospaceSmall:
            return .monospacedSystemFont(ofSize: 11, weight: .regular)
        case .monospaceCaptionMedium:
            return .monospacedSystemFont(ofSize: 11, weight: .medium)
        case .monospaceCaptionSemibold:
            return .monospacedSystemFont(ofSize: 10, weight: .semibold)
        case .monospaceBody:
            return .monospacedSystemFont(ofSize: 12, weight: .regular)
        }
    }
}

public enum CormacButtonStyle {
    case chrome
    case toolbar
    case toolbarCompact
    case inline
    case largeRounded
}

public extension NSTextField {
    static func cormacLabel(
        _ text: String = "",
        style: CormacLabelStyle = .body,
        color: NSColor? = nil
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.applyCormacLabelStyle(style, color: color)
        return label
    }

    func applyCormacLabelStyle(_ style: CormacLabelStyle, color: NSColor? = nil) {
        font = style.font
        if let color {
            textColor = color
        }
    }
}

public extension NSButton {
    static func cormacButton(
        title: String = "",
        target: AnyObject?,
        action: Selector?,
        style: CormacButtonStyle = .toolbar
    ) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.applyCormacButtonStyle(style)
        return button
    }

    func applyCormacButtonStyle(_ style: CormacButtonStyle) {
        switch style {
        case .chrome:
            setButtonType(.momentaryPushIn)
            bezelStyle = .texturedRounded
            isBordered = false
            focusRingType = .none
            font = .systemFont(ofSize: 11, weight: .medium)
            contentTintColor = .secondaryLabelColor
        case .toolbar:
            bezelStyle = .texturedRounded
            isBordered = false
            focusRingType = .none
            font = .systemFont(ofSize: 12, weight: .medium)
            contentTintColor = .secondaryLabelColor
        case .toolbarCompact:
            bezelStyle = .texturedRounded
            isBordered = false
            focusRingType = .none
            font = .systemFont(ofSize: 11, weight: .medium)
            contentTintColor = .secondaryLabelColor
        case .inline:
            bezelStyle = .inline
            controlSize = .small
        case .largeRounded:
            bezelStyle = .rounded
            controlSize = .large
            font = .systemFont(ofSize: 14, weight: .medium)
        }
    }
}

public extension NSPopUpButton {
    func applyCormacPopupStyle(fontSize: CGFloat = 11, weight: NSFont.Weight = .medium) {
        controlSize = .small
        font = .systemFont(ofSize: fontSize, weight: weight)
        bezelStyle = .texturedRounded
        focusRingType = .none
    }
}

public extension NSSearchField {
    func applyCormacOverlaySearchStyle() {
        font = .systemFont(ofSize: 15)
        isBordered = false
        focusRingType = .none
        drawsBackground = false
    }
}

public extension NSView {
    func applyCormacLayer(
        backgroundColor: NSColor? = nil,
        cornerRadius: CGFloat = 0,
        borderColor: NSColor? = nil,
        borderWidth: CGFloat = 0,
        masksToBounds: Bool = false
    ) {
        wantsLayer = true
        layer?.backgroundColor = backgroundColor?.cgColor
        layer?.cornerRadius = cornerRadius
        layer?.borderColor = borderColor?.cgColor
        layer?.borderWidth = borderWidth
        layer?.masksToBounds = masksToBounds
    }
}

@MainActor
open class CormacOverlayPanelView: NSView {
    public let backgroundView = NSVisualEffectView()

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupPanel()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupPanel()
    }

    private func setupPanel() {
        applyCormacLayer(cornerRadius: CormacDesign.Radius.overlay, masksToBounds: true)

        backgroundView.material = .hudWindow
        backgroundView.state = .active
        backgroundView.blendingMode = .behindWindow
        backgroundView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backgroundView)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}

@MainActor
public final class CormacToolbarView: NSView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(backgroundColor: CormacDesign.Color.toolbarBackground)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(backgroundColor: CormacDesign.Color.toolbarBackground)
    }
}

@MainActor
public enum CormacSeparator {
    public static func make(width: CGFloat? = nil) -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        if let width {
            line.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        return line
    }
}

@MainActor
public enum CormacSettingsControls {
    public static func label(_ text: String, alignment: NSTextAlignment = .left) -> NSTextField {
        let label = NSTextField.cormacLabel(text, style: .body)
        label.alignment = alignment
        return label
    }

    public static func unitLabel(_ text: String) -> NSTextField {
        NSTextField.cormacLabel(text, style: .caption, color: .secondaryLabelColor)
    }

    public static func noteLabel(_ text: String, maxWidth: CGFloat = 480) -> NSTextField {
        let note = NSTextField.cormacLabel(text, style: .caption, color: .secondaryLabelColor)
        note.maximumNumberOfLines = 0
        note.lineBreakMode = .byWordWrapping
        note.preferredMaxLayoutWidth = maxWidth
        return note
    }

    public static func resetButton(title: String = "Reset", target: AnyObject?, action: Selector) -> NSButton {
        NSButton.cormacButton(title: title, target: target, action: action, style: .inline)
    }

    public static func horizontalStack(_ views: [NSView], spacing: CGFloat = CormacDesign.Spacing.small) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = spacing
        stack.alignment = .firstBaseline
        return stack
    }

    public static func configureIntegerField(
        _ field: NSTextField,
        stepper: NSStepper,
        min: Double,
        max: Double,
        increment: Double,
        value: Double,
        target: AnyObject?,
        action: Selector,
        width: CGFloat
    ) {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = min as NSNumber
        formatter.maximum = max as NSNumber
        formatter.allowsFloats = false
        field.formatter = formatter
        field.alignment = .right
        field.doubleValue = value
        field.target = target
        field.action = action
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true

        stepper.minValue = min
        stepper.maxValue = max
        stepper.increment = increment
        stepper.valueWraps = false
        stepper.doubleValue = value
        stepper.target = target
        stepper.action = action
    }
}
