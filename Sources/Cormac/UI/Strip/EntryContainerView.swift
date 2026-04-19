import AppKit

/// One card in the scrollable strip: header bar + content region + right-edge
/// resize handle. Owns the WorkspaceEntryContent for one entry.
@MainActor
final class EntryContainerView: NSView {
    static let headerHeight: CGFloat = 28
    static let cardInset: CGFloat = 6

    private let entryID: WorkspaceEntry.ID
    private(set) var content: any WorkspaceEntryContent
    private let cardDecorationView = NSView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let indexLabel = NSTextField(labelWithString: "")
    private let kindDot = NSView()
    private let headerView = NSView()
    private let contentContainer = NSView()
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var isActive = false

    var onResizeCommit: ((CGFloat) -> Void)?
    var onActivate: (() -> Void)?
    var entryWidthProvider: () -> CGFloat = { 0 }
    var guideContainerProvider: () -> NSView? = { nil }

    init(entryID: WorkspaceEntry.ID, kind: EntryKind, title: String, index: Int, content: any WorkspaceEntryContent) {
        self.entryID = entryID
        self.content = content
        super.init(frame: .zero)

        setupCardDecoration()
        setupHeader(title: title, index: index, kind: kind)
        setupContent()
        setupResizeHandle()
        applyActiveStyling()

        content.onTitleChange = { [weak self] newTitle in
            self?.headerLabel.stringValue = newTitle
        }
        content.onBecomeActive = { [weak self] in
            self?.onActivate?()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var entryIdentifier: WorkspaceEntry.ID { entryID }

    func updateIndex(_ index: Int) {
        indexLabel.stringValue = String(format: "%02d", index + 1)
    }

    func updateTitle(_ title: String) {
        headerLabel.stringValue = title
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        applyActiveStyling()
    }

    func viewportDidChange() {
        content.viewportDidChange()
        contentContainer.needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Ensure clicks in the header still focus the content.
        let hit = super.hitTest(point)
        if hit === self || hit === headerView || hit === headerLabel || hit === indexLabel || hit === kindDot {
            onActivate?()
            content.makeFirstResponder()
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

        content.view.frame = contentContainer.bounds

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

        headerLabel.stringValue = title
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
    }

    private func setupContent() {
        contentContainer.wantsLayer = true
        contentContainer.layer?.backgroundColor = NSColor.black.cgColor
        contentContainer.clipsToBounds = true
        contentContainer.layer?.masksToBounds = true
        addSubview(contentContainer)

        let view = content.view
        view.autoresizingMask = [.width, .height]
        view.frame = contentContainer.bounds
        contentContainer.addSubview(view)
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

        kindDot.frame = NSRect(
            x: headerView.bounds.origin.x + inset,
            y: (headerView.bounds.height - dotSize) / 2,
            width: dotSize,
            height: dotSize
        )

        let indexSize = indexLabel.intrinsicContentSize
        indexLabel.frame = NSRect(
            x: headerView.bounds.maxX - inset - indexSize.width,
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
