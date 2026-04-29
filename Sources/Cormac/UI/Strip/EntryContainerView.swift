import AppKit
import CormacDesignSystem
import CormacVimBindings

struct CodingAgentPickerItem: Equatable {
    var id: UUID
    var title: String
}

enum CodingAgentPickerSelection: Equatable {
    case client(UUID)
    case manage
}

private final class NonHitTestingView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// One card in the scrollable strip: header bar + content region + right-edge
/// resize handle. Owns the WorkspaceEntryContent for one entry.
@MainActor
final class EntryContainerView: NSView {
    static let headerHeight: CGFloat = CormacDesign.Size.entryHeaderHeight
    static let cardInset: CGFloat = 6
    private static let headerButtonSize = CormacDesign.Size.headerButton

    private let entryID: WorkspaceEntry.ID
    private let cardDecorationView = NSView()
    private let borderOverlayView = NonHitTestingView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let indexLabel = NSTextField(labelWithString: "")
    private let vimModeLabel = NSTextField(labelWithString: "")
    private let kindDot = NSView()
    private let headerView = NSView()
    private let contentContainer = NSView()
    private let splitTreeView = SplitTreeView()
    private let vimHelpOverlay = NSView()
    private let vimHelpTitleLabel = NSTextField(labelWithString: "")
    private let vimHelpTextLabel = NSTextField(labelWithString: "")
    private let splitButton = NSButton(title: "", target: nil, action: nil)
    private let closeButton = NSButton(title: "", target: nil, action: nil)
    private let historyButton = NSButton(title: "", target: nil, action: nil)
    private let codingAgentPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let codingAgentConversationsButton = NSButton(title: "", target: nil, action: nil)
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var codingAgentClientID: UUID?
    private var isActive = false
    private var hasCardAgentAttention = false
    private var attentionPaneIDs: Set<PaneID> = []
    private var hasHistory = false
    private var isVimHelpVisible = false

    var onResizeCommit: ((CGFloat) -> Void)?
    var onActivate: (() -> Void)?
    var onSplitRequest: (() -> Void)?
    var onCloseRequest: (() -> Void)?
    var onHistoryRequest: (() -> Void)?
    var onCodingAgentPickerSelection: ((CodingAgentPickerSelection) -> Void)?
    var onCodingAgentPastConversationsRequest: (() -> Void)?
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

    func setCodingAgentPicker(items: [CodingAgentPickerItem], selectedClientID: UUID?) {
        codingAgentClientID = selectedClientID
        codingAgentPopup.removeAllItems()

        guard !items.isEmpty else {
            codingAgentPopup.isHidden = true
            codingAgentConversationsButton.isHidden = true
            needsLayout = true
            return
        }

        codingAgentPopup.isHidden = false
        codingAgentConversationsButton.isHidden = false
        for item in items {
            codingAgentPopup.addItem(withTitle: item.title)
            codingAgentPopup.lastItem?.representedObject = item.id.uuidString
        }
        codingAgentPopup.menu?.addItem(.separator())
        let manageItem = NSMenuItem(title: "Manage…", action: nil, keyEquivalent: "")
        manageItem.representedObject = Self.manageCodingAgentsRepresentedObject
        codingAgentPopup.menu?.addItem(manageItem)
        selectCodingAgentPopupItem(for: selectedClientID)
        needsLayout = true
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
        refreshHeaderState()
    }

    func setTree(_ tree: SplitTree) {
        splitTreeView.setTree(tree)
    }

    func setAgentAttention(highlightWholeCard: Bool, paneIDs: Set<PaneID>) {
        guard highlightWholeCard != hasCardAgentAttention || paneIDs != attentionPaneIDs else { return }
        hasCardAgentAttention = highlightWholeCard
        attentionPaneIDs = paneIDs
        splitTreeView.setHighlightedPaneIDs(paneIDs)
        applyActiveStyling()
        refreshHeaderState()
    }

    func setRunningState(anyPaneRunning: Bool) {
    }

