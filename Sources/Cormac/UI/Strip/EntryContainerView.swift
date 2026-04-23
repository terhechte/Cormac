import AppKit

/// One card in the scrollable strip: header bar + content region + right-edge
/// resize handle. Owns the WorkspaceEntryContent for one entry.
@MainActor
final class EntryContainerView: NSView {
    static let headerHeight: CGFloat = 40
    static let cardInset: CGFloat = 8

    private let entryID: WorkspaceEntry.ID
    private let kind: EntryKind

    private let cardDecorationView = CardView()
    private let headerView = NSView()
    private let kindBadge = KindBadge()
    private let statusDot = StatusDot()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let indexBadge = ChipView(style: .outline, mono: true)
    private let paneCountChip = ChipView(style: .neutral, mono: true)
    private let splitDepthChip = ChipView(style: .outline, mono: true)
    private let runningChip = ChipView(style: .accent(.terminalRunning), mono: true)
    private let historyButton = IconButton(iconName: "clock.arrow.circlepath", size: 22)
    private let splitButton = IconButton(iconName: "rectangle.split.2x1", size: 22)
    private let closeButton = IconButton(iconName: "xmark", size: 22)
    private let headerDivider = HairlineDivider(color: Theme.borderQuiet)
    private let contentContainer = NSView()
    private let splitTreeView = SplitTreeView()
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var isActive = false
    private var isAnyPaneRunning = false
    private var runningCount: Int = 0
    private var paneCount: Int = 1
    private var splitDepth: Int = 0
    private var hasHistory = false
    private var rawTitle: String = ""

    var onResizeCommit: ((CGFloat) -> Void)?
    var onActivate: (() -> Void)?
    var onSplitRequest: (() -> Void)?
    var onCloseRequest: (() -> Void)?
    var onHistoryRequest: (() -> Void)?
    var onContentTitleChange: ((String) -> Void)?
    var entryWidthProvider: () -> CGFloat = { 0 }
    var guideContainerProvider: () -> NSView? = { nil }
    var paneViewProvider: ((PaneID) -> NSView?)? {
        didSet { splitTreeView.paneViewProvider = paneViewProvider }
    }
    var onDividerDrag: ((_ path: [Int], _ dividerIndex: Int, _ delta: CGFloat, _ pairLength: CGFloat) -> Void)? {
        didSet { splitTreeView.onDividerDrag = onDividerDrag }
    }

    /// Forwarded to the inner split tree so mini-headers can highlight the
    /// active pane.
    var activePaneID: PaneID? {
        didSet { splitTreeView.activePaneID = activePaneID }
    }
    /// Fires when a leaf mini-header close control is pressed.
    var onClosePane: ((PaneID) -> Void)? {
        didSet { splitTreeView.onClosePane = onClosePane }
    }
    /// Fires when a leaf mini-header is clicked to activate a pane.
    var onActivatePane: ((PaneID) -> Void)? {
        didSet { splitTreeView.onActivatePane = onActivatePane }
    }
    /// Fires when a leaf mini-header split affordance is pressed.
    var onSplitPane: ((PaneID) -> Void)? {
        didSet { splitTreeView.onRequestSplit = onSplitPane }
    }

    init(entryID: WorkspaceEntry.ID, kind: EntryKind, title: String, index: Int) {
        self.entryID = entryID
        self.kind = kind
        self.rawTitle = title
        super.init(frame: .zero)

        setupCardDecoration()
        setupHeader(kind: kind)
        setupContent()
        setupResizeHandle()
        updateTitle(title)
        updateIndex(index)
        applyActiveStyling()
    }

    required init?(coder: NSCoder) { fatalError() }

    var entryIdentifier: WorkspaceEntry.ID { entryID }

    func updateIndex(_ index: Int) {
        indexBadge.text = String(format: "%02d", index + 1)
    }

