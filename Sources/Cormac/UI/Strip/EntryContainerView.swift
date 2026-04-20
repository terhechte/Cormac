import AppKit

/// One card in the scrollable strip: header bar + content region + right-edge
/// resize handle. Owns the WorkspaceEntryContent for one entry.
@MainActor
final class EntryContainerView: NSView {
    static let headerHeight: CGFloat = 28
    static let cardInset: CGFloat = 6
    private static let headerButtonSize = NSSize(width: 18, height: 18)

    private let entryID: WorkspaceEntry.ID
    private let cardDecorationView = NSView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let indexLabel = NSTextField(labelWithString: "")
    private let runningIndicator = NSView()
    private let kindDot = NSView()
    private let headerView = NSView()
    private let contentContainer = NSView()
    private let splitTreeView = SplitTreeView()
    private let splitButton = NSButton(title: "▤", target: nil, action: nil)
    private let closeButton = NSButton(title: "✕", target: nil, action: nil)
    private let historyButton = NSButton(title: "⏱", target: nil, action: nil)
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var isActive = false
    private var isAnyPaneRunning = false
    private var hasHistory = false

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

    init(entryID: WorkspaceEntry.ID, kind: EntryKind, title: String, index: Int) {
        self.entryID = entryID
        super.init(frame: .zero)

        setupCardDecoration()
        setupHeader(title: title, index: index, kind: kind)
        setupContent()
        setupResizeHandle()
        applyActiveStyling()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var entryIdentifier: WorkspaceEntry.ID { entryID }

    func updateIndex(_ index: Int) {
        indexLabel.stringValue = String(format: "%02d", index + 1)
    }

    func updateTitle(_ title: String) {
        headerLabel.stringValue = Self.sanitizedForDisplay(title)
    }

    /// Strip characters that are known to crash `NSStringMeasurementCache`
    /// (null bytes, other C0/C1 control chars, unpaired surrogates,
    /// non-character codepoints) — Swift's UTF16 bridge trips a bounds
    /// assertion on these when AppKit hashes the string for its measurement
    /// cache. Terminal titles from Ghostty can include them. Uses raw value
    /// ranges instead of `scalar.properties.*` because the property lookups
    /// themselves fatal-error on some scalars (unknown general category).
    static func sanitizedForDisplay(_ raw: String) -> String {
        var out = String.UnicodeScalarView()
        out.reserveCapacity(raw.unicodeScalars.count)
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            // C0 controls (0x00-0x1F) except tab (0x09); DEL (0x7F);
            // C1 controls (0x80-0x9F).
            if v == 0x09 {
                out.append(scalar)
                continue
            }
            if v < 0x20 || v == 0x7F { continue }
            if v >= 0x80 && v <= 0x9F { continue }
            // Unpaired surrogates (D800-DFFF) cannot appear in a valid
            // Unicode.Scalar, but guard anyway.
            if v >= 0xD800 && v <= 0xDFFF { continue }
            // Non-characters: U+FDD0..U+FDEF, and last two code points of
            // each plane (U+xxFFFE, U+xxFFFF).
            if v >= 0xFDD0 && v <= 0xFDEF { continue }
            if (v & 0xFFFF) == 0xFFFE || (v & 0xFFFF) == 0xFFFF { continue }
            out.append(scalar)
        }
        return String(out)
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        applyActiveStyling()
    }

    func setTree(_ tree: SplitTree) {
        splitTreeView.setTree(tree)
    }

    func setRunningState(anyPaneRunning: Bool) {
        isAnyPaneRunning = anyPaneRunning
        refreshHeaderState()
    }

