import AppKit

// MARK: - CardView

/// Rounded, layered panel with optional border and shadow. Use for entry
/// cards, overlay containers, drawers. Purely visual — no behaviour.
final class CardView: NSView {
    var cornerRadius: CGFloat = Theme.Radius.card { didSet { needsLayoutLayer() } }
    var fill: NSColor = Theme.surfaceElevated { didSet { needsLayoutLayer() } }
    var borderColor: NSColor? = Theme.borderQuiet { didSet { needsLayoutLayer() } }
    var borderWidth: CGFloat = Theme.Stroke.hairline { didSet { needsLayoutLayer() } }
    var cardShadow: Theme.Shadow? { didSet { applyShadow() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        needsLayoutLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        needsLayoutLayer()
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.backgroundColor = fill.cgColor
        if let borderColor, borderWidth > 0 {
            layer.borderColor = borderColor.cgColor
            layer.borderWidth = borderWidth
        } else {
            layer.borderWidth = 0
        }
        applyShadow()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayoutLayer()
    }

    private func needsLayoutLayer() { needsDisplay = true }

    private func applyShadow() {
        guard let layer else { return }
        if let cardShadow {
            cardShadow.apply(to: layer)
        } else {
            layer.shadowOpacity = 0
        }
    }
}

// MARK: - HairlineDivider

/// 1pt horizontal or vertical hairline using the designed border colour.
final class HairlineDivider: NSView {
    enum Orientation { case horizontal, vertical }

    var orientation: Orientation = .horizontal
    var color: NSColor = Theme.border

    init(orientation: Orientation = .horizontal, color: NSColor = Theme.border) {
        self.orientation = orientation
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = color.cgColor
        translatesAutoresizingMaskIntoConstraints = false
        if orientation == .horizontal {
            heightAnchor.constraint(equalToConstant: 1).isActive = true
        } else {
            widthAnchor.constraint(equalToConstant: 1).isActive = true
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }
}

// MARK: - ChipView

/// Small rounded pill, used for keybinds, counts, filter tags, workspace pills.
class ChipView: NSView {
    enum Style {
        case neutral
        case mono
        case accent(Theme.AccentRole)
        case outline
    }

    private let label = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private var style: Style = .neutral
    private var iconSystemName: String?

    /// Visible text.
    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue; invalidateIntrinsicContentSize() }
    }

    /// Optional leading SF Symbol.
    var iconName: String? {
        didSet {
            iconSystemName = iconName
            refreshIcon()
            invalidateIntrinsicContentSize()
        }
    }

    var verticalPadding: CGFloat = 3
    var horizontalPadding: CGFloat = 8
    var cornerRadius: CGFloat = Theme.Radius.chip
    var useMonoFont: Bool = true

    init(text: String = "", style: Style = .neutral, mono: Bool = true) {
        self.style = style
        self.useMonoFont = mono
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        translatesAutoresizingMaskIntoConstraints = false
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.isHidden = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.isEditable = false
        label.isSelectable = false
        label.drawsBackground = false
        label.isBordered = false
        addSubview(iconView)
        addSubview(label)
        refreshFont()
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 11),
            iconView.heightAnchor.constraint(equalToConstant: 11),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding),
        ])
        leadingLabelConstraint = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding)
        leadingLabelConstraint?.isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    private var leadingLabelConstraint: NSLayoutConstraint?

    func setStyle(_ style: Style) {
        self.style = style
        needsDisplay = true
        refreshFont()
    }

    private func refreshFont() {
        let font: NSFont = useMonoFont
            ? Typography.mono(Typography.monoSize, weight: .medium)
            : Typography.secondary(Typography.secondarySize, weight: .medium)
        label.font = font
        label.textColor = textColor
    }

    private var textColor: NSColor {
        switch style {
        case .neutral: return Theme.textSecondary
        case .mono: return Theme.textSecondary
        case .accent(let role): return Theme.accent(role)
        case .outline: return Theme.textSecondary
        }
    }

    private var backgroundColor: NSColor {
        switch style {
        case .neutral: return Theme.surfaceInset
        case .mono: return Theme.surfaceInset
        case .accent(let role): return Theme.tint(role, alpha: 0.18)
        case .outline: return .clear
        }
    }

    private var strokeColor: NSColor {
        switch style {
        case .neutral: return Theme.borderQuiet
        case .mono: return Theme.borderQuiet
        case .accent(let role): return Theme.accent(role).withAlphaComponent(0.55)
        case .outline: return Theme.border
        }
    }

    private func refreshIcon() {
        if let name = iconSystemName,
           let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            iconView.image = image
            iconView.contentTintColor = textColor
            iconView.isHidden = false
            leadingLabelConstraint?.constant = horizontalPadding + 11 + 4
        } else {
            iconView.image = nil
            iconView.isHidden = true
            leadingLabelConstraint?.constant = horizontalPadding
        }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.backgroundColor = backgroundColor.cgColor
        layer.borderColor = strokeColor.cgColor
        layer.borderWidth = Theme.Stroke.hairline
        label.textColor = textColor
        iconView.contentTintColor = textColor
    }

    override var intrinsicContentSize: NSSize {
        let baseHeight: CGFloat = useMonoFont ? 18 : 18
        let labelSize = label.intrinsicContentSize
        let iconContribution: CGFloat = (iconSystemName != nil) ? (11 + 4) : 0
        let width = horizontalPadding * 2 + iconContribution + ceil(labelSize.width)
        return NSSize(width: width, height: baseHeight)
    }
}

