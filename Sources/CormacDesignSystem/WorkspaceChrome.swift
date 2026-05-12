import AppKit
import SwiftUI

// MARK: - Icon Buttons

public enum CormacIconButtonStyle {
    case toolbarToggle
    case sidebarControl

    public var size: NSSize {
        switch self {
        case .toolbarToggle:
            return CormacDesign.Size.toolbarIconButton
        case .sidebarControl:
            return CormacDesign.Size.sidebarControlButton
        }
    }

    var defaultTintColor: NSColor {
        switch self {
        case .toolbarToggle, .sidebarControl:
            return CormacDesign.Color.sidebarControlInactive
        }
    }
}

public extension NSButton {
    static func cormacIconButton(
        symbolName: String,
        accessibilityLabel: String,
        target: AnyObject?,
        action: Selector?,
        style: CormacIconButtonStyle = .toolbarToggle
    ) -> NSButton {
        let button = NSButton(title: "", target: target, action: action)
        button.applyCormacIconButtonStyle(
            symbolName: symbolName,
            accessibilityLabel: accessibilityLabel,
            target: target,
            action: action,
            style: style
        )
        return button
    }

    func applyCormacIconButtonStyle(
        symbolName: String,
        accessibilityLabel: String,
        target: AnyObject?,
        action: Selector?,
        style: CormacIconButtonStyle = .toolbarToggle
    ) {
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        bezelStyle = .texturedRounded
        isBordered = false
        focusRingType = .none
        controlSize = .small
        contentTintColor = style.defaultTintColor
        toolTip = accessibilityLabel
        setAccessibilityLabel(accessibilityLabel)
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
    }

    func constrainToCormacIconButtonSize(_ style: CormacIconButtonStyle) {
        let size = style.size
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
    }

    func setCormacIconButtonActive(_ active: Bool) {
        contentTintColor = active
            ? CormacDesign.Color.sidebarControlActive
            : CormacDesign.Color.sidebarControlInactive
    }
}

// MARK: - Sidebar Chrome

@MainActor
public final class CormacSidebarBackgroundView: NSVisualEffectView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        material = .sidebar
        state = .followsWindowActiveState
        blendingMode = .behindWindow
        translatesAutoresizingMaskIntoConstraints = false
    }
}

@MainActor
public enum CormacSidebarStyling {
    public static func applyModeControl(_ control: NSSegmentedControl) {
        control.controlSize = .small
        control.segmentDistribution = .fillEqually
    }

    public static func applySearchField(_ searchField: NSSearchField) {
        searchField.applyCormacLabelStyle(.caption)
    }

    public static func applyScrollView(_ scrollView: NSScrollView) {
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.backgroundColor = .clear
    }

    public static func applyOutlineView(_ outlineView: NSOutlineView) {
        outlineView.rowHeight = CormacDesign.Size.sidebarRowHeight
        outlineView.indentationPerLevel = CormacDesign.Size.sidebarIndentation
        outlineView.style = .sourceList
        outlineView.backgroundColor = .clear
    }

    public static func applyInteractionTableView(_ tableView: NSTableView) {
        tableView.rowHeight = CormacDesign.Size.sidebarInteractionRowHeight
        tableView.style = .sourceList
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
    }
}

@MainActor
public final class CormacSidebarResizeHandle: NSView {
    public enum Edge {
        case left
        case right
    }

    public static let hitThickness: CGFloat = 10

    public var currentWidth: () -> CGFloat = { 0 }
    public var availableWidth: () -> CGFloat = { .greatestFiniteMagnitude }
    public var onResize: ((CGFloat) -> Void)?

    private let edge: Edge
    private var dragStartX: CGFloat = 0
    private var dragStartWidth: CGFloat = 0

    public init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
        wantsLayer = true
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var mouseDownCanMoveWindow: Bool { false }

    public override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    public override func mouseDown(with event: NSEvent) {
        dragStartX = event.locationInWindow.x
        dragStartWidth = currentWidth()
        NSCursor.resizeLeftRight.set()
    }

    public override func mouseDragged(with event: NSEvent) {
        let delta: CGFloat
        switch edge {
        case .left:
            delta = dragStartX - event.locationInWindow.x
        case .right:
            delta = event.locationInWindow.x - dragStartX
        }
        let proposed = min(max(0, dragStartWidth + delta), availableWidth())
        onResize?(proposed)
        NSCursor.resizeLeftRight.set()
    }
}

