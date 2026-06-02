import AppKit
import CormacACP
import CormacDesignSystem
import CormacGitDiff
import Foundation
import VikerKit

enum GitReviewSource: Equatable, Sendable {
    case workingTree
    case branch(baseBranch: String, headRef: String = "HEAD")

    var isBranchReview: Bool {
        if case .branch = self { return true }
        return false
    }

    var branchBase: String? {
        if case .branch(let baseBranch, _) = self { return baseBranch }
        return nil
    }

    var diffReference: String? {
        switch self {
        case .workingTree:
            return nil
        case .branch(let baseBranch, let headRef):
            return "\(baseBranch)...\(headRef)"
        }
    }

    var capabilities: GitReviewCapabilities {
        switch self {
        case .workingTree:
            return .workingTree
        case .branch:
            return .branchReview
        }
    }
}

struct GitReviewCapabilities: Equatable, Sendable {
    let showsSidebarModes: Bool
    let showsStatusFilters: Bool
    let showsSidebarStageToggle: Bool
    let autoSelectsFirstFile: Bool
    let showsAllFilesWhenSelectionEmpty: Bool
    let supportsReferenceTargetOperations: Bool

    static let workingTree = GitReviewCapabilities(
        showsSidebarModes: true,
        showsStatusFilters: true,
        showsSidebarStageToggle: true,
        autoSelectsFirstFile: true,
        showsAllFilesWhenSelectionEmpty: false,
        supportsReferenceTargetOperations: false
    )

    static let branchReview = GitReviewCapabilities(
        showsSidebarModes: false,
        showsStatusFilters: false,
        showsSidebarStageToggle: false,
        autoSelectsFirstFile: false,
        showsAllFilesWhenSelectionEmpty: true,
        supportsReferenceTargetOperations: true
    )
}

@MainActor
final class GitReviewScreenView: NSView, NSTextFieldDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSplitViewDelegate {
    var onClose: (() -> Void)?
    var onCommit: (() -> Void)?
    var onPush: (() -> Void)?
    var onRepositoryDidChange: (() -> Void)?

    private enum SidebarMode: Int {
        case files
        case stashes
        case branches
        case commits
    }

    private enum DiffPresentationMode: Int {
        case unified
        case split
    }

    fileprivate enum DiffSource: Hashable {
        case worktree
        case staged
        case branchReview(baseBranch: String, reference: String)
        case reference(String)

        var label: String {
            switch self {
            case .worktree: return "Unstaged"
            case .staged: return "Staged"
            case .branchReview(let baseBranch, _): return "vs \(baseBranch)"
            case .reference(let title): return title
            }
        }

        var branchReviewReference: String? {
            if case .branchReview(_, let reference) = self { return reference }
            return nil
        }
    }

    private enum ReviewFilter {
        case staged
        case unstaged
        case new
        case deleted
    }

    private let repositoryURL: URL
    private let repository: GitRepository
    private let reviewSource: GitReviewSource
    private let reviewCapabilities: GitReviewCapabilities
    private let refreshService: GitReviewRefreshService

    private let windowBar = NSView()
    private let titleLabel = NSTextField.cormacLabel("Git Review", style: .caption, color: .secondaryLabelColor)
    private let commitButton = NSButton.cormacButton(title: "Commit", target: nil, action: nil, style: .toolbarCompact)
    private let pushButton = NSButton.cormacButton(title: "Push", target: nil, action: nil, style: .toolbarCompact)
    private let copyCommentsButton = NSButton.cormacButton(title: "Copy Comments", target: nil, action: nil, style: .toolbarCompact)
    private let closeButton = NSButton.cormacIconButton(
        symbolName: "xmark",
        accessibilityLabel: "Close Git Review",
        target: nil,
        action: nil,
        style: .toolbarToggle
    )

