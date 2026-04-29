import AppKit
import CormacDesignSystem

/// Compact snapshot of the workspace's entries, floating along the bottom of
/// the workspace viewport. Each tile is a miniature of its entry's split
/// layout — splits rendered side-by-side or stacked to mirror the real
/// card — with a letter badge (a–z, A–Z) floating above the top edge so
/// the user can jump to a card by keyboard. Within the active card, each
/// pane gets a digit badge (1–9, 0) for pane selection.
///
/// Summoned two ways:
///   1. ⌘. pins the minimap open until toggled off. Pinned mode makes the
///      overlay first responder so letter/digit keystrokes jump between
///      cards and panes.
///   2. Hovering the very bottom of the workspace viewport opens it in
///      "auto" mode; leaving the combined hover band + minimap collapses
///      it again after a short grace period. Auto mode doesn't capture
///      the keyboard — keep typing in your terminal as normal.
@MainActor
final class MinimapOverlayView: NSView {
    /// Target per-tile width when the workspace has room for everyone.
    /// Tiles shrink below this when there are more cards than fit; they
    /// never grow larger.
    static let targetTileWidth: CGFloat = CormacDesign.Size.minimapTileWidth
    static let tileSpacing: CGFloat = 12
    static let horizontalInset: CGFloat = 16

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
        layer?.cornerRadius = CormacDesign.Radius.overlay
        layer?.masksToBounds = false
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 18
        layer?.shadowOffset = NSSize(width: 0, height: 8)

