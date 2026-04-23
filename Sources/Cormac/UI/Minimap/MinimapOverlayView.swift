import AppKit

/// Compact snapshot of the workspace's entries, floating along the bottom of
/// the workspace viewport. Tiles divide the available width equally (no
/// horizontal scroll — everything is always visible at once), and each tile
/// shows a kind-colored top bar, a keyboard-shortcut letter, and a short
/// list of pane rows (colored dot + pane title + optional digit badge). The
/// active tile gets an accent outline.
///
/// Summoned two ways:
///   1. ⌘. pins the minimap open until toggled off. Pinned mode makes the
///      overlay first responder so the user can jump to a card by pressing
///      its letter (a–z, then A–Z). If the chosen card has multiple panes,
///      the next keystroke (1–9, 0) picks the pane; otherwise the single
///      pane is focused immediately.
///   2. Hovering the very bottom of the workspace viewport opens it in
///      "auto" mode; leaving the combined hover band + minimap collapses it
///      again after a short grace period. Auto mode doesn't capture the
///      keyboard — keep typing in your terminal as normal.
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
    private var keyInputEnabled = false

    var onSelect: ((WorkspaceEntry.ID) -> Void)?
    /// Called whenever the mouse enters or leaves the minimap panel. The
    /// controller uses this to extend or cancel the auto-hide grace when
    /// the minimap is in hover-summoned mode.
    var onMouseInside: ((Bool) -> Void)?
    /// Called when keyboard input is enabled and the user presses a key.
    /// Return `true` if the event was handled (swallow it); `false` lets
    /// it fall through to the default responder chain.
    var onKey: ((NSEvent) -> Bool)?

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

    // MARK: - Keyboard input (pinned mode only)

    /// Flip on when the user pins the minimap, off when unpinned. Gates
    /// `acceptsFirstResponder` so the hover-summoned minimap doesn't
    /// fight the active terminal for focus.
    func setKeyInputEnabled(_ enabled: Bool) {
        keyInputEnabled = enabled
    }

    override var acceptsFirstResponder: Bool { keyInputEnabled && !isHidden }

    override func keyDown(with event: NSEvent) {
        if let handler = onKey, handler(event) { return }
        super.keyDown(with: event)
    }

    /// Belt-and-braces Escape handling. `keyDown` catches Escape via
    /// keyCode for the common path, but AppKit also routes Escape through
    /// `cancelOperation(_:)` in a few edge cases (e.g. when the view
    /// relinquishes first responder briefly). Forward both paths to the
    /// key handler so dismissal is reliable.
    override func cancelOperation(_ sender: Any?) {
        if let event = NSApp.currentEvent, let handler = onKey, handler(event) { return }
        super.cancelOperation(sender)
    }
}

/// Snapshot of a single entry for the minimap. Pre-computed by the controller
/// so `MinimapOverlayView` stays display-only.
struct MinimapTileData {
    let entryID: WorkspaceEntry.ID
    /// 1-based index into the workspace's entry list (`01`, `02`, …).
    let index: Int
    /// Keyboard shortcut letter assigned to this tile — `"a"` through `"Z"`.
    /// `nil` for entries past the 52nd (ran out of letters).
    let letter: String?
    let kind: EntryKind
    let panes: [PaneInfo]
    let isActive: Bool
    /// True when the user typed this tile's letter and the controller is
    /// now waiting for a pane digit. Distinct from `isActive`, which tracks
    /// the workspace's currently-focused entry.
    let isPending: Bool

    struct PaneInfo {
        let title: String
        let isAlive: Bool
        /// `"1"`–`"9"`, `"0"`, or `nil`. Set only for the active/pending
        /// tile when digit-selection is useful (multi-pane entry).
        let digit: String?
    }
}