    private let mainSplitView = NSSplitView()
    private let splitContentContainer = NSView()
    private let leftSidebar = NSView()
    private let leftBackground = CormacSidebarBackgroundView()
    private let sidebarModeControl = NSSegmentedControl(labels: ["Files", "Stashes", "Branches", "Commits"], trackingMode: .selectOne, target: nil, action: nil)
    private let treeModeControl = NSSegmentedControl(labels: ["List", "Tree"], trackingMode: .selectOne, target: nil, action: nil)
    private let stagedFilterButton = NSButton.cormacButton(title: "Staged", target: nil, action: nil, style: .toolbarCompact)
    private let unstagedFilterButton = NSButton.cormacButton(title: "Unstaged", target: nil, action: nil, style: .toolbarCompact)
    private let newFilterButton = NSButton.cormacButton(title: "New", target: nil, action: nil, style: .toolbarCompact)
    private let deletedFilterButton = NSButton.cormacButton(title: "Deleted", target: nil, action: nil, style: .toolbarCompact)
    private let typeFilterField = NSTextField()
    private let fileSearchField = NSSearchField()
    private let sidebarScrollView = NSScrollView()
    private let sidebarStackView = NSStackView()
    private let sidebarStatusLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)

    private let mainContainer = NSView()
    private let diffToolbar = NSView()
    private let diffModeControl = NSSegmentedControl(labels: ["Unified", "Split"], trackingMode: .selectOne, target: nil, action: nil)
    private let diffSearchField = NSSearchField()
    private let diffSummaryLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)
    private let diffScrollView = NSScrollView()
    private let diffTableView = GitReviewDiffTableView()
    private let diffTableColumn = NSTableColumn(identifier: .gitReviewDiffColumn)
    private let diffVimStatusBar = NSView()
    private let diffVimStatusLabel = NSTextField.cormacLabel("", style: .monospaceCaption, color: .secondaryLabelColor)
    private var diffVimStatusBarHeightConstraint: NSLayoutConstraint?
    private let editorContainer = NSView()
    private let editorToolbar = NSView()
    private let editorTitleLabel = NSTextField.cormacLabel("", style: .captionMedium)
    private let closeEditorButton = NSButton.cormacIconButton(
        symbolName: "xmark",
        accessibilityLabel: "Close Editor",
        target: nil,
        action: nil,
        style: .toolbarToggle
    )
    private let editorHostView = NSView()

    private let rightSidebar = NSView()
    private let rightBackground = CormacSidebarBackgroundView()
    private let rightTitleLabel = NSTextField.cormacLabel("Review", style: .captionMedium, color: CormacDesign.Color.sidebarSecondaryText)
    private let rightScrollView = NSScrollView()
    private let rightStackView = NSStackView()
    private let chatSidebarContainer = NSView()
    private let chatHeaderView = NSView()
    private let chatTitleLabel = NSTextField.cormacLabel("Ask AI", style: .captionMedium)
    private let chatSubtitleLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)
    private let closeChatButton = NSButton.cormacIconButton(
        symbolName: "xmark",
        accessibilityLabel: "Close AI Chat",
        target: nil,
        action: nil,
        style: .toolbarToggle
    )
    private let chatSetupView = NSView()
    private let chatAgentPopup = NSPopUpButton()
    private let chatConversationPopup = NSPopUpButton()
    private let chatLoadConversationsButton = NSButton.cormacButton(title: "Load Conversations", target: nil, action: nil, style: .toolbarCompact)
    private let chatStartButton = NSButton.cormacButton(title: "Start Chat", target: nil, action: nil, style: .toolbarCompact)
    private let chatStatusLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)
    private let chatHostView = NSView()
    private var rightWidthConstraint: NSLayoutConstraint?

    private var loadTask: Task<Void, Never>?
    private var referenceTask: Task<Void, Never>?
    private var preferencesObserver: GitReviewNotificationObserver?
    private var acpClientsObserver: GitReviewNotificationObserver?
    private var allFiles: [GitReviewFile] = []
    private var visibleFiles: [GitReviewFile] = []
    private var branches: [GitReviewReference] = []
    private var stashes: [GitReviewReference] = []
    private var commits: [GitReviewReference] = []
    private var selectedFilePaths = Set<String>()
    private var selectedReferenceID: String?
    private var referenceFiles: [DiffFile] = []
    private var comments: [GitReviewAnnotationTarget: GitReviewComment] = [:]
    private var searchMatches: [GitReviewSearchMatch] = []
    private var navigation = GitReviewNavigationController()
    private var selectedDiffCursor: GitReviewDiffCursor? {
        get { navigation.selectedDiffCursor }
        set { navigation.selectedDiffCursor = newValue }
    }
    private var diffRows: [GitReviewDiffRow] = []
    private var diffRowByCursor: [GitReviewDiffCursor: Int] = [:]
    private var diffNavigationMode: GitReviewDiffNavigationMode {
        get { navigation.diffMode }
        set {
            navigation.diffMode = newValue
            updateDiffVimStatusBar()
        }
    }
    private var contextLines: UInt64 = 3
    private var activeFilters = Set<ReviewFilter>()
    private var isTreeMode = false
    private var sidebarMode: SidebarMode = .files
    private var diffPresentationMode: DiffPresentationMode = .unified
    private var focusedRegion: GitReviewFocusRegion {
        get { navigation.focusedRegion }
        set {
            navigation.focusedRegion = newValue
            updateDiffVimStatusBar()
        }
    }
    private var branchName = ""
    private var headRevision = ""
    private var embeddedEditor: EditorContent?
    private var commentComposer: GitReviewCommentComposerView?
    private var commentEditor: EditorContent?
    private var activeCommentDraft: GitReviewCommentDraft?
    private var chatSessions: [GitReviewAIChatKey: GitReviewAIChatSession] = [:]
    private var activeChatKey: GitReviewAIChatKey?
    private var pendingChatRequest: GitReviewAIChatRequest?
    private var loadedChatConversations: [ACPAgentPastConversation] = []
    private var chatConversationLoadTask: Task<Void, Never>?
    private weak var activeChatContentView: NSView?
    private var didSetInitialSidebarSplitPosition = false

    fileprivate static let diffHorizontalInset: CGFloat = 14
    fileprivate static let diffTopInset: CGFloat = 14
    fileprivate static let diffBottomInset: CGFloat = 18
    fileprivate static let diffFileSpacing: CGFloat = 12
    private static let minimumLeftSidebarWidth: CGFloat = 240
    private static let defaultLeftSidebarWidth: CGFloat = 322
    private static let maximumLeftSidebarWidth: CGFloat = 520
    private static let minimumMainContentWidth: CGFloat = 420

    private var diffMinimumContentWidth: CGFloat {
        diffPresentationMode == .split ? GitReviewSplitLineView.minimumWidth : 760
    }

    var isBranchReviewScreen: Bool { reviewSource.isBranchReview }

    init(repositoryURL: URL, source: GitReviewSource = .workingTree) {
        let standardizedURL = repositoryURL.standardizedFileURL
        let repository = GitRepository(rootURL: standardizedURL)
        self.repositoryURL = standardizedURL
        self.repository = repository
        self.reviewSource = source
        self.reviewCapabilities = source.capabilities
        self.refreshService = GitReviewRefreshService(repository: repository, reviewSource: source)
        super.init(frame: .zero)
        refreshService.canPoll = { [weak self] in
            guard let self else { return false }
            return self.embeddedEditor == nil
                && self.commentComposer == nil
                && self.window != nil
        }
        refreshService.onChange = { [weak self] in
            self?.reload()
        }
        setupViews()
        applyTheme()
        installPreferenceObserver()
        updateDiffVimStatusBar()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        preferencesObserver?.remove()
        acpClientsObserver?.remove()
        chatConversationLoadTask?.cancel()
        let chatContents = chatSessions.values.map(\.content)
        let refreshService = refreshService
        Task { @MainActor in
            refreshService.stop()
            chatContents.forEach { $0.willClose() }
        }
    }

    override var acceptsFirstResponder: Bool { true }

    func focusForKeyboardNavigation() {
        window?.makeFirstResponder(self)
    }

    func handleWindowKeyDown(_ event: NSEvent) -> Bool {
        if handleOwnedTextFieldKey(event) {
            return true
        }
        return handleReviewKey(event)
    }

    override func mouseDown(with event: NSEvent) {
        focusForKeyboardNavigation()
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if handleReviewKey(event) {
            return
        }
        super.keyDown(with: event)
    }

    override func layout() {
        super.layout()
        configureInitialSidebarSplitPositionIfNeeded()
        clampSidebarSplitPositionIfNeeded()
        updateDiffTableColumnWidth()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopChangePolling()
        } else {
            startChangePolling()
        }
    }

    func containsResponder(_ responder: NSResponder?) -> Bool {
        var view = responder as? NSView
        while let current = view {
            if current === self { return true }
            view = current.superview
        }
        return false
    }

    func applyTheme() {
        wantsLayer = true
        layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        windowBar.layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        mainSplitView.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        splitContentContainer.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        mainContainer.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        diffToolbar.layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        diffVimStatusBar.layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        diffVimStatusBar.layer?.borderColor = CormacDesign.Color.elevatedBorder.withAlphaComponent(0.45).cgColor
        editorToolbar.layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        chatHeaderView.layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        chatSetupView.layer?.backgroundColor = CormacDesign.Color.diffFileBackground.cgColor
        styleTopBarButton(commitButton, isPrimary: true)
        styleTopBarButton(pushButton, isPrimary: false)
        styleTopBarButton(copyCommentsButton, isPrimary: false)
        styleTopBarButton(chatLoadConversationsButton, isPrimary: false)
        styleTopBarButton(chatStartButton, isPrimary: true)
        updateFilterButtonStates()
        sidebarStackView.arrangedSubviews.forEach { $0.needsDisplay = true }
        rightStackView.arrangedSubviews.forEach { $0.needsDisplay = true }
        updateDiffVimStatusBar()
    }

    private func installPreferenceObserver() {
        let token = NotificationCenter.default.addObserver(
            forName: AppPreferences.didChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let key = notification.userInfo?[AppPreferences.changedKeyInfoKey] as? String,
                  key == AppPreferences.Key.vimBindingsEnabled.rawValue else {
                return
            }
            Task { @MainActor [weak self] in
                self?.updateDiffVimStatusBar()
                self?.chatSessions.values.forEach {
                    $0.content.setComposerVimBindingsEnabled(AppPreferences.shared.vimBindingsEnabled)
                }
            }
        }
        preferencesObserver = GitReviewNotificationObserver(token)

        let acpToken = NotificationCenter.default.addObserver(
            forName: ACPClientStore.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.populateChatAgentPopup()
            }
        }
        acpClientsObserver = GitReviewNotificationObserver(acpToken)
    }

    private func updateDiffVimStatusBar() {
        let visible = AppPreferences.shared.vimBindingsEnabled && embeddedEditor == nil
        diffVimStatusBar.isHidden = !visible
        diffVimStatusBarHeightConstraint?.constant = visible ? 24 : 0
        guard visible else { return }

        switch focusedRegion {
        case .sidebar:
            diffVimStatusLabel.stringValue = "Sidebar  Enter/l diff  j/k files  Space stage file  / search"
        case .diff:
            switch diffNavigationMode {
            case .hunk:
                diffVimStatusLabel.stringValue = "Hunk mode  Ctrl+D/U jump hunks  j/k hunks  Space stage hunk  i chat  a line mode  Esc sidebar"
            case .line:
                diffVimStatusLabel.stringValue = "Line mode  Ctrl+D/U jump hunks  j/k lines  Space stage line  i chat  Esc hunk mode"
            }
        }
    }

    func reload() {
        loadTask?.cancel()
        sidebarStatusLabel.stringValue = "Loading git status..."
        diffSummaryLabel.stringValue = ""
        let repository = repository
        let contextLines = contextLines
        let reviewSource = reviewSource
        loadTask = Task { [weak self] in
            do {
                let state: GitReviewLoadedState
                switch reviewSource {
                case .workingTree:
                    state = try await GitReviewLoadedState.load(repository: repository, contextLines: contextLines)
                case .branch(let baseBranch, let headRef):
                    state = try await GitReviewLoadedState.loadBranchReview(
                        repository: repository,
                        baseBranch: baseBranch,
                        headRef: headRef,
                        contextLines: contextLines
                    )
                }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.applyLoadedState(state)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.showError(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Setup

    private func setupViews() {
        translatesAutoresizingMaskIntoConstraints = false

        setupWindowBar()
        setupLeftSidebar()
        setupMainArea()
        setupRightSidebar()
        setupSplitView()

        addSubview(windowBar)
        addSubview(mainSplitView)

        mainSplitView.addArrangedSubview(leftSidebar)
        mainSplitView.addArrangedSubview(splitContentContainer)
        mainSplitView.setHoldingPriority(.init(255), forSubviewAt: 0)
        mainSplitView.setHoldingPriority(.init(250), forSubviewAt: 1)
        splitContentContainer.addSubview(mainContainer)
        splitContentContainer.addSubview(rightSidebar)

        let rightWidth = rightSidebar.widthAnchor.constraint(equalToConstant: 0)
        rightWidthConstraint = rightWidth

        NSLayoutConstraint.activate([
            windowBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            windowBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            windowBar.topAnchor.constraint(equalTo: topAnchor),
            windowBar.heightAnchor.constraint(equalToConstant: 40),

            mainSplitView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainSplitView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainSplitView.topAnchor.constraint(equalTo: windowBar.bottomAnchor),
            mainSplitView.bottomAnchor.constraint(equalTo: bottomAnchor),

            rightSidebar.trailingAnchor.constraint(equalTo: splitContentContainer.trailingAnchor),
            rightSidebar.topAnchor.constraint(equalTo: splitContentContainer.topAnchor),
            rightSidebar.bottomAnchor.constraint(equalTo: splitContentContainer.bottomAnchor),
            rightWidth,

            mainContainer.leadingAnchor.constraint(equalTo: splitContentContainer.leadingAnchor),
            mainContainer.trailingAnchor.constraint(equalTo: rightSidebar.leadingAnchor),
            mainContainer.topAnchor.constraint(equalTo: splitContentContainer.topAnchor),
            mainContainer.bottomAnchor.constraint(equalTo: splitContentContainer.bottomAnchor),
        ])
    }

    private func setupSplitView() {
        mainSplitView.translatesAutoresizingMaskIntoConstraints = false
        mainSplitView.isVertical = true
        mainSplitView.dividerStyle = .thin
        mainSplitView.delegate = self
        mainSplitView.wantsLayer = true

        splitContentContainer.translatesAutoresizingMaskIntoConstraints = false
        splitContentContainer.wantsLayer = true
    }

    private func configureInitialSidebarSplitPositionIfNeeded() {
        guard !didSetInitialSidebarSplitPosition,
              mainSplitView.subviews.count > 1,
              mainSplitView.bounds.width > 0 else {
            return
        }
        didSetInitialSidebarSplitPosition = true
        mainSplitView.setPosition(clampedSidebarSplitPosition(Self.defaultLeftSidebarWidth), ofDividerAt: 0)
    }

    private func clampSidebarSplitPositionIfNeeded() {
        guard didSetInitialSidebarSplitPosition,
              mainSplitView.subviews.count > 1,
              mainSplitView.bounds.width > 0 else {
            return
        }
        let currentWidth = leftSidebar.frame.width
        let clampedWidth = clampedSidebarSplitPosition(currentWidth)
        if abs(currentWidth - clampedWidth) > 0.5 {
            mainSplitView.setPosition(clampedWidth, ofDividerAt: 0)
        }
    }

    private func clampedSidebarSplitPosition(_ width: CGFloat) -> CGFloat {
        min(max(width, Self.minimumLeftSidebarWidth), maximumSidebarSplitPosition())
    }

    private func maximumSidebarSplitPosition() -> CGFloat {
        guard mainSplitView.bounds.width > 0 else {
            return Self.maximumLeftSidebarWidth
        }
        let rightWidth = rightWidthConstraint?.constant ?? 0
        let contentMinimumWidth = Self.minimumMainContentWidth + rightWidth
        let availableMaximum = mainSplitView.bounds.width - contentMinimumWidth
        return max(Self.minimumLeftSidebarWidth, min(Self.maximumLeftSidebarWidth, availableMaximum))
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        guard splitView === mainSplitView, dividerIndex == 0 else {
            return proposedMinimumPosition
        }
        return Self.minimumLeftSidebarWidth
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        guard splitView === mainSplitView, dividerIndex == 0 else {
            return proposedMaximumPosition
        }
        return maximumSidebarSplitPosition()
    }

    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
        guard splitView === mainSplitView else {
            return true
        }
        return view !== leftSidebar
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard notification.object as? NSSplitView === mainSplitView else {
            return
        }
        updateDiffTableColumnWidth()
    }

    private func setupWindowBar() {
        windowBar.translatesAutoresizingMaskIntoConstraints = false
        windowBar.wantsLayer = true

        for button in [commitButton, pushButton, copyCommentsButton, closeButton] {
            button.target = self
        }
        commitButton.action = #selector(commitPressed(_:))
        pushButton.action = #selector(pushPressed(_:))
        copyCommentsButton.action = #selector(copyCommentsPressed(_:))
        closeButton.action = #selector(closePressed(_:))
        closeButton.constrainToCormacIconButtonSize(.toolbarToggle)
        styleTopBarButton(commitButton, isPrimary: true)
        styleTopBarButton(pushButton, isPrimary: false)
        styleTopBarButton(copyCommentsButton, isPrimary: false)

        let actionStack = NSStackView(views: [commitButton, pushButton, copyCommentsButton, closeButton])
        actionStack.orientation = .horizontal
        actionStack.spacing = 8
        actionStack.alignment = .centerY

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        windowBar.addSubview(titleLabel)
        windowBar.addSubview(actionStack)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: windowBar.leadingAnchor, constant: 14),
            titleLabel.centerYAnchor.constraint(equalTo: windowBar.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionStack.leadingAnchor, constant: -20),

            actionStack.trailingAnchor.constraint(equalTo: windowBar.trailingAnchor, constant: -12),
            actionStack.centerYAnchor.constraint(equalTo: windowBar.centerYAnchor),
        ])
    }

    private func setupLeftSidebar() {
        leftSidebar.translatesAutoresizingMaskIntoConstraints = false
        leftSidebar.wantsLayer = true

        leftBackground.translatesAutoresizingMaskIntoConstraints = false
        leftSidebar.addSubview(leftBackground)

        sidebarModeControl.selectedSegment = SidebarMode.files.rawValue
        sidebarModeControl.target = self
        sidebarModeControl.action = #selector(sidebarModeChanged(_:))
        CormacSidebarStyling.applyModeControl(sidebarModeControl)

        treeModeControl.selectedSegment = 0
        treeModeControl.target = self
        treeModeControl.action = #selector(treeModeChanged(_:))
        styleSecondaryModeControl(treeModeControl)

        for button in [stagedFilterButton, unstagedFilterButton, newFilterButton, deletedFilterButton] {
            button.target = self
            button.setButtonType(.toggle)
            styleFilterButton(button, isActive: false)
        }
        stagedFilterButton.action = #selector(toggleStagedFilter(_:))
        unstagedFilterButton.action = #selector(toggleUnstagedFilter(_:))
        newFilterButton.action = #selector(toggleNewFilter(_:))
        deletedFilterButton.action = #selector(toggleDeletedFilter(_:))

        typeFilterField.placeholderString = "*.rs, *.sql"
        typeFilterField.bezelStyle = .roundedBezel
        typeFilterField.focusRingType = .none
        typeFilterField.font = .systemFont(ofSize: 12)
        typeFilterField.delegate = self

        fileSearchField.placeholderString = "Search files"
        CormacSidebarStyling.applySearchField(fileSearchField)
        fileSearchField.delegate = self

        let statusFilters = NSStackView(views: [stagedFilterButton, unstagedFilterButton, newFilterButton, deletedFilterButton])
        statusFilters.orientation = .horizontal
        statusFilters.spacing = 6
        statusFilters.alignment = .centerY
        statusFilters.setContentHuggingPriority(.required, for: .horizontal)
        treeModeControl.setContentHuggingPriority(.required, for: .horizontal)

        let filterStack = NSStackView(views: [treeModeControl, statusFilters, typeFilterField, fileSearchField])
        filterStack.orientation = .vertical
        filterStack.spacing = 8
        filterStack.alignment = .leading

        sidebarStackView.orientation = .vertical
        sidebarStackView.alignment = .width
        sidebarStackView.spacing = 2
        sidebarStackView.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 12, right: 8)
        sidebarStackView.translatesAutoresizingMaskIntoConstraints = false

        let document = GitReviewFlippedDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(sidebarStackView)
        sidebarScrollView.documentView = document
        CormacSidebarStyling.applyScrollView(sidebarScrollView)

        for view in [sidebarModeControl, filterStack, sidebarScrollView, sidebarStatusLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            leftSidebar.addSubview(view)
        }

        NSLayoutConstraint.activate([
            leftBackground.leadingAnchor.constraint(equalTo: leftSidebar.leadingAnchor),
            leftBackground.trailingAnchor.constraint(equalTo: leftSidebar.trailingAnchor),
            leftBackground.topAnchor.constraint(equalTo: leftSidebar.topAnchor),
            leftBackground.bottomAnchor.constraint(equalTo: leftSidebar.bottomAnchor),

            sidebarModeControl.leadingAnchor.constraint(equalTo: leftSidebar.leadingAnchor, constant: 10),
            sidebarModeControl.trailingAnchor.constraint(equalTo: leftSidebar.trailingAnchor, constant: -10),
            sidebarModeControl.topAnchor.constraint(equalTo: leftSidebar.topAnchor, constant: 10),
            sidebarModeControl.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarModeControlHeight),

            filterStack.leadingAnchor.constraint(equalTo: leftSidebar.leadingAnchor, constant: 10),
            filterStack.trailingAnchor.constraint(equalTo: leftSidebar.trailingAnchor, constant: -10),
            filterStack.topAnchor.constraint(equalTo: sidebarModeControl.bottomAnchor, constant: 10),

            statusFilters.trailingAnchor.constraint(lessThanOrEqualTo: filterStack.trailingAnchor),
            treeModeControl.trailingAnchor.constraint(lessThanOrEqualTo: filterStack.trailingAnchor),
            treeModeControl.widthAnchor.constraint(equalToConstant: 92),
            treeModeControl.heightAnchor.constraint(equalToConstant: 20),
            typeFilterField.widthAnchor.constraint(equalTo: filterStack.widthAnchor),
            typeFilterField.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),
            fileSearchField.widthAnchor.constraint(equalTo: filterStack.widthAnchor),
            fileSearchField.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),

            sidebarScrollView.leadingAnchor.constraint(equalTo: leftSidebar.leadingAnchor),
            sidebarScrollView.trailingAnchor.constraint(equalTo: leftSidebar.trailingAnchor),
            sidebarScrollView.topAnchor.constraint(equalTo: filterStack.bottomAnchor, constant: 10),
            sidebarScrollView.bottomAnchor.constraint(equalTo: sidebarStatusLabel.topAnchor, constant: -8),

            sidebarStackView.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            sidebarStackView.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            sidebarStackView.topAnchor.constraint(equalTo: document.topAnchor),
            sidebarStackView.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            sidebarStackView.widthAnchor.constraint(equalTo: sidebarScrollView.contentView.widthAnchor),

            sidebarStatusLabel.leadingAnchor.constraint(equalTo: leftSidebar.leadingAnchor, constant: 12),
            sidebarStatusLabel.trailingAnchor.constraint(equalTo: leftSidebar.trailingAnchor, constant: -12),
            sidebarStatusLabel.bottomAnchor.constraint(equalTo: leftSidebar.bottomAnchor, constant: -10),
        ])
    }

    private func setupMainArea() {
        mainContainer.translatesAutoresizingMaskIntoConstraints = false
        mainContainer.wantsLayer = true

        diffToolbar.translatesAutoresizingMaskIntoConstraints = false
        diffToolbar.wantsLayer = true
        mainContainer.addSubview(diffToolbar)

        diffModeControl.selectedSegment = DiffPresentationMode.unified.rawValue
        diffModeControl.target = self
        diffModeControl.action = #selector(diffModeChanged(_:))
        CormacSidebarStyling.applyModeControl(diffModeControl)

        diffSearchField.placeholderString = "Search in diff"
        diffSearchField.delegate = self
        CormacSidebarStyling.applySearchField(diffSearchField)

        let toolbarStack = NSStackView(views: [diffModeControl, diffSearchField, diffSummaryLabel])
        toolbarStack.orientation = .horizontal
        toolbarStack.spacing = 10
        toolbarStack.alignment = .centerY
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        diffToolbar.addSubview(toolbarStack)

        diffScrollView.translatesAutoresizingMaskIntoConstraints = false
        diffScrollView.hasVerticalScroller = true
        diffScrollView.hasHorizontalScroller = true
        diffScrollView.autohidesScrollers = true
        diffScrollView.scrollerStyle = .overlay
        diffScrollView.drawsBackground = false
        diffScrollView.contentView.drawsBackground = false
        diffScrollView.contentView.backgroundColor = .clear
        mainContainer.addSubview(diffScrollView)
        diffTableView.dataSource = self
        diffTableView.delegate = self
        diffTableView.headerView = nil
        diffTableView.rowSizeStyle = .custom
        diffTableView.intercellSpacing = .zero
        diffTableView.backgroundColor = .clear
        diffTableView.selectionHighlightStyle = .none
        diffTableView.allowsColumnResizing = false
        diffTableView.allowsColumnReordering = false
        diffTableView.allowsEmptySelection = true
        diffTableView.allowsMultipleSelection = false
        diffTableView.columnAutoresizingStyle = .noColumnAutoresizing
        diffTableColumn.minWidth = diffMinimumContentWidth + Self.diffHorizontalInset * 2
        diffTableView.addTableColumn(diffTableColumn)
        diffScrollView.documentView = diffTableView

        diffVimStatusBar.translatesAutoresizingMaskIntoConstraints = false
        diffVimStatusBar.wantsLayer = true
        diffVimStatusBar.layer?.borderWidth = 1
        diffVimStatusBar.layer?.borderColor = CormacDesign.Color.elevatedBorder.withAlphaComponent(0.45).cgColor
        diffVimStatusBar.addSubview(diffVimStatusLabel)
        diffVimStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        diffVimStatusLabel.lineBreakMode = .byTruncatingTail
        mainContainer.addSubview(diffVimStatusBar)

        setupEditorArea()

        let vimStatusHeight = diffVimStatusBar.heightAnchor.constraint(equalToConstant: 0)
        diffVimStatusBarHeightConstraint = vimStatusHeight

        NSLayoutConstraint.activate([
            diffToolbar.leadingAnchor.constraint(equalTo: mainContainer.leadingAnchor),
            diffToolbar.trailingAnchor.constraint(equalTo: mainContainer.trailingAnchor),
            diffToolbar.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            diffToolbar.heightAnchor.constraint(equalToConstant: 46),

            toolbarStack.leadingAnchor.constraint(equalTo: diffToolbar.leadingAnchor, constant: 12),
            toolbarStack.trailingAnchor.constraint(lessThanOrEqualTo: diffToolbar.trailingAnchor, constant: -12),
            toolbarStack.centerYAnchor.constraint(equalTo: diffToolbar.centerYAnchor),
            diffModeControl.widthAnchor.constraint(equalToConstant: 148),
            diffSearchField.widthAnchor.constraint(equalToConstant: 230),

            diffScrollView.leadingAnchor.constraint(equalTo: mainContainer.leadingAnchor),
            diffScrollView.trailingAnchor.constraint(equalTo: mainContainer.trailingAnchor),
            diffScrollView.topAnchor.constraint(equalTo: diffToolbar.bottomAnchor),
            diffScrollView.bottomAnchor.constraint(equalTo: diffVimStatusBar.topAnchor),

            diffVimStatusBar.leadingAnchor.constraint(equalTo: mainContainer.leadingAnchor),
            diffVimStatusBar.trailingAnchor.constraint(equalTo: mainContainer.trailingAnchor),
            diffVimStatusBar.bottomAnchor.constraint(equalTo: mainContainer.bottomAnchor),
            vimStatusHeight,

            diffVimStatusLabel.leadingAnchor.constraint(equalTo: diffVimStatusBar.leadingAnchor, constant: 12),
            diffVimStatusLabel.trailingAnchor.constraint(lessThanOrEqualTo: diffVimStatusBar.trailingAnchor, constant: -12),
            diffVimStatusLabel.centerYAnchor.constraint(equalTo: diffVimStatusBar.centerYAnchor),
        ])
    }

    private func setupEditorArea() {
        editorContainer.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.wantsLayer = true
        editorContainer.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        editorContainer.isHidden = true
        mainContainer.addSubview(editorContainer)

        editorToolbar.translatesAutoresizingMaskIntoConstraints = false
        editorToolbar.wantsLayer = true
        editorContainer.addSubview(editorToolbar)

        closeEditorButton.target = self
        closeEditorButton.action = #selector(closeEmbeddedEditorPressed(_:))
        closeEditorButton.constrainToCormacIconButtonSize(.toolbarToggle)

        let toolbarStack = NSStackView(views: [editorTitleLabel, closeEditorButton])
        toolbarStack.orientation = .horizontal
        toolbarStack.spacing = 10
        toolbarStack.alignment = .centerY
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        editorToolbar.addSubview(toolbarStack)
        editorTitleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        editorHostView.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.addSubview(editorHostView)

        NSLayoutConstraint.activate([
            editorContainer.leadingAnchor.constraint(equalTo: mainContainer.leadingAnchor),
            editorContainer.trailingAnchor.constraint(equalTo: mainContainer.trailingAnchor),
            editorContainer.topAnchor.constraint(equalTo: mainContainer.topAnchor),
            editorContainer.bottomAnchor.constraint(equalTo: mainContainer.bottomAnchor),

            editorToolbar.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            editorToolbar.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            editorToolbar.topAnchor.constraint(equalTo: editorContainer.topAnchor),
            editorToolbar.heightAnchor.constraint(equalToConstant: 46),

            toolbarStack.leadingAnchor.constraint(equalTo: editorToolbar.leadingAnchor, constant: 12),
            toolbarStack.trailingAnchor.constraint(equalTo: editorToolbar.trailingAnchor, constant: -12),
            toolbarStack.centerYAnchor.constraint(equalTo: editorToolbar.centerYAnchor),

            editorHostView.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            editorHostView.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            editorHostView.topAnchor.constraint(equalTo: editorToolbar.bottomAnchor),
            editorHostView.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor),
        ])
    }

    private func setupRightSidebar() {
        rightSidebar.translatesAutoresizingMaskIntoConstraints = false
        rightSidebar.wantsLayer = true

        rightBackground.translatesAutoresizingMaskIntoConstraints = false
        rightSidebar.addSubview(rightBackground)

        rightTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        rightSidebar.addSubview(rightTitleLabel)

        rightStackView.orientation = .vertical
        rightStackView.alignment = .width
        rightStackView.spacing = 8
        rightStackView.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 14, right: 10)
        rightStackView.translatesAutoresizingMaskIntoConstraints = false

        let document = GitReviewFlippedDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(rightStackView)
        rightScrollView.documentView = document
        CormacSidebarStyling.applyScrollView(rightScrollView)
        rightScrollView.translatesAutoresizingMaskIntoConstraints = false
        rightSidebar.addSubview(rightScrollView)

        setupChatSidebar()

        NSLayoutConstraint.activate([
            rightBackground.leadingAnchor.constraint(equalTo: rightSidebar.leadingAnchor),
            rightBackground.trailingAnchor.constraint(equalTo: rightSidebar.trailingAnchor),
            rightBackground.topAnchor.constraint(equalTo: rightSidebar.topAnchor),
            rightBackground.bottomAnchor.constraint(equalTo: rightSidebar.bottomAnchor),

            rightTitleLabel.leadingAnchor.constraint(equalTo: rightSidebar.leadingAnchor, constant: 12),
            rightTitleLabel.trailingAnchor.constraint(equalTo: rightSidebar.trailingAnchor, constant: -12),
            rightTitleLabel.topAnchor.constraint(equalTo: rightSidebar.topAnchor, constant: 10),

            rightScrollView.leadingAnchor.constraint(equalTo: rightSidebar.leadingAnchor),
            rightScrollView.trailingAnchor.constraint(equalTo: rightSidebar.trailingAnchor),
            rightScrollView.topAnchor.constraint(equalTo: rightTitleLabel.bottomAnchor, constant: 8),
            rightScrollView.bottomAnchor.constraint(equalTo: rightSidebar.bottomAnchor),

            rightStackView.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            rightStackView.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            rightStackView.topAnchor.constraint(equalTo: document.topAnchor),
            rightStackView.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            rightStackView.widthAnchor.constraint(equalTo: rightScrollView.contentView.widthAnchor),
        ])
    }

    private func setupChatSidebar() {
        chatSidebarContainer.translatesAutoresizingMaskIntoConstraints = false
        chatSidebarContainer.isHidden = true
        rightSidebar.addSubview(chatSidebarContainer)

        chatHeaderView.translatesAutoresizingMaskIntoConstraints = false
        chatHeaderView.wantsLayer = true
        chatSidebarContainer.addSubview(chatHeaderView)

        closeChatButton.target = self
        closeChatButton.action = #selector(closeChatPressed(_:))
        closeChatButton.constrainToCormacIconButtonSize(.toolbarToggle)

        let titleStack = NSStackView(views: [chatTitleLabel, chatSubtitleLabel])
        titleStack.orientation = .vertical
        titleStack.spacing = 2
        titleStack.alignment = .leading
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        chatHeaderView.addSubview(titleStack)
        closeChatButton.translatesAutoresizingMaskIntoConstraints = false
        chatHeaderView.addSubview(closeChatButton)
        chatSubtitleLabel.lineBreakMode = .byTruncatingMiddle

        chatSetupView.translatesAutoresizingMaskIntoConstraints = false
        chatSetupView.wantsLayer = true
        chatSetupView.layer?.cornerRadius = 8
        chatSetupView.layer?.borderWidth = 1
        chatSetupView.layer?.borderColor = CormacDesign.Color.elevatedBorder.withAlphaComponent(0.65).cgColor
        chatSidebarContainer.addSubview(chatSetupView)

        chatAgentPopup.target = self
        chatAgentPopup.action = #selector(chatAgentSelectionChanged(_:))
        chatConversationPopup.target = self
        chatConversationPopup.action = #selector(chatConversationSelectionChanged(_:))
        chatLoadConversationsButton.target = self
        chatLoadConversationsButton.action = #selector(loadChatConversationsPressed(_:))
        chatStartButton.target = self
        chatStartButton.action = #selector(startChatPressed(_:))
        for control in [chatAgentPopup, chatConversationPopup] {
            control.controlSize = .small
            control.font = .systemFont(ofSize: 12)
            control.focusRingType = .none
        }
        styleTopBarButton(chatLoadConversationsButton, isPrimary: false)
        styleTopBarButton(chatStartButton, isPrimary: true)

        let agentLabel = NSTextField.cormacLabel("Agent", style: .monospaceCaptionSemibold, color: CormacDesign.Color.sidebarSecondaryText)
        let conversationLabel = NSTextField.cormacLabel("Conversation", style: .monospaceCaptionSemibold, color: CormacDesign.Color.sidebarSecondaryText)
        let noteLabel = NSTextField.cormacLabel(
            "Existing conversations are loaded directly by the ACP agent. Use a new chat to keep the original session untouched.",
            style: .caption,
            color: CormacDesign.Color.sidebarSecondaryText
        )
        noteLabel.maximumNumberOfLines = 0
        noteLabel.lineBreakMode = .byWordWrapping

        let setupStack = NSStackView(views: [
            agentLabel,
            chatAgentPopup,
            conversationLabel,
            chatConversationPopup,
            chatLoadConversationsButton,
            noteLabel,
            chatStartButton,
            chatStatusLabel,
        ])
        setupStack.orientation = .vertical
        setupStack.spacing = 8
        setupStack.alignment = .width
        setupStack.translatesAutoresizingMaskIntoConstraints = false
        chatSetupView.addSubview(setupStack)
        chatStatusLabel.maximumNumberOfLines = 0
        chatStatusLabel.lineBreakMode = .byWordWrapping

        chatHostView.translatesAutoresizingMaskIntoConstraints = false
        chatHostView.isHidden = true
        chatSidebarContainer.addSubview(chatHostView)

        NSLayoutConstraint.activate([
            chatSidebarContainer.leadingAnchor.constraint(equalTo: rightSidebar.leadingAnchor),
            chatSidebarContainer.trailingAnchor.constraint(equalTo: rightSidebar.trailingAnchor),
            chatSidebarContainer.topAnchor.constraint(equalTo: rightSidebar.topAnchor),
            chatSidebarContainer.bottomAnchor.constraint(equalTo: rightSidebar.bottomAnchor),

            chatHeaderView.leadingAnchor.constraint(equalTo: chatSidebarContainer.leadingAnchor),
            chatHeaderView.trailingAnchor.constraint(equalTo: chatSidebarContainer.trailingAnchor),
            chatHeaderView.topAnchor.constraint(equalTo: chatSidebarContainer.topAnchor),
            chatHeaderView.heightAnchor.constraint(equalToConstant: 52),

            titleStack.leadingAnchor.constraint(equalTo: chatHeaderView.leadingAnchor, constant: 12),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: closeChatButton.leadingAnchor, constant: -10),
            titleStack.centerYAnchor.constraint(equalTo: chatHeaderView.centerYAnchor),
            closeChatButton.trailingAnchor.constraint(equalTo: chatHeaderView.trailingAnchor, constant: -10),
            closeChatButton.centerYAnchor.constraint(equalTo: chatHeaderView.centerYAnchor),

            chatSetupView.leadingAnchor.constraint(equalTo: chatSidebarContainer.leadingAnchor, constant: 10),
            chatSetupView.trailingAnchor.constraint(equalTo: chatSidebarContainer.trailingAnchor, constant: -10),
            chatSetupView.topAnchor.constraint(equalTo: chatHeaderView.bottomAnchor, constant: 10),

            setupStack.leadingAnchor.constraint(equalTo: chatSetupView.leadingAnchor, constant: 10),
            setupStack.trailingAnchor.constraint(equalTo: chatSetupView.trailingAnchor, constant: -10),
            setupStack.topAnchor.constraint(equalTo: chatSetupView.topAnchor, constant: 10),
            setupStack.bottomAnchor.constraint(equalTo: chatSetupView.bottomAnchor, constant: -10),

            chatAgentPopup.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),
            chatConversationPopup.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),

            chatHostView.leadingAnchor.constraint(equalTo: chatSidebarContainer.leadingAnchor),
            chatHostView.trailingAnchor.constraint(equalTo: chatSidebarContainer.trailingAnchor),
            chatHostView.topAnchor.constraint(equalTo: chatHeaderView.bottomAnchor),
            chatHostView.bottomAnchor.constraint(equalTo: chatSidebarContainer.bottomAnchor),
        ])

        populateChatAgentPopup()
        populateChatConversationPopup(conversations: [])
    }

    // MARK: - Loading

    private func applyLoadedState(_ state: GitReviewLoadedState) {
        branchName = state.branchName
        headRevision = state.headRevision
        refreshService.updateLoadedFingerprint(state.changeFingerprint)
        switch reviewSource {
        case .workingTree:
            titleLabel.stringValue = state.branchName.isEmpty ? "Git Review" : "Git Review: \(state.branchName)"
            allFiles = GitReviewFile.merge(
                statuses: state.fileStatuses,
                worktreeFiles: state.worktreeFiles,
                stagedFiles: state.stagedFiles
            )
        case .branch(let baseBranch, _):
            let current = state.branchName.isEmpty ? "HEAD" : state.branchName
            titleLabel.stringValue = "Branch Review: \(current) vs \(baseBranch)"
            allFiles = state.branchReviewFiles.map { file in
                GitReviewFile(
                    path: file.pathForGit,
                    oldPath: file.oldPath == "/dev/null" ? nil : file.oldPath,
                    status: nil,
                    worktreeDiff: file,
                    stagedDiff: nil
                )
            }
        }
        branches = state.branches
        stashes = state.stashes
        commits = state.commits

        let paths = Set(allFiles.map(\.path))
        selectedFilePaths = selectedFilePaths.intersection(paths)
        if reviewCapabilities.autoSelectsFirstFile,
           selectedFilePaths.isEmpty,
           let first = allFiles.first?.path {
            selectedFilePaths.insert(first)
        }

        applyFileFilters()
        renderSidebar()
        renderDiff()
    }

    private func showError(_ message: String) {
        sidebarStatusLabel.stringValue = message
        clearStack(sidebarStackView)
        selectedDiffCursor = nil
        diffSummaryLabel.stringValue = "Git review unavailable"
        setDiffRows([.spacer(Self.diffTopInset), .message(message), .spacer(Self.diffBottomInset)])
    }

    // MARK: - Sidebar Rendering

    private func applyFileFilters() {
        let query = fileSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let typeFilters = parsedTypeFilters()

        visibleFiles = allFiles.filter { file in
            if !query.isEmpty,
               file.path.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
                return false
            }
            if !typeFilters.isEmpty, !typeFilters.contains(where: { file.path.lowercased().hasSuffix($0) }) {
                return false
            }
            if reviewCapabilities.showsStatusFilters, !activeFilters.isEmpty {
                var matched = false
                if activeFilters.contains(.staged), file.isStaged { matched = true }
                if activeFilters.contains(.unstaged), file.isUnstaged { matched = true }
                if activeFilters.contains(.new), file.isNew { matched = true }
                if activeFilters.contains(.deleted), file.isDeleted { matched = true }
                if !matched { return false }
            }
            return true
        }
    }

    private func renderSidebar() {
        clearStack(sidebarStackView)
        updateSidebarControlVisibility()

        if !reviewCapabilities.showsSidebarModes {
            renderFileSidebar()
            return
        }

        switch sidebarMode {
        case .files:
            renderFileSidebar()
        case .stashes:
            renderReferenceSidebar(stashes, empty: "No stashes.")
        case .branches:
            renderReferenceSidebar(branches, empty: "No local branches.")
        case .commits:
            renderReferenceSidebar(commits, empty: "No commits on this branch.")
        }
    }

    private func updateSidebarControlVisibility() {
        let isFileMode = sidebarMode == .files || !reviewCapabilities.showsSidebarModes
        sidebarModeControl.isHidden = !reviewCapabilities.showsSidebarModes
        treeModeControl.isHidden = !isFileMode
        stagedFilterButton.isHidden = !isFileMode || !reviewCapabilities.showsStatusFilters
        unstagedFilterButton.isHidden = !isFileMode || !reviewCapabilities.showsStatusFilters
        newFilterButton.isHidden = !isFileMode || !reviewCapabilities.showsStatusFilters
        deletedFilterButton.isHidden = !isFileMode || !reviewCapabilities.showsStatusFilters
        typeFilterField.isHidden = !isFileMode
        fileSearchField.isHidden = !isFileMode
    }

    private func renderFileSidebar() {
        sidebarStatusLabel.stringValue = "\(visibleFiles.count) of \(allFiles.count) files"
        guard !visibleFiles.isEmpty else {
            let empty = reviewSource.isBranchReview ? "No branch changes." : "No working tree changes."
            sidebarStackView.addArrangedSubview(messageLabel(allFiles.isEmpty ? empty : "No files match the current filters."))
            return
        }

        for row in makeSidebarRows() {
            switch row {
            case .folder(let path, let name, let depth):
                let view = GitReviewFolderRowView(title: name, depth: depth)
                view.isSelected = selectedFilePaths.contains { $0 == path || $0.hasPrefix(path + "/") }
                view.onSelect = { [weak self] event in
                    self?.selectFolder(path, event: event)
                }
                addSidebarRow(view)
            case .file(let file, let depth):
                let view = GitReviewFileRowView(file: file, depth: depth, showsStageToggle: reviewCapabilities.showsSidebarStageToggle)
                view.isSelected = selectedFilePaths.contains(file.path)
                view.onSelect = { [weak self] event in
                    self?.selectFile(file.path, event: event)
                }
                if reviewCapabilities.showsSidebarStageToggle {
                    view.onStageToggle = { [weak self] in
                        self?.toggleStage(file)
                    }
                }
                view.onContextMenu = { [weak self, weak view] point in
                    guard let view else { return }
                    self?.showFileContextMenu(file, in: view, at: point)
                }
                addSidebarRow(view)
            }
        }
    }

    private func renderReferenceSidebar(_ references: [GitReviewReference], empty: String) {
        sidebarStatusLabel.stringValue = "\(references.count) item\(references.count == 1 ? "" : "s")"
        guard !references.isEmpty else {
            sidebarStackView.addArrangedSubview(messageLabel(empty))
            return
        }

        for reference in references {
            let row = GitReviewReferenceRowView(reference: reference)
            row.isSelected = selectedReferenceID == reference.id
            row.onSelect = { [weak self] in
                self?.selectReference(reference)
            }
            addSidebarRow(row)
        }
    }

    private func addSidebarRow(_ row: NSView) {
        sidebarStackView.addArrangedSubview(row)
        row.widthAnchor.constraint(
            equalTo: sidebarStackView.widthAnchor,
            constant: -(sidebarStackView.edgeInsets.left + sidebarStackView.edgeInsets.right)
        ).isActive = true
    }

    private func makeSidebarRows() -> [GitReviewSidebarRow] {
        guard isTreeMode else {
            return visibleFiles.map { .file($0, depth: 0) }
        }

        var rows: [GitReviewSidebarRow] = []
        var insertedFolders = Set<String>()
        for file in visibleFiles {
            let components = file.path.split(separator: "/").map(String.init)
            guard components.count > 1 else {
                rows.append(.file(file, depth: 0))
                continue
            }

            var folderPath = ""
            for (depth, component) in components.dropLast().enumerated() {
                folderPath = folderPath.isEmpty ? component : "\(folderPath)/\(component)"
                if insertedFolders.insert(folderPath).inserted {
                    rows.append(.folder(path: folderPath, name: component, depth: depth))
                }
            }
            rows.append(.file(file, depth: components.count - 1))
        }
        return rows
    }

    // MARK: - Diff Rendering

    private func renderDiff() {
        let groups = currentDiffGroups()
        guard !groups.isEmpty else {
            selectedDiffCursor = nil
            diffSummaryLabel.stringValue = "No diff selected"
            let message = reviewSource.isBranchReview
                ? "No branch changes to review."
                : "Select files, a stash, a branch, or a commit to review."
            setDiffRows([.spacer(Self.diffTopInset), .message(message), .spacer(Self.diffBottomInset)])
            updateSearchMatches(groups: [])
            return
        }
        reconcileSelectedDiffCursor(with: navigableDiffItems(for: groups))

        let fileCount = Set(groups.map(\.file.pathForGit)).count
        let hunkCount = groups.reduce(0) { $0 + $1.file.hunks.count }
        let additions = groups.reduce(0) { $0 + $1.file.addedLineCount }
        let deletions = groups.reduce(0) { $0 + $1.file.removedLineCount }
        diffSummaryLabel.stringValue = "\(fileCount) file\(fileCount == 1 ? "" : "s"), \(hunkCount) hunk\(hunkCount == 1 ? "" : "s"), +\(additions) -\(deletions)"

        setDiffRows(makeDiffRows(groups))

        updateSearchMatches(groups: groups)
    }

    private func setDiffRows(_ rows: [GitReviewDiffRow]) {
        diffRows = rows
        diffRowByCursor = Dictionary(uniqueKeysWithValues: rows.enumerated().compactMap { index, row in
            row.cursor.map { ($0, index) }
        })
        updateDiffTableColumnWidth()
        diffTableView.reloadData()
    }

    private func updateDiffTableColumnWidth() {
        let visibleWidth = max(0, diffScrollView.contentView.bounds.width)
        let minimumWidth = diffMinimumContentWidth + Self.diffHorizontalInset * 2
        let width = max(visibleWidth, minimumWidth)
        guard abs(diffTableColumn.width - width) > 0.5 else { return }
        diffTableColumn.width = width
        diffTableColumn.minWidth = minimumWidth
        diffTableView.frame.size.width = width
        if !diffRows.isEmpty {
            diffTableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<diffRows.count))
        }
    }

    private func makeDiffRows(_ groups: [GitReviewDiffGroup]) -> [GitReviewDiffRow] {
        var rows: [GitReviewDiffRow] = [.spacer(Self.diffTopInset)]
        for (groupIndex, group) in groups.enumerated() {
            if groupIndex > 0 {
                rows.append(.spacer(Self.diffFileSpacing))
            }

            let startIndex = rows.count
            rows.append(.fileHeader(group, cursor: diffCursor(group: group, kind: .fileHeader)))

            if group.file.isBinary {
                rows.append(.message("Binary file not shown.", chrome: .file(.bottom)))
            } else if group.file.hunks.isEmpty {
                rows.append(.message("No text hunks to show.", chrome: .file(.bottom)))
            } else {
                for (hunkIndex, hunk) in group.file.hunks.enumerated() {
                    rows.append(.hunkHeader(group: group, hunk: hunk, hunkIndex: hunkIndex, cursor: diffCursor(group: group, kind: .hunk(hunkIndex))))
                    if let comment = comments[annotationTarget(group: group, hunk: hunk, line: nil)] {
                        rows.append(.comment(comment))
                    }
                    for (lineIndex, line) in hunk.lines.enumerated() {
                        rows.append(.line(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex, cursor: diffCursor(group: group, kind: .line(hunkIndex, lineIndex))))
                        if let comment = comments[annotationTarget(group: group, hunk: hunk, line: line)] {
                            rows.append(.comment(comment))
                        }
                    }
                    rows.append(.moreContext)
                }
            }

            rows.markFileChrome(from: startIndex)
        }
        rows.append(.spacer(Self.diffBottomInset))
        return rows
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        guard tableView === diffTableView else { return 0 }
        return diffRows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard tableView === diffTableView,
              diffRows.indices.contains(row) else {
            return CormacDesign.Size.diffLineHeight
        }
        return diffRows[row].height(availableWidth: diffTableColumn.width - Self.diffHorizontalInset * 2)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        guard tableView === diffTableView,
              diffRows.indices.contains(row) else {
            return nil
        }
        let rowView = tableView.makeView(withIdentifier: .gitReviewDiffRow, owner: self) as? GitReviewDiffTableRowView
            ?? GitReviewDiffTableRowView()
        rowView.identifier = .gitReviewDiffRow
        rowView.chrome = diffRows[row].chrome
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard tableView === diffTableView,
              diffRows.indices.contains(row) else {
            return nil
        }
        let cell = tableView.makeView(withIdentifier: .gitReviewDiffCell, owner: self) as? GitReviewDiffTableCellView
            ?? GitReviewDiffTableCellView()
        cell.identifier = .gitReviewDiffCell
        cell.configure(
            content: makeDiffRowContent(diffRows[row]),
            horizontalInset: Self.diffHorizontalInset,
            minimumContentWidth: diffMinimumContentWidth
        )
        return cell
    }

    private func makeDiffRowContent(_ row: GitReviewDiffRow) -> NSView? {
        switch row.kind {
        case .spacer:
            return nil
        case .message(let text):
            return messageLabel(text)
        case .fileHeader(let group):
            return selectableDiffRow(makeFileHeader(group), cursor: diffCursor(group: group, kind: .fileHeader))
        case .hunkHeader(let group, let hunk, let hunkIndex):
            return makeHunkHeaderView(group: group, hunk: hunk, hunkIndex: hunkIndex)
        case .line(let group, let hunk, let hunkIndex, let line, let lineIndex):
            return makeLineView(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex)
        case .comment(let comment):
            return makeCommentBubble(comment)
        case .moreContext:
            return paddedRow(actionButton("More Context", action: #selector(moreContextPressed(_:)), payload: nil))
        }
    }

    private func currentDiffGroups() -> [GitReviewDiffGroup] {
        if case .branch(let baseBranch, _) = reviewSource,
           let reference = reviewSource.diffReference {
            let selected = selectedFilePaths.isEmpty && reviewCapabilities.showsAllFilesWhenSelectionEmpty
                ? allFiles
                : allFiles.filter { selectedFilePaths.contains($0.path) }
            return selected.compactMap { file in
                file.worktreeDiff.map {
                    GitReviewDiffGroup(source: .branchReview(baseBranch: baseBranch, reference: reference), file: $0)
                }
            }
        }

        if sidebarMode != .files {
            return referenceFiles.map {
                GitReviewDiffGroup(source: .reference(selectedReferenceTitle), file: $0)
            }
        }

        let selected = allFiles.filter { selectedFilePaths.contains($0.path) }
        return selected.flatMap { file -> [GitReviewDiffGroup] in
            var groups: [GitReviewDiffGroup] = []
            if let staged = file.stagedDiff {
                groups.append(GitReviewDiffGroup(source: .staged, file: staged))
            }
            if let worktree = file.worktreeDiff {
                groups.append(GitReviewDiffGroup(source: .worktree, file: worktree))
            }
            return groups
        }
    }

    private var selectedReferenceTitle: String {
        let all = branches + stashes + commits
        return all.first(where: { $0.id == selectedReferenceID })?.title ?? "Reference"
    }

    private func makeFileHeader(_ group: GitReviewDiffGroup) -> NSView {
        let header = GitReviewHoverSurfaceView()
        header.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileHeaderStyle(header)

        let title = NSTextField.cormacLabel(group.file.displayName, style: .captionMedium)
        title.lineBreakMode = .byTruncatingMiddle

        let source = badgeLabel(group.source.label, color: group.source == .staged ? .systemGreen : .secondaryLabelColor)
        let stats = badgeLabel("+\(group.file.addedLineCount) -\(group.file.removedLineCount)", color: .secondaryLabelColor)
        let chat = actionButton("Chat", action: #selector(chatFilePressed(_:)), payload: group)
        let comment = actionButton("Comment", action: #selector(commentFilePressed(_:)), payload: group)

        var views: [NSView] = [title, source, stats, chat, comment]
        if sidebarMode == .files {
            switch group.source {
            case .staged:
                views.append(actionButton("Unstage File", action: #selector(unstageFilePressed(_:)), payload: group))
            case .worktree:
                views.append(actionButton("Stage File", action: #selector(stageFilePressed(_:)), payload: group))
                views.append(actionButton("Discard File", action: #selector(discardFilePressed(_:)), payload: group))
            case .branchReview:
                views.append(actionButton("Stage File", action: #selector(stageBranchReviewFilePressed(_:)), payload: group))
                views.append(actionButton("Unstage File", action: #selector(unstageBranchReviewFilePressed(_:)), payload: group))
                views.append(actionButton("Drop File", action: #selector(dropBranchReviewFilePressed(_:)), payload: group))
            case .reference:
                break
            }
        }

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 42),
            header.widthAnchor.constraint(greaterThanOrEqualToConstant: diffMinimumContentWidth),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        return header
    }

    private func makeHunkHeaderView(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int) -> NSView {
        let header = GitReviewHoverSurfaceView()
        header.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyHunkHeaderStyle(header)

        let contextBefore = hunkHeaderActionButton("More Context", action: #selector(moreContextPressed(_:)), payload: nil)
        let title = NSTextField.cormacLabel(hunk.header, style: .monospaceCaptionMedium, color: .secondaryLabelColor)
        title.lineBreakMode = .byTruncatingMiddle
        let payload = GitReviewHunkPayload(group: group, hunk: hunk, hunkIndex: hunkIndex)
        let chat = hunkHeaderActionButton("Chat", action: #selector(chatHunkPressed(_:)), payload: payload)
        let comment = hunkHeaderActionButton("Comment", action: #selector(commentHunkPressed(_:)), payload: payload)

        var actions: [NSView] = [contextBefore, title, chat, comment]
        if sidebarMode == .files {
            switch group.source {
            case .worktree:
                actions.append(hunkHeaderActionButton("Stage", action: #selector(stageHunkPressed(_:)), payload: payload))
                actions.append(hunkHeaderActionButton("Drop", action: #selector(dropHunkPressed(_:)), payload: payload))
            case .staged:
                actions.append(hunkHeaderActionButton("Unstage", action: #selector(unstageHunkPressed(_:)), payload: payload))
            case .branchReview:
                actions.append(hunkHeaderActionButton("Stage", action: #selector(stageBranchReviewHunkPressed(_:)), payload: payload))
                actions.append(hunkHeaderActionButton("Unstage", action: #selector(unstageBranchReviewHunkPressed(_:)), payload: payload))
                actions.append(hunkHeaderActionButton("Drop", action: #selector(dropBranchReviewHunkPressed(_:)), payload: payload))
            case .reference:
                break
            }
        }

        let stack = NSStackView(views: actions)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffHunkHeaderHeight),
            header.widthAnchor.constraint(greaterThanOrEqualToConstant: diffMinimumContentWidth),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        return selectableDiffRow(header, cursor: diffCursor(group: group, kind: .hunk(hunkIndex)))
    }

    private func makeLineView(
        group: GitReviewDiffGroup,
        hunk: DiffHunk,
        hunkIndex: Int,
        line: DiffLine,
        lineIndex: Int
    ) -> NSView {
        let payload = GitReviewLinePayload(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex)
        let target = annotationTarget(group: group, hunk: hunk, line: line)
        let hasComment = comments[target] != nil
        let canMutateLine = sidebarMode == .files && line.isChange
        let actions = GitReviewLineActions(
            canEdit: line.newLineNumber != nil
                && line.type != .removed
                && (group.source == .worktree || group.source == .staged || reviewSource.isBranchReview),
            canStage: canMutateLine && (group.source == .worktree || group.source.branchReviewReference != nil),
            canUnstage: canMutateLine && (group.source == .staged || group.source.branchReviewReference != nil),
            canDiscard: canMutateLine && (group.source == .worktree || group.source.branchReviewReference != nil),
            onComment: { [weak self] in self?.editComment(payload: payload) },
            onEdit: { [weak self] in self?.editLine(payload: payload) },
            onStage: { [weak self] in self?.stageLineAction(payload: payload) },
            onUnstage: { [weak self] in self?.unstageLineAction(payload: payload) },
            onDiscard: { [weak self] in self?.discardLineAction(payload: payload) }
        )
        let lineView: NSView
        switch diffPresentationMode {
        case .unified:
            lineView = GitReviewUnifiedLineView(
                line: line,
                hasComment: hasComment
            )
        case .split:
            lineView = GitReviewSplitLineView(
                line: line,
                hasComment: hasComment
            )
        }
        return selectableDiffRow(
            lineView,
            cursor: diffCursor(group: group, kind: .line(hunkIndex, lineIndex)),
            pinnedHoverActions: makeLineActionViews(actions: actions, hasComment: hasComment)
        )
    }

    private func selectableDiffRow(
        _ content: NSView,
        cursor: GitReviewDiffCursor,
        pinnedHoverActions: [NSView] = []
    ) -> NSView {
        let row = GitReviewSelectableDiffRowView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.isSelected = selectedDiffCursor == cursor
        content.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(content)
        row.installSelectionOverlay()
        row.configurePinnedHoverActions(pinnedHoverActions)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            content.topAnchor.constraint(equalTo: row.topAnchor),
            content.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            row.widthAnchor.constraint(greaterThanOrEqualToConstant: diffMinimumContentWidth),
        ])
        return row
    }

    private func makeLineActionViews(actions: GitReviewLineActions, hasComment: Bool) -> [NSView] {
        let comment = GitReviewInlineButton(
            symbolName: hasComment ? "text.bubble.fill" : "text.bubble",
            accessibilityLabel: "Comment",
            actionHandler: actions.onComment
        )
        let edit = GitReviewInlineButton(symbolName: "pencil", accessibilityLabel: "Edit Line", actionHandler: actions.onEdit)
        let stage = GitReviewInlineButton(symbolName: "plus", accessibilityLabel: "Stage Line", actionHandler: actions.onStage)
        let unstage = GitReviewInlineButton(symbolName: "minus", accessibilityLabel: "Unstage Line", actionHandler: actions.onUnstage)
        let discard = GitReviewInlineButton(symbolName: "trash", accessibilityLabel: "Discard Line", actionHandler: actions.onDiscard)

        return [comment]
            + (actions.canEdit ? [edit] : [])
            + (actions.canStage ? [stage] : [])
            + (actions.canUnstage ? [unstage] : [])
            + (actions.canDiscard ? [discard] : [])
    }

    private func diffCursor(group: GitReviewDiffGroup, kind: GitReviewDiffCursor.Kind) -> GitReviewDiffCursor {
        GitReviewDiffCursor(source: group.source, filePath: group.file.pathForGit, kind: kind)
    }

    private func diffItems(for groups: [GitReviewDiffGroup]) -> [GitReviewDiffCursor] {
        groups.flatMap { group -> [GitReviewDiffCursor] in
            var items = [diffCursor(group: group, kind: .fileHeader)]
            for (hunkIndex, hunk) in group.file.hunks.enumerated() {
                items.append(diffCursor(group: group, kind: .hunk(hunkIndex)))
                for lineIndex in hunk.lines.indices {
                    items.append(diffCursor(group: group, kind: .line(hunkIndex, lineIndex)))
                }
            }
            return items
        }
    }

    private func hunkItems(for groups: [GitReviewDiffGroup]) -> [GitReviewDiffCursor] {
        groups.flatMap { group in
            group.file.hunks.indices.map { hunkIndex in
                diffCursor(group: group, kind: .hunk(hunkIndex))
            }
        }
    }

    private func fileHeaderItems(for groups: [GitReviewDiffGroup]) -> [GitReviewDiffCursor] {
        groups.map { diffCursor(group: $0, kind: .fileHeader) }
    }

    private func navigableDiffItems(for groups: [GitReviewDiffGroup]) -> [GitReviewDiffCursor] {
        switch diffNavigationMode {
        case .hunk:
            let hunks = hunkItems(for: groups)
            return hunks.isEmpty ? fileHeaderItems(for: groups) : hunks
        case .line:
            if let hunkCursor = currentHunkCursor(in: groups) {
                let lines = lineItems(for: hunkCursor, in: groups)
                if !lines.isEmpty {
                    return lines
                }
            }
            let hunks = hunkItems(for: groups)
            return hunks.isEmpty ? fileHeaderItems(for: groups) : hunks
        }
    }

    private func currentHunkCursor(in groups: [GitReviewDiffGroup]) -> GitReviewDiffCursor? {
        if let selectedDiffCursor,
           let hunkCursor = hunkCursor(for: selectedDiffCursor, in: groups) {
            return hunkCursor
        }
        return hunkItems(for: groups).first
    }

    private func hunkCursor(for cursor: GitReviewDiffCursor, in groups: [GitReviewDiffGroup]) -> GitReviewDiffCursor? {
        guard let group = groups.first(where: {
            $0.source == cursor.source && $0.file.pathForGit == cursor.filePath
        }) else {
            return nil
        }

        switch cursor.kind {
        case .fileHeader:
            guard group.file.hunks.indices.contains(0) else { return nil }
            return diffCursor(group: group, kind: .hunk(0))
        case .hunk(let hunkIndex), .line(let hunkIndex, _):
            guard group.file.hunks.indices.contains(hunkIndex) else { return nil }
            return diffCursor(group: group, kind: .hunk(hunkIndex))
        }
    }

    private func lineItems(for hunkCursor: GitReviewDiffCursor, in groups: [GitReviewDiffGroup]) -> [GitReviewDiffCursor] {
        guard case .hunk(let hunkIndex) = hunkCursor.kind,
              let group = groups.first(where: {
                  $0.source == hunkCursor.source && $0.file.pathForGit == hunkCursor.filePath
              }),
              group.file.hunks.indices.contains(hunkIndex) else {
            return []
        }
        return group.file.hunks[hunkIndex].lines.indices.map { lineIndex in
            diffCursor(group: group, kind: .line(hunkIndex, lineIndex))
        }
    }

    private func preferredLineCursor(for hunkCursor: GitReviewDiffCursor, in groups: [GitReviewDiffGroup]) -> GitReviewDiffCursor? {
        guard case .hunk(let hunkIndex) = hunkCursor.kind,
              let group = groups.first(where: {
                  $0.source == hunkCursor.source && $0.file.pathForGit == hunkCursor.filePath
              }),
              group.file.hunks.indices.contains(hunkIndex) else {
            return nil
        }

        let hunk = group.file.hunks[hunkIndex]
        let preferredIndex = hunk.lines.enumerated().first(where: { $0.element.isChange })?.offset
            ?? hunk.lines.indices.first
        return preferredIndex.map { diffCursor(group: group, kind: .line(hunkIndex, $0)) }
    }

    private func reconcileSelectedDiffCursor(with items: [GitReviewDiffCursor]) {
        guard !items.isEmpty else {
            selectedDiffCursor = nil
            return
        }
        if let selectedDiffCursor, items.contains(selectedDiffCursor) {
            return
        }
        selectedDiffCursor = items.first
    }

    private func updateDiffCursorSelection() {
        let visibleRows = diffTableView.rows(in: diffScrollView.contentView.documentVisibleRect)
        if visibleRows.length > 0 {
            diffTableView.reloadData(
                forRowIndexes: IndexSet(integersIn: visibleRows.location..<(visibleRows.location + visibleRows.length)),
                columnIndexes: IndexSet(integer: 0)
            )
        }
        scrollSelectedDiffCursorIntoView()
    }

    private func scrollSelectedDiffCursorIntoView() {
        guard let selectedDiffCursor,
              let row = diffRowByCursor[selectedDiffCursor] else {
            return
        }
        diffTableView.scrollRowToVisible(row)
    }

    // MARK: - Right Sidebar

    private func updateSearchMatches(groups: [GitReviewDiffGroup]) {
        let query = diffSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            searchMatches = []
            renderRightSidebar()
            return
        }

        var matches: [GitReviewSearchMatch] = []
        for group in groups {
            for (hunkIndex, hunk) in group.file.hunks.enumerated() {
                for (lineIndex, line) in hunk.lines.enumerated() where line.content.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                    matches.append(GitReviewSearchMatch(
                        filePath: group.file.pathForGit,
                        source: group.source.label,
                        hunkIndex: hunkIndex,
                        lineIndex: lineIndex,
                        lineNumber: line.newLineNumber ?? line.oldLineNumber,
                        text: line.content
                    ))
                }
            }
        }
        searchMatches = matches
        renderRightSidebar()
    }

    private func renderRightSidebar() {
        if activeChatKey != nil || pendingChatRequest != nil {
            renderChatSidebar()
            return
        }

        clearStack(rightStackView)
        rightTitleLabel.isHidden = false
        rightScrollView.isHidden = false
        chatSidebarContainer.isHidden = true

        if !searchMatches.isEmpty || !diffSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rightStackView.addArrangedSubview(sectionLabel("Search Results"))
            if searchMatches.isEmpty {
                rightStackView.addArrangedSubview(messageLabel("No matches in the selected diff."))
            } else {
                for match in searchMatches {
                    rightStackView.addArrangedSubview(GitReviewSearchMatchView(match: match))
                }
            }
        }

        if !comments.isEmpty {
            rightStackView.addArrangedSubview(sectionLabel("Comments"))
            for comment in comments.values.sorted(by: { $0.location.displayString < $1.location.displayString }) {
                let view = GitReviewCommentSummaryView(comment: comment)
                view.onEdit = { [weak self] in
                    self?.editComment(target: comment.target, location: comment.location, snippet: comment.snippet)
                }
                rightStackView.addArrangedSubview(view)
            }
        }

        if searchMatches.isEmpty,
           diffSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           comments.isEmpty {
            rightStackView.addArrangedSubview(messageLabel("Search the current diff or add review comments to populate this sidebar."))
        }

        let shouldShow = !searchMatches.isEmpty
            || !diffSearchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !comments.isEmpty
        rightWidthConstraint?.constant = shouldShow ? 288 : 0
        rightSidebar.isHidden = !shouldShow
        layoutSubtreeIfNeeded()
        clampSidebarSplitPositionIfNeeded()
    }

    private func renderChatSidebar() {
        guard let key = activeChatKey,
              let request = chatSessions[key]?.request ?? pendingChatRequest else {
            closeChatSidebar(keepSession: true)
            return
        }

        rightTitleLabel.isHidden = true
        rightScrollView.isHidden = true
        chatSidebarContainer.isHidden = false
        rightSidebar.isHidden = false
        rightWidthConstraint?.constant = 440
        layoutSubtreeIfNeeded()
        clampSidebarSplitPositionIfNeeded()

        chatTitleLabel.stringValue = request.title
        chatSubtitleLabel.stringValue = request.subtitle

        if let session = chatSessions[key] {
            chatSetupView.isHidden = true
            chatHostView.isHidden = false
            embedChatContent(session.content)
            DispatchQueue.main.async { [weak session] in
                session?.content.makeFirstResponder()
            }
        } else {
            activeChatContentView?.removeFromSuperview()
            activeChatContentView = nil
            chatHostView.isHidden = true
            chatSetupView.isHidden = false
            populateChatAgentPopup()
            populateChatConversationPopup(conversations: loadedChatConversations)
            updateChatSetupState()
        }

        layoutSubtreeIfNeeded()
        clampSidebarSplitPositionIfNeeded()
    }

    private func openAIChat(request: GitReviewAIChatRequest) {
        activeChatKey = request.key
        pendingChatRequest = chatSessions[request.key]?.request ?? request
        if chatSessions[request.key] == nil {
            loadedChatConversations = []
        }
        renderRightSidebar()
    }

    private func closeChatSidebar(keepSession: Bool) {
        let closedKey = activeChatKey
        activeChatKey = nil
        pendingChatRequest = nil
        loadedChatConversations = []
        chatConversationLoadTask?.cancel()
        chatConversationLoadTask = nil
        activeChatContentView?.removeFromSuperview()
        activeChatContentView = nil
        chatHostView.isHidden = true
        chatSetupView.isHidden = true
        chatSidebarContainer.isHidden = true
        if !keepSession, let closedKey, let session = chatSessions.removeValue(forKey: closedKey) {
            session.content.willClose()
        }
        renderRightSidebar()
    }

    private func embedChatContent(_ content: ACPAgentContent) {
        let view = content.view
        guard activeChatContentView !== view else { return }
        activeChatContentView?.removeFromSuperview()
        activeChatContentView = view
        view.translatesAutoresizingMaskIntoConstraints = false
        chatHostView.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: chatHostView.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: chatHostView.trailingAnchor),
            view.topAnchor.constraint(equalTo: chatHostView.topAnchor),
            view.bottomAnchor.constraint(equalTo: chatHostView.bottomAnchor),
        ])
    }

    private func populateChatAgentPopup(selectedID: UUID? = nil) {
        let clients = ACPClientStore.shared.clients
        let preferredID = selectedID ?? selectedChatClientID() ?? ACPClientStore.shared.preferredClient?.id
        chatAgentPopup.removeAllItems()
        for client in clients {
            chatAgentPopup.addItem(withTitle: client.name)
            chatAgentPopup.lastItem?.representedObject = client.id.uuidString
        }
        if let preferredID,
           let index = clients.firstIndex(where: { $0.id == preferredID }) {
            chatAgentPopup.selectItem(at: index)
        } else if !clients.isEmpty {
            chatAgentPopup.selectItem(at: 0)
        }
        updateChatSetupState()
    }

    private func populateChatConversationPopup(conversations: [ACPAgentPastConversation]) {
        chatConversationPopup.removeAllItems()
        chatConversationPopup.addItem(withTitle: "New side chat")
        chatConversationPopup.lastItem?.representedObject = ""
        for conversation in conversations {
            let title = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
            chatConversationPopup.addItem(withTitle: title.isEmpty ? "Untitled conversation" : title)
            chatConversationPopup.lastItem?.representedObject = conversation.sessionID
        }
        chatConversationPopup.selectItem(at: 0)
        updateChatSetupState()
    }

    private func updateChatSetupState() {
        let hasClient = selectedChatClient() != nil
        chatAgentPopup.isEnabled = hasClient
        chatConversationPopup.isEnabled = hasClient && chatConversationLoadTask == nil
        chatLoadConversationsButton.isEnabled = hasClient && chatConversationLoadTask == nil
        chatStartButton.isEnabled = hasClient && pendingChatRequest != nil
        if !hasClient {
            chatStatusLabel.stringValue = "Configure an ACP agent in Settings > Coding Agents."
        } else if chatConversationLoadTask != nil {
            chatStatusLabel.stringValue = "Loading past conversations..."
        } else if loadedChatConversations.isEmpty {
            chatStatusLabel.stringValue = "Starting a new side chat keeps previous ACP conversations untouched."
        } else {
            chatStatusLabel.stringValue = "\(loadedChatConversations.count) conversation\(loadedChatConversations.count == 1 ? "" : "s") loaded for this workspace."
        }
    }

    private func selectedChatClientID() -> UUID? {
        guard let rawID = chatAgentPopup.selectedItem?.representedObject as? String else { return nil }
        return UUID(uuidString: rawID)
    }

    private func selectedChatClient() -> ACPClientConfiguration? {
        guard let id = selectedChatClientID() else { return nil }
        return ACPClientStore.shared.client(id: id)
    }

    private func selectedChatConversationID() -> String? {
        let rawID = (chatConversationPopup.selectedItem?.representedObject as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return rawID.isEmpty ? nil : rawID
    }

    private func chatACPConfiguration(client: ACPClientConfiguration, sessionID: String?) -> ACPAgentEntryConfiguration {
        var client = client
        client.environment.merge(
            AgentHookBridge.shared.environmentVariables(
                workspaceID: nil,
                entryID: nil,
                paneID: nil,
                terminalRole: "git-review-chat"
            )
        ) { _, new in new }
        return ACPAgentEntryConfiguration(client: client, sessionID: sessionID)
    }

    private func makeFileChatRequest(group: GitReviewDiffGroup) -> GitReviewAIChatRequest {
        let title = "Ask AI"
        let subtitle = group.file.pathForGit
        let key = GitReviewAIChatKey(
            target: annotationTarget(group: group, hunk: nil, line: nil)
        )
        let prompt = makeChatContextPrompt(
            scope: "file",
            displayName: group.file.pathForGit,
            source: group.source.label,
            diff: diffText(for: group.file)
        )
        return GitReviewAIChatRequest(key: key, title: title, subtitle: subtitle, initialPrompt: prompt)
    }

    private func makeHunkChatRequest(payload: GitReviewHunkPayload) -> GitReviewAIChatRequest {
        let filePath = payload.group.file.pathForGit
        let key = GitReviewAIChatKey(
            target: annotationTarget(group: payload.group, hunk: payload.hunk, line: nil)
        )
        let prompt = makeChatContextPrompt(
            scope: "hunk",
            displayName: "\(filePath) \(payload.hunk.header)",
            source: payload.group.source.label,
            diff: diffText(for: payload.hunk)
        )
        return GitReviewAIChatRequest(
            key: key,
            title: "Ask AI",
            subtitle: "\(filePath) hunk \(payload.hunkIndex + 1)",
            initialPrompt: prompt
        )
    }

    private func makeChatContextPrompt(scope: String, displayName: String, source: String, diff: String) -> String {
        [
            "I am reviewing a local git diff in Cormac.",
            "",
            "Repository: \(repositoryURL.path)",
            "Scope: \(scope)",
            "Item: \(displayName)",
            "Diff source: \(source)",
            "",
            "Use the diff below as context for this side chat. Answer questions about the change. Do not modify files unless I explicitly ask you to.",
            "",
            "```diff",
            diff,
            "```",
        ].joined(separator: "\n")
    }

    private func diffText(for file: DiffFile) -> String {
        guard !file.isBinary else { return "Binary file not shown: \(file.pathForGit)" }
        let hunks = file.hunks.map(diffText(for:)).joined(separator: "\n")
        return limitedChatDiff(hunks.isEmpty ? "No text hunks to show." : hunks)
    }

    private func diffText(for hunk: DiffHunk) -> String {
        limitedChatDiff(([hunk.header] + hunk.rawLines).joined(separator: "\n"))
    }

    private func limitedChatDiff(_ text: String) -> String {
        let limit = 60_000
        guard text.count > limit else { return text }
        let index = text.index(text.startIndex, offsetBy: limit)
        return String(text[..<index]) + "\n\n[Diff context truncated at \(limit) characters.]"
    }

    @objc private func closeChatPressed(_ sender: Any?) {
        closeChatSidebar(keepSession: true)
    }

    @objc private func chatAgentSelectionChanged(_ sender: Any?) {
        loadedChatConversations = []
        populateChatConversationPopup(conversations: [])
        updateChatSetupState()
    }

    @objc private func chatConversationSelectionChanged(_ sender: Any?) {
        updateChatSetupState()
    }

    @objc private func loadChatConversationsPressed(_ sender: Any?) {
        guard let client = selectedChatClient() else {
            NSSound.beep()
            return
        }
        chatConversationLoadTask?.cancel()
        loadedChatConversations = []
        populateChatConversationPopup(conversations: [])
        let configuration = chatACPConfiguration(client: client, sessionID: nil)
        chatConversationLoadTask = Task { [weak self] in
            do {
                let conversations = try await ACPAgentSessionController.listPastConversations(
                    configuration: configuration,
                    workingDirectory: self?.repositoryURL.path ?? ""
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.chatConversationLoadTask = nil
                    self?.loadedChatConversations = conversations
                    self?.populateChatConversationPopup(conversations: conversations)
                    if conversations.isEmpty {
                        self?.chatStatusLabel.stringValue = "No resumable ACP conversations were returned for this workspace."
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.chatConversationLoadTask = nil
                    self?.loadedChatConversations = []
                    self?.populateChatConversationPopup(conversations: [])
                    self?.chatStatusLabel.stringValue = error.localizedDescription
                }
            }
        }
        updateChatSetupState()
    }

    @objc private func startChatPressed(_ sender: Any?) {
        guard let key = activeChatKey,
              let request = pendingChatRequest,
              let client = selectedChatClient() else {
            NSSound.beep()
            return
        }

        ACPClientStore.shared.selectClient(id: client.id)
        let selectedSessionID = selectedChatConversationID()
        let content = ACPAgentContent(
            configuration: chatACPConfiguration(client: client, sessionID: selectedSessionID),
            workingDirectory: repositoryURL.path,
            isVimBindingsEnabled: AppPreferences.shared.vimBindingsEnabled
        )
        let session = GitReviewAIChatSession(
            key: key,
            request: request,
            client: client,
            content: content,
            selectedBaseSessionID: selectedSessionID
        )
        content.onSessionIDChange = { [weak session] sessionID in
            session?.sessionID = sessionID
        }
        content.onTitleChange = { [weak self, weak session] title in
            guard let self,
                  let session,
                  self.activeChatKey == session.key else { return }
            self.chatStatusLabel.stringValue = title
        }
        chatSessions[key] = session
        pendingChatRequest = request
        renderRightSidebar()

        DispatchQueue.main.async { [weak content, prompt = request.initialPrompt] in
            content?.sendPrompt(prompt)
        }
    }

    // MARK: - Actions

    @objc private func commitPressed(_ sender: Any?) {
        onCommit?()
    }

    @objc private func pushPressed(_ sender: Any?) {
        onPush?()
    }

    @objc private func copyCommentsPressed(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(makeCommentsPrompt(), forType: .string)
        diffSummaryLabel.stringValue = "Copied \(comments.count) review comment\(comments.count == 1 ? "" : "s")"
    }

    @objc private func closePressed(_ sender: Any?) {
        onClose?()
    }

    @objc private func closeEmbeddedEditorPressed(_ sender: Any?) {
        closeEmbeddedEditor(reloadDiff: true)
    }

    @objc private func sidebarModeChanged(_ sender: NSSegmentedControl) {
        setSidebarMode(SidebarMode(rawValue: sender.selectedSegment) ?? .files)
    }

    private func setSidebarMode(_ mode: SidebarMode) {
        guard !reviewSource.isBranchReview else {
            sidebarMode = .files
            sidebarModeControl.selectedSegment = SidebarMode.files.rawValue
            return
        }
        sidebarMode = mode
        sidebarModeControl.selectedSegment = mode.rawValue
        diffNavigationMode = .hunk
        selectedReferenceID = nil
        referenceFiles = []
        renderSidebar()
        renderDiff()
    }

    @objc private func treeModeChanged(_ sender: NSSegmentedControl) {
        setTreeMode(sender.selectedSegment == 1)
    }

    private func setTreeMode(_ enabled: Bool) {
        isTreeMode = enabled
        treeModeControl.selectedSegment = enabled ? 1 : 0
        renderSidebar()
    }

    @objc private func diffModeChanged(_ sender: NSSegmentedControl) {
        setDiffPresentationMode(DiffPresentationMode(rawValue: sender.selectedSegment) ?? .unified)
    }

    private func setDiffPresentationMode(_ mode: DiffPresentationMode) {
        diffPresentationMode = mode
        diffModeControl.selectedSegment = mode.rawValue
        renderDiff()
    }

    @objc private func toggleStagedFilter(_ sender: Any?) { toggleFilter(.staged, button: stagedFilterButton) }
    @objc private func toggleUnstagedFilter(_ sender: Any?) { toggleFilter(.unstaged, button: unstagedFilterButton) }
    @objc private func toggleNewFilter(_ sender: Any?) { toggleFilter(.new, button: newFilterButton) }
    @objc private func toggleDeletedFilter(_ sender: Any?) { toggleFilter(.deleted, button: deletedFilterButton) }

    private func toggleFilter(_ filter: ReviewFilter, button: NSButton) {
        if activeFilters.contains(filter) {
            activeFilters.remove(filter)
            button.state = .off
        } else {
            activeFilters.insert(filter)
            button.state = .on
        }
        updateFilterButtonStates()
        applyFileFilters()
        renderSidebar()
        renderDiff()
    }

    @objc private func moreContextPressed(_ sender: Any?) {
        contextLines = min(contextLines + 5, 80)
        if let id = selectedReferenceID,
           let reference = (branches + stashes + commits).first(where: { $0.id == id }) {
            loadReferenceDiff(reference)
        } else {
            reload()
        }
    }

    @objc private func stageFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        runOperation("Staging \(group.file.pathForGit)") {
            try await self.repository.stageFile(group.file.pathForGit)
        }
    }

    @objc private func unstageFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        runOperation("Unstaging \(group.file.pathForGit)") {
            try await self.repository.unstageFile(group.file.pathForGit)
        }
    }

    @objc private func discardFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        confirm("Discard \(group.file.pathForGit)?", detail: "This discards unstaged changes in the file.") {
            self.runOperation("Discarding \(group.file.pathForGit)") {
                try await self.repository.resetFile(group.file.pathForGit)
            }
        }
    }

    @objc private func stageBranchReviewFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        stageBranchReviewFile(group)
    }

    @objc private func unstageBranchReviewFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        unstageBranchReviewFile(group)
    }

    @objc private func dropBranchReviewFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        confirm("Drop \(group.file.pathForGit)?", detail: "This creates an unstaged edit that removes this branch change from the working tree.") {
            self.dropBranchReviewFile(group)
        }
    }

    @objc private func chatFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        openAIChat(request: makeFileChatRequest(group: group))
    }

    @objc private func commentFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        editComment(group: group)
    }

    @objc private func chatHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        openAIChat(request: makeHunkChatRequest(payload: payload))
    }

    @objc private func commentHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        editComment(payload: payload)
    }

    @objc private func stageHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        runOperation("Staging hunk") {
            try await self.repository.stageHunk(filePath: payload.group.file.pathForGit, hunkID: payload.hunk.sourceID)
        }
    }

    @objc private func unstageHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        runOperation("Unstaging hunk") {
            try await self.repository.unstageHunk(filePath: payload.group.file.pathForGit, hunkID: payload.hunk.sourceID)
        }
    }

    @objc private func dropHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        confirm("Drop hunk?", detail: "This discards the selected hunk from the working tree.") {
            self.runOperation("Dropping hunk") {
                try await self.repository.discardHunk(
                    filePath: payload.group.file.pathForGit,
                    hunkID: payload.hunk.sourceID
                )
            }
        }
    }

    @objc private func stageBranchReviewHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        stageBranchReviewHunk(payload)
    }

    @objc private func unstageBranchReviewHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        unstageBranchReviewHunk(payload)
    }

    @objc private func dropBranchReviewHunkPressed(_ sender: GitReviewPayloadButton) {
        guard let payload = sender.payload as? GitReviewHunkPayload else { return }
        confirm("Drop hunk?", detail: "This creates an unstaged edit that removes this branch hunk from the working tree.") {
            self.dropBranchReviewHunk(payload)
        }
    }

    private func stageLine(payload: GitReviewLinePayload) {
        guard payload.line.isChange else {
            NSSound.beep()
            return
        }
        runOperation("Staging line") {
            try await self.repository.stageLine(
                filePath: payload.group.file.pathForGit,
                lineID: payload.line.sourceID
            )
        }
    }

    private func unstageLine(payload: GitReviewLinePayload) {
        guard payload.line.isChange else {
            NSSound.beep()
            return
        }
        runOperation("Unstaging line") {
            try await self.repository.unstageLine(
                filePath: payload.group.file.pathForGit,
                lineID: payload.line.sourceID
            )
        }
    }

    private func discardLine(payload: GitReviewLinePayload) {
        guard payload.line.isChange else {
            NSSound.beep()
            return
        }
        confirm("Discard line?", detail: "This discards the selected line from the working tree.") {
            self.runOperation("Discarding line") {
                try await self.repository.discardLine(
                    filePath: payload.group.file.pathForGit,
                    lineID: payload.line.sourceID
                )
            }
        }
    }

    private func stageLineAction(payload: GitReviewLinePayload) {
        if payload.group.source.branchReviewReference != nil {
            stageBranchReviewLine(payload)
        } else {
            stageLine(payload: payload)
        }
    }

    private func unstageLineAction(payload: GitReviewLinePayload) {
        if payload.group.source.branchReviewReference != nil {
            unstageBranchReviewLine(payload)
        } else {
            unstageLine(payload: payload)
        }
    }

    private func discardLineAction(payload: GitReviewLinePayload) {
        if payload.group.source.branchReviewReference != nil {
            confirm("Drop line?", detail: "This creates an unstaged edit that removes this branch line from the working tree.") {
                self.dropBranchReviewLine(payload)
            }
        } else {
            discardLine(payload: payload)
        }
    }

    private func stageBranchReviewFile(_ group: GitReviewDiffGroup) {
        applyBranchReviewFile(
            group,
            intent: .revertChange,
            destination: .index,
            operationName: "Staging revert for \(group.file.pathForGit)"
        )
    }

    private func unstageBranchReviewFile(_ group: GitReviewDiffGroup) {
        applyBranchReviewFile(
            group,
            intent: .applyChange,
            destination: .index,
            operationName: "Unstaging revert for \(group.file.pathForGit)"
        )
    }

    private func dropBranchReviewFile(_ group: GitReviewDiffGroup) {
        applyBranchReviewFile(
            group,
            intent: .revertChange,
            destination: .worktree,
            operationName: "Dropping \(group.file.pathForGit)"
        )
    }

    private func stageBranchReviewHunk(_ payload: GitReviewHunkPayload) {
        applyBranchReviewHunk(
            payload,
            intent: .revertChange,
            destination: .index,
            operationName: "Staging hunk revert"
        )
    }

    private func unstageBranchReviewHunk(_ payload: GitReviewHunkPayload) {
        applyBranchReviewHunk(
            payload,
            intent: .applyChange,
            destination: .index,
            operationName: "Unstaging hunk revert"
        )
    }

    private func dropBranchReviewHunk(_ payload: GitReviewHunkPayload) {
        applyBranchReviewHunk(
            payload,
            intent: .revertChange,
            destination: .worktree,
            operationName: "Dropping hunk"
        )
    }

    private func stageBranchReviewLine(_ payload: GitReviewLinePayload) {
        applyBranchReviewLine(
            payload,
            intent: .revertChange,
            destination: .index,
            operationName: "Staging line revert"
        )
    }

    private func unstageBranchReviewLine(_ payload: GitReviewLinePayload) {
        applyBranchReviewLine(
            payload,
            intent: .applyChange,
            destination: .index,
            operationName: "Unstaging line revert"
        )
    }

    private func dropBranchReviewLine(_ payload: GitReviewLinePayload) {
        applyBranchReviewLine(
            payload,
            intent: .revertChange,
            destination: .worktree,
            operationName: "Dropping line"
        )
    }

    private func applyBranchReviewFile(
        _ group: GitReviewDiffGroup,
        intent: VikerGitReviewDiffIntent,
        destination: VikerGitReviewDiffDestination,
        operationName: String
    ) {
        guard let reference = group.source.branchReviewReference else {
            NSSound.beep()
            return
        }
        runOperation(operationName) {
            try await self.repository.applyReferenceFile(
                reference: reference,
                fileID: group.file.sourceID,
                intent: intent,
                destination: destination
            )
        }
    }

    private func applyBranchReviewHunk(
        _ payload: GitReviewHunkPayload,
        intent: VikerGitReviewDiffIntent,
        destination: VikerGitReviewDiffDestination,
        operationName: String
    ) {
        guard let reference = payload.group.source.branchReviewReference else {
            NSSound.beep()
            return
        }
        runOperation(operationName) {
            try await self.repository.applyReferenceHunk(
                reference: reference,
                fileID: payload.group.file.sourceID,
                hunkID: payload.hunk.sourceID,
                intent: intent,
                destination: destination
            )
        }
    }

    private func applyBranchReviewLine(
        _ payload: GitReviewLinePayload,
        intent: VikerGitReviewDiffIntent,
        destination: VikerGitReviewDiffDestination,
        operationName: String
    ) {
        guard payload.line.isChange,
              let reference = payload.group.source.branchReviewReference else {
            NSSound.beep()
            return
        }
        runOperation(operationName) {
            try await self.repository.applyReferenceLines(
                reference: reference,
                fileID: payload.group.file.sourceID,
                hunkID: payload.hunk.sourceID,
                lineIDs: [payload.line.sourceID],
                intent: intent,
                destination: destination
            )
        }
    }

    private func toggleStage(_ file: GitReviewFile) {
        if file.isUnstaged {
            runOperation("Staging \(file.path)") {
                try await self.repository.stageFile(file.path)
            }
        } else if file.isStaged {
            runOperation("Unstaging \(file.path)") {
                try await self.repository.unstageFile(file.path)
            }
        }
    }

    private func showFileContextMenu(_ file: GitReviewFile, in view: NSView, at point: NSPoint) {
        let menu = NSMenu(title: "Git File")
        if reviewSource.isBranchReview {
            let copy = NSMenuItem(title: "Copy Path", action: #selector(copyFilePathFromMenu(_:)), keyEquivalent: "")
            copy.target = self
            copy.representedObject = file.path
            menu.addItem(copy)
            menu.popUp(positioning: copy, at: point, in: view)
            return
        }

        let stage = NSMenuItem(title: "Stage", action: #selector(stageFileFromMenu(_:)), keyEquivalent: "")
        let unstage = NSMenuItem(title: "Unstage", action: #selector(unstageFileFromMenu(_:)), keyEquivalent: "")
        let discard = NSMenuItem(title: "Discard Unstaged Changes", action: #selector(discardFileFromMenu(_:)), keyEquivalent: "")
        let copy = NSMenuItem(title: "Copy Path", action: #selector(copyFilePathFromMenu(_:)), keyEquivalent: "")
        for item in [stage, unstage, discard, copy] {
            item.target = self
            item.representedObject = file.path
            menu.addItem(item)
        }
        stage.isEnabled = file.isUnstaged
        unstage.isEnabled = file.isStaged
        discard.isEnabled = file.isUnstaged
        menu.popUp(positioning: stage, at: point, in: view)
    }

    @objc private func stageFileFromMenu(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        runOperation("Staging \(path)") { try await self.repository.stageFile(path) }
    }

    @objc private func unstageFileFromMenu(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        runOperation("Unstaging \(path)") { try await self.repository.unstageFile(path) }
    }

    @objc private func discardFileFromMenu(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        confirm("Discard \(path)?", detail: "This discards unstaged changes in the file.") {
            self.runOperation("Discarding \(path)") { try await self.repository.resetFile(path) }
        }
    }

    @objc private func copyFilePathFromMenu(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    private func selectFile(_ path: String, event: NSEvent) {
        selectedReferenceID = nil
        referenceFiles = []
        diffNavigationMode = .hunk
        if event.modifierFlags.contains(.command) {
            if selectedFilePaths.contains(path) {
                selectedFilePaths.remove(path)
            } else {
                selectedFilePaths.insert(path)
            }
        } else {
            selectedFilePaths = [path]
        }
        focusedRegion = .sidebar
        renderSidebar()
        renderDiff()
    }

    private func selectFolder(_ path: String, event: NSEvent) {
        let paths = Set(visibleFiles.map(\.path).filter { $0 == path || $0.hasPrefix(path + "/") })
        diffNavigationMode = .hunk
        if event.modifierFlags.contains(.command) {
            selectedFilePaths.formSymmetricDifference(paths)
        } else {
            selectedFilePaths = paths
        }
        focusedRegion = .sidebar
        renderSidebar()
        renderDiff()
    }

    private func selectReference(_ reference: GitReviewReference) {
        selectedReferenceID = reference.id
        diffNavigationMode = .hunk
        focusedRegion = .sidebar
        renderSidebar()
        loadReferenceDiff(reference)
    }

    private func loadReferenceDiff(_ reference: GitReviewReference) {
        referenceTask?.cancel()
        selectedDiffCursor = nil
        diffSummaryLabel.stringValue = "Loading \(reference.title)..."
        setDiffRows([.spacer(Self.diffTopInset), .message("Loading \(reference.title)..."), .spacer(Self.diffBottomInset)])
        let repository = repository
        let contextLines = contextLines
        referenceTask = Task { [weak self] in
            do {
                let diff = try await repository.diffReference(
                    reference.diffReferenceName,
                    contextLines: contextLines,
                    findRenames: true
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.referenceFiles = DiffFile.files(from: diff)
                    self?.renderDiff()
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.referenceFiles = []
                    self?.showError(error.localizedDescription)
                }
            }
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        handleTextFieldChange(field)
    }

    private func handleTextFieldChange(_ field: NSTextField) {
        if field === fileSearchField || field === typeFilterField {
            applyFileFilters()
            renderSidebar()
            renderDiff()
        } else if field === diffSearchField {
            updateSearchMatches(groups: currentDiffGroups())
        }
    }

    private func runOperation(_ status: String, operation: @escaping () async throws -> Void) {
        diffSummaryLabel.stringValue = status
        Task { [weak self] in
            do {
                try await operation()
                await MainActor.run {
                    self?.onRepositoryDidChange?()
                    self?.reload()
                }
            } catch {
                await MainActor.run {
                    self?.diffSummaryLabel.stringValue = error.localizedDescription
                }
            }
        }
    }

    private func confirm(_ title: String, detail: String, action: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        if let window {
            alert.beginSheetModal(for: window) { response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated { action() }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            action()
        }
    }

    // MARK: - Auto Refresh

    private func startChangePolling() {
        refreshService.start()
    }

    private func stopChangePolling() {
        refreshService.stop()
    }

    // MARK: - Comments & Editing

    private func editComment(payload: GitReviewHunkPayload) {
        let snippet = payload.hunk.rawLines.joined(separator: "\n")
        editComment(
            target: annotationTarget(group: payload.group, hunk: payload.hunk, line: nil),
            location: location(group: payload.group, hunk: payload.hunk, line: nil),
            snippet: snippet
        )
    }

    private func editComment(payload: GitReviewLinePayload) {
        editComment(
            target: annotationTarget(group: payload.group, hunk: payload.hunk, line: payload.line),
            location: location(group: payload.group, hunk: payload.hunk, line: payload.line),
            snippet: surroundingSnippet(payload: payload)
        )
    }

    private func editComment(group: GitReviewDiffGroup) {
        editComment(
            target: annotationTarget(group: group, hunk: nil, line: nil),
            location: location(group: group, hunk: nil, line: nil),
            snippet: group.file.displayName
        )
    }

    private func editComment(target: GitReviewAnnotationTarget, location: DiffLocation, snippet: String) {
        presentCommentComposer(target: target, location: location, snippet: snippet)
    }

    private func editLine(payload: GitReviewLinePayload) {
        guard (payload.group.source == .worktree || payload.group.source == .staged || reviewSource.isBranchReview),
              let lineNumber = payload.line.newLineNumber,
              payload.line.type != .removed else {
            NSSound.beep()
            return
        }
        let fileURL = repositoryURL.appendingPathComponent(payload.group.file.pathForGit)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            NSSound.beep()
            return
        }
        openEmbeddedEditor(fileURL: fileURL, displayPath: payload.group.file.pathForGit, lineNumber: lineNumber)
    }

    private func openEmbeddedEditor(fileURL: URL, displayPath: String, lineNumber: Int) {
        closeEmbeddedEditor(reloadDiff: false)
        do {
            let editor = try EditorContent(
                url: fileURL,
                showsToolbar: false,
                autosaves: true,
                workspaceRootURL: repositoryURL,
                loadsLSPs: false,
                vimBindingsEnabled: AppPreferences.shared.vimBindingsEnabled
            )
            embeddedEditor = editor
            editorTitleLabel.stringValue = "\(displayPath):\(lineNumber)"
            editor.view.translatesAutoresizingMaskIntoConstraints = false
            editorHostView.addSubview(editor.view)
            NSLayoutConstraint.activate([
                editor.view.leadingAnchor.constraint(equalTo: editorHostView.leadingAnchor),
                editor.view.trailingAnchor.constraint(equalTo: editorHostView.trailingAnchor),
                editor.view.topAnchor.constraint(equalTo: editorHostView.topAnchor),
                editor.view.bottomAnchor.constraint(equalTo: editorHostView.bottomAnchor),
            ])

            diffToolbar.isHidden = true
            diffScrollView.isHidden = true
            diffVimStatusBar.isHidden = true
            diffVimStatusBarHeightConstraint?.constant = 0
            editorContainer.isHidden = false
            editorContainer.alphaValue = 1

            DispatchQueue.main.async { [weak editor] in
                editor?.jumpTo(row: UInt64(max(0, lineNumber - 1)), column: 0)
                editor?.makeFirstResponder()
                editor?.viewportDidChange()
            }
        } catch {
            diffSummaryLabel.stringValue = error.localizedDescription
        }
    }

    private func closeEmbeddedEditor(reloadDiff: Bool) {
        guard let editor = embeddedEditor else {
            editorContainer.isHidden = true
            diffToolbar.isHidden = false
            diffScrollView.isHidden = false
            updateDiffVimStatusBar()
            return
        }
        editor.flushPendingAutosave()
        editor.save()
        editor.willClose()
        editor.view.removeFromSuperview()
        embeddedEditor = nil
        editorContainer.isHidden = true
        diffToolbar.isHidden = false
        diffScrollView.isHidden = false
        updateDiffVimStatusBar()
        window?.makeFirstResponder(self)
        if reloadDiff {
            reload()
        }
    }

    private func presentCommentComposer(target: GitReviewAnnotationTarget, location: DiffLocation, snippet: String) {
        dismissCommentComposer()

        do {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("CormacGitReviewComments", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let tempURL = directory.appendingPathComponent("\(UUID().uuidString).md")
            let existingBody = comments[target]?.body ?? ""
            try existingBody.write(to: tempURL, atomically: true, encoding: .utf8)

            let editor = try EditorContent(
                url: tempURL,
                showsToolbar: false,
                autosaves: true,
                forcedSyntaxLanguage: .markdown,
                workspaceRootURL: repositoryURL,
                loadsLSPs: false,
                vimBindingsEnabled: AppPreferences.shared.vimBindingsEnabled
            )
            let composer = GitReviewCommentComposerView(
                title: "Review Comment",
                subtitle: location.displayString,
                canDelete: comments[target] != nil
            )
            composer.translatesAutoresizingMaskIntoConstraints = false
            composer.onSave = { [weak self] in
                self?.saveCommentComposer()
            }
            composer.onDelete = { [weak self] in
                self?.deleteCommentComposer()
            }
            composer.onCancel = { [weak self] in
                self?.dismissCommentComposer()
            }

            addSubview(composer)
            NSLayoutConstraint.activate([
                composer.leadingAnchor.constraint(equalTo: leadingAnchor),
                composer.trailingAnchor.constraint(equalTo: trailingAnchor),
                composer.topAnchor.constraint(equalTo: topAnchor),
                composer.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])

            editor.view.translatesAutoresizingMaskIntoConstraints = false
            composer.editorHost.addSubview(editor.view)
            NSLayoutConstraint.activate([
                editor.view.leadingAnchor.constraint(equalTo: composer.editorHost.leadingAnchor),
                editor.view.trailingAnchor.constraint(equalTo: composer.editorHost.trailingAnchor),
                editor.view.topAnchor.constraint(equalTo: composer.editorHost.topAnchor),
                editor.view.bottomAnchor.constraint(equalTo: composer.editorHost.bottomAnchor),
            ])

            activeCommentDraft = GitReviewCommentDraft(target: target, location: location, snippet: snippet, tempURL: tempURL)
            commentComposer = composer
            commentEditor = editor
            DispatchQueue.main.async { [weak editor] in
                editor?.makeFirstResponder()
            }
        } catch {
            diffSummaryLabel.stringValue = error.localizedDescription
        }
    }

    private func saveCommentComposer() {
        guard let draft = activeCommentDraft,
              let editor = commentEditor else { return }
        editor.flushPendingAutosave()
        editor.save()
        do {
            let body = try String(contentsOf: draft.tempURL, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if body.isEmpty {
                comments.removeValue(forKey: draft.target)
            } else {
                comments[draft.target] = GitReviewComment(target: draft.target, location: draft.location, body: body, snippet: draft.snippet)
            }
            dismissCommentComposer()
            renderDiff()
        } catch {
            diffSummaryLabel.stringValue = error.localizedDescription
        }
    }

    private func deleteCommentComposer() {
        guard let draft = activeCommentDraft else { return }
        comments.removeValue(forKey: draft.target)
        dismissCommentComposer()
        renderDiff()
    }

    private func dismissCommentComposer() {
        commentEditor?.flushPendingAutosave()
        commentEditor?.willClose()
        commentEditor?.view.removeFromSuperview()
        if let tempURL = activeCommentDraft?.tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
        commentComposer?.removeFromSuperview()
        commentComposer = nil
        commentEditor = nil
        activeCommentDraft = nil
        window?.makeFirstResponder(self)
    }

    private func makeCommentsPrompt() -> String {
        guard !comments.isEmpty else {
            return "Review the git changes in \(repositoryURL.path). No inline comments were added."
        }

        var parts = [
            "Apply these git review comments to the local repository.",
            "Repository: \(repositoryURL.path)",
            "",
            "Instructions:",
            "- Make the smallest correct code changes for each comment.",
            "- Preserve unrelated changes.",
            "- After editing, summarize which comments were addressed.",
            "",
            "Comments:",
        ]

        for comment in comments.values.sorted(by: { $0.location.displayString < $1.location.displayString }) {
            parts.append("")
            parts.append("File/line: \(comment.location.displayString)")
            parts.append("Comment: \(comment.body)")
            parts.append("Surrounding code:")
            parts.append("```")
            parts.append(comment.snippet)
            parts.append("```")
        }
        return parts.joined(separator: "\n")
    }

    private func makeCommentBubble(_ comment: GitReviewComment) -> NSView {
        let bubble = NSView()
        bubble.translatesAutoresizingMaskIntoConstraints = false
        bubble.applyCormacLayer(
            backgroundColor: CormacDesign.Color.diffCommentIndicator.withAlphaComponent(0.14),
            cornerRadius: 6,
            borderColor: CormacDesign.Color.diffCommentIndicator.withAlphaComponent(0.35),
            borderWidth: 1
        )

        let label = NSTextField.cormacLabel(comment.body, style: .caption, color: .labelColor)
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.translatesAutoresizingMaskIntoConstraints = false

        let edit = actionButton("Edit", action: #selector(editCommentFromButton(_:)), payload: comment)
        edit.translatesAutoresizingMaskIntoConstraints = false

        bubble.addSubview(label)
        bubble.addSubview(edit)
        NSLayoutConstraint.activate([
            bubble.widthAnchor.constraint(greaterThanOrEqualToConstant: 760),
            label.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 92),
            label.trailingAnchor.constraint(lessThanOrEqualTo: edit.leadingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -8),
            edit.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -10),
            edit.centerYAnchor.constraint(equalTo: bubble.centerYAnchor),
        ])
        return bubble
    }

    @objc private func editCommentFromButton(_ sender: GitReviewPayloadButton) {
        guard let comment = sender.payload as? GitReviewComment else { return }
        editComment(target: comment.target, location: comment.location, snippet: comment.snippet)
    }

    private func surroundingSnippet(payload: GitReviewLinePayload) -> String {
        let lines = payload.hunk.lines
        let lower = max(0, payload.lineIndex - 2)
        let upper = min(lines.count - 1, payload.lineIndex + 2)
        guard lower <= upper else { return payload.line.raw }
        return lines[lower...upper].map(\.raw).joined(separator: "\n")
    }

    // MARK: - Keyboard

    private func handleReviewKey(_ event: NSEvent) -> Bool {
        guard AppPreferences.shared.vimBindingsEnabled,
              embeddedEditor == nil,
              commentComposer == nil,
              !isEditingOwnedTextField() else {
            return false
        }

        if focusedRegion == .diff,
           event.modifierFlags.contains(.control),
           event.modifierFlags.intersection([.command, .option]).isEmpty {
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            switch (key, event.keyCode) {
            case ("d", _), (_, 2):
                moveHunkCursor(by: 1)
                return true
            case ("u", _), (_, 32):
                moveHunkCursor(by: -1)
                return true
            default:
                break
            }
        }

        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            return false
        }

        switch event.keyCode {
        case 53:
            if focusedRegion == .diff {
                if diffNavigationMode == .line {
                    enterHunkNavigationMode()
                    return true
                }
                focusedRegion = .sidebar
                return true
            }
        default:
            break
        }

        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch key {
        case "h":
            focusedRegion = .sidebar
            return true
        case "l", "\r":
            focusDiffForKeyboardNavigation()
            return true
        case "j":
            if focusedRegion == .diff {
                moveDiffCursor(by: 1)
            } else {
                moveSelection(by: 1)
            }
            return true
        case "k":
            if focusedRegion == .diff {
                moveDiffCursor(by: -1)
            } else {
                moveSelection(by: -1)
            }
            return true
        case "1":
            setSidebarMode(.files)
            focusedRegion = .sidebar
            return true
        case "2":
            setSidebarMode(.stashes)
            focusedRegion = .sidebar
            return true
        case "3":
            setSidebarMode(.branches)
            focusedRegion = .sidebar
            return true
        case "4":
            setSidebarMode(.commits)
            focusedRegion = .sidebar
            return true
        case "t":
            if sidebarMode == .files {
                setTreeMode(!isTreeMode)
            }
            return true
        case "v":
            setDiffPresentationMode(diffPresentationMode == .unified ? .split : .unified)
            return true
        case "a":
            if focusedRegion == .diff {
                enterLineNavigationMode()
                return true
            }
            return false
        case "f":
            window?.makeFirstResponder(typeFilterField)
            return true
        case "z":
            toggleFilter(.staged, button: stagedFilterButton)
            return true
        case "x":
            toggleFilter(.unstaged, button: unstagedFilterButton)
            return true
        case "n":
            toggleFilter(.new, button: newFilterButton)
            return true
        case "d":
            if focusedRegion == .diff {
                discardSelectedDiffTarget()
            } else {
                toggleFilter(.deleted, button: deletedFilterButton)
            }
            return true
        case "=":
            if focusedRegion == .diff {
                moreContextPressed(nil)
            }
            return true
        case "s", " ":
            if focusedRegion == .diff {
                toggleStageSelectedDiffTarget()
            } else if let file = selectedPrimaryFile() {
                toggleStage(file)
            }
            return true
        case "u":
            if focusedRegion == .diff {
                unstageSelectedDiffTarget()
            } else if let file = selectedPrimaryFile(), file.isStaged {
                runOperation("Unstaging \(file.path)") { try await self.repository.unstageFile(file.path) }
            }
            return true
        case "c":
            if focusedRegion == .diff {
                commentSelectedDiffTarget()
            } else if let group = currentDiffGroups().first {
                editComment(group: group)
            }
            return true
        case "e":
            if focusedRegion == .diff {
                editSelectedDiffTarget()
            }
            return true
        case "i":
            if focusedRegion == .diff {
                chatSelectedDiffTarget()
            } else if let group = currentDiffGroups().first {
                openAIChat(request: makeFileChatRequest(group: group))
            }
            return true
        case "y":
            copyCommentsPressed(nil)
            return true
        case "m":
            onCommit?()
            return true
        case "p":
            onPush?()
            return true
        case "q":
            onClose?()
            return true
        case "r":
            reload()
            return true
        case "/":
            if focusedRegion == .sidebar {
                window?.makeFirstResponder(fileSearchField)
            } else {
                window?.makeFirstResponder(diffSearchField)
            }
            return true
        default:
            return false
        }
    }

    private func handleOwnedTextFieldKey(_ event: NSEvent) -> Bool {
        guard AppPreferences.shared.vimBindingsEnabled,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let field = activeOwnedTextField() else {
            return false
        }

        switch event.keyCode {
        case 36, 53, 76:
            if event.keyCode == 53, !field.stringValue.isEmpty {
                field.stringValue = ""
                handleTextFieldChange(field)
            }
            focusForKeyboardNavigation()
            return true
        default:
            return false
        }
    }

    private func activeOwnedTextField() -> NSTextField? {
        guard let fieldEditor = window?.firstResponder as? NSTextView,
              fieldEditor.isFieldEditor else {
            return nil
        }
        if fileSearchField.currentEditor() === fieldEditor {
            return fileSearchField
        }
        if diffSearchField.currentEditor() === fieldEditor {
            return diffSearchField
        }
        if typeFilterField.currentEditor() === fieldEditor {
            return typeFilterField
        }
        return nil
    }

    private func isEditingOwnedTextField() -> Bool {
        activeOwnedTextField() != nil
    }

    private func moveSelection(by delta: Int) {
        switch sidebarMode {
        case .files:
            moveFileSelection(by: delta)
        case .stashes:
            moveReferenceSelection(in: stashes, by: delta)
        case .branches:
            moveReferenceSelection(in: branches, by: delta)
        case .commits:
            moveReferenceSelection(in: commits, by: delta)
        }
    }

    private func moveFileSelection(by delta: Int) {
        guard !visibleFiles.isEmpty else { return }
        let currentPath = selectedPrimaryFile()?.path
        let fallbackIndex = selectedFilePaths.isEmpty && reviewCapabilities.showsAllFilesWhenSelectionEmpty ? -1 : 0
        let currentIndex = currentPath.flatMap { path in visibleFiles.firstIndex { $0.path == path } } ?? fallbackIndex
        let nextIndex = min(max(currentIndex + delta, 0), visibleFiles.count - 1)
        selectedFilePaths = [visibleFiles[nextIndex].path]
        diffNavigationMode = .hunk
        renderSidebar()
        renderDiff()
    }

    private func moveReferenceSelection(in references: [GitReviewReference], by delta: Int) {
        guard !references.isEmpty else { return }
        let currentIndex = selectedReferenceID.flatMap { id in references.firstIndex { $0.id == id } } ?? -1
        let nextIndex = min(max(currentIndex + delta, 0), references.count - 1)
        selectReference(references[nextIndex])
    }

    private func moveDiffCursor(by delta: Int) {
        switch diffNavigationMode {
        case .hunk:
            moveHunkCursor(by: delta)
        case .line:
            moveLineCursor(by: delta)
        }
    }

    private func moveHunkCursor(by delta: Int) {
        let groups = currentDiffGroups()
        let items = hunkItems(for: groups)
        guard !items.isEmpty else {
            reconcileSelectedDiffCursor(with: fileHeaderItems(for: groups))
            updateDiffCursorSelection()
            return
        }

        let currentIndex = currentHunkCursor(in: groups).flatMap { items.firstIndex(of: $0) }
            ?? (delta >= 0 ? -1 : items.count)
        let nextIndex = min(max(currentIndex + delta, 0), items.count - 1)
        let nextHunk = items[nextIndex]
        if diffNavigationMode == .line,
           let lineCursor = preferredLineCursor(for: nextHunk, in: groups) {
            selectedDiffCursor = lineCursor
        } else {
            selectedDiffCursor = nextHunk
        }
        updateDiffCursorSelection()
    }

    private func moveLineCursor(by delta: Int) {
        let groups = currentDiffGroups()
        guard let hunkCursor = currentHunkCursor(in: groups) else {
            moveHunkCursor(by: delta)
            return
        }

        let items = lineItems(for: hunkCursor, in: groups)
        guard !items.isEmpty else {
            NSSound.beep()
            return
        }

        let currentIndex = selectedDiffCursor.flatMap { items.firstIndex(of: $0) }
        let fallbackIndex = preferredLineCursor(for: hunkCursor, in: groups)
            .flatMap { items.firstIndex(of: $0) } ?? 0
        let nextIndex = currentIndex.map { min(max($0 + delta, 0), items.count - 1) } ?? fallbackIndex
        selectedDiffCursor = items[nextIndex]
        updateDiffCursorSelection()
    }

    private func focusDiffForKeyboardNavigation() {
        focusedRegion = .diff
        enterHunkNavigationMode()
    }

    private func enterHunkNavigationMode() {
        diffNavigationMode = .hunk
        let groups = currentDiffGroups()
        if let hunkCursor = currentHunkCursor(in: groups) {
            selectedDiffCursor = hunkCursor
        } else {
            reconcileSelectedDiffCursor(with: fileHeaderItems(for: groups))
        }
        updateDiffCursorSelection()
    }

    private func enterLineNavigationMode() {
        diffNavigationMode = .line
        let groups = currentDiffGroups()
        guard let hunkCursor = currentHunkCursor(in: groups),
              let lineCursor = preferredLineCursor(for: hunkCursor, in: groups) else {
            diffNavigationMode = .hunk
            NSSound.beep()
            return
        }
        selectedDiffCursor = lineCursor
        updateDiffCursorSelection()
    }

    private func scrollDiff(by delta: CGFloat) {
        guard let documentView = diffScrollView.documentView else { return }
        let clipView = diffScrollView.contentView
        let maxY = max(0, documentView.bounds.height - clipView.bounds.height)
        let currentOrigin = clipView.bounds.origin
        let nextY = min(max(currentOrigin.y + delta, 0), maxY)
        clipView.scroll(to: NSPoint(x: currentOrigin.x, y: nextY))
        diffScrollView.reflectScrolledClipView(clipView)
    }

    private func selectedPrimaryFile() -> GitReviewFile? {
        let path = selectedFilePaths.sorted().first
        return path.flatMap { selectedPath in allFiles.first { $0.path == selectedPath } }
    }

    private func selectedDiffTarget() -> GitReviewSelectedDiffTarget? {
        guard let cursor = selectedDiffCursor else { return nil }
        for group in currentDiffGroups()
            where group.source == cursor.source && group.file.pathForGit == cursor.filePath {
            switch cursor.kind {
            case .fileHeader:
                return .file(group)
            case .hunk(let hunkIndex):
                guard group.file.hunks.indices.contains(hunkIndex) else { return nil }
                let hunk = group.file.hunks[hunkIndex]
                return .hunk(GitReviewHunkPayload(group: group, hunk: hunk, hunkIndex: hunkIndex))
            case .line(let hunkIndex, let lineIndex):
                guard group.file.hunks.indices.contains(hunkIndex) else { return nil }
                let hunk = group.file.hunks[hunkIndex]
                guard hunk.lines.indices.contains(lineIndex) else { return nil }
                let line = hunk.lines[lineIndex]
                return .line(GitReviewLinePayload(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex))
            }
        }
        return nil
    }

    private func toggleStageSelectedDiffTarget() {
        guard let target = selectedDiffTarget() else { return }
        switch target {
        case .file(let group):
            switch group.source {
            case .worktree:
                runOperation("Staging \(group.file.pathForGit)") {
                    try await self.repository.stageFile(group.file.pathForGit)
                }
            case .staged:
                runOperation("Unstaging \(group.file.pathForGit)") {
                    try await self.repository.unstageFile(group.file.pathForGit)
                }
            case .branchReview:
                stageBranchReviewFile(group)
            case .reference:
                NSSound.beep()
            }
        case .hunk(let payload):
            switch payload.group.source {
            case .worktree:
                runOperation("Staging hunk") {
                    try await self.repository.stageHunk(filePath: payload.group.file.pathForGit, hunkID: payload.hunk.sourceID)
                }
            case .staged:
                runOperation("Unstaging hunk") {
                    try await self.repository.unstageHunk(filePath: payload.group.file.pathForGit, hunkID: payload.hunk.sourceID)
                }
            case .branchReview:
                stageBranchReviewHunk(payload)
            case .reference:
                NSSound.beep()
            }
        case .line(let payload):
            switch payload.group.source {
            case .worktree:
                stageLine(payload: payload)
            case .staged:
                unstageLine(payload: payload)
            case .branchReview:
                stageBranchReviewLine(payload)
            case .reference:
                NSSound.beep()
            }
        }
    }

    private func unstageSelectedDiffTarget() {
        guard let target = selectedDiffTarget() else { return }
        switch target {
        case .file(let group) where group.source == .staged:
            runOperation("Unstaging \(group.file.pathForGit)") {
                try await self.repository.unstageFile(group.file.pathForGit)
            }
        case .file(let group):
            if case .branchReview = group.source {
                unstageBranchReviewFile(group)
            } else {
                NSSound.beep()
            }
        case .hunk(let payload) where payload.group.source == .staged:
            runOperation("Unstaging hunk") {
                try await self.repository.unstageHunk(filePath: payload.group.file.pathForGit, hunkID: payload.hunk.sourceID)
            }
        case .hunk(let payload):
            if case .branchReview = payload.group.source {
                unstageBranchReviewHunk(payload)
            } else {
                NSSound.beep()
            }
        case .line(let payload) where payload.group.source == .staged:
            unstageLine(payload: payload)
        case .line(let payload) where payload.group.source.branchReviewReference != nil:
            unstageBranchReviewLine(payload)
        default:
            NSSound.beep()
        }
    }

    private func discardSelectedDiffTarget() {
        guard let target = selectedDiffTarget() else { return }
        switch target {
        case .file(let group) where group.source == .worktree:
            confirm("Discard \(group.file.pathForGit)?", detail: "This discards unstaged changes in the file.") {
                self.runOperation("Discarding \(group.file.pathForGit)") {
                    try await self.repository.resetFile(group.file.pathForGit)
                }
            }
        case .file(let group):
            if case .branchReview = group.source {
                confirm("Drop \(group.file.pathForGit)?", detail: "This creates an unstaged edit that removes this branch change from the working tree.") {
                    self.dropBranchReviewFile(group)
                }
            } else {
                NSSound.beep()
            }
        case .hunk(let payload) where payload.group.source == .worktree:
            confirm("Drop hunk?", detail: "This discards the selected hunk from the working tree.") {
                self.runOperation("Dropping hunk") {
                    try await self.repository.discardHunk(
                        filePath: payload.group.file.pathForGit,
                        hunkID: payload.hunk.sourceID
                    )
                }
            }
        case .hunk(let payload):
            if case .branchReview = payload.group.source {
                confirm("Drop hunk?", detail: "This creates an unstaged edit that removes this branch hunk from the working tree.") {
                    self.dropBranchReviewHunk(payload)
                }
            } else {
                NSSound.beep()
            }
        case .line(let payload) where payload.group.source == .worktree:
            discardLine(payload: payload)
        case .line(let payload) where payload.group.source.branchReviewReference != nil:
            confirm("Drop line?", detail: "This creates an unstaged edit that removes this branch line from the working tree.") {
                self.dropBranchReviewLine(payload)
            }
        default:
            NSSound.beep()
        }
    }

    private func commentSelectedDiffTarget() {
        guard let target = selectedDiffTarget() else { return }
        switch target {
        case .file(let group):
            editComment(group: group)
        case .hunk(let payload):
            editComment(payload: payload)
        case .line(let payload):
            editComment(payload: payload)
        }
    }

    private func chatSelectedDiffTarget() {
        guard let target = selectedDiffTarget() else { return }
        switch target {
        case .file(let group):
            openAIChat(request: makeFileChatRequest(group: group))
        case .hunk(let payload):
            openAIChat(request: makeHunkChatRequest(payload: payload))
        case .line(let payload):
            let hunkPayload = GitReviewHunkPayload(group: payload.group, hunk: payload.hunk, hunkIndex: payload.hunkIndex)
            openAIChat(request: makeHunkChatRequest(payload: hunkPayload))
        }
    }

    private func editSelectedDiffTarget() {
        guard case .line(let payload) = selectedDiffTarget() else {
            NSSound.beep()
            return
        }
        editLine(payload: payload)
    }

    // MARK: - Helpers

    private func parsedTypeFilters() -> [String] {
        typeFilterField.stringValue
            .split { $0 == "," || $0 == " " || $0 == ";" }
            .map { token in
                var value = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if value.hasPrefix("*.") { value.removeFirst(2) }
                if value.hasPrefix(".") { value.removeFirst() }
                return value.isEmpty ? "" : ".\(value)"
            }
            .filter { !$0.isEmpty }
    }

    private func clearStack(_ stack: NSStackView) {
        stack.arrangedSubviews.forEach { view in
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func messageLabel(_ text: String) -> NSView {
        let label = NSTextField.cormacLabel(text, style: .caption, color: .secondaryLabelColor)
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        return paddedRow(label)
    }

    private func sectionLabel(_ text: String) -> NSView {
        let label = NSTextField.cormacLabel(text.uppercased(), style: .monospaceCaptionSemibold, color: CormacDesign.Color.sidebarSecondaryText)
        return paddedRow(label)
    }

    private func paddedRow(_ view: NSView) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            view.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -10),
            view.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    private func styleTopBarButton(_ button: NSButton, isPrimary: Bool) {
        button.bezelStyle = .rounded
        button.isBordered = true
        button.controlSize = .small
        button.focusRingType = .none
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.contentTintColor = isPrimary ? CormacDesign.Color.composerPrimaryButtonForeground : CormacDesign.Color.composerButtonForeground
        button.toolTip = button.title
    }

    private func updateFilterButtonStates() {
        styleFilterButton(stagedFilterButton, isActive: activeFilters.contains(.staged))
        styleFilterButton(unstagedFilterButton, isActive: activeFilters.contains(.unstaged))
        styleFilterButton(newFilterButton, isActive: activeFilters.contains(.new))
        styleFilterButton(deletedFilterButton, isActive: activeFilters.contains(.deleted))
    }

    private func styleFilterButton(_ button: NSButton, isActive: Bool) {
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.focusRingType = .none
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.wantsLayer = true
        button.layer?.cornerRadius = 7
        button.layer?.masksToBounds = true
        button.layer?.backgroundColor = (isActive
            ? CormacDesign.Color.sidebarControlActive.withAlphaComponent(0.22)
            : CormacDesign.Color.sidebarControlInactive.withAlphaComponent(0.08)).cgColor
        button.layer?.borderWidth = 1
        button.layer?.borderColor = (isActive
            ? CormacDesign.Color.sidebarControlActive.withAlphaComponent(0.55)
            : CormacDesign.Color.elevatedBorder.withAlphaComponent(0.35)).cgColor
        button.contentTintColor = isActive
            ? CormacDesign.Color.sidebarControlActive
            : CormacDesign.Color.sidebarControlInactive
    }

    private func styleSecondaryModeControl(_ control: NSSegmentedControl) {
        CormacSidebarStyling.applyModeControl(control)
        control.controlSize = .mini
        control.font = .systemFont(ofSize: 11, weight: .regular)
        control.segmentDistribution = .fillEqually
    }

    private func actionButton(_ title: String, action: Selector, payload: Any?) -> GitReviewPayloadButton {
        let button = GitReviewPayloadButton(title: title, target: self, action: action)
        button.payload = payload
        button.applyCormacButtonStyle(.toolbarCompact)
        return button
    }

    private func hunkHeaderActionButton(_ title: String, action: Selector, payload: Any?) -> GitReviewPayloadButton {
        let button = actionButton(title, action: action, payload: payload)
        let accent = NSColor.systemBlue
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.controlSize = .small
        button.focusRingType = .none
        button.font = font
        button.contentTintColor = accent
        button.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font,
                .foregroundColor: accent,
            ]
        )
        button.wantsLayer = true
        button.layer?.cornerRadius = 4
        button.layer?.masksToBounds = true
        button.layer?.backgroundColor = accent.withAlphaComponent(0.16).cgColor
        button.layer?.borderWidth = 1
        button.layer?.borderColor = accent.withAlphaComponent(0.95).cgColor
        button.setContentHuggingPriority(.required, for: .horizontal)
        let titleWidth = NSString(string: title).size(withAttributes: [.font: font]).width
        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: 20),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: ceil(titleWidth) + 18),
        ])
        return button
    }

    private func badgeLabel(_ text: String, color: NSColor) -> NSTextField {
        let label = NSTextField.cormacLabel(" \(text) ", style: .caption, color: color)
        label.alignment = .center
        label.applyCormacLayer(
            backgroundColor: color.withAlphaComponent(0.12),
            cornerRadius: 5,
            borderColor: color.withAlphaComponent(0.28),
            borderWidth: 1
        )
        label.setContentHuggingPriority(.required, for: .horizontal)
        return label
    }

    private func annotationTarget(group: GitReviewDiffGroup, hunk: DiffHunk?, line: DiffLine?) -> GitReviewAnnotationTarget {
        let scope: GitReviewAnnotationTarget.Scope
        if let line, let hunk {
            scope = .line(hunkID: hunk.sourceID, lineID: line.sourceID)
        } else if let hunk {
            scope = .hunk(hunk.sourceID)
        } else {
            scope = .file
        }
        return GitReviewAnnotationTarget(
            source: group.source,
            fileID: group.file.sourceID,
            filePath: group.file.pathForGit,
            scope: scope
        )
    }

    private func location(group: GitReviewDiffGroup, hunk: DiffHunk?, line: DiffLine?) -> DiffLocation {
        DiffLocation(
            filePath: group.file.pathForGit,
            hunkHeader: hunk?.header ?? "file",
            oldLine: line?.oldLineNumber,
            newLine: line?.newLineNumber,
            kind: line?.prefix ?? (hunk == nil ? "file" : "hunk")
        )
    }
}

private enum GitReviewFocusRegion {
    case sidebar
    case diff
}

private enum GitReviewDiffNavigationMode {
    case hunk
    case line
}

private struct GitReviewNavigationController {
    var focusedRegion: GitReviewFocusRegion = .sidebar
    var diffMode: GitReviewDiffNavigationMode = .hunk
    var selectedDiffCursor: GitReviewDiffCursor?
}

private final class GitReviewNotificationObserver: @unchecked Sendable {
    private let token: NSObjectProtocol

    init(_ token: NSObjectProtocol) {
        self.token = token
    }

    func remove() {
        NotificationCenter.default.removeObserver(token)
    }
}

private struct GitReviewDiffCursor: Hashable {
    enum Kind: Hashable {
        case fileHeader
        case hunk(Int)
        case line(Int, Int)
    }

    let source: GitReviewScreenView.DiffSource
    let filePath: String
    let kind: Kind
}

private enum GitReviewSelectedDiffTarget {
    case file(GitReviewDiffGroup)
    case hunk(GitReviewHunkPayload)
    case line(GitReviewLinePayload)
}

private struct GitReviewAnnotationTarget: Hashable {
    enum Scope: Hashable {
        case file
        case hunk(String)
        case line(hunkID: String, lineID: String)
    }

    let source: GitReviewScreenView.DiffSource
    let fileID: String
    let filePath: String
    let scope: Scope
}

private struct GitReviewAIChatKey: Hashable {
    let target: GitReviewAnnotationTarget
}

private struct GitReviewAIChatRequest {
    let key: GitReviewAIChatKey
    let title: String
    let subtitle: String
    let initialPrompt: String
}

@MainActor
private final class GitReviewAIChatSession {
    let key: GitReviewAIChatKey
    let request: GitReviewAIChatRequest
    let client: ACPClientConfiguration
    let content: ACPAgentContent
    let selectedBaseSessionID: String?
    var sessionID: String?

    init(
        key: GitReviewAIChatKey,
        request: GitReviewAIChatRequest,
        client: ACPClientConfiguration,
        content: ACPAgentContent,
        selectedBaseSessionID: String?
    ) {
        self.key = key
        self.request = request
        self.client = client
        self.content = content
        self.selectedBaseSessionID = selectedBaseSessionID
    }
}

private extension NSUserInterfaceItemIdentifier {
    static let gitReviewDiffColumn = NSUserInterfaceItemIdentifier("GitReviewDiffColumn")
    static let gitReviewDiffCell = NSUserInterfaceItemIdentifier("GitReviewDiffCell")
    static let gitReviewDiffRow = NSUserInterfaceItemIdentifier("GitReviewDiffRow")
}

private enum GitReviewDiffFileChromePosition {
    case single
    case top
    case middle
    case bottom
}

private enum GitReviewDiffRowChrome {
    case none
    case file(GitReviewDiffFileChromePosition)
}

private enum GitReviewDiffRowKind {
    case spacer(CGFloat)
    case message(String)
    case fileHeader(GitReviewDiffGroup)
    case hunkHeader(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int)
    case line(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int, line: DiffLine, lineIndex: Int)
    case comment(GitReviewComment)
    case moreContext
}

private struct GitReviewDiffRow {
    var kind: GitReviewDiffRowKind
    var cursor: GitReviewDiffCursor?
    var chrome: GitReviewDiffRowChrome

    static func spacer(_ height: CGFloat) -> GitReviewDiffRow {
        GitReviewDiffRow(kind: .spacer(height), cursor: nil, chrome: .none)
    }

    static func message(_ text: String, chrome: GitReviewDiffRowChrome = .none) -> GitReviewDiffRow {
        GitReviewDiffRow(kind: .message(text), cursor: nil, chrome: chrome)
    }

    static func fileHeader(_ group: GitReviewDiffGroup, cursor: GitReviewDiffCursor) -> GitReviewDiffRow {
        GitReviewDiffRow(kind: .fileHeader(group), cursor: cursor, chrome: .none)
    }

    static func hunkHeader(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int, cursor: GitReviewDiffCursor) -> GitReviewDiffRow {
        GitReviewDiffRow(kind: .hunkHeader(group: group, hunk: hunk, hunkIndex: hunkIndex), cursor: cursor, chrome: .none)
    }

    static func line(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int, line: DiffLine, lineIndex: Int, cursor: GitReviewDiffCursor) -> GitReviewDiffRow {
        GitReviewDiffRow(kind: .line(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex), cursor: cursor, chrome: .none)
    }

    static func comment(_ comment: GitReviewComment) -> GitReviewDiffRow {
        GitReviewDiffRow(kind: .comment(comment), cursor: nil, chrome: .none)
    }

    static var moreContext: GitReviewDiffRow {
        GitReviewDiffRow(kind: .moreContext, cursor: nil, chrome: .none)
    }

    func height(availableWidth: CGFloat) -> CGFloat {
        switch kind {
        case .spacer(let height):
            return height
        case .message:
            return 32
        case .fileHeader:
            return 42
        case .hunkHeader:
            return CormacDesign.Size.diffHunkHeaderHeight
        case .line:
            return CormacDesign.Size.diffLineHeight
        case .moreContext:
            return 32
        case .comment(let comment):
            let width = max(260, availableWidth - 140)
            let rect = NSString(string: comment.body).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: CormacLabelStyle.caption.font]
            )
            return max(44, ceil(rect.height) + 18)
        }
    }
}

private extension Array where Element == GitReviewDiffRow {
    mutating func markFileChrome(from startIndex: Int) {
        guard indices.contains(startIndex), startIndex < count else { return }
        let endIndex = count - 1
        if startIndex == endIndex {
            self[startIndex].chrome = .file(.single)
            return
        }
        for index in startIndex...endIndex {
            if index == startIndex {
                self[index].chrome = .file(.top)
            } else if index == endIndex {
                self[index].chrome = .file(.bottom)
            } else {
                self[index].chrome = .file(.middle)
            }
        }
    }
}

@MainActor
private final class GitReviewDiffTableView: NSTableView {
    override func drawBackground(inClipRect clipRect: NSRect) {
        CormacDesign.Color.appBackground.setFill()
        clipRect.fill()
    }
}

@MainActor
private final class GitReviewDiffTableRowView: NSTableRowView {
    var chrome: GitReviewDiffRowChrome = .none {
        didSet { needsDisplay = true }
    }

    override var isEmphasized: Bool {
        get { false }
        set {}
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard case .file(let position) = chrome else { return }

        let rect = bounds.insetBy(dx: GitReviewScreenView.diffHorizontalInset, dy: 0)
        CormacDesign.Color.diffFileBackground.setFill()
        rect.fill()

        let border = CormacDesign.Color.elevatedBorder
        border.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1
        let minX = rect.minX + 0.5
        let maxX = rect.maxX - 0.5
        let minY = rect.minY + 0.5
        let maxY = rect.maxY - 0.5

        path.move(to: NSPoint(x: minX, y: rect.minY))
        path.line(to: NSPoint(x: minX, y: rect.maxY))
        path.move(to: NSPoint(x: maxX, y: rect.minY))
        path.line(to: NSPoint(x: maxX, y: rect.maxY))

        switch position {
        case .single:
            let rounded = NSBezierPath(
                roundedRect: NSRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY)),
                xRadius: CormacDesign.CornerRadius.card,
                yRadius: CormacDesign.CornerRadius.card
            )
            rounded.lineWidth = 1
            rounded.stroke()
            return
        case .top:
            path.move(to: NSPoint(x: minX, y: minY))
            path.line(to: NSPoint(x: maxX, y: minY))
        case .middle:
            break
        case .bottom:
            path.move(to: NSPoint(x: minX, y: maxY))
            path.line(to: NSPoint(x: maxX, y: maxY))
        }
        path.stroke()
    }

    override func drawSelection(in dirtyRect: NSRect) {}
}

@MainActor
private final class GitReviewDiffTableCellView: NSTableCellView {
    private weak var hostedView: NSView?
    private var hostedConstraints: [NSLayoutConstraint] = []

    func configure(content: NSView?, horizontalInset: CGFloat, minimumContentWidth: CGFloat) {
        NSLayoutConstraint.deactivate(hostedConstraints)
        hostedConstraints.removeAll()
        hostedView?.removeFromSuperview()
        hostedView = nil

        guard let content else { return }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        hostedView = content
        hostedConstraints = [
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalInset),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalInset),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.widthAnchor.constraint(greaterThanOrEqualToConstant: minimumContentWidth),
        ]
        NSLayoutConstraint.activate(hostedConstraints)
    }
}

@MainActor
private protocol GitReviewHoverVisibilityTarget: AnyObject {
    func hideRegisteredHover()
}

@MainActor
private final class GitReviewHoverVisibilityRegistry {
    static let shared = GitReviewHoverVisibilityRegistry()

    private struct WeakTarget {
        weak var value: (any GitReviewHoverVisibilityTarget)?
    }

    private var visibleTargets: [WeakTarget] = []

    func markVisible(_ target: any GitReviewHoverVisibilityTarget) {
        compact()
        for entry in visibleTargets {
            guard let value = entry.value, value !== target else { continue }
            value.hideRegisteredHover()
        }
        visibleTargets = visibleTargets.filter { entry in
            guard let value = entry.value else { return false }
            return value === target
        }
        if !visibleTargets.contains(where: { $0.value === target }) {
            visibleTargets.append(WeakTarget(value: target))
        }
    }

    func markHidden(_ target: any GitReviewHoverVisibilityTarget) {
        visibleTargets.removeAll { entry in
            guard let value = entry.value else { return true }
            return value === target
        }
    }

    private func compact() {
        visibleTargets.removeAll { $0.value == nil }
    }
}

@MainActor
private final class GitReviewSelectableDiffRowView: NSView {
    private let selectionOverlay = GitReviewSelectionOverlayView()
    private var pinnedActionStack: NSStackView?
    private var pinnedActionLeadingConstraint: NSLayoutConstraint?
    private var trackingArea: NSTrackingArea?
    private weak var observedClipView: NSClipView?
    private var scrollObserver: NSObjectProtocol?

    var isSelected = false {
        didSet { applySelectionStyle() }
    }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 3
        selectionOverlay.translatesAutoresizingMaskIntoConstraints = false
        selectionOverlay.wantsLayer = true
        selectionOverlay.layer?.cornerRadius = 3
        selectionOverlay.layer?.borderWidth = 1.5
        selectionOverlay.layer?.borderColor = CormacDesign.Color.sidebarControlActive.withAlphaComponent(0.95).cgColor
        selectionOverlay.layer?.backgroundColor = CormacDesign.Color.sidebarControlActive.withAlphaComponent(0.12).cgColor
        applySelectionStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func installSelectionOverlay() {
        guard selectionOverlay.superview == nil else {
            applySelectionStyle()
            return
        }
        addSubview(selectionOverlay, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            selectionOverlay.leadingAnchor.constraint(equalTo: leadingAnchor),
            selectionOverlay.trailingAnchor.constraint(equalTo: trailingAnchor),
            selectionOverlay.topAnchor.constraint(equalTo: topAnchor),
            selectionOverlay.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        applySelectionStyle()
    }

    func configurePinnedHoverActions(_ actions: [NSView]) {
        hidePinnedActions()
        pinnedActionStack?.removeFromSuperview()
        pinnedActionStack = nil
        pinnedActionLeadingConstraint = nil
        removeScrollObserver()

        guard !actions.isEmpty else { return }

        let actionStack = NSStackView(views: actions)
        actionStack.orientation = .horizontal
        actionStack.spacing = 4
        actionStack.alignment = .centerY
        actionStack.edgeInsets = NSEdgeInsets(top: 2, left: 5, bottom: 2, right: 5)
        actionStack.wantsLayer = true
        actionStack.layer?.cornerRadius = 6
        actionStack.layer?.backgroundColor = CormacDesign.Color.floatingChromeBackground.withAlphaComponent(0.94).cgColor
        actionStack.layer?.borderWidth = 1
        actionStack.layer?.borderColor = CormacDesign.Color.elevatedBorder.withAlphaComponent(0.78).cgColor
        actionStack.setContentHuggingPriority(.required, for: .horizontal)
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(actionStack, positioned: .above, relativeTo: selectionOverlay)

        let leading = actionStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8)
        NSLayoutConstraint.activate([
            leading,
            actionStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            actionStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
        ])

        pinnedActionStack = actionStack
        pinnedActionLeadingConstraint = leading
        updatePinnedActionsPosition()
        setPinnedActionsVisible(false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        guard pinnedActionStack != nil else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        updatePinnedActionsPosition()
        showPinnedActions()
    }

    override func mouseMoved(with event: NSEvent) {
        updatePinnedActionsPosition()
        showPinnedActions()
    }

    override func mouseExited(with event: NSEvent) {
        hidePinnedActions()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            hidePinnedActions()
            removeScrollObserver()
        } else {
            installScrollObserverIfNeeded()
            updatePinnedActionsPosition()
            hidePinnedActions()
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hidePinnedActions()
        installScrollObserverIfNeeded()
        updatePinnedActionsPosition()
    }

    override func layout() {
        super.layout()
        updatePinnedActionsPosition()
    }

    private func applySelectionStyle() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.borderWidth = 0
        selectionOverlay.isHidden = !isSelected
    }

    private func installScrollObserverIfNeeded() {
        guard pinnedActionStack != nil,
              let clipView = enclosingScrollView?.contentView,
              observedClipView !== clipView else { return }
        removeScrollObserver()
        observedClipView = clipView
        clipView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clipView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updatePinnedActionsPosition()
                self?.hidePinnedActions()
            }
        }
    }

    private func removeScrollObserver() {
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
        scrollObserver = nil
        observedClipView = nil
    }

    private func updatePinnedActionsPosition() {
        guard let actionStack = pinnedActionStack,
              let leading = pinnedActionLeadingConstraint,
              let scrollView = enclosingScrollView,
              let documentView = scrollView.documentView else { return }

        actionStack.layoutSubtreeIfNeeded()
        let visibleInDocument = scrollView.contentView.documentVisibleRect
        let visibleInRow = convert(visibleInDocument, from: documentView)
        let actionWidth = max(actionStack.fittingSize.width, 1)
        let inset: CGFloat = 8
        let minLeading = bounds.minX + inset
        let maxLeading = max(minLeading, bounds.maxX - actionWidth - inset)
        let desiredLeading = visibleInRow.maxX - actionWidth - inset
        leading.constant = min(max(desiredLeading, minLeading), maxLeading)
    }

    private func showPinnedActions() {
        guard pinnedActionStack != nil else { return }
        GitReviewHoverVisibilityRegistry.shared.markVisible(self)
        setPinnedActionsVisible(true)
    }

    private func hidePinnedActions() {
        GitReviewHoverVisibilityRegistry.shared.markHidden(self)
        setPinnedActionsVisible(false)
    }

    fileprivate func hideRegisteredHover() {
        setPinnedActionsVisible(false)
    }

    private func setPinnedActionsVisible(_ visible: Bool) {
        guard let actionStack = pinnedActionStack else { return }
        actionStack.isHidden = !visible
        actionStack.alphaValue = visible ? 1 : 0
        actionStack.arrangedSubviews.forEach { view in
            (view as? NSControl)?.isEnabled = visible
        }
    }
}

extension GitReviewSelectableDiffRowView: GitReviewHoverVisibilityTarget {}

@MainActor
private final class GitReviewSelectionOverlayView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

@MainActor
private final class GitReviewFlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class GitReviewHoverSurfaceView: NSView {
    var hoverViews: [NSView] = [] {
        didSet { setHoverViewsVisible(false) }
    }

    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        setHoverViewsVisible(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHoverViewsVisible(false)
    }

    override func mouseMoved(with event: NSEvent) {
        setHoverViewsVisible(true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setHoverViewsVisible(false)
    }

    private func setHoverViewsVisible(_ visible: Bool) {
        hoverViews.forEach { view in
            view.alphaValue = visible ? 1 : 0
            (view as? NSControl)?.isEnabled = visible
        }
    }
}

@MainActor
private final class GitReviewCommentComposerView: NSView {
    var onSave: (() -> Void)?
    var onDelete: (() -> Void)?
    var onCancel: (() -> Void)?

    let editorHost = NSView()

    private let surface = CormacComposerSurface()
    private let titleLabel = NSTextField.cormacLabel("", style: .titleSmall, color: CormacDesign.Color.composerPrimaryText)
    private let subtitleLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.composerSecondaryText)
    private let saveButton = NSButton.cormacButton(title: "Save", target: nil, action: nil, style: .toolbarCompact)
    private let deleteButton = NSButton.cormacButton(title: "Delete", target: nil, action: nil, style: .toolbarCompact)
    private let cancelButton = NSButton.cormacButton(title: "Cancel", target: nil, action: nil, style: .toolbarCompact)

    init(title: String, subtitle: String, canDelete: Bool) {
        super.init(frame: .zero)
        setup(title: title, subtitle: subtitle, canDelete: canDelete)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(title: String, subtitle: String, canDelete: Bool) {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor

        surface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(surface)

        titleLabel.stringValue = title
        subtitleLabel.stringValue = subtitle
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        editorHost.translatesAutoresizingMaskIntoConstraints = false
        editorHost.applyCormacLayer(
            backgroundColor: CormacDesign.Color.composerPromptBackground,
            cornerRadius: CormacDesign.CornerRadius.overlay,
            borderColor: CormacDesign.Color.composerPromptBorder,
            borderWidth: 1
        )

        saveButton.target = self
        saveButton.action = #selector(savePressed(_:))
        deleteButton.target = self
        deleteButton.action = #selector(deletePressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        deleteButton.isHidden = !canDelete

        saveButton.applyGitReviewComposerButtonStyle(primary: true)
        deleteButton.applyGitReviewComposerButtonStyle(primary: false)
        cancelButton.applyGitReviewComposerButtonStyle(primary: false)

        let titleStack = NSStackView(views: [titleLabel, subtitleLabel])
        titleStack.orientation = .vertical
        titleStack.spacing = 3
        titleStack.alignment = .leading

        let buttonStack = NSStackView(views: [deleteButton, cancelButton, saveButton])
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        buttonStack.alignment = .centerY

        for view in [titleStack, editorHost, buttonStack] {
            view.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview(view)
        }

        NSLayoutConstraint.activate([
            surface.centerXAnchor.constraint(equalTo: centerXAnchor),
            surface.centerYAnchor.constraint(equalTo: centerYAnchor),
            surface.widthAnchor.constraint(equalToConstant: 680),
            surface.heightAnchor.constraint(equalToConstant: 390),

            titleStack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 22),
            titleStack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -22),
            titleStack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 18),

            editorHost.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 22),
            editorHost.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -22),
            editorHost.topAnchor.constraint(equalTo: titleStack.bottomAnchor, constant: 14),
            editorHost.bottomAnchor.constraint(equalTo: buttonStack.topAnchor, constant: -14),

            buttonStack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -22),
            buttonStack.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -18),
        ])
    }

    @objc private func savePressed(_ sender: Any?) {
        onSave?()
    }

    @objc private func deletePressed(_ sender: Any?) {
        onDelete?()
    }

    @objc private func cancelPressed(_ sender: Any?) {
        onCancel?()
    }
}