        let backgroundContainer = NSView()
        backgroundContainer.wantsLayer = true
        backgroundContainer.layer?.cornerRadius = CormacDesign.Radius.overlay
        backgroundContainer.layer?.masksToBounds = true
        backgroundContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backgroundContainer)

        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .withinWindow
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
        background.translatesAutoresizingMaskIntoConstraints = false
        backgroundContainer.addSubview(background)

        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.distribution = .fillEqually
        stackView.spacing = Self.tileSpacing
        stackView.edgeInsets = NSEdgeInsets(
            top: 14,
            left: Self.horizontalInset,
            bottom: 10,
            right: Self.horizontalInset
        )
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            backgroundContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundContainer.topAnchor.constraint(equalTo: topAnchor),
            backgroundContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            background.leadingAnchor.constraint(equalTo: backgroundContainer.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: backgroundContainer.trailingAnchor),
            background.topAnchor.constraint(equalTo: backgroundContainer.topAnchor),
            background.bottomAnchor.constraint(equalTo: backgroundContainer.bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func update(_ tiles: [MinimapTileData], hasWorkspaceAttention: Bool = false) {
        updateWorkspaceAttentionAppearance(hasWorkspaceAttention)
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

    private func updateWorkspaceAttentionAppearance(_ hasAttention: Bool) {
        if hasAttention {
            layer?.borderWidth = CormacDesign.AgentAttention.minimapWorkspaceBorderWidth
            layer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
        } else {
            layer?.borderWidth = 1
            layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
        }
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

    override var mouseDownCanMoveWindow: Bool { false }
}

/// One row in the extended workspace minimap: workspace metadata plus
/// that workspace's regular card minimap tiles.
struct WorkspaceMinimapRowData {
    let workspaceID: Workspace.ID
    let index: Int
    let selector: String?
    let title: String
    let workingDirectory: String
    let accentColor: NSColor
    let tiles: [MinimapTileData]
    let isActive: Bool
    let isSelected: Bool
    let hasAgentAttention: Bool
}

@MainActor
final class WorkspaceMinimapOverlayView: NSView {
    static let horizontalInset: CGFloat = 14
    static let verticalInset: CGFloat = 12
    static let rowSpacing: CGFloat = 10
    static let minimumWidth: CGFloat = 620

    private let background = NSVisualEffectView()
    private let backgroundContainer = NSView()
    private let scrollView = NSScrollView()
    private let documentView = NSView()
    private let stackView = NSStackView()
    private var rowViews: [Workspace.ID: WorkspaceMinimapRowView] = [:]
    private var rowWidthConstraints: [Workspace.ID: NSLayoutConstraint] = [:]
    private var keyInputEnabled = false

    var onSelectWorkspace: ((Workspace.ID) -> Void)?
    var onSelectEntry: ((Workspace.ID, WorkspaceEntry.ID) -> Void)?
    var onKey: ((NSEvent) -> Bool)?

    var idealWidth: CGFloat {
        let widestRow = rowViews.values.map(\.idealWidth).max() ?? 0
        return max(Self.minimumWidth, widestRow + Self.horizontalInset * 2)
    }

    var idealHeight: CGFloat {
        let rowCount = max(rowViews.count, 1)
        return CGFloat(rowCount) * WorkspaceMinimapRowView.rowHeight
            + CGFloat(max(0, rowCount - 1)) * Self.rowSpacing
            + Self.verticalInset * 2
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
        layer?.cornerRadius = CormacDesign.Radius.overlay
        layer?.masksToBounds = false
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.26
        layer?.shadowRadius = 22
        layer?.shadowOffset = NSSize(width: 0, height: 10)

        backgroundContainer.wantsLayer = true
        backgroundContainer.layer?.cornerRadius = CormacDesign.Radius.overlay
        backgroundContainer.layer?.masksToBounds = true
        backgroundContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backgroundContainer)

        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .withinWindow
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.20).cgColor
        background.translatesAutoresizingMaskIntoConstraints = false
        backgroundContainer.addSubview(background)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.distribution = .fill
        stackView.spacing = Self.rowSpacing
        stackView.edgeInsets = NSEdgeInsets(
            top: Self.verticalInset,
            left: Self.horizontalInset,
            bottom: Self.verticalInset,
            right: Self.horizontalInset
        )
        stackView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stackView)

        NSLayoutConstraint.activate([
            backgroundContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundContainer.topAnchor.constraint(equalTo: topAnchor),
            backgroundContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            background.leadingAnchor.constraint(equalTo: backgroundContainer.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: backgroundContainer.trailingAnchor),
            background.topAnchor.constraint(equalTo: backgroundContainer.topAnchor),
            background.bottomAnchor.constraint(equalTo: backgroundContainer.bottomAnchor),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            documentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            stackView.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: documentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: documentView.bottomAnchor),
        ])
    }

    func update(_ rows: [WorkspaceMinimapRowData]) {
        var newRows: [Workspace.ID: WorkspaceMinimapRowView] = [:]
        var ordered: [WorkspaceMinimapRowView] = []

        for data in rows {
            let row = rowViews[data.workspaceID] ?? WorkspaceMinimapRowView(workspaceID: data.workspaceID)
            row.onSelectWorkspace = { [weak self] in
                self?.onSelectWorkspace?(data.workspaceID)
            }
            row.onSelectEntry = { [weak self] entryID in
                self?.onSelectEntry?(data.workspaceID, entryID)
            }
            row.configure(with: data)
            newRows[data.workspaceID] = row
            ordered.append(row)
        }

        for (id, row) in rowViews where newRows[id] == nil {
            rowWidthConstraints[id]?.isActive = false
            rowWidthConstraints[id] = nil
            stackView.removeArrangedSubview(row)
            row.removeFromSuperview()
        }

        let existing = stackView.arrangedSubviews.compactMap { $0 as? WorkspaceMinimapRowView }
        if existing.map(\.workspaceID) != ordered.map(\.workspaceID) {
            for row in existing {
                stackView.removeArrangedSubview(row)
                row.removeFromSuperview()
            }
            for row in ordered {
                stackView.addArrangedSubview(row)
                ensureWidthConstraint(for: row)
            }
        }

        rowViews = newRows
    }

    private func ensureWidthConstraint(for row: WorkspaceMinimapRowView) {
        guard rowWidthConstraints[row.workspaceID] == nil else { return }
        let constraint = row.widthAnchor.constraint(
            equalTo: stackView.widthAnchor,
            constant: -Self.horizontalInset * 2
        )
        constraint.isActive = true
        rowWidthConstraints[row.workspaceID] = constraint
    }

    func setKeyInputEnabled(_ enabled: Bool) {
        keyInputEnabled = enabled
    }

    override var acceptsFirstResponder: Bool { keyInputEnabled && !isHidden }

    override func keyDown(with event: NSEvent) {
        if let handler = onKey, handler(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let event = NSApp.currentEvent, let handler = onKey, handler(event) { return }
        super.cancelOperation(sender)
    }

    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
private final class WorkspaceMinimapRowView: NSView {
    static let rowHeight: CGFloat = 96
    private static let metadataWidth: CGFloat = 230
    private static let tileTargetWidth: CGFloat = 154
    private static let tileSpacing: CGFloat = 10
    private static let rowInset: CGFloat = 12

    let workspaceID: Workspace.ID
    private let numberPill = NSView()
    private let numberLabel = NSTextField(labelWithString: "")
    private let colorSwatch = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let tileArea = NSView()
    private let tileStack = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: "No cards")
    private var tileViews: [WorkspaceEntry.ID: MinimapTileView] = [:]

    var onSelectWorkspace: (() -> Void)?
    var onSelectEntry: ((WorkspaceEntry.ID) -> Void)?

    var idealWidth: CGFloat {
        let tileCount = max(tileViews.count, 1)
        let tileStripWidth = CGFloat(tileCount) * Self.tileTargetWidth
            + CGFloat(max(0, tileCount - 1)) * Self.tileSpacing
        return Self.rowInset * 3 + Self.metadataWidth + tileStripWidth
    }

    init(workspaceID: Workspace.ID) {
        self.workspaceID = workspaceID
        super.init(frame: .zero)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        wantsLayer = true
        applyCormacLayer(
            backgroundColor: NSColor.black.withAlphaComponent(0.22),
            cornerRadius: CormacDesign.Radius.medium,
            borderColor: NSColor.white.withAlphaComponent(0.10),
            borderWidth: 1
        )
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: Self.rowHeight).isActive = true

        numberPill.applyCormacLayer(
            backgroundColor: NSColor.black.withAlphaComponent(0.78),
            cornerRadius: 12,
            borderColor: NSColor.white.withAlphaComponent(0.14),
            borderWidth: 1
        )
        numberPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(numberPill)

        numberLabel.applyCormacLabelStyle(.monospaceSmallBold, color: .secondaryLabelColor)
        numberLabel.alignment = .center
        numberLabel.translatesAutoresizingMaskIntoConstraints = false
        numberPill.addSubview(numberLabel)

        colorSwatch.wantsLayer = true
        colorSwatch.layer?.cornerRadius = 5
        colorSwatch.translatesAutoresizingMaskIntoConstraints = false
        addSubview(colorSwatch)

        titleLabel.applyCormacLabelStyle(.bodyMedium, color: .labelColor)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        pathLabel.applyCormacLabelStyle(.monospaceSmall, color: .secondaryLabelColor)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.maximumNumberOfLines = 1
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pathLabel)

        tileArea.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tileArea)

        tileStack.orientation = .horizontal
        tileStack.alignment = .centerY
        tileStack.distribution = .fillEqually
        tileStack.spacing = Self.tileSpacing
        tileStack.translatesAutoresizingMaskIntoConstraints = false
        tileArea.addSubview(tileStack)

        emptyLabel.applyCormacLabelStyle(.monospaceSmall, color: .tertiaryLabelColor)
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        tileArea.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            numberPill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.rowInset),
            numberPill.centerYAnchor.constraint(equalTo: centerYAnchor),
            numberPill.widthAnchor.constraint(equalToConstant: 24),
            numberPill.heightAnchor.constraint(equalToConstant: 24),

            numberLabel.leadingAnchor.constraint(equalTo: numberPill.leadingAnchor, constant: 4),
            numberLabel.trailingAnchor.constraint(equalTo: numberPill.trailingAnchor, constant: -4),
            numberLabel.centerYAnchor.constraint(equalTo: numberPill.centerYAnchor),

            colorSwatch.leadingAnchor.constraint(equalTo: numberPill.trailingAnchor, constant: 11),
            colorSwatch.topAnchor.constraint(equalTo: titleLabel.topAnchor, constant: 3),
            colorSwatch.widthAnchor.constraint(equalToConstant: 10),
            colorSwatch.heightAnchor.constraint(equalToConstant: 10),

            titleLabel.leadingAnchor.constraint(equalTo: colorSwatch.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(equalTo: leadingAnchor, constant: Self.rowInset + Self.metadataWidth),
            titleLabel.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -3),

            pathLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            pathLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            pathLabel.topAnchor.constraint(equalTo: centerYAnchor, constant: 4),

            tileArea.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.rowInset * 2 + Self.metadataWidth),
            tileArea.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.rowInset),
            tileArea.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            tileArea.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            tileStack.leadingAnchor.constraint(equalTo: tileArea.leadingAnchor),
            tileStack.trailingAnchor.constraint(equalTo: tileArea.trailingAnchor),
            tileStack.topAnchor.constraint(equalTo: tileArea.topAnchor),
            tileStack.bottomAnchor.constraint(equalTo: tileArea.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: tileArea.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tileArea.centerYAnchor),
        ])
    }

    func configure(with data: WorkspaceMinimapRowData) {
        numberLabel.stringValue = data.selector ?? ""
        titleLabel.stringValue = String.sanitizedForAppKit(data.title)
        pathLabel.stringValue = data.workingDirectory
        colorSwatch.layer?.backgroundColor = data.accentColor.cgColor

        var newTiles: [WorkspaceEntry.ID: MinimapTileView] = [:]
        var ordered: [MinimapTileView] = []
        for tileData in data.tiles {
            let tile = tileViews[tileData.entryID] ?? MinimapTileView(entryID: tileData.entryID)
            tile.onClick = { [weak self] in
                self?.onSelectEntry?(tileData.entryID)
            }
            tile.configure(with: tileData)
            newTiles[tileData.entryID] = tile
            ordered.append(tile)
        }

        for (id, tile) in tileViews where newTiles[id] == nil {
            tileStack.removeArrangedSubview(tile)
            tile.removeFromSuperview()
        }

        let existing = tileStack.arrangedSubviews.compactMap { $0 as? MinimapTileView }
        if existing.map(\.entryID) != ordered.map(\.entryID) {
            for tile in existing {
                tileStack.removeArrangedSubview(tile)
                tile.removeFromSuperview()
            }
            for tile in ordered {
                tileStack.addArrangedSubview(tile)
            }
        }

        tileViews = newTiles
        emptyLabel.isHidden = !ordered.isEmpty
        tileStack.isHidden = ordered.isEmpty
        updateAppearance(data)
    }

    private func updateAppearance(_ data: WorkspaceMinimapRowData) {
        let accent = data.accentColor
        if data.hasAgentAttention {
            layer?.backgroundColor = CormacDesign.Color.agentAttentionBackground.cgColor
            layer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
            layer?.borderWidth = CormacDesign.AgentAttention.minimapWorkspaceBorderWidth
            numberLabel.textColor = CormacDesign.Color.agentAttentionIcon
            numberPill.layer?.borderColor = CormacDesign.Color.agentAttentionBorder.withAlphaComponent(0.65).cgColor
        } else if data.isSelected {
            layer?.backgroundColor = accent.withAlphaComponent(0.16).cgColor
            layer?.borderColor = accent.cgColor
            layer?.borderWidth = 2
            numberLabel.textColor = .labelColor
            numberPill.layer?.borderColor = accent.withAlphaComponent(0.75).cgColor
        } else if data.isActive {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.055).cgColor
            layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
            layer?.borderWidth = 1
            numberLabel.textColor = CormacDesign.Color.vimModeAccent
            numberPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        } else {
            layer?.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
            layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
            layer?.borderWidth = 1
            numberLabel.textColor = .secondaryLabelColor
            numberPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        }

        titleLabel.textColor = data.isSelected || data.isActive ? .labelColor : .secondaryLabelColor
        pathLabel.textColor = data.isSelected ? .secondaryLabelColor : .tertiaryLabelColor
    }

    override func mouseDown(with event: NSEvent) {
        onSelectWorkspace?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override var mouseDownCanMoveWindow: Bool { false }
}

