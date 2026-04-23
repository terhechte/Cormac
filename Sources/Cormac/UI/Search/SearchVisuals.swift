import AppKit

// MARK: - ScopePillSelector

/// Two-line pill selector, replaces the stock `NSSegmentedControl` used by
/// ⌘F. Each segment shows a bold title and (optional) secondary subtitle.
/// Exposes the same callsite surface as the old segmented control: callers
/// call `selectedSegment`/`setLabel(_:forSegment:)` and receive a `target`/
/// `action` callback on change.
@MainActor
final class ScopePillSelector: NSView {
    weak var target: AnyObject?
    var action: Selector?

    private var segments: [SegmentButton] = []
    private let stack = NSStackView()
    private var _selectedSegment: Int = 0

    var selectedSegment: Int {
        get { _selectedSegment }
        set {
            _selectedSegment = newValue
            refresh()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func setSegments(_ items: [(title: String, subtitle: String?)]) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        segments.removeAll()
        for (index, item) in items.enumerated() {
            let button = SegmentButton(
                title: item.title,
                subtitle: item.subtitle,
                index: index
            )
            button.onClick = { [weak self] idx in
                self?._selectedSegment = idx
                self?.refresh()
                if let target = self?.target, let action = self?.action {
                    _ = target.perform(action, with: self)
                }
            }
            segments.append(button)
            stack.addArrangedSubview(button)
        }
        refresh()
    }

    func setSubtitle(_ subtitle: String?, forSegment index: Int) {
        guard segments.indices.contains(index) else { return }
        segments[index].update(subtitle: subtitle)
    }

    private func refresh() {
        for (index, button) in segments.enumerated() {
            button.setSelected(index == _selectedSegment)
        }
    }

    @MainActor
    final class SegmentButton: NSView {
        var onClick: ((Int) -> Void)?

        private let titleLabel = NSTextField(labelWithString: "")
        private let subtitleLabel = NSTextField(labelWithString: "")
        private let index: Int
        private var isSelected = false
        private var isHovering = false { didSet { refresh() } }
        private var trackingArea: NSTrackingArea?

        init(title: String, subtitle: String?, index: Int) {
            self.index = index
            super.init(frame: .zero)
            wantsLayer = true
            translatesAutoresizingMaskIntoConstraints = false

            titleLabel.stringValue = title
            titleLabel.font = Typography.body(Typography.bodySize, weight: .semibold)
            titleLabel.textColor = Theme.textPrimary
            titleLabel.alignment = .center
            titleLabel.translatesAutoresizingMaskIntoConstraints = false

            subtitleLabel.stringValue = subtitle ?? ""
            subtitleLabel.isHidden = subtitle == nil
            subtitleLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
            subtitleLabel.textColor = Theme.textTertiary
            subtitleLabel.alignment = .center
            subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

            let stack = NSStackView(views: [titleLabel, subtitleLabel])
            stack.orientation = .vertical
            stack.spacing = 2
            stack.alignment = .centerX
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)

            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: centerYAnchor),
                heightAnchor.constraint(greaterThanOrEqualToConstant: 42),
            ])
            refresh()
        }
        required init?(coder: NSCoder) { fatalError() }

        func update(subtitle: String?) {
            subtitleLabel.stringValue = subtitle ?? ""
            subtitleLabel.isHidden = subtitle == nil
        }

        func setSelected(_ value: Bool) {
            isSelected = value
            refresh()
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea { removeTrackingArea(existing) }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self
            )
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) { isHovering = true }
        override func mouseExited(with event: NSEvent) { isHovering = false }

        override func mouseDown(with event: NSEvent) {
            onClick?(index)
        }

        private func refresh() {
            guard let layer else { return }
            layer.cornerRadius = Theme.Radius.card
            layer.cornerCurve = .continuous
            layer.borderWidth = 1
            if isSelected {
                layer.backgroundColor = Theme.tint(.search, alpha: 0.18).cgColor
                layer.borderColor = Theme.accent(.search).withAlphaComponent(0.8).cgColor
                titleLabel.textColor = Theme.textPrimary
                subtitleLabel.textColor = Theme.accent(.search)
            } else if isHovering {
                layer.backgroundColor = Theme.surfaceHover.cgColor
                layer.borderColor = Theme.borderQuiet.cgColor
                titleLabel.textColor = Theme.textPrimary
                subtitleLabel.textColor = Theme.textTertiary
            } else {
                layer.backgroundColor = Theme.surfaceInset.cgColor
                layer.borderColor = Theme.borderQuiet.cgColor
                titleLabel.textColor = Theme.textSecondary
                subtitleLabel.textColor = Theme.textMuted
            }
        }
    }
}

// MARK: - FilterPillToggle

/// Pill chip with a boolean on/off state. Used for the Live Terminals / Web
/// Views / Past Sessions source filters.
@MainActor
final class FilterPillToggle: NSView {
    var onChange: ((Bool) -> Void)?

