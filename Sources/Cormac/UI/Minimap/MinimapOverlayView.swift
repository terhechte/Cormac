import AppKit

/// Compact snapshot of the workspace's entries, floating along the bottom of
/// the workspace viewport. Tiles divide the available width equally (no
/// horizontal scroll — everything is always visible at once). Each tile is
/// built as a miniature card summary with a kind chip, index pill, pane
/// status rows, and a scroll-position progress bar.
@MainActor
final class MinimapOverlayView: NSView {
    private let container = CardView()
    private let stackView = NSStackView()
    private var tileViews: [WorkspaceEntry.ID: MinimapTileView] = [:]
    private var trackingArea: NSTrackingArea?

    var onSelect: ((WorkspaceEntry.ID) -> Void)?
    var onMouseInside: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        wantsLayer = true
        layer?.masksToBounds = false

        container.fill = Theme.surfaceElevated.withAlphaComponent(0.92)
        container.cornerRadius = Theme.Radius.panel
        container.borderColor = Theme.borderQuiet
        container.borderWidth = 1
        container.cardShadow = Theme.Shadows.overlay
        container.translatesAutoresizingMaskIntoConstraints = false
        addSubview(container)

        stackView.orientation = .horizontal
        stackView.alignment = .top
        stackView.distribution = .fillEqually
        stackView.spacing = 8
        stackView.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)

        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: leadingAnchor),
            container.trailingAnchor.constraint(equalTo: trailingAnchor),
            container.topAnchor.constraint(equalTo: topAnchor),
            container.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    func update(_ tiles: [MinimapTileData]) {
        var newTiles: [WorkspaceEntry.ID: MinimapTileView] = [:]
        var ordered: [MinimapTileView] = []
        for data in tiles {
            let tile = tileViews[data.entryID] ?? MinimapTileView(entryID: data.entryID)
            tile.onClick = { [weak self] in
                self?.onSelect?(data.entryID)
            }
            tile.configure(with: data)
            newTiles[data.entryID] = tile
            ordered.append(tile)
        }

        for (id, tile) in tileViews where newTiles[id] == nil {
            stackView.removeArrangedSubview(tile)
            tile.removeFromSuperview()
        }

        let existing = stackView.arrangedSubviews.compactMap { $0 as? MinimapTileView }
        if existing.map(\.entryID) != ordered.map(\.entryID) {
            for view in existing { stackView.removeArrangedSubview(view); view.removeFromSuperview() }
            for tile in ordered { stackView.addArrangedSubview(tile) }
        }

        tileViews = newTiles
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onMouseInside?(true) }
    override func mouseExited(with event: NSEvent) { onMouseInside?(false) }
}

// MARK: - MinimapTileData

struct MinimapTileData {
    let entryID: WorkspaceEntry.ID
    /// 1-based index into the workspace's entry list (`01`, `02`, …).
    let index: Int
    let kind: EntryKind
    let panes: [PaneInfo]
    let isActive: Bool
    /// Horizontal scroll progress for this entry (0…1). `nil` when we don't
    /// have a meaningful scroll position to show (e.g. empty pane).
    var scrollProgress: CGFloat? = nil

    struct PaneInfo {
        let title: String
        let isAlive: Bool
    }
}

// MARK: - MinimapTileView

@MainActor
final class MinimapTileView: HoverableView {
    let entryID: WorkspaceEntry.ID

    private let kindBadge = KindBadge()
    private let kindLabel = NSTextField(labelWithString: "")
    private let indexPill = ChipView(style: .outline, mono: true)
    private let panesStack = NSStackView()
    private let progressBar = ProgressBarView()
    private let divider = HairlineDivider(color: Theme.borderQuiet)
    private var isActive = false
    private var kind: EntryKind = .terminal

    var onClick: (() -> Void)?