/// Snapshot of a single entry for the minimap. Pre-computed by the
/// controller so `MinimapOverlayView` stays display-only.
struct MinimapTileData {
    let entryID: WorkspaceEntry.ID
    /// 1-based index into the workspace's entry list (`01`, `02`, …).
    let index: Int
    /// Keyboard shortcut letter assigned to this tile — `"a"` through `"Z"`.
    /// `nil` for entries past the 52nd (ran out of letters).
    let letter: String?
    let kind: EntryKind
    /// The entry's real split tree — rendered recursively so vertical
    /// splits show side-by-side in the minimap just like in the card.
    let splitTree: SplitTree
    /// Per-pane info keyed by `PaneID`. Every leaf in `splitTree` has a
    /// matching entry here.
    let panes: [PaneID: PaneInfo]
    /// True when this is the workspace's currently focused entry.
    let isActive: Bool
    /// True when the user typed this tile's letter and the controller is
    /// now waiting for a pane digit. Distinct from `isActive`, which
    /// tracks the workspace's currently-focused entry.
    let isPending: Bool
    /// True when any agent attention event currently targets this entry.
    let hasAgentAttention: Bool

    struct PaneInfo {
        let title: String
        let isAlive: Bool
        /// `"1"`–`"9"`, `"0"`, or `nil`. Set only for the active/pending
        /// tile when digit-selection is useful (multi-pane entry).
        let digit: String?
        /// True for the single pane that currently has input focus inside
        /// its entry. Used to brighten the pane title so you can see
        /// which one your keystrokes would hit if you re-entered the card.
        let isActivePane: Bool
        /// True when an agent attention event targets this exact pane.
        let hasAgentAttention: Bool
    }
}

