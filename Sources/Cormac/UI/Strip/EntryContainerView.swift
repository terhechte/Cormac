import AppKit
import CormacDesignSystem
import CormacVimBindings
import QuartzCore
import SwiftUI

struct CodingAgentPickerItem: Equatable, Identifiable {
    var id: UUID
    var title: String
}

enum CodingAgentPickerSelection: Equatable {
    case client(UUID)
    case manage
}

/// One card in the scrollable strip: header bar + content region + right-edge
/// resize handle. Owns the WorkspaceEntryContent for one entry.
@MainActor
final class EntryContainerView: NSView, NSGestureRecognizerDelegate {
    static var headerHeight: CGFloat { CormacDesign.Size.entryHeaderHeight }
    static var cardInset: CGFloat { CormacDesign.Margin.EntryCard.cardInset }

    private let entryID: WorkspaceEntry.ID
    private let cardDecorationView = CormacEntryCardBackgroundView()
    private let borderOverlayView = CormacEntryCardBorderView()
    private let headerModel = EntryHeaderModel()
    private let headerHostingController: NSHostingController<EntryHeaderView>
    private let contentContainer = NSView()
    private let splitTreeView = SplitTreeView()
    private let vimHelpOverlay = CormacHelpOverlay()
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var isActive = false
    private var hasCardAgentAttention = false
    private var attentionPaneIDs: Set<PaneID> = []
    private var isVimHelpVisible = false
    private var isCardDragActive = false
    private weak var cardPanGestureRecognizer: NSPanGestureRecognizer?

    var onResizeCommit: ((CGFloat) -> Void)?
    var onActivate: (() -> Void)?
    var onRevealRequest: (() -> Void)?
    var onCardDragStart: (() -> Void)?
    var onCardDragChange: ((CGFloat) -> Void)?
    var onCardDragEnd: ((CGFloat) -> Void)?
    var onSplitRequest: (() -> Void)? {
        didSet { headerModel.onSplit = onSplitRequest }
    }
    var onCloseRequest: (() -> Void)? {
        didSet { headerModel.onClose = onCloseRequest }
    }
    var onHistoryRequest: (() -> Void)? {
        didSet { headerModel.onHistory = onHistoryRequest }
    }
    var onVimModeToggleRequest: (() -> Void)? {
        didSet { headerModel.onVimModeToggle = onVimModeToggleRequest }
    }
    var onEditorSaveRequest: (() -> Void)? {
        didSet { headerModel.onEditorSave = onEditorSaveRequest }
    }
    var onEditorActionMenuRequest: ((NSView?) -> Void)? {
        didSet { headerModel.onEditorActionMenu = onEditorActionMenuRequest }
    }
    var onCodingAgentPickerSelection: ((CodingAgentPickerSelection) -> Void)? {
        didSet { headerModel.onCodingAgentSelection = onCodingAgentPickerSelection }
    }
    var onCodingAgentPastConversationsRequest: (() -> Void)? {
        didSet { headerModel.onCodingAgentPastConversations = onCodingAgentPastConversationsRequest }
    }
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
        headerModel.title = Self.sanitizedForDisplay(title)
        if case .editor = kind {
            headerModel.editorControlsVisible = true
        }
        headerHostingController = NSHostingController(
            rootView: EntryHeaderView(model: headerModel)
        )
        super.init(frame: .zero)

        wantsLayer = true
        setupCardDecoration()
        setupHeader()
        setupContent()
        setupResizeHandle()
        applyActiveStyling()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var entryIdentifier: WorkspaceEntry.ID { entryID }

    func updateIndex(_ index: Int) {
        // Index labels are not currently rendered; method preserved so the
        // workspace controller can keep calling through without behaviour
        // changes.
    }

    func updateTitle(_ title: String) {
        headerModel.title = Self.sanitizedForDisplay(title)
    }

    func setCodingAgentPicker(items: [CodingAgentPickerItem], selectedClientID: UUID?) {
        headerModel.codingAgentItems = items
        headerModel.codingAgentSelectedClientID = selectedClientID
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
        headerModel.isActive = active
        applyActiveStyling()
    }

    func setTree(_ tree: SplitTree) {
        splitTreeView.setTree(tree)
    }

    func setAgentAttention(highlightWholeCard: Bool, paneIDs: Set<PaneID>) {
        guard highlightWholeCard != hasCardAgentAttention || paneIDs != attentionPaneIDs else { return }
        hasCardAgentAttention = highlightWholeCard
        attentionPaneIDs = paneIDs
        headerModel.hasAttention = highlightWholeCard
        splitTreeView.setHighlightedPaneIDs(paneIDs)
        applyActiveStyling()
    }

    func setRunningState(anyPaneRunning: Bool) {
    }

    func setHasHistory(_ value: Bool) {
        headerModel.hasHistory = value
    }

    func setVimModeIndicator(isVisible: Bool, mode: VimMode) {
        headerModel.vimModeVisible = isVisible
        headerModel.vimMode = mode
    }

    func setEditorControls(isVisible: Bool) {
        headerModel.editorControlsVisible = isVisible
    }