private enum GitReviewSidebarRow {
    case folder(path: String, name: String, depth: Int)
    case file(GitReviewFile, depth: Int)
}

private struct GitReviewDiffGroup: Equatable {
    let source: GitReviewScreenView.DiffSource
    let file: DiffFile
}

private final class GitReviewPayloadButton: NSButton {
    var payload: Any?
}

private final class GitReviewHunkPayload: NSObject {
    let group: GitReviewDiffGroup
    let hunk: DiffHunk
    let hunkIndex: Int

    init(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int) {
        self.group = group
        self.hunk = hunk
        self.hunkIndex = hunkIndex
    }
}

private final class GitReviewLinePayload: NSObject {
    let group: GitReviewDiffGroup
    let hunk: DiffHunk
    let hunkIndex: Int
    let line: DiffLine
    let lineIndex: Int

    init(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int, line: DiffLine, lineIndex: Int) {
        self.group = group
        self.hunk = hunk
        self.hunkIndex = hunkIndex
        self.line = line
        self.lineIndex = lineIndex
    }
}

private struct GitReviewLineActions {
    let canEdit: Bool
    let canStage: Bool
    let canUnstage: Bool
    let canDiscard: Bool
    let onComment: () -> Void
    let onEdit: () -> Void
    let onStage: () -> Void
    let onUnstage: () -> Void
    let onDiscard: () -> Void
}