@MainActor
final class MinimapTileView: NSView {
    static let topOverhang: CGFloat = 10
    private static let tileCornerRadius: CGFloat = 8
    private static let tileHorizontalInset: CGFloat = 12
    private static let tileBottomInset: CGFloat = 9
    private static let letterPillHeight: CGFloat = 20
    private static let letterPillMinWidth: CGFloat = 26

    let entryID: WorkspaceEntry.ID
    private let cardBody = NSView()
    private let kindBar = NSView()
    private let bodyContainer = NSView()
    private let letterPill = NSView()
    private let letterLabel = NSTextField(labelWithString: "·")
    private var isActive = false
    private var isPending = false
    private var hasAgentAttention = false
    private var hasLetter = false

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

        cardBody.applyCormacLayer(
            backgroundColor: CormacDesign.Color.minimapTileBackground,
            cornerRadius: Self.tileCornerRadius,
            borderColor: Self.inactiveBorderColor,
            borderWidth: 1,
            masksToBounds: true
        )
        cardBody.translatesAutoresizingMaskIntoConstraints = false
        addSubview(cardBody)

        kindBar.wantsLayer = true
        kindBar.layer?.cornerRadius = CormacDesign.Size.minimapKindBarHeight / 2
        kindBar.translatesAutoresizingMaskIntoConstraints = false
        cardBody.addSubview(kindBar)