@MainActor
final class MinimapTileView: NSView {
    let entryID: WorkspaceEntry.ID
    private let kindBar = NSView()
    // Seeded with a one-char placeholder so AutoLayout can resolve the
    // label's intrinsic size on first layout. `configure(with:)` replaces
    // the string before the tile is ever visible.
    private let letterBadge = NSTextField(labelWithString: "·")
    private let indexLabel = NSTextField(labelWithString: "00")
    private let panesStack = NSStackView()
    private var isActive = false
    private var isPending = false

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

        // The letter floats in the top-right corner as a bold pill —
        // prominent enough to scan but compact so it doesn't steal height
        // from the pane list.
        letterBadge.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
        letterBadge.textColor = .labelColor
        letterBadge.alignment = .center
        letterBadge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(letterBadge)

        // Small 2-digit index below the letter, secondary weight.
        indexLabel.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .regular)
        indexLabel.textColor = .tertiaryLabelColor
        indexLabel.alignment = .center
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
            kindBar.heightAnchor.constraint(equalToConstant: 3),

            letterBadge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            letterBadge.topAnchor.constraint(equalTo: kindBar.bottomAnchor, constant: 3),
            letterBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 14),
            letterBadge.heightAnchor.constraint(equalToConstant: 16),

            indexLabel.trailingAnchor.constraint(equalTo: letterBadge.trailingAnchor),
            indexLabel.topAnchor.constraint(equalTo: letterBadge.bottomAnchor, constant: -2),
            indexLabel.widthAnchor.constraint(equalTo: letterBadge.widthAnchor),

            panesStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            panesStack.trailingAnchor.constraint(equalTo: letterBadge.leadingAnchor, constant: -4),
            panesStack.topAnchor.constraint(equalTo: kindBar.bottomAnchor, constant: 4),
            panesStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),
        ])
    }

    func configure(with data: MinimapTileData) {
        kindBar.layer?.backgroundColor = Self.color(for: data.kind).cgColor
        letterBadge.stringValue = data.letter ?? "·"
        indexLabel.stringValue = String(format: "%02d", data.index)

        // Swap out the pane rows. Cheap enough at this scale to rebuild from
        // scratch — tiles themselves are reused across refreshes so the
        // visible flicker stays minimal.
        for view in panesStack.arrangedSubviews {
            panesStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        if data.panes.isEmpty {
            panesStack.addArrangedSubview(PaneRowView(title: "—", isAlive: false, digit: nil))
        } else {
            for (idx, pane) in data.panes.enumerated() {
                if idx > 0 {
                    panesStack.addArrangedSubview(SeparatorView())
                }
                panesStack.addArrangedSubview(
                    PaneRowView(title: pane.title, isAlive: pane.isAlive, digit: pane.digit)
                )
            }
        }

        isActive = data.isActive
        isPending = data.isPending
        updateActiveAppearance()
    }

    private func updateActiveAppearance() {
        if isPending {
            // The user just typed this card's letter and we're waiting for a
            // pane digit. Bright cyan distinguishes it from the "currently
            // focused in the workspace" orange.
            layer?.borderColor = NSColor.systemCyan.cgColor
            layer?.borderWidth = 2
            letterBadge.textColor = .systemCyan
        } else if isActive {
            layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.9).cgColor
            layer?.borderWidth = 2
            letterBadge.textColor = .systemOrange
        } else {
            layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
            layer?.borderWidth = 1
            letterBadge.textColor = .labelColor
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
    private let digitBadge = NSTextField(labelWithString: "")

    init(title: String, isAlive: Bool, digit: String?) {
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

        digitBadge.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)
        digitBadge.textColor = .systemCyan
        digitBadge.alignment = .right
        digitBadge.stringValue = digit ?? ""
        digitBadge.isHidden = digit == nil
        digitBadge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(digitBadge)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: digitBadge.leadingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            digitBadge.trailingAnchor.constraint(equalTo: trailingAnchor),
            digitBadge.centerYAnchor.constraint(equalTo: centerYAnchor),
            digitBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 8),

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