// MARK: - KeybindBadge

/// Dedicated chip for keyboard shortcut display (mono, bordered, tight).
final class KeybindBadge: ChipView {
    init(keyEquivalent: String) {
        super.init(text: keyEquivalent, style: .outline, mono: true)
        verticalPadding = 2
        horizontalPadding = 6
        cornerRadius = 4
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - IconButton

/// Borderless square button with an SF Symbol icon and hover highlight. Use
/// anywhere we'd otherwise reach for `NSButton` + a text glyph.
final class IconButton: NSView {

    var action: (() -> Void)?
    var tooltip: String? { didSet { toolTip = tooltip } }
    var tint: NSColor = Theme.textSecondary { didSet { update() } }
    var hoverTint: NSColor = Theme.textPrimary { didSet { update() } }
    var size: CGFloat = 24 { didSet { invalidateIntrinsicContentSize() } }
    var symbolPointSize: CGFloat = 11
    var isPressed: Bool = false { didSet { update() } }

    private let imageView = NSImageView()
    private var trackingArea: NSTrackingArea?
    private var isHovering = false { didSet { update() } }
    private var iconName: String = ""

    init(iconName: String, size: CGFloat = 24) {
        self.size = size
        self.iconName = iconName
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: symbolPointSize + 2),
            imageView.heightAnchor.constraint(equalToConstant: symbolPointSize + 2),
        ])
        setIcon(iconName)
        update()
    }
    required init?(coder: NSCoder) { fatalError() }

    func setIcon(_ systemName: String) {
        iconName = systemName
        let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
        imageView.image = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    override var intrinsicContentSize: NSSize { NSSize(width: size, height: size) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false; isPressed = false }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseUp(with event: NSEvent) {
        if isPressed { action?() }
        isPressed = false
    }

    private func update() {
        guard let layer else { return }
        layer.cornerRadius = 5
        let bg: NSColor
        if isPressed { bg = Theme.surfaceSelected }
        else if isHovering { bg = Theme.surfaceHover }
        else { bg = .clear }
        layer.backgroundColor = bg.cgColor
        imageView.contentTintColor = isHovering ? hoverTint : tint
    }
}

// MARK: - CustomToggle

/// Pill-shaped on/off switch. Matches the design rather than the `NSSwitch`
/// stock control, which is visibly off-model.
final class CustomToggle: NSView {
    private(set) var isOn: Bool = false
    var onChange: ((Bool) -> Void)?
    var tint: NSColor = Theme.accent(.palette)

    private let thumb = NSView()

