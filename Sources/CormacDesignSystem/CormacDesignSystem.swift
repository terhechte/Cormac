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
            inactiveCardHeaderBackground
        }

        public static var inactiveCardHeaderBackground: NSColor {
            NSColor(calibratedRed: 0x15 / 255, green: 0x15 / 255, blue: 0x15 / 255, alpha: 1.0)
        }

        public static var activeCardHeaderBackground: NSColor {
            NSColor(calibratedRed: 0x20 / 255, green: 0x20 / 255, blue: 0x20 / 255, alpha: 1.0)
        }

        public static var inactiveCardHeaderText: NSColor {
            NSColor(calibratedRed: 0xAB / 255, green: 0xAB / 255, blue: 0xAB / 255, alpha: 1.0)
        }

        public static var activeCardHeaderText: NSColor {
            .white
        }

        public static var toolbarBackground: NSColor {
            NSColor.windowBackgroundColor.withAlphaComponent(0.6)
        }

        public static var floatingChromeBackground: NSColor {
            NSColor.windowBackgroundColor.withAlphaComponent(0.72)
        }

        public static var sidebarBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.28)
        }

        public static var sidebarIcon: NSColor {
            .secondaryLabelColor
        }

        public static var sidebarFolderIcon: NSColor {
            .systemBlue
        }

        public static var sidebarSecondaryText: NSColor {
            .secondaryLabelColor
        }

        public static var sidebarControlInactive: NSColor {
            .secondaryLabelColor
        }

        public static var sidebarControlActive: NSColor {
            .controlAccentColor
        }

        public static var statusBarBorder: NSColor {
            sidebarBorder
        }

        public static var statusBarText: NSColor {
            .secondaryLabelColor
        }

        public static var overlayScrim: NSColor {
            NSColor.black.withAlphaComponent(0.35)
        }

        public static var activeBorder: NSColor {
            NSColor(calibratedRed: 0x97 / 255, green: 0x97 / 255, blue: 0x97 / 255, alpha: 1.0)
        }

        public static var inactiveBorder: NSColor {
            .clear
        }

        public static var elevatedBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.65)
        }

        public static var helpBackground: NSColor {
            NSColor(calibratedWhite: 0.04, alpha: 0.92)
        }

        // MARK: - Diff palette

        public static var diffFileBackground: NSColor {
            NSColor(calibratedWhite: 0.12, alpha: 1)
        }

        public static var diffFileHeaderBackground: NSColor {
            NSColor(calibratedWhite: 0.16, alpha: 1)
        }

        public static var diffHunkHeaderBackground: NSColor {
            NSColor.systemBlue.withAlphaComponent(0.16)
        }

        public static var diffContextLineBackground: NSColor {
            NSColor(calibratedWhite: 0.10, alpha: 1)
        }

        public static var diffAddedLineBackground: NSColor {
            NSColor.systemGreen.withAlphaComponent(0.16)
        }

        public static var diffAddedLineForeground: NSColor {
            NSColor(calibratedRed: 0.70, green: 0.95, blue: 0.76, alpha: 1)
        }

        public static var diffRemovedLineBackground: NSColor {
            NSColor.systemRed.withAlphaComponent(0.17)
        }

        public static var diffRemovedLineForeground: NSColor {
            NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.70, alpha: 1)
        }

        public static var diffLineNumberBackground: NSColor {
            NSColor.black.withAlphaComponent(0.18)
        }

        public static var diffCommentIndicator: NSColor {
            NSColor.systemYellow.withAlphaComponent(0.8)
        }

        // MARK: - Strip / split chrome

        public static var splitDividerBackground: NSColor {
            NSColor(calibratedWhite: 0.42, alpha: 0.9)
        }

        public static var quickTerminalBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.35)
        }

        // MARK: - Minimap palette

        public static var minimapTileBackground: NSColor {
            NSColor(calibratedWhite: 0.18, alpha: 0.94)
        }

        public static var minimapTileBorder: NSColor {
            NSColor.white.withAlphaComponent(0.18)
        }

        public static var minimapLetterPillBackground: NSColor {
            NSColor.black.withAlphaComponent(0.86)
        }

        public static var minimapInternalDivider: NSColor {
            NSColor.white.withAlphaComponent(0.18)
        }

        public static var minimapPaneIdleText: NSColor {
            NSColor.white.withAlphaComponent(0.62)
        }

        public static var pendingBorder: NSColor {
            .systemCyan
        }

        // MARK: - Agent attention

        public static var agentAttentionBorder: NSColor {
            NSColor(calibratedRed: 0.28, green: 0.64, blue: 1.0, alpha: 1.0)
        }

        public static var agentAttentionBackground: NSColor {
            agentAttentionBorder.withAlphaComponent(0.18)
        }

        public static var agentAttentionPaneBackground: NSColor {
            agentAttentionBorder.withAlphaComponent(0.14)
        }

        public static var agentAttentionIcon: NSColor {
            NSColor(calibratedRed: 0.62, green: 0.84, blue: 1.0, alpha: 1.0)
        }

        // MARK: - Status / running indicators

        public static var runningIndicator: NSColor {
            .systemGreen
        }

        public static var vimModeAccent: NSColor {
            .systemYellow
        }

        // MARK: - Composer chrome

        public static var composerBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.65)
        }

        public static var composerBackground: NSColor {
            NSColor.windowBackgroundColor.withAlphaComponent(0.92)
        }

        public static var composerPromptBackground: NSColor {
            NSColor.textBackgroundColor.withAlphaComponent(0.28)
        }

        public static var composerPromptBorder: NSColor {
            NSColor.separatorColor.withAlphaComponent(0.5)
        }

        public static var composerResponseBackground: NSColor {
            NSColor.controlBackgroundColor.withAlphaComponent(0.78)
        }

        // MARK: - Key recorder

        public static var keyRecorderRecordingBackground: NSColor {
            NSColor.selectedControlColor.withAlphaComponent(0.3)
        }

        public static var keyRecorderIdleBackground: NSColor {
            NSColor.textBackgroundColor.withAlphaComponent(0.5)
        }
    }

    public enum Opacity {
        public static let hairline: Double = 0.10
    }

    public enum Duration {
        public static let transition: Double = 0.22
    }

    public enum Radius {
        public static let control: CGFloat = 5
        public static let small: CGFloat = 6
        public static let medium: CGFloat = 10
        public static let overlay: CGFloat = 12
        public static let composer: CGFloat = 18
        public static let pill: CGFloat = 9
        public static let tile: CGFloat = 7
        public static let bubble: CGFloat = 14
        public static let largeBubble: CGFloat = 22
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
        public static let toolbarIconButton = NSSize(width: 24, height: 22)
        public static let sidebarControlButton = NSSize(width: 22, height: 20)
        public static let sidebarRowHeight: CGFloat = 22
        public static let sidebarInteractionRowHeight: CGFloat = 50
        public static let sidebarIcon: CGFloat = 16
        public static let sidebarTrailingBadgeWidth: CGFloat = 18
        public static let sidebarMetaWidth: CGFloat = 44
        public static let sidebarIndentation: CGFloat = 14
        public static let overlaySearchHeight: CGFloat = 32
        public static let statusDot: CGFloat = 6
        public static let kindDot: CGFloat = 8

        public static let entryHeaderHeight: CGFloat = 28
        public static let workspaceTabHeight: CGFloat = 26
        public static let diffFileHeaderHeight: CGFloat = 34
        public static let diffHunkHeaderHeight: CGFloat = 28
        public static let diffLineHeight: CGFloat = 24
        public static let splitDividerThickness: CGFloat = 4
        public static let internalDividerThickness: CGFloat = 1
        public static let minimapTileWidth: CGFloat = 210
        public static let minimapKindBarHeight: CGFloat = 2
        public static let letterPillHeight: CGFloat = 18
        public static let letterPillMinWidth: CGFloat = 22
    }

    public enum AgentAttention {
        public static let workspaceTabIconSymbolName = "bell.badge.fill"
        public static let workspaceTabIconSize = NSSize(width: 13, height: 13)
        public static let workspaceTabBorderWidth: CGFloat = 1
        public static let cardBorderWidth: CGFloat = 2
        public static let paneBorderWidth: CGFloat = 2
        public static let minimapWorkspaceBorderWidth: CGFloat = 2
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
    case monospaceDigitCaption
    case monospaceDigitSmall
    case monospaceSmallBold
    case monospaceBodyBold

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
        case .monospaceDigitCaption:
            return .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        case .monospaceDigitSmall:
            return .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        case .monospaceSmallBold:
            return .monospacedSystemFont(ofSize: 11, weight: .bold)
        case .monospaceBodyBold:
            return .monospacedSystemFont(ofSize: 12, weight: .bold)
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