@MainActor
public final class CormacSidebarFileCellView: NSTableCellView {
    public struct Configuration {
        public var title: String
        public var symbolName: String
        public var symbolAccessibilityDescription: String
        public var symbolTintColor: NSColor
        public var trailingText: String?
        public var trailingColor: NSColor

        public init(
            title: String,
            symbolName: String,
            symbolAccessibilityDescription: String,
            symbolTintColor: NSColor = CormacDesign.Color.sidebarIcon,
            trailingText: String? = nil,
            trailingColor: NSColor = CormacDesign.Color.sidebarSecondaryText
        ) {
            self.title = title
            self.symbolName = symbolName
            self.symbolAccessibilityDescription = symbolAccessibilityDescription
            self.symbolTintColor = symbolTintColor
            self.trailingText = trailingText
            self.trailingColor = trailingColor
        }
    }

    private let iconView = NSImageView()
    private let titleField = NSTextField.cormacLabel("", style: .caption)
    private let trailingField = NSTextField.cormacLabel("", style: .monospaceCaptionSemibold)

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func configure(_ configuration: Configuration) {
        titleField.stringValue = configuration.title
        iconView.image = NSImage(
            systemSymbolName: configuration.symbolName,
            accessibilityDescription: configuration.symbolAccessibilityDescription
        )
        iconView.contentTintColor = configuration.symbolTintColor

        if let trailingText = configuration.trailingText {
            trailingField.isHidden = false
            trailingField.stringValue = trailingText
            trailingField.textColor = configuration.trailingColor
        } else {
            trailingField.isHidden = true
            trailingField.stringValue = ""
        }
    }

    private func setup() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        iconView.contentTintColor = CormacDesign.Color.sidebarIcon
        addSubview(iconView)

        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleField)

        trailingField.alignment = .right
        trailingField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(trailingField)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.Sidebar.fileIconLeading),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarIcon),
            iconView.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarIcon),

            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: CormacDesign.Padding.Sidebar.fileIconGap),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: trailingField.leadingAnchor, constant: -CormacDesign.Padding.Sidebar.fileTrailing),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),

            trailingField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.Sidebar.fileTrailing),
            trailingField.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingField.widthAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarTrailingBadgeWidth),
        ])
    }
}

@MainActor
public final class CormacSidebarTwoLineCellView: NSTableCellView {
    public struct Configuration {
        public var title: String
        public var subtitle: String
        public var trailingText: String
        public var toolTip: String?

        public init(
            title: String,
            subtitle: String,
            trailingText: String = "",
            toolTip: String? = nil
        ) {
            self.title = title
            self.subtitle = subtitle
            self.trailingText = trailingText
            self.toolTip = toolTip
        }
    }

    private let titleField = NSTextField.cormacLabel("", style: .captionMedium)
    private let subtitleField = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)
    private let trailingField = NSTextField.cormacLabel("", style: .captionMedium, color: CormacDesign.Color.sidebarSecondaryText)

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func configure(_ configuration: Configuration) {
        titleField.stringValue = configuration.title
        subtitleField.stringValue = configuration.subtitle
        trailingField.stringValue = configuration.trailingText
        toolTip = configuration.toolTip
    }

    private func setup() {
        titleField.lineBreakMode = .byTruncatingTail
        titleField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleField)

        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitleField)

        trailingField.alignment = .right
        trailingField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(trailingField)

        NSLayoutConstraint.activate([
            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.Sidebar.interactionHorizontal),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: trailingField.leadingAnchor, constant: -CormacDesign.Padding.medium),
            titleField.topAnchor.constraint(equalTo: topAnchor, constant: CormacDesign.Padding.Sidebar.interactionTop),

            subtitleField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            subtitleField.trailingAnchor.constraint(lessThanOrEqualTo: trailingField.leadingAnchor, constant: -CormacDesign.Padding.medium),
            subtitleField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: CormacDesign.Padding.Sidebar.interactionSubtitleGap),

            trailingField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.Sidebar.interactionHorizontal),
            trailingField.firstBaselineAnchor.constraint(equalTo: titleField.firstBaselineAnchor),
            trailingField.widthAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarMetaWidth),
        ])
    }
}

// MARK: - Status Bar Chrome

