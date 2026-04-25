import AppKit
import CormacVimBindings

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
    private let vimModeLabel = NSTextField(labelWithString: "")
    private let runningIndicator = NSView()
    private let kindDot = NSView()
    private let headerView = NSView()
    private let contentContainer = NSView()
    private let splitTreeView = SplitTreeView()
    private let vimHelpOverlay = NSView()
    private let vimHelpTitleLabel = NSTextField(labelWithString: "")
    private let vimHelpTextLabel = NSTextField(labelWithString: "")
    private let splitButton = NSButton(title: "▤", target: nil, action: nil)
    private let closeButton = NSButton(title: "✕", target: nil, action: nil)
    private let historyButton = NSButton(title: "⏱", target: nil, action: nil)
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var isActive = false
    private var isAnyPaneRunning = false
    private var hasHistory = false
    private var isVimHelpVisible = false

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

    /// Forwards to the shared `String.sanitizedForAppKit` helper. Kept as a
    /// static entry point so existing call sites remain unchanged while the
    /// scalar-filter logic lives in one place.
    static func sanitizedForDisplay(_ raw: String) -> String {
        String.sanitizedForAppKit(raw)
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

    func setVimModeIndicator(isVisible: Bool, mode: VimMode) {
        vimModeLabel.isHidden = !isVisible
        vimModeLabel.stringValue = mode == .normal ? "NOR" : "INS"
        vimModeLabel.textColor = mode == .normal ? .systemBlue : .systemYellow
        vimModeLabel.toolTip = mode == .normal
            ? "Vim Normal mode is active for this card. Press Ctrl+; to return to Insert mode."
            : "Vim Insert mode is active for this card. Press Ctrl+; to enter Normal mode."
        needsLayout = true
    }

    func setVimShortcutHelp(isVisible: Bool, title: String, rows: [(String, String)]) {
        isVimHelpVisible = isVisible
        vimHelpOverlay.isHidden = !isVisible
        vimHelpTitleLabel.stringValue = title
        vimHelpTextLabel.stringValue = Self.formattedShortcutRows(rows)
        needsLayout = true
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
        vimHelpOverlay.frame = vimHelpFrame()
        layoutVimHelpOverlay()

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

        vimModeLabel.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
        vimModeLabel.textColor = .systemYellow
        vimModeLabel.isBordered = false
        vimModeLabel.drawsBackground = false
        vimModeLabel.alignment = .center
        vimModeLabel.isHidden = true
        headerView.addSubview(vimModeLabel)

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

        vimHelpOverlay.wantsLayer = true
        vimHelpOverlay.layer?.backgroundColor = NSColor(calibratedWhite: 0.04, alpha: 0.92).cgColor
        vimHelpOverlay.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.65).cgColor
        vimHelpOverlay.layer?.borderWidth = 1
        vimHelpOverlay.layer?.cornerRadius = 6
        vimHelpOverlay.isHidden = true
        contentContainer.addSubview(vimHelpOverlay)

        vimHelpTitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        vimHelpTitleLabel.textColor = .labelColor
        vimHelpTitleLabel.isBordered = false
        vimHelpTitleLabel.drawsBackground = false
        vimHelpOverlay.addSubview(vimHelpTitleLabel)

        vimHelpTextLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        vimHelpTextLabel.textColor = .secondaryLabelColor
        vimHelpTextLabel.isBordered = false
        vimHelpTextLabel.drawsBackground = false
        vimHelpTextLabel.maximumNumberOfLines = 0
        vimHelpTextLabel.lineBreakMode = .byWordWrapping
        vimHelpOverlay.addSubview(vimHelpTextLabel)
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

        if vimModeLabel.isHidden {
            vimModeLabel.frame = .zero
        } else {
            let modeSize = vimModeLabel.intrinsicContentSize
            vimModeLabel.frame = NSRect(
                x: indexLabel.frame.minX - 8 - modeSize.width,
                y: (headerView.bounds.height - modeSize.height) / 2,
                width: modeSize.width,
                height: modeSize.height
            )
        }

        let labelX = kindDot.frame.maxX + 8
        let labelRightX = vimModeLabel.isHidden ? indexLabel.frame.minX : vimModeLabel.frame.minX
        let labelWidth = labelRightX - labelX - 8
        let labelSize = headerLabel.intrinsicContentSize
        headerLabel.frame = NSRect(
            x: labelX,
            y: (headerView.bounds.height - labelSize.height) / 2,
            width: max(0, labelWidth),
            height: labelSize.height
        )
    }

    private func vimHelpFrame() -> NSRect {
        guard isVimHelpVisible else { return .zero }
        let horizontalInset: CGFloat = 12
        let bottomInset: CGFloat = 12
        let contentWidth = max(0, contentContainer.bounds.width - horizontalInset * 2)
        vimHelpTextLabel.preferredMaxLayoutWidth = max(0, contentWidth - 24)
        let textHeight = vimHelpTextLabel.intrinsicContentSize.height
        let height = min(
            max(96, textHeight + 48),
            max(96, contentContainer.bounds.height * 0.55)
        )
        return NSRect(
            x: horizontalInset,
            y: bottomInset,
            width: contentWidth,
            height: height
        )
    }

    private func layoutVimHelpOverlay() {
        guard !vimHelpOverlay.isHidden else { return }
        let inset: CGFloat = 12
        let titleHeight = vimHelpTitleLabel.intrinsicContentSize.height
        vimHelpTitleLabel.frame = NSRect(
            x: inset,
            y: vimHelpOverlay.bounds.height - inset - titleHeight,
            width: max(0, vimHelpOverlay.bounds.width - inset * 2),
            height: titleHeight
        )

        let textTop = vimHelpTitleLabel.frame.minY - 8
        vimHelpTextLabel.preferredMaxLayoutWidth = max(0, vimHelpOverlay.bounds.width - inset * 2)
        vimHelpTextLabel.frame = NSRect(
            x: inset,
            y: inset,
            width: max(0, vimHelpOverlay.bounds.width - inset * 2),
            height: max(0, textTop - inset)
        )
    }

    private static func formattedShortcutRows(_ rows: [(String, String)]) -> String {
        let keyWidth = min(18, max(0, rows.map { $0.0.count }.max() ?? 0))
        return rows.map { key, description in
            let padding = String(repeating: " ", count: max(1, keyWidth - key.count + 2))
            return "\(key)\(padding)\(description)"
        }.joined(separator: "\n")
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
        case .gitDiff:
            return NSColor.systemOrange
        case .codingAgent:
            return NSColor.systemIndigo
        }
    }
}