private struct GitReviewComment: Hashable {
    let target: GitReviewAnnotationTarget
    let location: DiffLocation
    let body: String
    let snippet: String
}

private struct GitReviewCommentDraft {
    let target: GitReviewAnnotationTarget
    let location: DiffLocation
    let snippet: String
    let tempURL: URL
}

private struct GitReviewSearchMatch {
    let filePath: String
    let source: String
    let hunkIndex: Int
    let lineIndex: Int
    let lineNumber: Int?
    let text: String
}

private struct GitReviewReference: Sendable {
    enum Kind: Sendable {
        case branch
        case stash(UInt64)
        case commit(String)
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String

    init(id: String, kind: Kind, title: String, subtitle: String) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
    }

    init(commit: VikerGitCommitSummary) {
        let decorations = commit.decorations.isEmpty ? "" : " \(commit.decorations.joined(separator: " "))"
        self.init(
            id: "commit:\(commit.oid)",
            kind: .commit(commit.oid),
            title: commit.shortOid,
            subtitle: "\(commit.summary)\(decorations)"
        )
    }

    var diffReferenceName: String {
        switch kind {
        case .branch:
            let name = title.replacingOccurrences(of: " (current)", with: "")
            return "HEAD...\(name)"
        case .stash(let index):
            return "stash@{\(index)}"
        case .commit(let oid):
            return oid
        }
    }
}