    func viewportDidChange() {
        contentContainer.needsDisplay = true
        splitTreeView.needsLayout = true
        refreshHeaderState()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Ensure clicks in the header still focus the entry.
        let hit = super.hitTest(point)
        if hit === self || hit === headerView || hit === headerLabel || hit === indexLabel || hit === kindDot {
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
        layoutHeaderSubviews()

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
        cardDecorationView.wantsLayer = true
        cardDecorationView.layer?.cornerRadius = 6
        cardDecorationView.layer?.borderWidth = 1
        addSubview(cardDecorationView)
    }

    private func setupHeader(title: String, index: Int, kind: EntryKind) {
        headerView.wantsLayer = true
        headerView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        addSubview(headerView)

        kindDot.wantsLayer = true
        kindDot.layer?.cornerRadius = 4
        kindDot.layer?.backgroundColor = color(for: kind).cgColor
        headerView.addSubview(kindDot)

        headerLabel.stringValue = Self.sanitizedForDisplay(title)
        headerLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        headerLabel.textColor = .labelColor
        headerLabel.lineBreakMode = .byTruncatingTail
        headerLabel.isBordered = false
        headerLabel.drawsBackground = false
        headerView.addSubview(headerLabel)

        indexLabel.stringValue = String(format: "%02d", index + 1)
        indexLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        indexLabel.textColor = .tertiaryLabelColor
        indexLabel.isBordered = false
        indexLabel.drawsBackground = false
        headerView.addSubview(indexLabel)

        runningIndicator.wantsLayer = true
        runningIndicator.layer?.cornerRadius = 3
        headerView.addSubview(runningIndicator)

        configureHeaderButton(splitButton, action: #selector(splitButtonPressed(_:)))
        configureHeaderButton(closeButton, action: #selector(closeButtonPressed(_:)))
        configureHeaderButton(historyButton, action: #selector(historyButtonPressed(_:)))
        historyButton.toolTip = "Show last session's scrollback"
        historyButton.isHidden = true
        headerView.addSubview(splitButton)
        headerView.addSubview(closeButton)
        headerView.addSubview(historyButton)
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

    private func layoutHeaderSubviews() {
        let inset: CGFloat = 10
        let dotSize: CGFloat = 8
        let buttonSpacing: CGFloat = 6
        let buttonSize = EntryContainerView.headerButtonSize

        kindDot.frame = NSRect(
            x: headerView.bounds.origin.x + inset,
            y: (headerView.bounds.height - dotSize) / 2,
            width: dotSize,
            height: dotSize
        )

        closeButton.frame = NSRect(
            x: headerView.bounds.maxX - inset - buttonSize.width,
            y: (headerView.bounds.height - buttonSize.height) / 2,
            width: buttonSize.width,
            height: buttonSize.height
        )

        splitButton.frame = NSRect(
            x: closeButton.frame.minX - buttonSpacing - buttonSize.width,
            y: closeButton.frame.minY,
            width: buttonSize.width,
            height: buttonSize.height
        )

        if hasHistory {
            historyButton.isHidden = false
            historyButton.frame = NSRect(
                x: splitButton.frame.minX - buttonSpacing - buttonSize.width,
                y: closeButton.frame.minY,
                width: buttonSize.width,
                height: buttonSize.height
            )
        } else {
            historyButton.isHidden = true
            historyButton.frame = .zero
        }

        let runningIndicatorAnchorX = hasHistory ? historyButton.frame.minX : splitButton.frame.minX
        let runningIndicatorSize: CGFloat = 6
        runningIndicator.frame = NSRect(
            x: runningIndicatorAnchorX - buttonSpacing - runningIndicatorSize,
            y: (headerView.bounds.height - runningIndicatorSize) / 2,
            width: runningIndicatorSize,
            height: runningIndicatorSize
        )

        let indexSize = indexLabel.intrinsicContentSize
        indexLabel.frame = NSRect(
            x: runningIndicator.frame.minX - 8 - indexSize.width,
            y: (headerView.bounds.height - indexSize.height) / 2,
            width: indexSize.width,
            height: indexSize.height
        )

        let labelX = kindDot.frame.maxX + 8
        let labelWidth = indexLabel.frame.minX - labelX - 8
        let labelSize = headerLabel.intrinsicContentSize
        headerLabel.frame = NSRect(
            x: labelX,
            y: (headerView.bounds.height - labelSize.height) / 2,
            width: max(0, labelWidth),
            height: labelSize.height
        )
    }

    private func applyActiveStyling() {
        cardDecorationView.layer?.backgroundColor = NSColor.black.cgColor
        if isActive {
            cardDecorationView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
        } else {
            cardDecorationView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
        }
    }

    private func refreshHeaderState() {
        runningIndicator.isHidden = !isAnyPaneRunning
        runningIndicator.layer?.backgroundColor = NSColor.systemGreen.cgColor
        closeButton.contentTintColor = isAnyPaneRunning ? .systemRed : .tertiaryLabelColor
    }

    private func configureHeaderButton(_ button: NSButton, action: Selector) {
        button.target = self
        button.action = action
        button.setButtonType(.momentaryPushIn)
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.focusRingType = .none
        button.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = .secondaryLabelColor
    }

    @objc private func splitButtonPressed(_ sender: Any?) {
        onSplitRequest?()
    }

    @objc private func closeButtonPressed(_ sender: Any?) {
        onCloseRequest?()
    }

    @objc private func historyButtonPressed(_ sender: Any?) {
        onHistoryRequest?()
    }

    func setHasHistory(_ value: Bool) {
        guard value != hasHistory else { return }
        hasHistory = value
        needsLayout = true
    }

    private func color(for kind: EntryKind) -> NSColor {
        switch kind {
        case .terminal:
            return NSColor.systemGreen
        case .webView:
            return NSColor.systemBlue
        case .image:
            return NSColor.systemPurple
        case .fileList:
            return NSColor.systemTeal
        }
    }
}