    func setVimShortcutHelp(isVisible: Bool, title: String, rows: [(String, String)]) {
        isVimHelpVisible = isVisible
        vimHelpOverlay.isHidden = !isVisible
        vimHelpOverlay.titleLabel.stringValue = title
        vimHelpOverlay.bodyLabel.stringValue = Self.formattedShortcutRows(rows)
        needsLayout = true
    }

    func viewportDidChange() {
        contentContainer.needsDisplay = true
        splitTreeView.needsLayout = true
    }

    func setCardDragTranslation(_ translationX: CGFloat) {
        wantsLayer = true
        layer?.zPosition = 100
        layer?.transform = CATransform3DMakeTranslation(translationX, 0, 0)
        alphaValue = 0.97
    }

    func resetCardDragTranslation(animated: Bool) {
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.allowsImplicitAnimation = true
                layer?.transform = CATransform3DIdentity
                animator().alphaValue = 1
            }
        } else {
            layer?.transform = CATransform3DIdentity
            alphaValue = 1
        }
        layer?.zPosition = 0
    }

    func applyTheme() {
        contentContainer.layer?.backgroundColor = CormacDesign.Color.cardBackground.cgColor
        cardDecorationView.applyTheme()
        borderOverlayView.applyTheme()
        headerModel.themeRevision += 1
        splitTreeView.needsDisplay = true
        splitTreeView.needsLayout = true
        vimHelpOverlay.applyTheme()
        needsLayout = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Reveal on mouse selection anywhere in the card, while preserving
        // header activation and returning the actual hit view unchanged so
        // content clicks and SwiftUI button taps still flow normally.
        let hit = super.hitTest(point)
        if hit != nil {
            if Self.isMouseDownEvent(NSApp.currentEvent) {
                onRevealRequest?()
            }
            if headerHostingController.view.frame.contains(point) {
                onActivate?()
            }
        }
        return hit
    }

    private static func isMouseDownEvent(_ event: NSEvent?) -> Bool {
        switch event?.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return true
        default:
            return false
        }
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

        headerHostingController.view.frame = NSRect(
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
        vimHelpOverlay.needsLayout = true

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
        addSubview(cardDecorationView)
    }

    private func setupHeader() {
        let view = headerHostingController.view
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = []
        let panGestureRecognizer = NSPanGestureRecognizer(target: self, action: #selector(handleCardPan(_:)))
        panGestureRecognizer.buttonMask = 0x1
        panGestureRecognizer.delegate = self
        view.addGestureRecognizer(panGestureRecognizer)
        cardPanGestureRecognizer = panGestureRecognizer
        addSubview(view)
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

        vimHelpOverlay.isHidden = true
        contentContainer.addSubview(vimHelpOverlay)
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

    private func canStartCardDrag(at point: NSPoint) -> Bool {
        let headerFrame = headerHostingController.view.frame
        guard headerFrame.contains(point) else { return false }

        var trailingControlReserve: CGFloat = headerModel.hasHistory ? 116 : 88
        if headerModel.vimModeVisible {
            trailingControlReserve += 48
        }
        if headerModel.editorControlsVisible {
            trailingControlReserve += 76
        }
        return point.x < headerFrame.maxX - trailingControlReserve
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard gestureRecognizer === cardPanGestureRecognizer else { return true }
        return canStartCardDrag(at: gestureRecognizer.location(in: self))
    }

    @objc private func handleCardPan(_ recognizer: NSPanGestureRecognizer) {
        let translationX = recognizer.translation(in: self).x

        switch recognizer.state {
        case .began:
            isCardDragActive = true
            onCardDragStart?()
            onCardDragChange?(translationX)
        case .changed:
            guard isCardDragActive else { return }
            onCardDragChange?(translationX)
        case .ended:
            if isCardDragActive {
                onCardDragEnd?(translationX)
            }
            isCardDragActive = false
        case .cancelled, .failed:
            if isCardDragActive {
                onCardDragEnd?(translationX)
            }
            isCardDragActive = false
        default:
            break
        }
    }

    private func vimHelpFrame() -> NSRect {
        guard isVimHelpVisible else { return .zero }
        let horizontalInset = CormacDesign.Margin.EntryCard.helpHorizontal
        let bottomInset = CormacDesign.Margin.EntryCard.helpBottom
        let contentWidth = max(0, contentContainer.bounds.width - horizontalInset * 2)
        vimHelpOverlay.bodyLabel.preferredMaxLayoutWidth = max(0, contentWidth - 24)
        let textHeight = vimHelpOverlay.bodyLabel.intrinsicContentSize.height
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

    private static func formattedShortcutRows(_ rows: [(String, String)]) -> String {
        let keyWidth = min(18, max(0, rows.map { $0.0.count }.max() ?? 0))
        return rows.map { key, description in
            let padding = String(repeating: " ", count: max(1, keyWidth - key.count + 2))
            return "\(key)\(padding)\(description)"
        }.joined(separator: "\n")
    }

    private func applyActiveStyling() {
        let state: CormacEntryCardState
        if hasCardAgentAttention {
            state = .attention
        } else if isActive {
            state = .active
        } else {
            state = .inactive
        }
        cardDecorationView.state = state
        borderOverlayView.state = state
    }
}