        bodyContainer.wantsLayer = true
        bodyContainer.translatesAutoresizingMaskIntoConstraints = false
        cardBody.addSubview(bodyContainer)

        // Letter pill floats above the card body, centered horizontally,
        // straddling the top edge like the mockup.
        letterPill.applyCormacLayer(
            backgroundColor: CormacDesign.Color.minimapLetterPillBackground,
            cornerRadius: Self.letterPillHeight / 2,
            borderColor: CormacDesign.Color.minimapTileBorder,
            borderWidth: 1
        )
        letterPill.layer?.shadowColor = NSColor.black.cgColor
        letterPill.layer?.shadowOpacity = 0.30
        letterPill.layer?.shadowRadius = 5
        letterPill.layer?.shadowOffset = .zero
        letterPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(letterPill, positioned: .above, relativeTo: cardBody)

        letterLabel.applyCormacLabelStyle(.monospaceSmallBold, color: .secondaryLabelColor)
        letterLabel.alignment = .center
        letterLabel.translatesAutoresizingMaskIntoConstraints = false
        letterPill.addSubview(letterLabel)

        NSLayoutConstraint.activate([
            cardBody.leadingAnchor.constraint(equalTo: leadingAnchor),
            cardBody.trailingAnchor.constraint(equalTo: trailingAnchor),
            cardBody.topAnchor.constraint(equalTo: topAnchor, constant: Self.topOverhang),
            cardBody.bottomAnchor.constraint(equalTo: bottomAnchor),

            kindBar.leadingAnchor.constraint(equalTo: cardBody.leadingAnchor, constant: Self.tileHorizontalInset),
            kindBar.trailingAnchor.constraint(equalTo: cardBody.trailingAnchor, constant: -Self.tileHorizontalInset),
            kindBar.topAnchor.constraint(equalTo: cardBody.topAnchor, constant: 8),
            kindBar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.minimapKindBarHeight),

            bodyContainer.leadingAnchor.constraint(equalTo: cardBody.leadingAnchor, constant: Self.tileHorizontalInset),
            bodyContainer.trailingAnchor.constraint(equalTo: cardBody.trailingAnchor, constant: -Self.tileHorizontalInset),
            bodyContainer.topAnchor.constraint(equalTo: kindBar.bottomAnchor, constant: 10),
            bodyContainer.bottomAnchor.constraint(equalTo: cardBody.bottomAnchor, constant: -Self.tileBottomInset),

            letterPill.centerXAnchor.constraint(equalTo: centerXAnchor),
            letterPill.topAnchor.constraint(equalTo: topAnchor),
            letterPill.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.letterPillMinWidth),
            letterPill.heightAnchor.constraint(equalToConstant: Self.letterPillHeight),