private extension VikerGitChangeSnapshot {
    var gitReviewFingerprint: String {
        [
            repositoryRoot,
            head ?? "",
            indexTree ?? "",
            stagedSignature,
            unstagedSignature,
            untrackedSignature,
            statusSignature,
        ].joined(separator: "\u{1e}")
    }
}

@MainActor
private final class GitReviewRefreshService {
    var canPoll: () -> Bool = { true }
    var onChange: () -> Void = {}

    private let repository: GitRepository
    private let reviewSource: GitReviewSource
    private var timer: Timer?
    private var isPolling = false
    private var lastFingerprint: String?

    init(repository: GitRepository, reviewSource: GitReviewSource) {
        self.repository = repository
        self.reviewSource = reviewSource
    }

    func updateLoadedFingerprint(_ fingerprint: String) {
        lastFingerprint = fingerprint
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isPolling = false
    }

    private func poll() {
        guard !isPolling, canPoll() else { return }
        isPolling = true
        let repository = repository
        let reviewSource = reviewSource
        Task { [weak self] in
            let fingerprint = try? await GitReviewLoadedState.changeFingerprint(repository: repository, reviewSource: reviewSource)
            await MainActor.run {
                guard let self else { return }
                self.isPolling = false
                guard let fingerprint else { return }
                if let previous = self.lastFingerprint, previous != fingerprint {
                    self.onChange()
                } else if self.lastFingerprint == nil {
                    self.lastFingerprint = fingerprint
                }
            }
        }
    }
}