    init(entryID: WorkspaceEntry.ID) {
        self.entryID = entryID
        super.init(frame: .zero)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.tile
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = Theme.borderQuiet.cgColor
        layer?.backgroundColor = Theme.surfaceInset.cgColor

        kindBadge.translatesAutoresizingMaskIntoConstraints = false
        kindLabel.font = Typography.mono(Typography.technicalSize, weight: .semibold)
        kindLabel.textColor = Theme.textTertiary
        kindLabel.translatesAutoresizingMaskIntoConstraints = false

        indexPill.translatesAutoresizingMaskIntoConstraints = false

        panesStack.orientation = .vertical
        panesStack.alignment = .leading
        panesStack.spacing = 2
        panesStack.translatesAutoresizingMaskIntoConstraints = false

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        divider.translatesAutoresizingMaskIntoConstraints = false

        addSubview(kindBadge)
        addSubview(kindLabel)
        addSubview(indexPill)
        addSubview(divider)
        addSubview(panesStack)
        addSubview(progressBar)

        NSLayoutConstraint.activate([
            kindBadge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            kindBadge.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            kindBadge.widthAnchor.constraint(equalToConstant: 18),
            kindBadge.heightAnchor.constraint(equalToConstant: 18),

            kindLabel.leadingAnchor.constraint(equalTo: kindBadge.trailingAnchor, constant: 6),
            kindLabel.centerYAnchor.constraint(equalTo: kindBadge.centerYAnchor),

            indexPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            indexPill.centerYAnchor.constraint(equalTo: kindBadge.centerYAnchor),

            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            divider.topAnchor.constraint(equalTo: kindBadge.bottomAnchor, constant: 6),

            panesStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            panesStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            panesStack.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 4),

            progressBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            progressBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            progressBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            progressBar.heightAnchor.constraint(equalToConstant: 3),
        ])

        onHoverChange = { [weak self] hovering in
            guard let self else { return }
            if !self.isActive {
                self.layer?.backgroundColor = (hovering ? Theme.surfaceHover : Theme.surfaceInset).cgColor
            }
        }
    }

    func configure(with data: MinimapTileData) {
        kind = data.kind
        let role = EntryKindVisuals.role(for: data.kind)
        kindBadge.configure(role: role, systemName: EntryKindVisuals.symbol(for: data.kind))
        kindLabel.stringValue = EntryKindVisuals.label(for: data.kind).uppercased()
        kindLabel.textColor = Theme.accent(role)
        indexPill.text = String(format: "%02d", data.index)

        for view in panesStack.arrangedSubviews {
            panesStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        if data.panes.isEmpty {
            panesStack.addArrangedSubview(PaneRowView(title: "—", isAlive: false))
        } else {
            for pane in data.panes {
                panesStack.addArrangedSubview(PaneRowView(title: pane.title, isAlive: pane.isAlive))
            }
        }

        progressBar.progress = data.scrollProgress ?? 0
        progressBar.isHidden = data.scrollProgress == nil

        isActive = data.isActive
        updateActiveAppearance(role: role)
    }

    private func updateActiveAppearance(role: Theme.AccentRole) {
        if isActive {
            layer?.borderColor = Theme.accent(role).withAlphaComponent(0.8).cgColor
            layer?.borderWidth = Theme.Stroke.active
            layer?.backgroundColor = Theme.tint(role, alpha: 0.15).cgColor
        } else {
            layer?.borderColor = Theme.borderQuiet.cgColor
            layer?.borderWidth = Theme.Stroke.hairline
            layer?.backgroundColor = Theme.surfaceInset.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

// MARK: - Helpers

@MainActor
private final class PaneRowView: NSView {
    private let dot = NSView()
    private let label = NSTextField(labelWithString: "")

    init(title: String, isAlive: Bool) {
        super.init(frame: .zero)
        wantsLayer = true

        dot.wantsLayer = true
        dot.layer?.backgroundColor = (isAlive
            ? Theme.accent(.terminalRunning)
            : Theme.textMuted).cgColor
        dot.layer?.cornerRadius = 3
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)

        label.font = Typography.mono(Typography.technicalSize, weight: .regular)
        label.textColor = isAlive ? Theme.textPrimary : Theme.textTertiary
        label.stringValue = title.isEmpty ? "Untitled" : title
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
private final class ProgressBarView: NSView {
    var progress: CGFloat = 0 { didSet { needsDisplay = true } }
    private let track = NSView()
    private let fill = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        track.wantsLayer = true
        track.layer?.cornerRadius = 1.5
        track.layer?.backgroundColor = Theme.borderQuiet.cgColor
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 1.5
        fill.layer?.backgroundColor = Theme.accent(.search).cgColor
        addSubview(track)
        addSubview(fill)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        track.frame = bounds
        let clamped = max(0, min(1, progress))
        fill.frame = NSRect(x: 0, y: 0, width: bounds.width * clamped, height: bounds.height)
    }
}

/// Invisible tracking strip that hangs along the bottom of the workspace
/// viewport. Hovering into it triggers the minimap's auto-summon path.
@MainActor
final class MinimapHoverEdgeView: NSView {
    static let height: CGFloat = 8
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