            letterLabel.leadingAnchor.constraint(equalTo: letterPill.leadingAnchor, constant: 6),
            letterLabel.trailingAnchor.constraint(equalTo: letterPill.trailingAnchor, constant: -6),
            letterLabel.centerYAnchor.constraint(equalTo: letterPill.centerYAnchor),
        ])
    }

    func configure(with data: MinimapTileData) {
        kindBar.layer?.backgroundColor = Self.color(for: data.kind).cgColor
        if let letter = data.letter {
            letterLabel.stringValue = letter
            letterPill.isHidden = false
            hasLetter = true
        } else {
            letterPill.isHidden = true
            hasLetter = false
        }

        // Clear and rebuild the body. Cheap — a tile rebuilds only when
        // its splitTree or any pane title changes.
        bodyContainer.subviews.forEach { $0.removeFromSuperview() }
        let body: NSView
        switch data.kind {
        case .terminal:
            body = Self.buildSplitView(
                tree: data.splitTree,
                panes: data.panes,
                showDigits: data.isActive || data.isPending
            )
        case .webView, .image, .fileList, .gitDiff, .codingAgent:
            let paneID = data.splitTree.firstPaneID
            let info = data.panes[paneID] ?? MinimapTileData.PaneInfo(
                title: "",
                isAlive: false,
                digit: nil,
                isActivePane: true,
                hasAgentAttention: data.hasAgentAttention
            )
            body = PaneLabelView(info: info, stylesCommand: false)
        }
        body.translatesAutoresizingMaskIntoConstraints = false
        bodyContainer.addSubview(body)
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor),
            body.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
            body.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
        ])

        isActive = data.isActive
        isPending = data.isPending
        let hasPaneAttention = data.panes.values.contains { $0.hasAgentAttention }
        hasAgentAttention = data.hasAgentAttention
            && (data.splitTree.allPaneIDs().count <= 1 || !hasPaneAttention)
        updateActiveAppearance()
    }

    // MARK: - Split-tree renderer

    private static func buildSplitView(
        tree: SplitTree,
        panes: [PaneID: MinimapTileData.PaneInfo],
        showDigits: Bool
    ) -> NSView {
        switch tree {
        case .leaf(let paneID):
            let info = panes[paneID] ?? MinimapTileData.PaneInfo(
                title: "",
                isAlive: false,
                digit: nil,
                isActivePane: false,
                hasAgentAttention: false
            )
            let effectiveInfo = MinimapTileData.PaneInfo(
                title: info.title,
                isAlive: info.isAlive,
                digit: showDigits ? info.digit : nil,
                isActivePane: info.isActivePane,
                hasAgentAttention: info.hasAgentAttention
            )
            return PaneLabelView(info: effectiveInfo, stylesCommand: true)
        case .split(let axis, let children):
            let stack = NSStackView()
            stack.orientation = axis == .horizontal ? .horizontal : .vertical
            stack.alignment = axis == .horizontal ? .centerY : .leading
            stack.distribution = .fillEqually
            stack.spacing = 0
            stack.translatesAutoresizingMaskIntoConstraints = false
            for (index, child) in children.enumerated() {
                let childView = Self.buildSplitView(
                    tree: child.tree,
                    panes: panes,
                    showDigits: showDigits
                )
                // Wrap each child but the first in a container that
                // draws a thin divider on its leading/top edge. This
                // works around NSStackView's refusal to give `.fillEqually`
                // room for a zero-width divider view alongside equally-
                // sized children.
                if index > 0 {
                    let bordered = SplitBorderedContainer(axis: axis)
                    bordered.translatesAutoresizingMaskIntoConstraints = false
                    childView.translatesAutoresizingMaskIntoConstraints = false
                    bordered.addSubview(childView)
                    switch axis {
                    case .horizontal:
                        // Children side-by-side: divider runs down the
                        // leading edge, child text is inset slightly so
                        // the line doesn't clip the first glyph.
                        NSLayoutConstraint.activate([
                            childView.topAnchor.constraint(equalTo: bordered.topAnchor),
                            childView.bottomAnchor.constraint(equalTo: bordered.bottomAnchor),
                            childView.leadingAnchor.constraint(equalTo: bordered.leadingAnchor, constant: 3),
                            childView.trailingAnchor.constraint(equalTo: bordered.trailingAnchor),
                        ])
                    case .vertical:
                        // Children stacked: divider runs across the top.
                        NSLayoutConstraint.activate([
                            childView.topAnchor.constraint(equalTo: bordered.topAnchor, constant: 2),
                            childView.bottomAnchor.constraint(equalTo: bordered.bottomAnchor),
                            childView.leadingAnchor.constraint(equalTo: bordered.leadingAnchor),
                            childView.trailingAnchor.constraint(equalTo: bordered.trailingAnchor),
                        ])
                    }
                    stack.addArrangedSubview(bordered)
                } else {
                    stack.addArrangedSubview(childView)
                }
            }
            return stack
        }
    }

    private func updateActiveAppearance() {
        if hasAgentAttention {
            cardBody.layer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
            cardBody.layer?.borderWidth = CormacDesign.AgentAttention.cardBorderWidth
            letterLabel.textColor = CormacDesign.Color.agentAttentionIcon
            letterPill.layer?.borderColor = CormacDesign.Color.agentAttentionBorder.withAlphaComponent(0.65).cgColor
        } else if isPending {
            cardBody.layer?.borderColor = Self.pendingBorderColor.cgColor
            cardBody.layer?.borderWidth = 2
            letterLabel.textColor = Self.pendingBorderColor
            letterPill.layer?.borderColor = Self.pendingBorderColor.withAlphaComponent(0.5).cgColor
        } else if isActive {
            cardBody.layer?.borderColor = Self.activeBorderColor.cgColor
            cardBody.layer?.borderWidth = 2
            letterLabel.textColor = Self.activeLetterColor
            letterPill.layer?.borderColor = Self.activeBorderColor.withAlphaComponent(0.5).cgColor
        } else {
            cardBody.layer?.borderColor = Self.inactiveBorderColor.cgColor
            cardBody.layer?.borderWidth = 1
            letterLabel.textColor = .secondaryLabelColor
            letterPill.layer?.borderColor = CormacDesign.Color.minimapTileBorder.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    // MARK: - Palette

    private static let inactiveBorderColor = CormacDesign.Color.minimapTileBorder
    private static let activeBorderColor = CormacDesign.Color.runningIndicator
    private static let activeLetterColor = CormacDesign.Color.vimModeAccent
    private static let pendingBorderColor = CormacDesign.Color.pendingBorder

    private static func color(for kind: EntryKind) -> NSColor {
        switch kind {
        case .terminal: return .systemGreen
        case .webView: return .systemBlue
        case .image: return .systemPurple
        case .fileList: return .systemTeal
        case .gitDiff: return .systemOrange
        case .codingAgent: return .systemIndigo
        }
    }
}

/// Wraps a child pane inside a split, drawing a 1-pt divider line on
/// its leading edge (for horizontal splits) or top edge (for vertical
/// splits). Using a bordered container rather than inserting divider
/// siblings dodges NSStackView's `.fillEqually` distribution getting
/// confused when one "arranged view" is only a pixel thick.
@MainActor
private final class SplitBorderedContainer: NSView {
    private let axis: SplitAxis
    init(axis: SplitAxis) {
        self.axis = axis
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("unavailable") }

    override func layout() {
        super.layout()
        // Existing border sublayers are removed before each redraw so
        // layout changes don't accumulate lines.
        layer?.sublayers?.removeAll { $0.name == "split.divider" }
        let border = CALayer()
        border.name = "split.divider"
        border.backgroundColor = CormacDesign.Color.minimapInternalDivider.cgColor
        switch axis {
        case .horizontal:
            border.frame = NSRect(x: 0, y: 3, width: 1, height: bounds.height - 6)
        case .vertical:
            border.frame = NSRect(x: 6, y: 0, width: bounds.width - 12, height: 1)
        }
        layer?.addSublayer(border)
    }
}

/// Renders a single pane (leaf) of a tile. Shows a compacted form of
/// the pane's title (commands stripped of paths) plus an optional digit
/// badge on the right.
@MainActor
private final class PaneLabelView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let digitBadge = NSTextField(labelWithString: "")

    init(info: MinimapTileData.PaneInfo, stylesCommand: Bool) {
        super.init(frame: .zero)
        wantsLayer = true

        if info.hasAgentAttention {
            applyCormacLayer(
                backgroundColor: CormacDesign.Color.agentAttentionPaneBackground,
                cornerRadius: CormacDesign.Radius.small,
                borderColor: CormacDesign.Color.agentAttentionBorder,
                borderWidth: CormacDesign.AgentAttention.paneBorderWidth
            )
        }

        titleLabel.applyCormacLabelStyle(.monospaceSmall)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        digitBadge.applyCormacLabelStyle(.monospaceSmallBold, color: CormacDesign.Color.pendingBorder)
        digitBadge.alignment = .right
        digitBadge.stringValue = info.digit ?? ""
        digitBadge.isHidden = info.digit == nil
        digitBadge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(digitBadge)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: digitBadge.leadingAnchor, constant: -6),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            digitBadge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            digitBadge.centerYAnchor.constraint(equalTo: centerYAnchor),
            digitBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 10),
        ])

        let rendered = stylesCommand
            ? MinimapTitleFormatter.compact(info.title)
            : String.sanitizedForAppKit(info.title)
        titleLabel.stringValue = rendered.isEmpty ? "—" : rendered

        // Color priority: active pane → yellow highlight bold (matches
        // the active-card letter pill colour); dead → very dim; else
        // muted grey. Active beats dead because the user cares which
        // pane receives their next keystroke even when the underlying
        // process is idle (Ghostty's `needs_confirm_quit` is only true
        // while a foreground command is running, so `isAlive` is really
        // "a command is running," not "the shell is up").
        if info.isActivePane {
            titleLabel.applyCormacLabelStyle(.monospaceCaptionMedium, color: CormacDesign.Color.vimModeAccent)
        } else if !info.isAlive {
            titleLabel.textColor = .tertiaryLabelColor
        } else {
            titleLabel.textColor = CormacDesign.Color.minimapPaneIdleText
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Formats a terminal title for the minimap: strips directory paths from
/// commands, shortens path arguments to `…/basename`, and truncates long
/// output to keep the tile readable at 200-ish points wide.
enum MinimapTitleFormatter {
    private static let maxLength = 28

    static func compact(_ raw: String) -> String {
        let sanitized = String.sanitizedForAppKit(raw)
        let trimmed = sanitized.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "" }

        // Bare directory paths (from zsh's precmd "cwd" title) — just
        // the last component. We detect them by the absence of spaces
        // combined with a leading `/` or `~`.
        if !trimmed.contains(" "),
           trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            return truncate(basename(of: trimmed))
        }

        let tokens = trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !tokens.isEmpty else { return truncate(trimmed) }

        var out: [String] = []
        out.reserveCapacity(tokens.count)
        for (index, token) in tokens.enumerated() {
            out.append(compactToken(token, isFirst: index == 0))
        }
        return truncate(out.joined(separator: " "))
    }

    private static func compactToken(_ token: String, isFirst: Bool) -> String {
        // Leading flag like `-laF` or `--verbose` passes through.
        if token.hasPrefix("-") { return token }

        // Path-ish if it contains `/`. We shorten aggressively to fit
        // the tile: absolute/home paths become `basename`, relative
        // paths with multiple components become `…/basename`.
        guard token.contains("/") else { return token }

        let base = basename(of: token)
        if isFirst {
            // `/usr/local/bin/node` → `node` (the leading command)
            return base.isEmpty ? token : base
        }
        // Argument position. Show the last path component with an
        // ellipsis prefix so the user can tell something was dropped.
        return base.isEmpty ? token : "…\(base)"
    }

    private static func basename(of path: String) -> String {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        let last = (trimmed as NSString).lastPathComponent
        return last
    }

    private static func truncate(_ text: String) -> String {
        if text.count <= maxLength { return text }
        let head = text.prefix(maxLength - 1)
        return "\(head)…"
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