private struct GitReviewFile: Sendable {
    let path: String
    let oldPath: String?
    let status: VikerGitFileStatus?
    let worktreeDiff: DiffFile?
    let stagedDiff: DiffFile?

    var isStaged: Bool { status?.staged == true || stagedDiff != nil }
    var isUnstaged: Bool { status?.unstaged == true || status?.untracked == true || worktreeDiff != nil }
    var isNew: Bool {
        status?.untracked == true
            || status?.index == .added
            || status?.worktree == .added
            || worktreeDiff?.change == .added
            || worktreeDiff?.change == .untracked
            || stagedDiff?.change == .added
            || stagedDiff?.change == .untracked
    }
    var isDeleted: Bool {
        status?.index == .deleted
            || status?.worktree == .deleted
            || worktreeDiff?.change == .deleted
            || stagedDiff?.change == .deleted
    }

    var statusBadge: String {
        if status?.conflicted == true { return "!" }
        if isStaged && isUnstaged { return "SM" }
        if isStaged { return "S" }
        if isNew { return "A" }
        if isDeleted { return "D" }
        switch worktreeDiff?.change {
        case .added, .untracked:
            return "A"
        case .deleted:
            return "D"
        case .renamed:
            return "R"
        case .copied:
            return "C"
        case .typechange:
            return "T"
        case .conflicted:
            return "!"
        case .modified, .unknown, .none:
            break
        }
        return "M"
    }

