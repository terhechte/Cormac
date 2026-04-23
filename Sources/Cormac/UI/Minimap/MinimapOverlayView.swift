import AppKit

/// Compact snapshot of the workspace's entries, floating along the bottom of
/// the workspace viewport. Tiles divide the available width equally (no
/// horizontal scroll — everything is always visible at once), and each tile
/// shows a kind-colored top bar, an entry index badge, and a short list of
/// pane rows (colored dot + pane title). The active tile gets an accent
/// outline.
///
/// Summoned two ways:
///   1. ⌘. pins the minimap open until toggled off.
///   2. Hovering the very bottom of the workspace viewport opens it in
///      "auto" mode; leaving the combined hover band + minimap collapses it
///      again after a short grace period.
@MainActor
final class MinimapOverlayView: NSView {
    /// Target per-tile width when the workspace has room for everyone.
    /// Tiles shrink below this when there are more cards than fit; they
    /// never grow larger. With 1 card the minimap is ~162 pt wide
    /// (one tile + insets), not the full window width.
    static let targetTileWidth: CGFloat = 150
    static let tileSpacing: CGFloat = 8
    static let horizontalInset: CGFloat = 10

    private let background = NSVisualEffectView()
    private let stackView = NSStackView()
    private var tileViews: [WorkspaceEntry.ID: MinimapTileView] = [:]
    private var trackingArea: NSTrackingArea?

    var onSelect: ((WorkspaceEntry.ID) -> Void)?
    /// Called whenever the mouse enters or leaves the minimap panel. The
    /// controller uses this to extend or cancel the auto-hide grace when
    /// the minimap is in hover-summoned mode.
    var onMouseInside: ((Bool) -> Void)?

    /// Width that fits every tile at its target size plus insets. The
    /// controller caps this to the available viewport width before
    /// applying it.
    var idealWidth: CGFloat {
        guard !tileViews.isEmpty else { return 0 }
        let count = CGFloat(tileViews.count)
        return count * Self.targetTileWidth
            + (count - 1) * Self.tileSpacing
            + Self.horizontalInset * 2
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.06).cgColor

        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .withinWindow
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)

        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.distribution = .fillEqually
        stackView.spacing = Self.tileSpacing
        stackView.edgeInsets = NSEdgeInsets(top: 8, left: Self.horizontalInset, bottom: 8, right: Self.horizontalInset)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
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
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onMouseInside?(true) }
    override func mouseExited(with event: NSEvent) { onMouseInside?(false) }
}

/// Snapshot of a single entry for the minimap. Pre-computed by the controller
/// so `MinimapOverlayView` stays display-only.
struct MinimapTileData {
    let entryID: WorkspaceEntry.ID
    /// 1-based index into the workspace's entry list (`01`, `02`, …).
    let index: Int
    let kind: EntryKind
    let panes: [PaneInfo]
    let isActive: Bool

    struct PaneInfo {
        let title: String
        let isAlive: Bool
    }
}

@MainActor
final class MinimapTileView: NSView {
    let entryID: WorkspaceEntry.ID
    private let kindBar = NSView()
    private let indexLabel = NSTextField(labelWithString: "")
    private let panesStack = NSStackView()
    private var isActive = false

    var onClick: (() -> Void)?

    init(entryID: WorkspaceEntry.ID) {
        self.entryID = entryID
        super.init(frame: .zero)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
        layer?.backgroundColor = NSColor(calibratedWhite: 0.15, alpha: 0.6).cgColor

        kindBar.wantsLayer = true
        kindBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(kindBar)

        indexLabel.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
        indexLabel.textColor = .tertiaryLabelColor
        indexLabel.alignment = .right
        indexLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(indexLabel)

        panesStack.orientation = .vertical
        panesStack.alignment = .leading
        panesStack.spacing = 2
        panesStack.distribution = .fillProportionally
        panesStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panesStack)

        NSLayoutConstraint.activate([
            kindBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            kindBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            kindBar.topAnchor.constraint(equalTo: topAnchor),
            kindBar.heightAnchor.constraint(equalToConstant: 4),

            indexLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            indexLabel.topAnchor.constraint(equalTo: kindBar.bottomAnchor, constant: 2),
            indexLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),

            panesStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            panesStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            panesStack.topAnchor.constraint(equalTo: kindBar.bottomAnchor, constant: 4),
            panesStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -6),
        ])
    }

    func configure(with data: MinimapTileData) {
        kindBar.layer?.backgroundColor = Self.color(for: data.kind).cgColor
        indexLabel.stringValue = String(format: "%02d", data.index)

        // Swap out the pane rows. Cheap enough at this scale to rebuild from
        // scratch — tiles themselves are reused across refreshes so the
        // visible flicker stays minimal.
        for view in panesStack.arrangedSubviews {
            panesStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        if data.panes.isEmpty {
            panesStack.addArrangedSubview(PaneRowView(title: "—", isAlive: false))
        } else {
            for (idx, pane) in data.panes.enumerated() {
                if idx > 0 {
                    panesStack.addArrangedSubview(SeparatorView())
                }
                panesStack.addArrangedSubview(PaneRowView(title: pane.title, isAlive: pane.isAlive))
            }
        }

        isActive = data.isActive
        updateActiveAppearance()
    }

    private func updateActiveAppearance() {
        if isActive {
            layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.9).cgColor
            layer?.borderWidth = 2
        } else {
            layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
            layer?.borderWidth = 1
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    private static func color(for kind: EntryKind) -> NSColor {
        switch kind {
        case .terminal: return .systemGreen
        case .webView: return .systemBlue
        case .image: return .systemPurple
        case .fileList: return .systemTeal
        }
    }
}

@MainActor
private final class PaneRowView: NSView {
    private let dot = NSView()
    private let label = NSTextField(labelWithString: "")

    init(title: String, isAlive: Bool) {
        super.init(frame: .zero)
        wantsLayer = true

        dot.wantsLayer = true
        dot.layer?.backgroundColor = (isAlive ? NSColor.systemGreen : NSColor.tertiaryLabelColor).cgColor
        dot.layer?.cornerRadius = 3
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)

        label.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        label.textColor = isAlive ? .labelColor : .secondaryLabelColor
        label.stringValue = title.isEmpty ? "Untitled" : String.sanitizedForAppKit(title)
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

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
private final class SeparatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }

    /// Don't swallow clicks — pass them through to whatever's underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