    init(isOn: Bool = false) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 8
        thumb.layer?.backgroundColor = NSColor.white.cgColor
        addSubview(thumb)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 32),
            heightAnchor.constraint(equalToConstant: 18),
        ])
        self.isOn = isOn
        applyStyle(animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        applyStyle(animated: false)
    }

    override func mouseDown(with event: NSEvent) {
        setOn(!isOn, animated: true)
        onChange?(isOn)
    }

    func setOn(_ value: Bool, animated: Bool) {
        isOn = value
        applyStyle(animated: animated)
    }

    private func applyStyle(animated: Bool) {
        let thumbSize: CGFloat = 14
        let padding: CGFloat = 2
        let offX = isOn ? bounds.width - thumbSize - padding : padding
        let frame = CGRect(x: offX, y: padding, width: thumbSize, height: thumbSize)
        let bgColor = isOn ? tint : Theme.surfaceInset
        let borderColor = isOn ? tint.withAlphaComponent(0.7) : Theme.border
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.allowsImplicitAnimation = true
                thumb.frame = frame
                layer?.backgroundColor = bgColor.cgColor
                layer?.borderColor = borderColor.cgColor
                layer?.borderWidth = 1
            }
        } else {
            thumb.frame = frame
            layer?.backgroundColor = bgColor.cgColor
            layer?.borderColor = borderColor.cgColor
            layer?.borderWidth = 1
        }
    }
}

// MARK: - StatusDot

/// Small filled circle used as a status indicator in entry headers.
final class StatusDot: NSView {
    enum Shape { case circle, diamond }

    var color: NSColor = Theme.accent(.terminalIdle) { didSet { needsDisplay = true } }
    var shape: Shape = .circle { didSet { needsDisplay = true } }
    var diameter: CGFloat = 8 { didSet { invalidateIntrinsicContentSize() } }

    init(color: NSColor = Theme.accent(.terminalIdle), shape: Shape = .circle, diameter: CGFloat = 8) {
        self.color = color
        self.shape = shape
        self.diameter = diameter
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: diameter, height: diameter) }

    override func draw(_ dirtyRect: NSRect) {
        let rect = NSRect(
            x: (bounds.width - diameter) / 2,
            y: (bounds.height - diameter) / 2,
            width: diameter, height: diameter
        )
        let path: NSBezierPath
        switch shape {
        case .circle:
            path = NSBezierPath(ovalIn: rect)
        case .diamond:
            path = NSBezierPath()
            path.move(to: NSPoint(x: rect.midX, y: rect.maxY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.midY))
            path.line(to: NSPoint(x: rect.midX, y: rect.minY))
            path.line(to: NSPoint(x: rect.minX, y: rect.midY))
            path.close()
        }
        color.setFill()
        path.fill()
    }
}

// MARK: - KindBadge

/// 20x20 rounded-square badge carrying the entry-kind icon. Sits on the
/// leading edge of every entry header.
final class KindBadge: NSView {
    private let iconView = NSImageView()
    private var role: Theme.AccentRole = .terminal
    private var symbolName: String = "terminal"

    init(role: Theme.AccentRole = .terminal, systemName: String = "terminal") {
        self.role = role
        self.symbolName = systemName
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 20),
            heightAnchor.constraint(equalToConstant: 20),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 12),
            iconView.heightAnchor.constraint(equalToConstant: 12),
        ])
        apply()
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(role: Theme.AccentRole, systemName: String) {
        self.role = role
        self.symbolName = systemName
        apply()
    }

    private func apply() {
        guard let layer else { return }
        layer.cornerRadius = 5
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = Theme.accent(role).withAlphaComponent(0.55).cgColor
        layer.backgroundColor = Theme.tint(role, alpha: 0.20).cgColor
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.contentTintColor = Theme.accent(role)
    }
}

// MARK: - HoverableView

/// `NSView` subclass that exposes hover state to callers. Used to drive the
/// hover-visible chrome described in the designs (tab index badges, strip add
/// affordance, minimap hover states).
class HoverableView: NSView {
    var onHoverChange: ((Bool) -> Void)?
    private(set) var isHovering = false
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        onHoverChange?(false)
    }
}

// MARK: - FilterChipRow

/// Horizontal stack of chips — palette / search filter bars.
final class FilterChipRow: NSStackView {
    init(chips: [ChipView] = []) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        orientation = .horizontal
        spacing = 6
        alignment = .centerY
        for chip in chips { addArrangedSubview(chip) }
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - NSImage helper

extension NSImage {
    /// Convenience: produce a tinted copy of the receiver for legacy AppKit
    /// locations that expect an image rather than a symbol configuration.
    func tinted(_ color: NSColor) -> NSImage {
        let copy = self.copy() as! NSImage
        copy.isTemplate = false
        copy.lockFocus()
        color.set()
        let rect = NSRect(origin: .zero, size: copy.size)
        rect.fill(using: .sourceAtop)
        copy.unlockFocus()
        return copy
    }
}
