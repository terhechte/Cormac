import AppKit
import CormacDesignSystem
import SwiftUI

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
///
/// The visible content (tiles, recursive split rendering, letter pills,
/// dividers) is SwiftUI hosted via NSHostingController. This NSView shell
/// exists for the things SwiftUI can't do well: NSTrackingArea-driven
/// hover, first-responder gating, and `cancelOperation` belt-and-braces
/// Escape handling.
@MainActor
final class MinimapOverlayView: NSView {
    /// Target per-tile width when the workspace has room for everyone.
    /// Tiles shrink below this when there are more cards than fit; they
    /// never grow larger.
    static var targetTileWidth: CGFloat { CormacDesign.Size.minimapTileWidth }
    static let tileSpacing: CGFloat = 12
    static let horizontalInset: CGFloat = 16

    private let background = NSVisualEffectView()
    private let backgroundContainer = NSView()
    private let model = MinimapContentModel()
    private let hostingController: NSHostingController<MinimapContentView>
    private var trackingArea: NSTrackingArea?
    private var keyInputEnabled = false

    var onSelect: ((WorkspaceEntry.ID) -> Void)? {
        didSet { model.onSelect = onSelect }
    }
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
        let count = CGFloat(model.tiles.count)
        guard count > 0 else { return 0 }
        return count * Self.targetTileWidth
            + (count - 1) * Self.tileSpacing
            + Self.horizontalInset * 2
    }

    override init(frame frameRect: NSRect) {
        hostingController = NSHostingController(
            rootView: MinimapContentView(model: model)
        )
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

        let hostView = hostingController.view
        hostView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostView)

        NSLayoutConstraint.activate([
            backgroundContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundContainer.topAnchor.constraint(equalTo: topAnchor),
            backgroundContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            background.leadingAnchor.constraint(equalTo: backgroundContainer.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: backgroundContainer.trailingAnchor),
            background.topAnchor.constraint(equalTo: backgroundContainer.topAnchor),
            background.bottomAnchor.constraint(equalTo: backgroundContainer.bottomAnchor),

            hostView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostView.topAnchor.constraint(equalTo: topAnchor),
            hostView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func update(_ tiles: [MinimapTileData], hasWorkspaceAttention: Bool = false) {
        updateWorkspaceAttentionAppearance(hasWorkspaceAttention)
        model.tiles = tiles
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
    static let rowHeight: CGFloat = 130
    private static let rowMetadataWidth: CGFloat = 230
    private static let rowTileTargetWidth: CGFloat = 154
    private static let rowTileSpacing: CGFloat = 10
    private static let rowInset: CGFloat = 12

    private let background = NSVisualEffectView()
    private let backgroundContainer = NSView()
    private let model = WorkspaceMinimapContentModel()
    private let hostingController: NSHostingController<WorkspaceMinimapContentView>
    private var keyInputEnabled = false

    var onSelectWorkspace: ((Workspace.ID) -> Void)? {
        didSet { model.onSelectWorkspace = onSelectWorkspace }
    }
    var onSelectEntry: ((Workspace.ID, WorkspaceEntry.ID) -> Void)? {
        didSet { model.onSelectEntry = onSelectEntry }
    }
    var onKey: ((NSEvent) -> Bool)?

    var idealWidth: CGFloat {
        let widestRow = model.rows.map(rowIdealWidth(for:)).max() ?? 0
        return max(Self.minimumWidth, widestRow + Self.horizontalInset * 2)
    }

    var idealHeight: CGFloat {
        let rowCount = max(model.rows.count, 1)
        return CGFloat(rowCount) * Self.rowHeight
            + CGFloat(max(0, rowCount - 1)) * Self.rowSpacing
            + Self.verticalInset * 2
    }

    override init(frame frameRect: NSRect) {
        hostingController = NSHostingController(
            rootView: WorkspaceMinimapContentView(model: model)
        )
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

        let hostView = hostingController.view
        hostView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostView)

        NSLayoutConstraint.activate([
            backgroundContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundContainer.topAnchor.constraint(equalTo: topAnchor),
            backgroundContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            background.leadingAnchor.constraint(equalTo: backgroundContainer.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: backgroundContainer.trailingAnchor),
            background.topAnchor.constraint(equalTo: backgroundContainer.topAnchor),
            background.bottomAnchor.constraint(equalTo: backgroundContainer.bottomAnchor),

            hostView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostView.topAnchor.constraint(equalTo: topAnchor),
            hostView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func update(_ rows: [WorkspaceMinimapRowData]) {
        model.rows = rows
    }

    private func rowIdealWidth(for row: WorkspaceMinimapRowData) -> CGFloat {
        let tileCount = max(row.tiles.count, 1)
        let tileStripWidth = CGFloat(tileCount) * Self.rowTileTargetWidth
            + CGFloat(max(0, tileCount - 1)) * Self.rowTileSpacing
        return Self.rowInset * 3 + Self.rowMetadataWidth + tileStripWidth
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

// MARK: - Previews

/// SwiftUI bridge so the AppKit minimap shell (with shadow, border,
/// translucent background) can be previewed against mock data. The
/// representable owns the minimap view and feeds it tiles from
/// `MinimapPreviewMocks` on first build.
private struct MinimapOverlayBridge: NSViewRepresentable {
    let tiles: [MinimapTileData]
    var hasWorkspaceAttention: Bool = false

    func makeNSView(context: Context) -> MinimapOverlayView {
        let view = MinimapOverlayView()
        view.update(tiles, hasWorkspaceAttention: hasWorkspaceAttention)
        return view
    }

    func updateNSView(_ nsView: MinimapOverlayView, context: Context) {
        nsView.update(tiles, hasWorkspaceAttention: hasWorkspaceAttention)
    }
}

private struct WorkspaceMinimapOverlayBridge: NSViewRepresentable {
    let rows: [WorkspaceMinimapRowData]

    func makeNSView(context: Context) -> WorkspaceMinimapOverlayView {
        let view = WorkspaceMinimapOverlayView()
        view.update(rows)
        return view
    }

    func updateNSView(_ nsView: WorkspaceMinimapOverlayView, context: Context) {
        nsView.update(rows)
    }
}

#Preview("Overlay shell · single workspace") {
    MinimapOverlayBridge(tiles: MinimapPreviewMocks.diverseTiles())
        .frame(width: 1200, height: 112)
        .padding(40)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
        .preferredColorScheme(.dark)
}

#Preview("Overlay shell · workspace attention") {
    MinimapOverlayBridge(
        tiles: MinimapPreviewMocks.diverseTiles(),
        hasWorkspaceAttention: true
    )
    .frame(width: 1200, height: 112)
    .padding(40)
    .background(Color(nsColor: CormacDesign.Color.appBackground))
    .preferredColorScheme(.dark)
}

#Preview("Overlay shell · extended (all workspaces)") {
    WorkspaceMinimapOverlayBridge(rows: MinimapPreviewMocks.diverseRows())
        .frame(width: 920, height: 460)
        .padding(40)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
        .preferredColorScheme(.dark)
}