@MainActor
public final class CormacStatusBarChromeView: NSView {
    private let backgroundView: CormacSidebarBackgroundView = {
        let view = CormacSidebarBackgroundView()
        view.state = .active
        view.blendingMode = .withinWindow
        return view
    }()
    private let topBorder = NSView()

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false

        addSubview(backgroundView)

        topBorder.wantsLayer = true
        topBorder.layer?.backgroundColor = CormacDesign.Color.statusBarBorder.cgColor
        topBorder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topBorder)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),

            topBorder.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBorder.topAnchor.constraint(equalTo: topAnchor),
            topBorder.heightAnchor.constraint(equalToConstant: CormacDesign.Size.internalDividerThickness),
        ])
    }

    public func applyTheme() {
        topBorder.layer?.backgroundColor = CormacDesign.Color.statusBarBorder.cgColor
    }
}

// MARK: - Entry Card Chrome

public enum CormacEntryCardState {
    case inactive
    case active
    case attention
}

@MainActor
public final class CormacEntryCardBackgroundView: NSView {
    public var state: CormacEntryCardState = .inactive {
        didSet { updateAppearance() }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        applyCormacLayer(
            backgroundColor: CormacDesign.Color.cardBackground,
            cornerRadius: CormacDesign.CornerRadius.card,
            borderWidth: 0
        )
        layer?.masksToBounds = false
        updateAppearance()
    }

    public func applyTheme() {
        layer?.cornerRadius = CormacDesign.CornerRadius.card
        updateAppearance()
    }

    private func updateAppearance() {
        layer?.backgroundColor = CormacDesign.Color.cardBackground.cgColor
        switch state {
        case .attention:
            layer?.shadowColor = CormacDesign.Color.agentAttentionBorder.cgColor
            layer?.shadowOpacity = 0.32
            layer?.shadowRadius = 10
            layer?.shadowOffset = .zero
        case .active, .inactive:
            layer?.shadowOpacity = 0
        }
    }
}

@MainActor
public final class CormacEntryCardBorderView: NSView {
    public var state: CormacEntryCardState = .inactive {
        didSet { updateAppearance() }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    private func commonInit() {
        applyCormacLayer(
            cornerRadius: CormacDesign.CornerRadius.card,
            borderWidth: 0
        )
        updateAppearance()
    }

    public func applyTheme() {
        layer?.cornerRadius = CormacDesign.CornerRadius.card
        updateAppearance()
    }

    private func updateAppearance() {
        switch state {
        case .attention:
            layer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
            layer?.borderWidth = CormacDesign.AgentAttention.cardBorderWidth
        case .active:
            layer?.borderColor = CormacDesign.Color.activeBorder.cgColor
            layer?.borderWidth = 1
        case .inactive:
            layer?.borderColor = nil
            layer?.borderWidth = 0
        }
    }
}

public enum CormacCardHeaderStyling {
    public static func textColor(isHighlighted: Bool) -> Color {
        Color(nsColor: isHighlighted
            ? CormacDesign.Color.activeCardHeaderText
            : CormacDesign.Color.inactiveCardHeaderText)
    }

    public static func backgroundColor(isHighlighted: Bool) -> Color {
        Color(nsColor: isHighlighted
            ? CormacDesign.Color.activeCardHeaderBackground
            : CormacDesign.Color.inactiveCardHeaderBackground)
    }
}

public struct CormacCardHeaderSymbolButton: View {
    private let systemName: String
    private let tooltip: String
    private let tint: Color
    private let action: () -> Void

    public init(
        systemName: String,
        tooltip: String,
        tint: Color,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.tooltip = tooltip
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: CormacDesign.Typography.body, weight: .semibold))
                .foregroundStyle(tint)
                .frame(
                    width: CormacDesign.Size.headerButton.width,
                    height: CormacDesign.Size.headerButton.height
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }
}

public struct CormacCardHeaderBadge: View {
    private let label: String
    private let color: Color
    private let opacity: Double
    private let tooltip: String

    public init(
        label: String,
        color: Color,
        opacity: Double = 1,
        tooltip: String
    ) {
        self.label = label
        self.color = color
        self.opacity = opacity
        self.tooltip = tooltip
    }

    public var body: some View {
        Text(label)
            .font(.system(size: CormacDesign.Typography.monospaceCaption, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .opacity(opacity)
            .padding(.horizontal, CormacDesign.Padding.CardHeader.badgeHorizontal)
            .help(tooltip)
    }
}