    func setVimModeIndicator(isVisible: Bool, mode: VimMode) {
        vimModeLabel.isHidden = !isVisible
        vimModeLabel.stringValue = mode == .normal ? "NOR" : "INS"
        vimModeLabel.textColor = mode == .normal ? .systemBlue : CormacDesign.Color.vimModeAccent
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
        if hit === self || hit === headerView || hit === headerLabel || hit === indexLabel || hit === kindDot || hit === codingAgentPopup || hit === codingAgentConversationsButton {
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
        borderOverlayView.frame = cardWithoutHandle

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

        layoutHeaderSubviews()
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
            borderOverlayView.layer?.contentsScale = scale
        }
    }

    // MARK: - Setup

    private func setupCardDecoration() {
        cardDecorationView.applyCormacLayer(
            cornerRadius: CormacDesign.Radius.small,
            borderWidth: 0
        )
        addSubview(cardDecorationView)

        borderOverlayView.applyCormacLayer(
            cornerRadius: CormacDesign.Radius.small,
            borderWidth: 0
        )
    }

    private func setupHeader(title: String, index: Int, kind: EntryKind) {
        headerView.applyCormacLayer(
            backgroundColor: CormacDesign.Color.headerBackground,
            cornerRadius: CormacDesign.Radius.small,
            masksToBounds: true
        )
        headerView.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        addSubview(headerView)

        kindDot.applyCormacLayer(cornerRadius: CormacDesign.Size.kindDot / 2)
        kindDot.layer?.backgroundColor = color(for: kind).cgColor
        kindDot.isHidden = true
        headerView.addSubview(kindDot)

        headerLabel.stringValue = Self.sanitizedForDisplay(title)
        headerLabel.applyCormacLabelStyle(.monospaceBody)
        headerLabel.textColor = CormacDesign.Color.inactiveCardHeaderText
        headerLabel.lineBreakMode = .byTruncatingTail
        headerLabel.isBordered = false
        headerLabel.drawsBackground = false
        headerView.addSubview(headerLabel)

        indexLabel.stringValue = String(format: "%02d", index + 1)
        indexLabel.applyCormacLabelStyle(.monospaceDigitCaption, color: .tertiaryLabelColor)
        indexLabel.isBordered = false
        indexLabel.drawsBackground = false
        indexLabel.isHidden = true
        headerView.addSubview(indexLabel)

        vimModeLabel.applyCormacLabelStyle(.monospaceCaptionSemibold)
        vimModeLabel.textColor = CormacDesign.Color.vimModeAccent
        vimModeLabel.isBordered = false
        vimModeLabel.drawsBackground = false
        vimModeLabel.alignment = .center
        vimModeLabel.isHidden = true
        headerView.addSubview(vimModeLabel)

        configureHeaderButton(splitButton, action: #selector(splitButtonPressed(_:)))
        configureHeaderButton(closeButton, action: #selector(closeButtonPressed(_:)))
        configureHeaderButton(historyButton, action: #selector(historyButtonPressed(_:)))
        applyHeaderSymbol("square.split.1x2", fallbackTitle: "▤", accessibilityDescription: "Split card", to: splitButton)
        applyHeaderSymbol("xmark", fallbackTitle: "✕", accessibilityDescription: "Close card", to: closeButton)
        applyHeaderSymbol("clock.fill", fallbackTitle: "⏱", accessibilityDescription: "Show last session's scrollback", to: historyButton)
        historyButton.toolTip = "Show last session's scrollback"
        historyButton.isHidden = true
        configureCodingAgentPopup()
        configureCodingAgentConversationsButton()
        headerView.addSubview(splitButton)
        headerView.addSubview(closeButton)
        headerView.addSubview(historyButton)
        headerView.addSubview(codingAgentPopup)
        headerView.addSubview(codingAgentConversationsButton)
    }

    private func setupContent() {
        contentContainer.wantsLayer = true
        contentContainer.layer?.backgroundColor = CormacDesign.Color.cardBackground.cgColor
        contentContainer.clipsToBounds = true
        contentContainer.layer?.masksToBounds = true
        addSubview(contentContainer)

        splitTreeView.autoresizingMask = [.width, .height]
        splitTreeView.frame = contentContainer.bounds
        contentContainer.addSubview(splitTreeView)
        addSubview(borderOverlayView)

        vimHelpOverlay.applyCormacLayer(
            backgroundColor: CormacDesign.Color.helpBackground,
            cornerRadius: CormacDesign.Radius.small,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )
        vimHelpOverlay.isHidden = true
        contentContainer.addSubview(vimHelpOverlay)

        vimHelpTitleLabel.applyCormacLabelStyle(.captionSemibold)
        vimHelpTitleLabel.textColor = .labelColor
        vimHelpTitleLabel.isBordered = false
        vimHelpTitleLabel.drawsBackground = false
        vimHelpOverlay.addSubview(vimHelpTitleLabel)

        vimHelpTextLabel.applyCormacLabelStyle(.monospaceSmall)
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
        let buttonSpacing = CormacDesign.Spacing.small
        let buttonSize = EntryContainerView.headerButtonSize

        kindDot.frame = .zero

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

        let controlsLeftX = hasHistory ? historyButton.frame.minX : splitButton.frame.minX

        indexLabel.frame = .zero

        if vimModeLabel.isHidden {
            vimModeLabel.frame = .zero
        } else {
            let modeSize = vimModeLabel.intrinsicContentSize
            vimModeLabel.frame = NSRect(
                x: controlsLeftX - 8 - modeSize.width,
                y: (headerView.bounds.height - modeSize.height) / 2,
                width: modeSize.width,
                height: modeSize.height
            )
        }

        let labelX = headerView.bounds.origin.x + inset
        var labelRightX = vimModeLabel.isHidden ? controlsLeftX : vimModeLabel.frame.minX
        if codingAgentPopup.isHidden {
            codingAgentPopup.frame = .zero
            codingAgentConversationsButton.frame = .zero
        } else {
            let buttonSpacing: CGFloat = 4
            let historyButtonSize = EntryContainerView.headerButtonSize
            codingAgentConversationsButton.frame = NSRect(
                x: labelRightX - historyButtonSize.width,
                y: (headerView.bounds.height - historyButtonSize.height) / 2,
                width: historyButtonSize.width,
                height: historyButtonSize.height
            )

            let popupRightX = codingAgentConversationsButton.frame.minX - buttonSpacing
            let popupHeight = min(codingAgentPopup.intrinsicContentSize.height, headerView.bounds.height - 4)
            let preferredWidth = max(96, min(150, codingAgentPopup.intrinsicContentSize.width + 12))
            let availableWidth = max(0, popupRightX - labelX - 8)
            let popupWidth = min(preferredWidth, max(72, availableWidth * 0.45))
            codingAgentPopup.frame = NSRect(
                x: max(labelX, popupRightX - popupWidth),
                y: (headerView.bounds.height - popupHeight) / 2,
                width: min(popupWidth, availableWidth),
                height: popupHeight
            )
            labelRightX = codingAgentPopup.frame.minX
        }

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
        let cardLayer = cardDecorationView.layer
        let borderLayer = borderOverlayView.layer
        cardLayer?.backgroundColor = CormacDesign.Color.cardBackground.cgColor
        cardLayer?.masksToBounds = false
        headerView.layer?.backgroundColor = (isActive || hasCardAgentAttention
            ? CormacDesign.Color.activeCardHeaderBackground
            : CormacDesign.Color.inactiveCardHeaderBackground).cgColor
        let headerTextColor = (isActive || hasCardAgentAttention)
            ? CormacDesign.Color.activeCardHeaderText
            : CormacDesign.Color.inactiveCardHeaderText
        headerLabel.textColor = headerTextColor
        indexLabel.textColor = headerTextColor.withAlphaComponent(0.55)
        vimModeLabel.alphaValue = (isActive || hasCardAgentAttention) ? 1.0 : 0.78
        if hasCardAgentAttention {
            borderLayer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
            borderLayer?.borderWidth = CormacDesign.AgentAttention.cardBorderWidth
            cardLayer?.shadowColor = CormacDesign.Color.agentAttentionBorder.cgColor
            cardLayer?.shadowOpacity = 0.32
            cardLayer?.shadowRadius = 10
            cardLayer?.shadowOffset = .zero
        } else if isActive {
            borderLayer?.borderColor = CormacDesign.Color.activeBorder.cgColor
            borderLayer?.borderWidth = 1
            cardLayer?.shadowOpacity = 0
        } else {
            borderLayer?.borderColor = nil
            borderLayer?.borderWidth = 0
            cardLayer?.shadowOpacity = 0
        }
    }

    private func refreshHeaderState() {
        let headerTextColor = (isActive || hasCardAgentAttention)
            ? CormacDesign.Color.activeCardHeaderText
            : CormacDesign.Color.inactiveCardHeaderText
        splitButton.contentTintColor = headerTextColor
        historyButton.contentTintColor = headerTextColor
        codingAgentConversationsButton.contentTintColor = headerTextColor
        closeButton.contentTintColor = headerTextColor
    }

    private func configureHeaderButton(_ button: NSButton, action: Selector) {
        button.target = self
        button.action = action
        button.applyCormacButtonStyle(.chrome)
    }

    private func applyHeaderSymbol(
        _ symbolName: String,
        fallbackTitle: String,
        accessibilityDescription: String,
        to button: NSButton
    ) {
        if let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription) {
            let image = baseImage.withSymbolConfiguration(.init(pointSize: 13, weight: .semibold)) ?? baseImage
            image.isTemplate = true
            button.title = ""
            button.image = image
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
        } else {
            button.image = nil
            button.title = fallbackTitle
        }
        button.toolTip = accessibilityDescription
    }

    private static let manageCodingAgentsRepresentedObject = "__manage_coding_agents__"

    private func configureCodingAgentPopup() {
        codingAgentPopup.target = self
        codingAgentPopup.action = #selector(codingAgentPopupChanged(_:))
        codingAgentPopup.applyCormacPopupStyle()
        codingAgentPopup.toolTip = "Change ACP agent"
        codingAgentPopup.isHidden = true
    }

    private func configureCodingAgentConversationsButton() {
        codingAgentConversationsButton.target = self
        codingAgentConversationsButton.action = #selector(codingAgentConversationsButtonPressed(_:))
        codingAgentConversationsButton.applyCormacButtonStyle(.chrome)
        codingAgentConversationsButton.toolTip = "Resume past conversation"
        codingAgentConversationsButton.isHidden = true
        if let image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: "Past conversations") {
            codingAgentConversationsButton.image = image
            codingAgentConversationsButton.imageScaling = .scaleProportionallyDown
        } else {
            codingAgentConversationsButton.title = "◷"
            codingAgentConversationsButton.font = CormacLabelStyle.captionMedium.font
        }
    }

    private func selectCodingAgentPopupItem(for clientID: UUID?) {
        guard let clientID else {
            codingAgentPopup.selectItem(at: 0)
            return
        }
        let rawID = clientID.uuidString
        if let item = codingAgentPopup.itemArray.first(where: { ($0.representedObject as? String) == rawID }) {
            codingAgentPopup.select(item)
        } else {
            codingAgentPopup.selectItem(at: 0)
        }
    }

    @objc private func codingAgentPopupChanged(_ sender: Any?) {
        guard let representedObject = codingAgentPopup.selectedItem?.representedObject as? String else {
            selectCodingAgentPopupItem(for: codingAgentClientID)
            return
        }

        if representedObject == Self.manageCodingAgentsRepresentedObject {
            selectCodingAgentPopupItem(for: codingAgentClientID)
            onCodingAgentPickerSelection?(.manage)
            return
        }

        guard let clientID = UUID(uuidString: representedObject) else {
            selectCodingAgentPopupItem(for: codingAgentClientID)
            return
        }
        codingAgentClientID = clientID
        onCodingAgentPickerSelection?(.client(clientID))
    }

    @objc private func codingAgentConversationsButtonPressed(_ sender: Any?) {
        onCodingAgentPastConversationsRequest?()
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