    var isOn: Bool { didSet { if oldValue != isOn { refresh(); onChange?(isOn) } } }
    var isEnabled: Bool = true { didSet { refresh() } }
    var count: Int? = nil { didSet { refreshLabel() } }
    var title: String { didSet { refreshLabel() } }

    private let label = NSTextField(labelWithString: "")
    private let badge = NSTextField(labelWithString: "")
    private let dot = NSView()
    private var trackingArea: NSTrackingArea?
    private var isHovering = false { didSet { refresh() } }

    init(title: String, isOn: Bool = true, count: Int? = nil) {
        self.title = title
        self.isOn = isOn
        self.count = count
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = Typography.body(Typography.secondarySize, weight: .medium)
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.font = Typography.mono(Typography.technicalSize, weight: .medium)
        badge.alignment = .center
        dot.wantsLayer = true
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)
        addSubview(label)
        addSubview(badge)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 24),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 10),
        ])
        refreshLabel()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isOn.toggle()
    }

    private func refreshLabel() {
        label.stringValue = title
        if let count {
            badge.stringValue = "\(count)"
            badge.isHidden = false
        } else {
            badge.isHidden = true
        }
    }

    private func refresh() {
        guard let layer else { return }
        layer.cornerRadius = Theme.Radius.chip + 2
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        let bg: NSColor
        let stroke: NSColor
        let dotColor: NSColor
        let textColor: NSColor
        let alpha: CGFloat = isEnabled ? 1.0 : 0.4
        if isOn {
            bg = Theme.tint(.terminal, alpha: 0.15)
            stroke = Theme.accent(.terminal).withAlphaComponent(0.55)
            dotColor = Theme.accent(.terminal)
            textColor = Theme.textPrimary
        } else {
            bg = isHovering ? Theme.surfaceHover : Theme.surfaceInset
            stroke = Theme.borderQuiet
            dotColor = Theme.textMuted
            textColor = Theme.textTertiary
        }
        layer.backgroundColor = bg.cgColor
        layer.borderColor = stroke.cgColor
        label.textColor = textColor
        badge.textColor = textColor
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = dotColor.cgColor
        alphaValue = alpha
    }
}

// MARK: - FilterPopupChip

/// Pop-up chip. Trailing chevron, opens a menu. Reports selection via
/// `onSelect(representedObject)`. Matches the pill style of the source
/// toggles so filters visually belong to the same row.
@MainActor
final class FilterPopupChip: NSView {
    var onSelect: ((Any?) -> Void)?
    var menuTitle: String = "" { didSet { refreshLabel() } }

    private let label = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private let menuImpl = NSMenu()
    private var trackingArea: NSTrackingArea?
    private var isHovering = false { didSet { refresh() } }

    init(title: String) {
        self.menuTitle = title
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = Typography.body(Typography.secondarySize, weight: .medium)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        chevron.contentTintColor = Theme.textTertiary
        addSubview(label)
        addSubview(chevron)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 24),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.heightAnchor.constraint(equalToConstant: 10),
            trailingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 10),
        ])
        refreshLabel()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func addItem(title: String, representedObject: Any?) {
        let item = NSMenuItem(title: title, action: #selector(itemSelected(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = representedObject
        menuImpl.addItem(item)
    }

    @objc private func itemSelected(_ sender: NSMenuItem) {
        menuTitle = sender.title
        refreshLabel()
        onSelect?(sender.representedObject)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }
    override func mouseDown(with event: NSEvent) {
        let menuOrigin = NSPoint(x: 0, y: bounds.maxY + 4)
        menuImpl.popUp(positioning: nil, at: menuOrigin, in: self)
    }

    private func refreshLabel() {
        label.stringValue = menuTitle
    }

    private func refresh() {
        guard let layer else { return }
        layer.cornerRadius = Theme.Radius.chip + 2
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        let bg = isHovering ? Theme.surfaceHover : Theme.surfaceInset
        layer.backgroundColor = bg.cgColor
        layer.borderColor = Theme.borderQuiet.cgColor
        label.textColor = Theme.textSecondary
    }
}

// MARK: - FooterHintRow

/// Designed key-hint row for overlay footers. Each hint is `<chip> <label>`.
@MainActor
final class FooterHintRow: NSStackView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        orientation = .horizontal
        alignment = .centerY
        spacing = 10
    }
    required init?(coder: NSCoder) { fatalError() }

    func setHints(_ items: [(key: String, label: String)]) {
        for view in arrangedSubviews {
            removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for item in items {
            let chip = KeybindBadge(keyEquivalent: item.key)
            let label = NSTextField(labelWithString: item.label)
            label.font = Typography.mono(Typography.technicalSize, weight: .regular)
            label.textColor = Theme.textTertiary
            label.isBordered = false
            label.drawsBackground = false
            let group = NSStackView(views: [chip, label])
            group.orientation = .horizontal
            group.spacing = 4
            group.alignment = .centerY
            addArrangedSubview(group)
        }
    }
}