    var statusColor: NSColor {
        if status?.conflicted == true { return .systemOrange }
        if isNew { return CormacDesign.Color.diffAddedLineForeground }
        if isDeleted { return CormacDesign.Color.diffRemovedLineForeground }
        if isStaged { return .systemGreen }
        switch worktreeDiff?.change {
        case .added, .untracked:
            return CormacDesign.Color.diffAddedLineForeground
        case .deleted:
            return CormacDesign.Color.diffRemovedLineForeground
        case .renamed, .copied, .typechange:
            return .systemBlue
        case .conflicted:
            return .systemOrange
        case .modified, .unknown, .none:
            break
        }
        return CormacDesign.Color.sidebarSecondaryText
    }

    static func merge(
        statuses: [VikerGitFileStatus],
        worktreeFiles: [DiffFile],
        stagedFiles: [DiffFile]
    ) -> [GitReviewFile] {
        var paths = Set<String>()
        statuses.forEach { paths.insert($0.path) }
        worktreeFiles.forEach { paths.insert($0.pathForGit) }
        stagedFiles.forEach { paths.insert($0.pathForGit) }

        let statusByPath = Dictionary(uniqueKeysWithValues: statuses.map { ($0.path, $0) })
        let worktreeByPath = Dictionary(uniqueKeysWithValues: worktreeFiles.map { ($0.pathForGit, $0) })
        let stagedByPath = Dictionary(uniqueKeysWithValues: stagedFiles.map { ($0.pathForGit, $0) })

        return paths.sorted().map { path in
            GitReviewFile(
                path: path,
                oldPath: statusByPath[path]?.oldPath,
                status: statusByPath[path],
                worktreeDiff: worktreeByPath[path],
                stagedDiff: stagedByPath[path]
            )
        }
    }
}

