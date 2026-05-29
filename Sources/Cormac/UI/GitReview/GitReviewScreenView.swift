import AppKit
import CormacDesignSystem
import CormacGitDiff
import Foundation
import VikerKit

@MainActor
final class GitReviewScreenView: NSView, NSTextFieldDelegate, NSSearchFieldDelegate {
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

    fileprivate enum DiffSource: Equatable {
        case worktree
        case staged
        case reference(String)

        var label: String {
            switch self {
            case .worktree: return "Unstaged"
            case .staged: return "Staged"
            case .reference(let title): return title
            }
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

    private let windowBar = NSView()
    private let titleLabel = NSTextField.cormacLabel("Git Review", style: .titleSmall)
    private let repositoryLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)
    private let commitButton = NSButton.cormacButton(title: "Commit", target: nil, action: nil, style: .toolbarCompact)
    private let pushButton = NSButton.cormacButton(title: "Push", target: nil, action: nil, style: .toolbarCompact)
    private let refreshButton = NSButton.cormacButton(title: "Refresh", target: nil, action: nil, style: .toolbarCompact)
    private let copyCommentsButton = NSButton.cormacButton(title: "Copy Comments", target: nil, action: nil, style: .toolbarCompact)
    private let vimButton = NSButton.cormacButton(title: "VIM", target: nil, action: nil, style: .toolbarCompact)
    private let closeButton = NSButton.cormacButton(title: "Done", target: nil, action: nil, style: .toolbarCompact)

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
    private let diffStackView = NSStackView()

    private let rightSidebar = NSView()
    private let rightBackground = CormacSidebarBackgroundView()
    private let rightTitleLabel = NSTextField.cormacLabel("Review", style: .captionMedium, color: CormacDesign.Color.sidebarSecondaryText)
    private let rightScrollView = NSScrollView()
    private let rightStackView = NSStackView()
    private var rightWidthConstraint: NSLayoutConstraint?

    private var loadTask: Task<Void, Never>?
    private var referenceTask: Task<Void, Never>?
    private var allFiles: [GitReviewFile] = []
    private var visibleFiles: [GitReviewFile] = []
    private var branches: [GitReviewReference] = []
    private var stashes: [GitReviewReference] = []
    private var commits: [GitReviewReference] = []
    private var selectedFilePaths = Set<String>()
    private var selectedReferenceID: String?
    private var referenceFiles: [DiffFile] = []
    private var comments: [DiffLocation: GitReviewComment] = [:]
    private var searchMatches: [GitReviewSearchMatch] = []
    private var contextLines: UInt64 = 3
    private var activeFilters = Set<ReviewFilter>()
    private var isTreeMode = false
    private var sidebarMode: SidebarMode = .files
    private var diffPresentationMode: DiffPresentationMode = .unified
    private var vimBindingsEnabled = false
    private var focusedRegion: GitReviewFocusRegion = .sidebar
    private var branchName = ""
    private var headRevision = ""

    init(repositoryURL: URL) {
        self.repositoryURL = repositoryURL.standardizedFileURL
        self.repository = GitRepository(rootURL: repositoryURL.standardizedFileURL)
        super.init(frame: .zero)
        setupViews()
        applyTheme()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if handleReviewKey(event) {
            return
        }
        super.keyDown(with: event)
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
        mainContainer.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        diffToolbar.layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        sidebarStackView.arrangedSubviews.forEach { $0.needsDisplay = true }
        rightStackView.arrangedSubviews.forEach { $0.needsDisplay = true }
    }

    func reload() {
        loadTask?.cancel()
        sidebarStatusLabel.stringValue = "Loading git status..."
        diffSummaryLabel.stringValue = ""
        let repository = repository
        let contextLines = contextLines
        loadTask = Task { [weak self] in
            do {
                let state = try await GitReviewLoadedState.load(repository: repository, contextLines: contextLines)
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

        addSubview(windowBar)
        addSubview(leftSidebar)
        addSubview(mainContainer)
        addSubview(rightSidebar)

        let rightWidth = rightSidebar.widthAnchor.constraint(equalToConstant: 0)
        rightWidthConstraint = rightWidth

        NSLayoutConstraint.activate([
            windowBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            windowBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            windowBar.topAnchor.constraint(equalTo: topAnchor),
            windowBar.heightAnchor.constraint(equalToConstant: 48),

            leftSidebar.leadingAnchor.constraint(equalTo: leadingAnchor),
            leftSidebar.topAnchor.constraint(equalTo: windowBar.bottomAnchor),
            leftSidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
            leftSidebar.widthAnchor.constraint(equalToConstant: 322),

            rightSidebar.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightSidebar.topAnchor.constraint(equalTo: windowBar.bottomAnchor),
            rightSidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
            rightWidth,

            mainContainer.leadingAnchor.constraint(equalTo: leftSidebar.trailingAnchor),
            mainContainer.trailingAnchor.constraint(equalTo: rightSidebar.leadingAnchor),
            mainContainer.topAnchor.constraint(equalTo: windowBar.bottomAnchor),
            mainContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func setupWindowBar() {
        windowBar.translatesAutoresizingMaskIntoConstraints = false
        windowBar.wantsLayer = true

        repositoryLabel.stringValue = repositoryURL.path
        repositoryLabel.lineBreakMode = .byTruncatingMiddle

        for button in [commitButton, pushButton, refreshButton, copyCommentsButton, vimButton, closeButton] {
            button.target = self
        }
        commitButton.action = #selector(commitPressed(_:))
        pushButton.action = #selector(pushPressed(_:))
        refreshButton.action = #selector(refreshPressed(_:))
        copyCommentsButton.action = #selector(copyCommentsPressed(_:))
        vimButton.action = #selector(toggleVimPressed(_:))
        closeButton.action = #selector(closePressed(_:))

        let titleStack = NSStackView(views: [titleLabel, repositoryLabel])
        titleStack.orientation = .vertical
        titleStack.spacing = 2
        titleStack.alignment = .leading

        let actionStack = NSStackView(views: [commitButton, pushButton, refreshButton, copyCommentsButton, vimButton, closeButton])
        actionStack.orientation = .horizontal
        actionStack.spacing = 8
        actionStack.alignment = .centerY

        titleStack.translatesAutoresizingMaskIntoConstraints = false
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        windowBar.addSubview(titleStack)
        windowBar.addSubview(actionStack)

        NSLayoutConstraint.activate([
            titleStack.leadingAnchor.constraint(equalTo: windowBar.leadingAnchor, constant: 14),
            titleStack.centerYAnchor.constraint(equalTo: windowBar.centerYAnchor),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: actionStack.leadingAnchor, constant: -20),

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
        CormacSidebarStyling.applyModeControl(treeModeControl)

        for button in [stagedFilterButton, unstagedFilterButton, newFilterButton, deletedFilterButton] {
            button.target = self
            button.setButtonType(.toggle)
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

        let filterStack = NSStackView(views: [treeModeControl, statusFilters, typeFilterField, fileSearchField])
        filterStack.orientation = .vertical
        filterStack.spacing = 8
        filterStack.alignment = .width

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

            typeFilterField.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),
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
        diffScrollView.drawsBackground = false
        mainContainer.addSubview(diffScrollView)

        diffStackView.orientation = .vertical
        diffStackView.alignment = .leading
        diffStackView.spacing = 12
        diffStackView.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 18, right: 14)
        diffStackView.translatesAutoresizingMaskIntoConstraints = false

        let document = GitReviewFlippedDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(diffStackView)
        diffScrollView.documentView = document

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
            diffScrollView.bottomAnchor.constraint(equalTo: mainContainer.bottomAnchor),

            diffStackView.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            diffStackView.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            diffStackView.topAnchor.constraint(equalTo: document.topAnchor),
            diffStackView.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            diffStackView.widthAnchor.constraint(greaterThanOrEqualTo: diffScrollView.contentView.widthAnchor),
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

    // MARK: - Loading

    private func applyLoadedState(_ state: GitReviewLoadedState) {
        branchName = state.branchName
        headRevision = state.headRevision
        titleLabel.stringValue = state.branchName.isEmpty ? "Git Review" : "Git Review: \(state.branchName)"
        repositoryLabel.stringValue = "\(repositoryURL.path)  •  \(state.fileStatuses.count) changed"

        allFiles = GitReviewFile.merge(
            statuses: state.fileStatuses,
            worktreeFiles: state.worktreeFiles,
            stagedFiles: state.stagedFiles
        )
        branches = state.branches
        stashes = state.stashes
        commits = state.commits

        let paths = Set(allFiles.map(\.path))
        selectedFilePaths = selectedFilePaths.intersection(paths)
        if selectedFilePaths.isEmpty, let first = allFiles.first?.path {
            selectedFilePaths.insert(first)
        }

        applyFileFilters()
        renderSidebar()
        renderDiff()
    }

    private func showError(_ message: String) {
        sidebarStatusLabel.stringValue = message
        clearStack(sidebarStackView)
        clearStack(diffStackView)
        diffStackView.addArrangedSubview(messageLabel(message))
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
            if !activeFilters.isEmpty {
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
        let isFileMode = sidebarMode == .files
        treeModeControl.isHidden = !isFileMode
        stagedFilterButton.isHidden = !isFileMode
        unstagedFilterButton.isHidden = !isFileMode
        newFilterButton.isHidden = !isFileMode
        deletedFilterButton.isHidden = !isFileMode
        typeFilterField.isHidden = !isFileMode
        fileSearchField.isHidden = !isFileMode
    }

    private func renderFileSidebar() {
        sidebarStatusLabel.stringValue = "\(visibleFiles.count) of \(allFiles.count) files"
        guard !visibleFiles.isEmpty else {
            sidebarStackView.addArrangedSubview(messageLabel(allFiles.isEmpty ? "No working tree changes." : "No files match the current filters."))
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
                sidebarStackView.addArrangedSubview(view)
            case .file(let file, let depth):
                let view = GitReviewFileRowView(file: file, depth: depth)
                view.isSelected = selectedFilePaths.contains(file.path)
                view.onSelect = { [weak self] event in
                    self?.selectFile(file.path, event: event)
                }
                view.onStageToggle = { [weak self] in
                    self?.toggleStage(file)
                }
                view.onContextMenu = { [weak self, weak view] point in
                    guard let view else { return }
                    self?.showFileContextMenu(file, in: view, at: point)
                }
                sidebarStackView.addArrangedSubview(view)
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
            sidebarStackView.addArrangedSubview(row)
        }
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
        clearStack(diffStackView)

        let groups = currentDiffGroups()
        guard !groups.isEmpty else {
            diffSummaryLabel.stringValue = "No diff selected"
            diffStackView.addArrangedSubview(messageLabel("Select files, a stash, a branch, or a commit to review."))
            updateSearchMatches(groups: [])
            return
        }

        let fileCount = Set(groups.map(\.file.pathForGit)).count
        let hunkCount = groups.reduce(0) { $0 + $1.file.hunks.count }
        let additions = groups.reduce(0) { $0 + $1.file.addedLineCount }
        let deletions = groups.reduce(0) { $0 + $1.file.removedLineCount }
        diffSummaryLabel.stringValue = "\(fileCount) file\(fileCount == 1 ? "" : "s"), \(hunkCount) hunk\(hunkCount == 1 ? "" : "s"), +\(additions) -\(deletions)"

        for group in groups {
            diffStackView.addArrangedSubview(makeFileDiffView(group))
        }

        updateSearchMatches(groups: groups)
    }

    private func currentDiffGroups() -> [GitReviewDiffGroup] {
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

    private func makeFileDiffView(_ group: GitReviewDiffGroup) -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0
        outer.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileContainerStyle(outer)

        let header = makeFileHeader(group)
        outer.addArrangedSubview(header)

        if group.file.isBinary {
            outer.addArrangedSubview(messageLabel("Binary file not shown."))
        } else if group.file.hunks.isEmpty {
            outer.addArrangedSubview(messageLabel("No text hunks to show."))
        } else {
            for (hunkIndex, hunk) in group.file.hunks.enumerated() {
                outer.addArrangedSubview(makeHunkView(group: group, hunk: hunk, hunkIndex: hunkIndex))
            }
        }

        NSLayoutConstraint.activate([
            outer.widthAnchor.constraint(greaterThanOrEqualToConstant: 760),
        ])
        return outer
    }

    private func makeFileHeader(_ group: GitReviewDiffGroup) -> NSView {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileHeaderStyle(header)

        let title = NSTextField.cormacLabel(group.file.displayName, style: .captionMedium)
        title.lineBreakMode = .byTruncatingMiddle

        let source = badgeLabel(group.source.label, color: group.source == .staged ? .systemGreen : .secondaryLabelColor)
        let stats = badgeLabel("+\(group.file.addedLineCount) -\(group.file.removedLineCount)", color: .secondaryLabelColor)
        let comment = actionButton("Comment", action: #selector(commentFilePressed(_:)), payload: group)

        var views: [NSView] = [title, source, stats, comment]
        if sidebarMode == .files {
            switch group.source {
            case .staged:
                views.append(actionButton("Unstage File", action: #selector(unstageFilePressed(_:)), payload: group))
            case .worktree:
                views.append(actionButton("Stage File", action: #selector(stageFilePressed(_:)), payload: group))
                views.append(actionButton("Discard File", action: #selector(discardFilePressed(_:)), payload: group))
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
            header.widthAnchor.constraint(greaterThanOrEqualToConstant: 760),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        return header
    }

    private func makeHunkView(group: GitReviewDiffGroup, hunk: DiffHunk, hunkIndex: Int) -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyHunkHeaderStyle(header)

        let contextBefore = actionButton("More Context", action: #selector(moreContextPressed(_:)), payload: nil)
        let title = NSTextField.cormacLabel(hunk.header, style: .monospaceCaptionMedium, color: .secondaryLabelColor)
        title.lineBreakMode = .byTruncatingMiddle
        let comment = actionButton("Comment", action: #selector(commentHunkPressed(_:)), payload: GitReviewHunkPayload(group: group, hunk: hunk, hunkIndex: hunkIndex))

        var actions: [NSView] = [contextBefore, title, comment]
        if sidebarMode == .files {
            let payload = GitReviewHunkPayload(group: group, hunk: hunk, hunkIndex: hunkIndex)
            switch group.source {
            case .worktree:
                actions.append(actionButton("Stage", action: #selector(stageHunkPressed(_:)), payload: payload))
                actions.append(actionButton("Drop", action: #selector(dropHunkPressed(_:)), payload: payload))
            case .staged:
                actions.append(actionButton("Unstage", action: #selector(unstageHunkPressed(_:)), payload: payload))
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
        outer.addArrangedSubview(header)

        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffHunkHeaderHeight),
            header.widthAnchor.constraint(greaterThanOrEqualToConstant: 760),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        if let comment = comments[location(file: group.file, hunk: hunk, line: nil)] {
            outer.addArrangedSubview(makeCommentBubble(comment))
        }

        for (lineIndex, line) in hunk.lines.enumerated() {
            outer.addArrangedSubview(makeLineView(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex))
            if let comment = comments[location(file: group.file, hunk: hunk, line: line)] {
                outer.addArrangedSubview(makeCommentBubble(comment))
            }
        }

        let contextAfter = actionButton("More Context", action: #selector(moreContextPressed(_:)), payload: nil)
        let contextRow = paddedRow(contextAfter)
        outer.addArrangedSubview(contextRow)

        return outer
    }

    private func makeLineView(
        group: GitReviewDiffGroup,
        hunk: DiffHunk,
        hunkIndex: Int,
        line: DiffLine,
        lineIndex: Int
    ) -> NSView {
        let payload = GitReviewLinePayload(group: group, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex)
        switch diffPresentationMode {
        case .unified:
            return GitReviewUnifiedLineView(
                line: line,
                hasComment: comments[location(file: group.file, hunk: hunk, line: line)] != nil,
                onComment: { [weak self] in self?.editComment(payload: payload) },
                onEdit: { [weak self] in self?.editLine(payload: payload) }
            )
        case .split:
            return GitReviewSplitLineView(
                line: line,
                hasComment: comments[location(file: group.file, hunk: hunk, line: line)] != nil,
                onComment: { [weak self] in self?.editComment(payload: payload) },
                onEdit: { [weak self] in self?.editLine(payload: payload) }
            )
        }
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
        clearStack(rightStackView)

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
                    self?.editComment(location: comment.location, snippet: comment.snippet)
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
    }

    // MARK: - Actions

    @objc private func commitPressed(_ sender: Any?) {
        onCommit?()
    }

    @objc private func pushPressed(_ sender: Any?) {
        onPush?()
    }

    @objc private func refreshPressed(_ sender: Any?) {
        reload()
    }

    @objc private func copyCommentsPressed(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(makeCommentsPrompt(), forType: .string)
        diffSummaryLabel.stringValue = "Copied \(comments.count) review comment\(comments.count == 1 ? "" : "s")"
    }

    @objc private func toggleVimPressed(_ sender: Any?) {
        vimBindingsEnabled.toggle()
        vimButton.contentTintColor = vimBindingsEnabled ? CormacDesign.Color.sidebarControlActive : CormacDesign.Color.sidebarControlInactive
        window?.makeFirstResponder(self)
    }

    @objc private func closePressed(_ sender: Any?) {
        onClose?()
    }

    @objc private func sidebarModeChanged(_ sender: NSSegmentedControl) {
        sidebarMode = SidebarMode(rawValue: sender.selectedSegment) ?? .files
        selectedReferenceID = nil
        referenceFiles = []
        renderSidebar()
        renderDiff()
    }

    @objc private func treeModeChanged(_ sender: NSSegmentedControl) {
        isTreeMode = sender.selectedSegment == 1
        renderSidebar()
    }

    @objc private func diffModeChanged(_ sender: NSSegmentedControl) {
        diffPresentationMode = DiffPresentationMode(rawValue: sender.selectedSegment) ?? .unified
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

    @objc private func commentFilePressed(_ sender: GitReviewPayloadButton) {
        guard let group = sender.payload as? GitReviewDiffGroup else { return }
        let location = DiffLocation(filePath: group.file.pathForGit, hunkHeader: "file", oldLine: nil, newLine: nil, kind: "file")
        editComment(location: location, snippet: group.file.displayName)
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
            let patch = GitDiffPatchBuilder.patch(for: payload.group.file, hunk: payload.hunk)
            self.runOperation("Dropping hunk") {
                try await self.repository.dropPatch(patch)
            }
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
        focusedRegion = .sidebar
        renderSidebar()
        loadReferenceDiff(reference)
    }

    private func loadReferenceDiff(_ reference: GitReviewReference) {
        referenceTask?.cancel()
        clearStack(diffStackView)
        diffStackView.addArrangedSubview(messageLabel("Loading \(reference.title)..."))
        let repositoryURL = repositoryURL
        let contextLines = contextLines
        referenceTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                GitReviewGitCommand.diff(reference: reference, repositoryURL: repositoryURL, contextLines: contextLines)
            }.value
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                if result.succeeded {
                    self.referenceFiles = DiffParser.parse(result.output)
                    self.renderDiff()
                } else {
                    self.referenceFiles = []
                    self.showError(result.output)
                }
            }
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if obj.object as? NSTextField === fileSearchField || obj.object as? NSTextField === typeFilterField {
            applyFileFilters()
            renderSidebar()
            renderDiff()
        } else if obj.object as? NSTextField === diffSearchField {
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

    // MARK: - Comments & Editing

    private func editComment(payload: GitReviewHunkPayload) {
        let snippet = payload.hunk.rawLines.joined(separator: "\n")
        editComment(location: location(file: payload.group.file, hunk: payload.hunk, line: nil), snippet: snippet)
    }

    private func editComment(payload: GitReviewLinePayload) {
        editComment(location: location(file: payload.group.file, hunk: payload.hunk, line: payload.line), snippet: surroundingSnippet(payload: payload))
    }

    private func editComment(location: DiffLocation, snippet: String) {
        let alert = NSAlert()
        alert.messageText = "Review Comment"
        alert.informativeText = location.displayString
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 460, height: 26))
        input.stringValue = comments[location]?.body ?? ""
        alert.accessoryView = input

        let apply: (NSApplication.ModalResponse) -> Void = { response in
            switch response {
            case .alertFirstButtonReturn:
                let body = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if body.isEmpty {
                    self.comments.removeValue(forKey: location)
                } else {
                    self.comments[location] = GitReviewComment(location: location, body: body, snippet: snippet)
                }
                self.renderDiff()
            case .alertSecondButtonReturn:
                self.comments.removeValue(forKey: location)
                self.renderDiff()
            default:
                break
            }
        }

        if let window {
            alert.beginSheetModal(for: window) { response in
                MainActor.assumeIsolated { apply(response) }
            }
        } else {
            apply(alert.runModal())
        }
    }

    private func editLine(payload: GitReviewLinePayload) {
        guard payload.group.source == .worktree || payload.group.source == .staged,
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

        let alert = NSAlert()
        alert.messageText = "Edit Line \(lineNumber)"
        alert.informativeText = payload.group.file.pathForGit
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 560, height: 26))
        input.stringValue = payload.line.content
        alert.accessoryView = input

        let save: () -> Void = {
            do {
                var text = try String(contentsOf: fileURL, encoding: .utf8)
                let hadTrailingNewline = text.hasSuffix("\n")
                var lines = text.components(separatedBy: "\n")
                if hadTrailingNewline { lines.removeLast() }
                let index = lineNumber - 1
                guard lines.indices.contains(index) else { throw CocoaError(.fileReadCorruptFile) }
                lines[index] = input.stringValue
                text = lines.joined(separator: "\n") + (hadTrailingNewline ? "\n" : "")
                try text.write(to: fileURL, atomically: true, encoding: .utf8)
                self.reload()
            } catch {
                self.diffSummaryLabel.stringValue = error.localizedDescription
            }
        }

        if let window {
            alert.beginSheetModal(for: window) { response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated { save() }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            save()
        }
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
        editComment(location: comment.location, snippet: comment.snippet)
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
        guard vimBindingsEnabled,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            return false
        }

        switch event.keyCode {
        case 53:
            if focusedRegion == .diff {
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
            focusedRegion = .diff
            return true
        case "j":
            moveSelection(by: 1)
            return true
        case "k":
            moveSelection(by: -1)
            return true
        case "s", " ":
            if let file = selectedPrimaryFile() {
                toggleStage(file)
            }
            return true
        case "u":
            if let file = selectedPrimaryFile(), file.isStaged {
                runOperation("Unstaging \(file.path)") { try await self.repository.unstageFile(file.path) }
            }
            return true
        case "c":
            if let group = currentDiffGroups().first {
                let location = DiffLocation(filePath: group.file.pathForGit, hunkHeader: "file", oldLine: nil, newLine: nil, kind: "file")
                editComment(location: location, snippet: group.file.displayName)
            }
            return true
        case "y":
            copyCommentsPressed(nil)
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

    private func moveSelection(by delta: Int) {
        guard sidebarMode == .files, !visibleFiles.isEmpty else { return }
        let currentPath = selectedPrimaryFile()?.path
        let currentIndex = currentPath.flatMap { path in visibleFiles.firstIndex { $0.path == path } } ?? 0
        let nextIndex = min(max(currentIndex + delta, 0), visibleFiles.count - 1)
        selectedFilePaths = [visibleFiles[nextIndex].path]
        renderSidebar()
        renderDiff()
    }

    private func selectedPrimaryFile() -> GitReviewFile? {
        let path = selectedFilePaths.sorted().first
        return path.flatMap { selectedPath in allFiles.first { $0.path == selectedPath } }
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

    private func actionButton(_ title: String, action: Selector, payload: Any?) -> GitReviewPayloadButton {
        let button = GitReviewPayloadButton(title: title, target: self, action: action)
        button.payload = payload
        button.applyCormacButtonStyle(.toolbarCompact)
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

    private func location(file: DiffFile, hunk: DiffHunk, line: DiffLine?) -> DiffLocation {
        DiffLocation(
            filePath: file.pathForGit,
            hunkHeader: hunk.header,
            oldLine: line?.oldLineNumber,
            newLine: line?.newLineNumber,
            kind: line?.prefix ?? "hunk"
        )
    }
}

private enum GitReviewFocusRegion {
    case sidebar
    case diff
}

@MainActor
private final class GitReviewFlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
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

private struct GitReviewComment: Hashable {
    let location: DiffLocation
    let body: String
    let snippet: String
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
        return "M"
    }

    var statusColor: NSColor {
        if status?.conflicted == true { return .systemOrange }
        if isNew { return CormacDesign.Color.diffAddedLineForeground }
        if isDeleted { return CormacDesign.Color.diffRemovedLineForeground }
        if isStaged { return .systemGreen }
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
    let fileStatuses: [VikerGitFileStatus]
    let worktreeFiles: [DiffFile]
    let stagedFiles: [DiffFile]
    let branches: [GitReviewReference]
    let stashes: [GitReviewReference]
    let commits: [GitReviewReference]

    static func load(repository: GitRepository, contextLines: UInt64) async throws -> GitReviewLoadedState {
        async let statusValue = repository.status()
        async let worktreeDiff = repository.diff(mode: .worktree, contextLines: contextLines)
        async let stagedDiff = repository.diff(mode: .staged, contextLines: contextLines)
        async let commitsValue = GitReviewGitCommand.commits(repositoryURL: repository.rootURL)

        let status = try await statusValue
        let worktree = try await worktreeDiff
        let staged = try await stagedDiff
        let commits = await commitsValue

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
            fileStatuses: status.files,
            worktreeFiles: DiffFile.files(from: worktree),
            stagedFiles: DiffFile.files(from: staged),
            branches: branchReferences,
            stashes: stashReferences,
            commits: commits
        )
    }
}

private struct GitReviewGitCommandResult: Sendable {
    let terminationStatus: Int32
    let output: String
    var succeeded: Bool { terminationStatus == 0 }
}

private enum GitReviewGitCommand {
    static func commits(repositoryURL: URL) async -> [GitReviewReference] {
        await Task.detached(priority: .utility) {
            let result = run(["log", "--oneline", "--decorate", "-n", "60"], in: repositoryURL)
            guard result.succeeded else { return [] }
            return result.output
                .split(separator: "\n", omittingEmptySubsequences: true)
                .compactMap { rawLine -> GitReviewReference? in
                    let line = String(rawLine)
                    guard let space = line.firstIndex(of: " ") else { return nil }
                    let oid = String(line[..<space])
                    let message = String(line[line.index(after: space)...])
                    return GitReviewReference(id: "commit:\(oid)", kind: .commit(oid), title: oid, subtitle: message)
                }
        }.value
    }

    static func diff(reference: GitReviewReference, repositoryURL: URL, contextLines: UInt64) -> GitReviewGitCommandResult {
        let unified = "--unified=\(contextLines)"
        switch reference.kind {
        case .branch:
            let name = reference.title.replacingOccurrences(of: " (current)", with: "")
            return run(["diff", "--find-renames", unified, "HEAD...\(name)"], in: repositoryURL)
        case .stash(let index):
            return run(["stash", "show", "-p", "--find-renames", unified, "stash@{\(index)}"], in: repositoryURL)
        case .commit(let oid):
            return run(["show", "--format=", "--find-renames", unified, oid], in: repositoryURL)
        }
    }

    static func run(_ arguments: [String], in directory: URL) -> GitReviewGitCommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + arguments
        process.currentDirectoryURL = directory

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return GitReviewGitCommandResult(terminationStatus: 1, output: error.localizedDescription)
        }

        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let error = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let data = output + error
        return GitReviewGitCommandResult(
            terminationStatus: process.terminationStatus,
            output: String(data: data, encoding: .utf8) ?? ""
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

    var isSelected: Bool = false {
        didSet { updateSelection() }
    }

    init(file: GitReviewFile, depth: Int) {
        self.file = file
        self.depth = depth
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

            statusLabel.trailingAnchor.constraint(equalTo: stageButton.leadingAnchor, constant: -6),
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
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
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
    init(line: DiffLine, hasComment: Bool, onComment: @escaping () -> Void, onEdit: @escaping () -> Void) {
        super.init(frame: .zero)
        setup(line: line, hasComment: hasComment, onComment: onComment, onEdit: onEdit)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(line: DiffLine, hasComment: Bool, onComment: @escaping () -> Void, onEdit: @escaping () -> Void) {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.backgroundColor = CormacDiffStyling.backgroundColor(for: lineKind(line.type)).cgColor

        let oldNumber = CormacDiffStyling.lineNumberLabel(line.oldLineNumber)
        let newNumber = CormacDiffStyling.lineNumberLabel(line.newLineNumber)
        let prefix = NSTextField.cormacLabel(line.prefix, style: .monospaceBody, color: CormacDiffStyling.textColor(for: lineKind(line.type)))
        let code = NSTextField.cormacLabel(line.content, style: .monospaceBody, color: CormacDiffStyling.textColor(for: lineKind(line.type)))
        code.lineBreakMode = .byClipping
        let comment = GitReviewInlineButton(symbolName: hasComment ? "text.bubble.fill" : "text.bubble", actionHandler: onComment)
        let edit = GitReviewInlineButton(symbolName: "pencil", actionHandler: onEdit)
        edit.isHidden = line.newLineNumber == nil || line.type == .removed

        for view in [oldNumber, newNumber, prefix, code, comment, edit] {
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
            code.trailingAnchor.constraint(lessThanOrEqualTo: comment.leadingAnchor, constant: -8),
            code.centerYAnchor.constraint(equalTo: centerYAnchor),
            comment.trailingAnchor.constraint(equalTo: edit.leadingAnchor, constant: -4),
            comment.centerYAnchor.constraint(equalTo: centerYAnchor),
            edit.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            edit.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}

@MainActor
private final class GitReviewSplitLineView: NSView {
    init(line: DiffLine, hasComment: Bool, onComment: @escaping () -> Void, onEdit: @escaping () -> Void) {
        super.init(frame: .zero)
        setup(line: line, hasComment: hasComment, onComment: onComment, onEdit: onEdit)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(line: DiffLine, hasComment: Bool, onComment: @escaping () -> Void, onEdit: @escaping () -> Void) {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        let left = splitHalf(line: line, side: .old)
        let right = splitHalf(line: line, side: .new)
        let comment = GitReviewInlineButton(symbolName: hasComment ? "text.bubble.fill" : "text.bubble", actionHandler: onComment)
        let edit = GitReviewInlineButton(symbolName: "pencil", actionHandler: onEdit)
        edit.isHidden = line.newLineNumber == nil || line.type == .removed

        for view in [left, right, comment, edit] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 920),
            left.leadingAnchor.constraint(equalTo: leadingAnchor),
            left.topAnchor.constraint(equalTo: topAnchor),
            left.bottomAnchor.constraint(equalTo: bottomAnchor),
            right.leadingAnchor.constraint(equalTo: left.trailingAnchor),
            right.topAnchor.constraint(equalTo: topAnchor),
            right.bottomAnchor.constraint(equalTo: bottomAnchor),
            right.widthAnchor.constraint(equalTo: left.widthAnchor),
            comment.leadingAnchor.constraint(equalTo: right.trailingAnchor, constant: 8),
            comment.centerYAnchor.constraint(equalTo: centerYAnchor),
            edit.leadingAnchor.constraint(equalTo: comment.trailingAnchor, constant: 4),
            edit.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            edit.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private enum Side {
        case old
        case new
    }

    private func splitHalf(line: DiffLine, side: Side) -> NSView {
        let container = NSView()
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
        container.applyCormacLayer(backgroundColor: CormacDiffStyling.backgroundColor(for: kind))

        let number = CormacDiffStyling.lineNumberLabel(side == .old ? line.oldLineNumber : line.newLineNumber)
        let prefix = NSTextField.cormacLabel(showsContent ? line.prefix : "", style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        let code = NSTextField.cormacLabel(showsContent ? line.content : "", style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        code.lineBreakMode = .byClipping

        for view in [number, prefix, code] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }

        NSLayoutConstraint.activate([
            number.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            number.topAnchor.constraint(equalTo: container.topAnchor),
            number.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            number.widthAnchor.constraint(equalToConstant: 44),
            prefix.leadingAnchor.constraint(equalTo: number.trailingAnchor, constant: 8),
            prefix.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            prefix.widthAnchor.constraint(equalToConstant: 16),
            code.leadingAnchor.constraint(equalTo: prefix.trailingAnchor, constant: 4),
            code.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            code.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }
}

@MainActor
private final class GitReviewInlineButton: NSButton {
    private let actionHandler: () -> Void

    init(symbolName: String, actionHandler: @escaping () -> Void) {
        self.actionHandler = actionHandler
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        bezelStyle = .inline
        isBordered = false
        contentTintColor = CormacDesign.Color.sidebarControlInactive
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