    func updateTitle(_ title: String) {
        rawTitle = title
        let sanitized = Self.sanitizedForDisplay(title)
        let parts = Self.splitTitle(sanitized, kind: kind)
        titleLabel.stringValue = parts.primary
        if let secondary = parts.secondary {
            subtitleLabel.stringValue = secondary
            subtitleLabel.isHidden = false
        } else {
            subtitleLabel.stringValue = Self.defaultSubtitle(for: kind)
            subtitleLabel.isHidden = false
        }
        needsLayout = true
    }

    /// Strip characters that crash NSStringMeasurementCache. Terminal titles
    /// from Ghostty can include null bytes, C0/C1 controls, surrogates, and
    /// non-character codepoints; AppKit fatally asserts on those while
    /// measuring. Uses raw value ranges instead of `scalar.properties.*` since
    /// property lookups themselves fatal-error on some scalars.
    static func sanitizedForDisplay(_ raw: String) -> String {
        var out = String.UnicodeScalarView()
        out.reserveCapacity(raw.unicodeScalars.count)
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            if v == 0x09 { out.append(scalar); continue }
            if v < 0x20 || v == 0x7F { continue }
            if v >= 0x80 && v <= 0x9F { continue }
            if v >= 0xD800 && v <= 0xDFFF { continue }
            if v >= 0xFDD0 && v <= 0xFDEF { continue }
            if (v & 0xFFFF) == 0xFFFE || (v & 0xFFFF) == 0xFFFF { continue }
            out.append(scalar)
        }
        return String(out)
    }

    /// Split a raw entry title into a two-line primary/secondary pair when it
    /// matches a known pattern (`name — subtitle`, `name - subtitle`).
    private static func splitTitle(_ raw: String, kind: EntryKind) -> (primary: String, secondary: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return (EntryKindVisuals.label(for: kind), nil)
        }
        let separators: [String] = [" — ", " – ", " - ", " · "]
        for sep in separators {
            if let range = trimmed.range(of: sep) {
                let primary = String(trimmed[..<range.lowerBound])
                let secondary = String(trimmed[range.upperBound...])
                if !primary.isEmpty && !secondary.isEmpty {
                    return (primary, secondary)
                }
            }
        }
        return (trimmed, nil)
    }

    private static func defaultSubtitle(for kind: EntryKind) -> String {
        switch kind {
        case .terminal: return "Terminal"
        case .webView(let url): return url.host ?? url.absoluteString
        case .image(let url): return url.lastPathComponent
        case .fileList(let url):
            return (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        applyActiveStyling()
    }

    func setTree(_ tree: SplitTree) {
        splitTreeView.setTree(tree)
        paneCount = tree.leafCount()
        splitDepth = tree.maximumDepth()
        refreshHeaderState()
        needsLayout = true
    }

    func setRunningState(anyPaneRunning: Bool, runningCount: Int) {
        self.isAnyPaneRunning = anyPaneRunning
        self.runningCount = runningCount
        refreshHeaderState()
    }

    // Back-compat wrapper: callers may still pass a single bool.
    func setRunningState(anyPaneRunning: Bool) {
        setRunningState(anyPaneRunning: anyPaneRunning, runningCount: anyPaneRunning ? 1 : 0)
    }

    func viewportDidChange() {
        contentContainer.needsDisplay = true
        splitTreeView.needsLayout = true
        refreshHeaderState()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === self || hit === headerView || hit === titleLabel || hit === subtitleLabel {
            onActivate?()
        }
        return hit
    }

    override func layout() {
        super.layout()

        let handleWidth = EntryResizeHandle.handleThickness
        let cardRect = bounds.insetBy(dx: EntryContainerView.cardInset, dy: EntryContainerView.cardInset)
        let cardWithoutHandle = NSRect(
            x: cardRect.origin.x,
            y: cardRect.origin.y,
            width: cardRect.width - handleWidth,
            height: cardRect.height
        )

        cardDecorationView.frame = cardWithoutHandle

        headerView.frame = NSRect(
            x: cardWithoutHandle.origin.x,
            y: cardWithoutHandle.maxY - EntryContainerView.headerHeight,
            width: cardWithoutHandle.width,
            height: EntryContainerView.headerHeight
        )

        contentContainer.frame = NSRect(
            x: cardWithoutHandle.origin.x,
            y: cardWithoutHandle.origin.y,
            width: cardWithoutHandle.width,
            height: cardWithoutHandle.height - EntryContainerView.headerHeight
        )

        splitTreeView.frame = contentContainer.bounds

        refreshHeaderState()

        resizeHandle.frame = NSRect(
            x: bounds.maxX - handleWidth - EntryContainerView.cardInset,
            y: bounds.origin.y,
            width: handleWidth,
            height: bounds.height
        )
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor {
            cardDecorationView.layer?.contentsScale = scale
        }
    }

    // MARK: - Setup

    private func setupCardDecoration() {
        cardDecorationView.cornerRadius = Theme.Radius.card
        cardDecorationView.fill = Theme.surfaceElevated
        cardDecorationView.borderColor = Theme.borderQuiet
        cardDecorationView.borderWidth = 1
        cardDecorationView.cardShadow = Theme.Shadows.card
        addSubview(cardDecorationView)
    }

    private func setupHeader(kind: EntryKind) {
        let role = EntryKindVisuals.role(for: kind)
        headerView.wantsLayer = true
        headerView.layer?.backgroundColor = Theme.surfaceElevated.cgColor
        addSubview(headerView)

        kindBadge.configure(role: role, systemName: EntryKindVisuals.symbol(for: kind))
        headerView.addSubview(kindBadge)

        statusDot.color = Theme.accent(.terminalIdle)
        statusDot.diameter = 7
        headerView.addSubview(statusDot)

        titleLabel.font = Typography.body(Typography.bodySize, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(titleLabel)

        subtitleLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        subtitleLabel.textColor = Theme.textTertiary
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.isBordered = false
        subtitleLabel.drawsBackground = false
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(subtitleLabel)

        indexBadge.translatesAutoresizingMaskIntoConstraints = false
        paneCountChip.translatesAutoresizingMaskIntoConstraints = false
        splitDepthChip.translatesAutoresizingMaskIntoConstraints = false
        runningChip.translatesAutoresizingMaskIntoConstraints = false
        runningChip.iconName = "circle.fill"
        paneCountChip.iconName = "square.split.2x1"
        splitDepthChip.iconName = "square.grid.2x2"
        runningChip.isHidden = true
        paneCountChip.isHidden = true
        splitDepthChip.isHidden = true
        headerView.addSubview(runningChip)
        headerView.addSubview(paneCountChip)
        headerView.addSubview(splitDepthChip)
        headerView.addSubview(indexBadge)

        historyButton.tooltip = "Show last session's scrollback"
        historyButton.action = { [weak self] in self?.onHistoryRequest?() }
        historyButton.isHidden = true

        splitButton.tooltip = "Split pane"
        splitButton.action = { [weak self] in self?.onSplitRequest?() }

        closeButton.tooltip = "Close entry"
        closeButton.action = { [weak self] in self?.onCloseRequest?() }

        headerView.addSubview(historyButton)
        headerView.addSubview(splitButton)
        headerView.addSubview(closeButton)

        headerDivider.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerDivider)

        configureHeaderLayout()
    }

    private func configureHeaderLayout() {
        let stackLeading: CGFloat = 12
        let stackTrailing: CGFloat = 10

        kindBadge.translatesAutoresizingMaskIntoConstraints = false
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        historyButton.translatesAutoresizingMaskIntoConstraints = false
        splitButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            kindBadge.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: stackLeading),
            kindBadge.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            statusDot.leadingAnchor.constraint(equalTo: kindBadge.trailingAnchor, constant: 8),
            statusDot.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),

            titleLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 8),
            titleLabel.topAnchor.constraint(equalTo: headerView.topAnchor, constant: 5),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),

            closeButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -stackTrailing),
            closeButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            splitButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            splitButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            historyButton.trailingAnchor.constraint(equalTo: splitButton.leadingAnchor, constant: -2),
            historyButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            indexBadge.trailingAnchor.constraint(equalTo: historyButton.leadingAnchor, constant: -6),
            indexBadge.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            runningChip.trailingAnchor.constraint(equalTo: indexBadge.leadingAnchor, constant: -6),
            runningChip.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            paneCountChip.trailingAnchor.constraint(equalTo: runningChip.leadingAnchor, constant: -6),
            paneCountChip.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            splitDepthChip.trailingAnchor.constraint(equalTo: paneCountChip.leadingAnchor, constant: -6),
            splitDepthChip.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: splitDepthChip.leadingAnchor, constant: -8),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: splitDepthChip.leadingAnchor, constant: -8),

            headerDivider.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            headerDivider.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),
        ])
    }

    private func setupContent() {
        contentContainer.wantsLayer = true
        contentContainer.layer?.backgroundColor = NSColor.black.cgColor
        contentContainer.clipsToBounds = true
        contentContainer.layer?.masksToBounds = true
        addSubview(contentContainer)

        splitTreeView.autoresizingMask = [.width, .height]
        splitTreeView.frame = contentContainer.bounds
        contentContainer.addSubview(splitTreeView)
    }

    private func setupResizeHandle() {
        resizeHandle.currentWidth = { [weak self] in
            self?.entryWidthProvider() ?? 0
        }
        resizeHandle.guideContainerProvider = { [weak self] in
            self?.guideContainerProvider()
        }
        resizeHandle.onCommit = { [weak self] delta in
            self?.onResizeCommit?(delta)
        }
        addSubview(resizeHandle)
    }

    private func applyActiveStyling() {
        let role = EntryKindVisuals.role(for: kind)
        cardDecorationView.fill = Theme.surfaceElevated
        if isActive {
            cardDecorationView.borderColor = Theme.accent(role).withAlphaComponent(0.8)
            cardDecorationView.borderWidth = Theme.Stroke.active
            cardDecorationView.cardShadow = Theme.Shadows.card
        } else {
            cardDecorationView.borderColor = Theme.borderQuiet
            cardDecorationView.borderWidth = Theme.Stroke.hairline
            cardDecorationView.cardShadow = nil
        }
    }

    private func refreshHeaderState() {
        // Status dot
        if isAnyPaneRunning {
            statusDot.color = Theme.accent(.terminalRunning)
            statusDot.shape = .circle
        } else {
            switch kind {
            case .terminal:
                statusDot.color = Theme.accent(.terminalIdle)
                statusDot.shape = .circle
            case .webView:
                statusDot.color = Theme.accent(.web)
                statusDot.shape = .circle
            case .image:
                statusDot.color = Theme.accent(.image)
                statusDot.shape = .circle
            case .fileList:
                statusDot.color = Theme.accent(.fileList)
                statusDot.shape = .circle
            }
        }
        statusDot.needsDisplay = true

        // Pane count
        if paneCount > 1 {
            paneCountChip.text = "\(paneCount)×"
            paneCountChip.isHidden = false
        } else {
            paneCountChip.isHidden = true
        }

        // Split depth
        if splitDepth >= 2 {
            splitDepthChip.text = "lvl \(splitDepth)"
            splitDepthChip.isHidden = false
        } else {
            splitDepthChip.isHidden = true
        }

        // Running chip
        if runningCount > 0 {
            runningChip.text = "\(runningCount)"
            runningChip.isHidden = false
        } else {
            runningChip.isHidden = true
        }

        historyButton.isHidden = !hasHistory
    }

    func setHasHistory(_ value: Bool) {
        guard value != hasHistory else { return }
        hasHistory = value
        refreshHeaderState()
        needsLayout = true
    }
}

// MARK: - SplitTree helpers

extension SplitTree {
    /// Count of leaf panes in this tree.
    func leafCount() -> Int {
        switch self {
        case .leaf: return 1
        case .split(_, let children):
            return children.reduce(0) { $0 + $1.tree.leafCount() }
        }
    }

    /// Maximum nesting depth. A single leaf is 0; a single split is 1.
    func maximumDepth() -> Int {
        switch self {
        case .leaf: return 0
        case .split(_, let children):
            return 1 + (children.map { $0.tree.maximumDepth() }.max() ?? 0)
        }
    }
}