private struct GitReviewLoadedState: Sendable {
    let branchName: String
    let headRevision: String
    let changeFingerprint: String
    let fileStatuses: [VikerGitFileStatus]
    let worktreeFiles: [DiffFile]
    let stagedFiles: [DiffFile]
    let branchReviewFiles: [DiffFile]
    let branches: [GitReviewReference]
    let stashes: [GitReviewReference]
    let commits: [GitReviewReference]

    static func changeFingerprint(repository: GitRepository, reviewSource: GitReviewSource) async throws -> String {
        switch reviewSource {
        case .workingTree:
            return try await repository.changeSnapshot().gitReviewFingerprint
        case .branch(let baseBranch, let headRef):
            async let statusValue = repository.status()
            async let snapshotValue = repository.changeSnapshot()
            let status = try await statusValue
            let snapshot = try await snapshotValue
            let reference = "\(baseBranch)...\(headRef)"
            let baseTarget = status.branches.first(where: { $0.name == baseBranch })?.target ?? ""
            return [
                snapshot.gitReviewFingerprint,
                reference,
                baseTarget,
            ].joined(separator: "\u{1e}")
        }
    }

    static func load(repository: GitRepository, contextLines: UInt64) async throws -> GitReviewLoadedState {
        async let statusValue = repository.status()
        async let worktreeDiff = repository.diff(mode: .worktree, contextLines: contextLines)
        async let stagedDiff = repository.diff(mode: .staged, contextLines: contextLines)
        async let commitsValue = repository.listCommits(limit: 60)
        async let snapshotValue = repository.changeSnapshot()

        let status = try await statusValue
        let worktree = try await worktreeDiff
        let staged = try await stagedDiff
        let commits = try await commitsValue
        let snapshot = try await snapshotValue

        let branchReferences = status.branches
            .filter { !$0.isRemote }
            .sorted { lhs, rhs in
                if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent && !rhs.isCurrent }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            .map { branch in
                GitReviewReference(
                    id: "branch:\(branch.name)",
                    kind: .branch,
                    title: branch.isCurrent ? "\(branch.name) (current)" : branch.name,
                    subtitle: branch.upstream ?? String((branch.target ?? "").prefix(12))
                )
            }

        let stashReferences = status.stashes.map { stash in
            GitReviewReference(
                id: "stash:\(stash.index)",
                kind: .stash(stash.index),
                title: "stash@{\(stash.index)}",
                subtitle: stash.message
            )
        }

        return GitReviewLoadedState(
            branchName: status.branch ?? "detached",
            headRevision: status.head ?? "",
            changeFingerprint: snapshot.gitReviewFingerprint,
            fileStatuses: status.files,
            worktreeFiles: DiffFile.files(from: worktree),
            stagedFiles: DiffFile.files(from: staged),
            branchReviewFiles: [],
            branches: branchReferences,
            stashes: stashReferences,
            commits: commits.map(GitReviewReference.init(commit:))
        )
    }

    static func loadBranchReview(
        repository: GitRepository,
        baseBranch: String,
        headRef: String,
        contextLines: UInt64
    ) async throws -> GitReviewLoadedState {
        let reference = "\(baseBranch)...\(headRef)"
        async let statusValue = repository.status()
        async let branchDiffValue = repository.diffReference(
            reference,
            contextLines: contextLines,
            findRenames: true
        )
        async let snapshotValue = repository.changeSnapshot()

        let status = try await statusValue
        let branchDiff = try await branchDiffValue
        let snapshot = try await snapshotValue
        let baseTarget = status.branches.first(where: { $0.name == baseBranch })?.target ?? ""
        let branchReferences = status.branches
            .filter { !$0.isRemote }
            .sorted { lhs, rhs in
                if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent && !rhs.isCurrent }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            .map { branch in
                GitReviewReference(
                    id: "branch:\(branch.name)",
                    kind: .branch,
                    title: branch.isCurrent ? "\(branch.name) (current)" : branch.name,
                    subtitle: branch.upstream ?? String((branch.target ?? "").prefix(12))
                )
            }

        return GitReviewLoadedState(
            branchName: status.branch ?? "detached",
            headRevision: status.head ?? "",
            changeFingerprint: [
                snapshot.gitReviewFingerprint,
                reference,
                baseTarget,
            ].joined(separator: "\u{1e}"),
            fileStatuses: [],
            worktreeFiles: [],
            stagedFiles: [],
            branchReviewFiles: DiffFile.files(from: branchDiff),
            branches: branchReferences,
            stashes: [],
            commits: []
        )
    }
}

@MainActor
private final class GitReviewFileRowView: NSView {
    var onSelect: ((NSEvent) -> Void)?
    var onStageToggle: (() -> Void)?
    var onContextMenu: ((NSPoint) -> Void)?

    private let file: GitReviewFile
    private let depth: Int
    private let selectionView = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField.cormacLabel("", style: .caption)
    private let statusLabel = NSTextField.cormacLabel("", style: .monospaceCaptionSemibold)
    private let stageButton = NSButton()
    private let showsStageToggle: Bool

    var isSelected: Bool = false {
        didSet { updateSelection() }
    }

    init(file: GitReviewFile, depth: Int, showsStageToggle: Bool = true) {
        self.file = file
        self.depth = depth
        self.showsStageToggle = showsStageToggle
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onContextMenu?(convert(event.locationInWindow, from: nil))
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        selectionView.translatesAutoresizingMaskIntoConstraints = false
        selectionView.applyCormacLayer(cornerRadius: CormacDesign.CornerRadius.sidebarRow)
        addSubview(selectionView)

        iconView.image = NSImage(systemSymbolName: symbolName(for: file.path), accessibilityDescription: "File")
        iconView.contentTintColor = CormacDesign.Color.sidebarIcon
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        titleLabel.stringValue = URL(fileURLWithPath: file.path).lastPathComponent
        titleLabel.toolTip = file.path
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        statusLabel.stringValue = file.statusBadge
        statusLabel.textColor = file.statusColor
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusLabel)

        stageButton.title = file.isUnstaged ? "+" : "-"
        stageButton.toolTip = file.isUnstaged ? "Stage file" : "Unstage file"
        stageButton.bezelStyle = .inline
        stageButton.isBordered = false
        stageButton.isHidden = !showsStageToggle
        stageButton.target = self
        stageButton.action = #selector(stagePressed(_:))
        stageButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stageButton)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarRowHeight),

            selectionView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            selectionView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            selectionView.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            selectionView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8 + CGFloat(depth) * CormacDesign.Size.sidebarIndentation),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarIcon),
            iconView.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarIcon),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            statusLabel.trailingAnchor.constraint(
                equalTo: showsStageToggle ? stageButton.leadingAnchor : trailingAnchor,
                constant: showsStageToggle ? -6 : -10
            ),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusLabel.widthAnchor.constraint(equalToConstant: 28),

            stageButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stageButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            stageButton.widthAnchor.constraint(equalToConstant: 20),
        ])
        updateSelection()
    }

    @objc private func stagePressed(_ sender: Any?) {
        onStageToggle?()
    }

    private func updateSelection() {
        selectionView.layer?.backgroundColor = isSelected
            ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.72).cgColor
            : NSColor.clear.cgColor
        titleLabel.textColor = isSelected ? .white : .labelColor
    }

    private func symbolName(for path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "swift", "rs", "js", "ts", "tsx", "jsx", "py", "go", "c", "h", "cpp", "hpp":
            return "chevron.left.forwardslash.chevron.right"
        case "md", "txt":
            return "doc.text"
        case "sql":
            return "cylinder.split.1x2"
        case "json", "yml", "yaml", "toml":
            return "curlybraces"
        default:
            return "doc"
        }
    }
}

@MainActor
private final class GitReviewFolderRowView: NSView {
    var onSelect: ((NSEvent) -> Void)?

    private let selectionView = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField.cormacLabel("", style: .captionMedium)
    private let depth: Int

    var isSelected = false {
        didSet { updateSelection() }
    }

    init(title: String, depth: Int) {
        self.depth = depth
        titleLabel.stringValue = title
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?(event)
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        selectionView.translatesAutoresizingMaskIntoConstraints = false
        selectionView.applyCormacLayer(cornerRadius: CormacDesign.CornerRadius.sidebarRow)
        addSubview(selectionView)

        iconView.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Folder")
        iconView.contentTintColor = CormacDesign.Color.sidebarFolderIcon
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.alignment = .left
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarRowHeight),
            selectionView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            selectionView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            selectionView.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            selectionView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8 + CGFloat(depth) * CormacDesign.Size.sidebarIndentation),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarIcon),
            iconView.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarIcon),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateSelection()
    }

    private func updateSelection() {
        selectionView.layer?.backgroundColor = isSelected
            ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.46).cgColor
            : NSColor.clear.cgColor
    }
}

@MainActor
private final class GitReviewReferenceRowView: NSView {
    var onSelect: (() -> Void)?

    private let selectionView = NSView()
    private let titleLabel = NSTextField.cormacLabel("", style: .captionMedium)
    private let subtitleLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)

    var isSelected = false {
        didSet { updateSelection() }
    }

    init(reference: GitReviewReference) {
        titleLabel.stringValue = reference.title
        subtitleLabel.stringValue = reference.subtitle
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        selectionView.translatesAutoresizingMaskIntoConstraints = false
        selectionView.applyCormacLayer(cornerRadius: CormacDesign.CornerRadius.sidebarRow)
        addSubview(selectionView)

        for label in [titleLabel, subtitleLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarInteractionRowHeight),
            selectionView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            selectionView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            selectionView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            selectionView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
        ])
        updateSelection()
    }

    private func updateSelection() {
        selectionView.layer?.backgroundColor = isSelected
            ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.72).cgColor
            : NSColor.clear.cgColor
        titleLabel.textColor = isSelected ? .white : .labelColor
    }
}

@MainActor
private final class GitReviewUnifiedLineView: NSView {
    private let hasComment: Bool

    init(line: DiffLine, hasComment: Bool) {
        self.hasComment = hasComment
        super.init(frame: .zero)
        setup(line: line)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(line: DiffLine) {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        let kind = lineKind(line.type)
        layer?.backgroundColor = CormacDiffStyling.backgroundColor(for: kind).cgColor

        let oldNumber = CormacDiffStyling.lineNumberLabel(line.oldLineNumber)
        let newNumber = CormacDiffStyling.lineNumberLabel(line.newLineNumber)
        let prefix = NSTextField.cormacLabel(line.prefix, style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        let code = NSTextField(labelWithString: "")
        let font = CormacLabelStyle.monospaceBody.font
        let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        code.attributedStringValue = GitReviewDiffAttributedContent.make(
            line: line,
            kind: kind,
            font: font,
            italicFont: italicFont
        )
        code.lineBreakMode = .byClipping

        let commentIndicator = NSView()
        commentIndicator.wantsLayer = true
        commentIndicator.layer?.backgroundColor = CormacDesign.Color.diffCommentIndicator.cgColor
        commentIndicator.isHidden = !hasComment

        for view in [oldNumber, newNumber, prefix, code, commentIndicator] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 760),

            oldNumber.leadingAnchor.constraint(equalTo: leadingAnchor),
            oldNumber.topAnchor.constraint(equalTo: topAnchor),
            oldNumber.bottomAnchor.constraint(equalTo: bottomAnchor),
            oldNumber.widthAnchor.constraint(equalToConstant: 44),
            newNumber.leadingAnchor.constraint(equalTo: oldNumber.trailingAnchor),
            newNumber.topAnchor.constraint(equalTo: topAnchor),
            newNumber.bottomAnchor.constraint(equalTo: bottomAnchor),
            newNumber.widthAnchor.constraint(equalToConstant: 44),
            prefix.leadingAnchor.constraint(equalTo: newNumber.trailingAnchor, constant: 8),
            prefix.centerYAnchor.constraint(equalTo: centerYAnchor),
            prefix.widthAnchor.constraint(equalToConstant: 16),
            code.leadingAnchor.constraint(equalTo: prefix.trailingAnchor, constant: 4),
            code.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            code.centerYAnchor.constraint(equalTo: centerYAnchor),
            commentIndicator.trailingAnchor.constraint(equalTo: trailingAnchor),
            commentIndicator.topAnchor.constraint(equalTo: topAnchor),
            commentIndicator.bottomAnchor.constraint(equalTo: bottomAnchor),
            commentIndicator.widthAnchor.constraint(equalToConstant: 3),
        ])
    }
}

@MainActor
private final class GitReviewSplitLineView: NSView {
    static let minimumWidth: CGFloat = 1280

    private let line: DiffLine
    private let hasComment: Bool
    private let content: NSAttributedString
    private let lineFont: NSFont
    private let numberFont: NSFont

    init(line: DiffLine, hasComment: Bool) {
        self.line = line
        self.hasComment = hasComment
        let lineFont = CormacLabelStyle.monospaceBody.font
        self.lineFont = lineFont
        self.numberFont = CormacLabelStyle.monospaceDigitSmall.font
        self.content = GitReviewDiffAttributedContent.make(
            line: line,
            kind: lineKind(line.type),
            font: lineFont,
            italicFont: NSFontManager.shared.convert(lineFont, toHaveTrait: .italicFontMask)
        )
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.minimumWidth, height: CormacDesign.Size.diffLineHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rowBounds = bounds
        CormacDiffStyling.backgroundColor(for: .context).setFill()
        rowBounds.fill()

        let contentWidth = max(0, rowBounds.width)
        let halfWidth = floor(contentWidth / 2)
        let leftRect = NSRect(x: 0, y: 0, width: halfWidth, height: rowBounds.height)
        let rightRect = NSRect(x: halfWidth, y: 0, width: halfWidth, height: rowBounds.height)

        drawHalf(in: leftRect, side: .old)
        drawHalf(in: rightRect, side: .new)

        NSColor.separatorColor.withAlphaComponent(0.32).setFill()
        NSRect(x: halfWidth, y: 0, width: 1, height: rowBounds.height).fill()

        if hasComment {
            CormacDesign.Color.diffCommentIndicator.setFill()
            NSRect(x: rowBounds.maxX - 3, y: 0, width: 3, height: rowBounds.height).fill()
        }
    }

    private func setup() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumWidth),
        ])
    }

    private enum Side {
        case old
        case new
    }

    private func drawHalf(in rect: NSRect, side: Side) {
        let showsContent: Bool
        switch (side, line.type) {
        case (.old, .added), (.new, .removed):
            showsContent = false
        default:
            showsContent = true
        }

        let kind: CormacDiffStyling.LineKind
        if !showsContent {
            kind = .context
        } else {
            kind = lineKind(line.type)
        }

        CormacDiffStyling.backgroundColor(for: kind).setFill()
        rect.fill()

        CormacDesign.Color.diffLineNumberBackground.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: Metrics.gutterWidth, height: rect.height).fill()

        NSColor.separatorColor.withAlphaComponent(0.22).setFill()
        NSRect(x: rect.minX + Metrics.gutterWidth, y: rect.minY, width: 1, height: rect.height).fill()

        guard showsContent else { return }

        let textY = floor((rect.height - lineFont.ascender + lineFont.descender) / 2)
        drawNumber(
            side == .old ? line.oldLineNumber : line.newLineNumber,
            in: NSRect(x: rect.minX + 6, y: textY, width: Metrics.numberWidth, height: rect.height)
        )
        drawPrefix(
            line.prefix,
            kind: kind,
            in: NSRect(x: rect.minX + Metrics.prefixX, y: textY, width: Metrics.prefixWidth, height: rect.height)
        )

        let contentRect = NSRect(
            x: rect.minX + Metrics.contentX,
            y: textY,
            width: max(0, rect.width - Metrics.contentX - Metrics.trailingPadding),
            height: rect.height
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: contentRect).addClip()
        content.draw(at: NSPoint(x: contentRect.minX, y: contentRect.minY))
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawNumber(_ value: Int?, in rect: NSRect) {
        guard let value else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        NSString(string: String(value)).draw(
            in: rect,
            withAttributes: [
                .font: numberFont,
                .foregroundColor: NSColor.tertiaryLabelColor,
                .paragraphStyle: style,
            ]
        )
    }

    private func drawPrefix(_ value: String, kind: CormacDiffStyling.LineKind, in rect: NSRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        NSString(string: value).draw(
            in: rect,
            withAttributes: [
                .font: lineFont,
                .foregroundColor: CormacDiffStyling.textColor(for: kind),
                .paragraphStyle: style,
            ]
        )
    }

    private enum Metrics {
        static let gutterWidth: CGFloat = 52
        static let numberWidth: CGFloat = 38
        static let prefixX: CGFloat = 60
        static let prefixWidth: CGFloat = 18
        static let contentX: CGFloat = 86
        static let trailingPadding: CGFloat = 14
    }
}

@MainActor
private enum GitReviewDiffAttributedContent {
    static func make(
        line: DiffLine,
        kind: CormacDiffStyling.LineKind,
        font: NSFont,
        italicFont: NSFont
    ) -> NSAttributedString {
        let baseColor = CormacDiffStyling.textColor(for: kind)
        let result = NSMutableAttributedString(
            string: line.content,
            attributes: [
                .font: font,
                .foregroundColor: baseColor,
            ]
        )
        let length = (line.content as NSString).length
        guard length > 0 else { return result }

        for highlight in line.highlights {
            let start = min(max(Int(highlight.startColumn), 0), length)
            let end = min(max(Int(highlight.endColumn), start), length)
            guard end > start else { continue }
            var attributes: [NSAttributedString.Key: Any] = [:]
            if let foreground = highlight.style.foreground {
                attributes[.foregroundColor] = foreground.nsColor
            }
            if highlight.style.italic {
                attributes[.font] = italicFont
            }
            if !attributes.isEmpty {
                result.addAttributes(attributes, range: NSRange(location: start, length: end - start))
            }
        }
        return result
    }
}

@MainActor
private final class GitReviewInlineButton: NSButton {
    private let actionHandler: () -> Void

    init(symbolName: String, accessibilityLabel: String, actionHandler: @escaping () -> Void) {
        self.actionHandler = actionHandler
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        bezelStyle = .inline
        isBordered = false
        contentTintColor = CormacDesign.Color.sidebarControlInactive
        toolTip = accessibilityLabel
        setAccessibilityLabel(accessibilityLabel)
        target = self
        action = #selector(pressed(_:))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 20),
            heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func pressed(_ sender: Any?) {
        actionHandler()
    }
}

private extension NSButton {
    func applyGitReviewComposerButtonStyle(primary: Bool) {
        bezelStyle = .rounded
        isBordered = true
        controlSize = .small
        focusRingType = .none
        font = .systemFont(ofSize: 12, weight: .medium)
        contentTintColor = primary
            ? CormacDesign.Color.composerPrimaryButtonForeground
            : CormacDesign.Color.composerButtonForeground
    }
}

@MainActor
private final class GitReviewSearchMatchView: NSView {
    init(match: GitReviewSearchMatch) {
        super.init(frame: .zero)
        setup(match: match)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(match: GitReviewSearchMatch) {
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(
            backgroundColor: CormacDesign.Color.diffFileBackground,
            cornerRadius: 6,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )
        let title = NSTextField.cormacLabel(match.filePath, style: .captionMedium)
        let subtitle = NSTextField.cormacLabel("\(match.source) \(match.lineNumber.map { ":\($0)" } ?? "")", style: .caption, color: .secondaryLabelColor)
        let text = NSTextField.cormacLabel(match.text.trimmingCharacters(in: .whitespaces), style: .monospaceCaption, color: .secondaryLabelColor)
        for label in [title, subtitle, text] {
            label.lineBreakMode = .byTruncatingMiddle
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 74),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 3),
            text.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            text.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            text.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 6),
            text.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
        ])
    }
}

@MainActor
private final class GitReviewCommentSummaryView: NSView {
    var onEdit: (() -> Void)?

    init(comment: GitReviewComment) {
        super.init(frame: .zero)
        setup(comment: comment)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onEdit?()
    }

    private func setup(comment: GitReviewComment) {
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(
            backgroundColor: CormacDesign.Color.diffCommentIndicator.withAlphaComponent(0.12),
            cornerRadius: 6,
            borderColor: CormacDesign.Color.diffCommentIndicator.withAlphaComponent(0.32),
            borderWidth: 1
        )
        let title = NSTextField.cormacLabel(comment.location.displayString, style: .captionMedium)
        let body = NSTextField.cormacLabel(comment.body, style: .caption, color: .secondaryLabelColor)
        body.maximumNumberOfLines = 3
        body.lineBreakMode = .byTruncatingTail
        for label in [title, body] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 68),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            body.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            body.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
            body.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
        ])
    }
}

private func lineKind(_ type: DiffLine.LineType) -> CormacDiffStyling.LineKind {
    switch type {
    case .added:
        return .added
    case .removed:
        return .removed
    case .context, .other:
        return .context
    }
}

private extension VikerColor {
    var nsColor: NSColor {
        NSColor(
            calibratedRed: CGFloat(red) / 255,
            green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255,
            alpha: 1
        )
    }
}
