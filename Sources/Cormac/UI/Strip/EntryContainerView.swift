import AppKit
import CormacDesignSystem
import CormacVimBindings
import SwiftUI

struct CodingAgentPickerItem: Equatable, Identifiable {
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

    private let entryID: WorkspaceEntry.ID
    private let cardDecorationView = NSView()
    private let borderOverlayView = NonHitTestingView()
    private let headerModel = EntryHeaderModel()
    private let headerHostingController: NSHostingController<EntryHeaderView>
    private let contentContainer = NSView()
    private let splitTreeView = SplitTreeView()
    private let vimHelpOverlay = NSView()
    private let vimHelpTitleLabel = NSTextField(labelWithString: "")
    private let vimHelpTextLabel = NSTextField(labelWithString: "")
    private let resizeHandle = EntryResizeHandle(frame: .zero)
    private var isActive = false
    private var hasCardAgentAttention = false
    private var attentionPaneIDs: Set<PaneID> = []
    private var isVimHelpVisible = false

    var onResizeCommit: ((CGFloat) -> Void)?
    var onActivate: (() -> Void)?
    var onSplitRequest: (() -> Void)? {
        didSet { headerModel.onSplit = onSplitRequest }
    }
    var onCloseRequest: (() -> Void)? {
        didSet { headerModel.onClose = onCloseRequest }
    }
    var onHistoryRequest: (() -> Void)? {
        didSet { headerModel.onHistory = onHistoryRequest }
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
        headerHostingController = NSHostingController(
            rootView: EntryHeaderView(model: headerModel)
        )
        super.init(frame: .zero)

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
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Activate on any click in the header — preserves the AppKit
        // behaviour of focusing the entry when the user clicks the title
        // bar, even on a non-button area. The hit view is returned
        // unchanged so SwiftUI button taps fire normally.
        let hit = super.hitTest(point)
        if hit != nil, headerHostingController.view.frame.contains(point) {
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
        layoutVimHelpOverlay()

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

    private func setupHeader() {
        let view = headerHostingController.view
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = []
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
}
