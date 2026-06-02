import AppKit
import CormacDesignSystem
import CormacVimBindings
import Foundation
import VikerKit

@MainActor
public protocol GitDiffViewDelegate: AnyObject {
    func gitDiffViewDidRequestFocus(_ view: GitDiffView)
}

public final class GitDiffView: NSView, NSTextFieldDelegate {
    public weak var delegate: GitDiffViewDelegate?

    private enum LayoutMode {
        case single
        case split
    }

    private enum FocusedPane {
        case fileList
        case diff
    }

    private enum DiffNavigationMode {
        case hunk
        case line
    }

    private let repository: GitRepository
    private let toolbar = CormacToolbarView()
    private let repositoryLabel = NSTextField(labelWithString: "")
    private let filenameField = GitDiffQuickFilterField()
    private let folderField = NSTextField()
    private let extensionsField = NSTextField()
    private let treeToggleButton = NSButton(title: "Tree", target: nil, action: nil)
    private let refreshButton = NSButton(title: "Refresh", target: nil, action: nil)
    private let copyPromptButton = NSButton(title: "Copy to Prompt", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")

    private let bodyContainer = NSView()
    private let filePanel = NSView()
    private let fileScrollView = NSScrollView()
    private let fileStackView = NSStackView()
    private let diffPanel = NSView()
    private let diffHeader = NSView()
    private let diffScrollView = NSScrollView()
    private let diffStackView = NSStackView()
    private let splitDivider = NSView()
    private let backButton = NSButton(title: "Back", target: nil, action: nil)

    private var allFiles: [DiffFile] = []
    private var displayedFiles: [DiffFile] = []
    private var comments: [DiffLocation: String] = [:]
    private var isLoading = false
    private var branchName: String?
    private var headRevision: String?
    private var selectedFileIndex = 0
    private var selectedDiffItem: DiffSelectionItem?
    private var selectedHunkNavigationIndex = 0
    private var selectedLineNavigationIndex = 0
    private var hunkSelectionItems: [DiffSelectionItem] = []
    private var lineSelectionItems: [DiffSelectionItem] = []
    private var fileRowViews: [Int: GitDiffFileRowView] = [:]
    private var diffSelectionViews: [String: NSView] = [:]
    private var focusedPane: FocusedPane = .fileList
    private var diffNavigationMode: DiffNavigationMode = .hunk
    private var layoutMode: LayoutMode = .single
    private var bodyConstraints: [NSLayoutConstraint] = []
    private var isTreeMode = false

    public init(repositoryURL: URL) {
        self.repository = GitRepository(rootURL: repositoryURL)
        super.init(frame: .zero)
        setupViews()
        reload()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var acceptsFirstResponder: Bool {
        true
    }

    public override func mouseDown(with event: NSEvent) {
        delegate?.gitDiffViewDidRequestFocus(self)
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if handleDirectKey(event) {
            return
        }
        super.keyDown(with: event)
    }

    public override func layout() {
        super.layout()
        updateResponsiveLayoutIfNeeded()
    }

    public func reload() {
        guard !isLoading else { return }
        isLoading = true
        setStatus("Loading diff...")
        Task {
            do {
                let diff = try await repository.diff()
                let files = DiffFile.files(from: diff)
                await MainActor.run {
                    self.isLoading = false
                    self.branchName = diff.branch
                    self.headRevision = diff.head
                    self.updateRepositoryLabel()
                    self.allFiles = files
                    self.applyFilters()
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.setStatus(error.localizedDescription)
                }
            }
        }
    }

    public var canActOnSelection: Bool {
        selectedActionItem != nil
    }

    public func copyPromptSummary() {
        copyPromptPressed(nil)
    }

    public func stageSelection() {
        _ = stageSelectedItem()
    }

    public func stashSelection() {
        _ = stashSelectedItem()
    }

    public func discardSelection() {
        _ = deleteSelectedItem()
    }

    public func commentSelection() {
        _ = commentSelectedItem()
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard notification.object as? NSTextField === filenameField else { return }
        applyFilters()
    }

    // MARK: - Setup

    private func setupViews() {
        applyCormacLayer(backgroundColor: CormacDesign.Color.stripBackground)
        autoresizingMask = [.width, .height]

        addSubview(toolbar)
        addSubview(bodyContainer)

        updateRepositoryLabel()
        repositoryLabel.applyCormacLabelStyle(.captionMedium)
        repositoryLabel.textColor = .secondaryLabelColor
        repositoryLabel.lineBreakMode = .byTruncatingMiddle

        configureField(filenameField, placeholder: "File filter /")
        configureField(folderField, placeholder: "Folder filter")
        configureField(extensionsField, placeholder: "Types: swift,md")
        filenameField.delegate = self
        filenameField.target = self
        filenameField.action = #selector(filenameFilterCommitted)
        filenameField.onCommit = { [weak self] in
            self?.filenameFilterCommitted(nil)
        }
        filenameField.onCancel = { [weak self] in
            self?.focusFileList()
        }
        folderField.target = self
        folderField.action = #selector(filtersChanged)
        extensionsField.target = self
        extensionsField.action = #selector(filtersChanged)

        treeToggleButton.setButtonType(.toggle)
        treeToggleButton.target = self
        treeToggleButton.action = #selector(treeTogglePressed)
        treeToggleButton.applyCormacButtonStyle(.toolbarCompact)
        refreshButton.target = self
        refreshButton.action = #selector(refreshPressed)
        refreshButton.applyCormacButtonStyle(.toolbarCompact)
        copyPromptButton.target = self
        copyPromptButton.action = #selector(copyPromptPressed)
        copyPromptButton.applyCormacButtonStyle(.toolbarCompact)

        statusLabel.applyCormacLabelStyle(.caption)
        statusLabel.textColor = .tertiaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let filterStack = NSStackView(views: [
            filenameField,
            folderField,
            extensionsField,
            treeToggleButton,
            refreshButton,
            copyPromptButton,
        ])
        filterStack.orientation = .horizontal
        filterStack.spacing = 8
        filterStack.alignment = .centerY
        filterStack.distribution = .fill
        filterStack.translatesAutoresizingMaskIntoConstraints = false

        let toolbarStack = NSStackView(views: [repositoryLabel, filterStack, statusLabel])
        toolbarStack.orientation = .vertical
        toolbarStack.spacing = 6
        toolbarStack.alignment = .leading
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarStack)

        bodyContainer.translatesAutoresizingMaskIntoConstraints = false
        filePanel.translatesAutoresizingMaskIntoConstraints = false
        diffPanel.translatesAutoresizingMaskIntoConstraints = false
        splitDivider.translatesAutoresizingMaskIntoConstraints = false
        splitDivider.wantsLayer = true
        splitDivider.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
        bodyContainer.addSubview(filePanel)
        bodyContainer.addSubview(diffPanel)
        bodyContainer.addSubview(splitDivider)

        configureFilePanel()
        configureDiffPanel()
        installBodyConstraints(for: .single)

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 82),

            toolbarStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolbarStack.trailingAnchor.constraint(lessThanOrEqualTo: toolbar.trailingAnchor, constant: -10),
            toolbarStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            filenameField.widthAnchor.constraint(equalToConstant: 190),
            folderField.widthAnchor.constraint(equalToConstant: 150),
            extensionsField.widthAnchor.constraint(equalToConstant: 125),

            bodyContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            bodyContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            bodyContainer.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            bodyContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func configureFilePanel() {
        fileScrollView.translatesAutoresizingMaskIntoConstraints = false
        fileScrollView.hasVerticalScroller = true
        fileScrollView.hasHorizontalScroller = false
        fileScrollView.drawsBackground = false
        filePanel.addSubview(fileScrollView)

        fileStackView.orientation = .vertical
        fileStackView.alignment = .width
        fileStackView.distribution = .fill
        fileStackView.spacing = 2
        fileStackView.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 12, right: 8)
        fileStackView.translatesAutoresizingMaskIntoConstraints = false

        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(fileStackView)
        fileScrollView.documentView = document

        NSLayoutConstraint.activate([
            fileScrollView.leadingAnchor.constraint(equalTo: filePanel.leadingAnchor),
            fileScrollView.trailingAnchor.constraint(equalTo: filePanel.trailingAnchor),
            fileScrollView.topAnchor.constraint(equalTo: filePanel.topAnchor),
            fileScrollView.bottomAnchor.constraint(equalTo: filePanel.bottomAnchor),

            fileStackView.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            fileStackView.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            fileStackView.topAnchor.constraint(equalTo: document.topAnchor),
            fileStackView.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            fileStackView.widthAnchor.constraint(equalTo: fileScrollView.contentView.widthAnchor),
        ])
    }

    private func configureDiffPanel() {
        diffHeader.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileHeaderStyle(diffHeader)
        diffPanel.addSubview(diffHeader)

        diffScrollView.translatesAutoresizingMaskIntoConstraints = false
        diffScrollView.hasVerticalScroller = true
        diffScrollView.hasHorizontalScroller = true
        diffScrollView.drawsBackground = false
        diffPanel.addSubview(diffScrollView)

        diffStackView.orientation = .vertical
        diffStackView.alignment = .leading
        diffStackView.distribution = .fill
        diffStackView.spacing = 0
        diffStackView.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 18, right: 12)
        diffStackView.translatesAutoresizingMaskIntoConstraints = false

        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(diffStackView)
        diffScrollView.documentView = document

        backButton.target = self
        backButton.action = #selector(backPressed)
        backButton.applyCormacButtonStyle(.toolbarCompact)

        NSLayoutConstraint.activate([
            diffHeader.leadingAnchor.constraint(equalTo: diffPanel.leadingAnchor),
            diffHeader.trailingAnchor.constraint(equalTo: diffPanel.trailingAnchor),
            diffHeader.topAnchor.constraint(equalTo: diffPanel.topAnchor),
            diffHeader.heightAnchor.constraint(equalToConstant: 46),

            diffScrollView.leadingAnchor.constraint(equalTo: diffPanel.leadingAnchor),
            diffScrollView.trailingAnchor.constraint(equalTo: diffPanel.trailingAnchor),
            diffScrollView.topAnchor.constraint(equalTo: diffHeader.bottomAnchor),
            diffScrollView.bottomAnchor.constraint(equalTo: diffPanel.bottomAnchor),

            diffStackView.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            diffStackView.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            diffStackView.topAnchor.constraint(equalTo: document.topAnchor),
            diffStackView.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            diffStackView.widthAnchor.constraint(greaterThanOrEqualTo: diffScrollView.contentView.widthAnchor),
        ])
    }

    private func configureField(_ field: NSTextField, placeholder: String) {
        field.applyCormacLabelStyle(.caption)
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
    }

    // MARK: - Layout

    private func updateResponsiveLayoutIfNeeded() {
        let nextMode: LayoutMode = bounds.width >= 1000 ? .split : .single
        if nextMode != layoutMode {
            installBodyConstraints(for: nextMode)
        }
        updatePanelVisibility()
    }

    private func installBodyConstraints(for mode: LayoutMode) {
        NSLayoutConstraint.deactivate(bodyConstraints)
        layoutMode = mode

        switch mode {
        case .single:
            bodyConstraints = [
                filePanel.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor),
                filePanel.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor),
                filePanel.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
                filePanel.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
                diffPanel.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor),
                diffPanel.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor),
                diffPanel.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
                diffPanel.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
            ]
        case .split:
            bodyConstraints = [
                filePanel.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor),
                filePanel.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
                filePanel.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
                filePanel.widthAnchor.constraint(equalToConstant: 320),
                splitDivider.leadingAnchor.constraint(equalTo: filePanel.trailingAnchor),
                splitDivider.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
                splitDivider.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
                splitDivider.widthAnchor.constraint(equalToConstant: 1),
                diffPanel.leadingAnchor.constraint(equalTo: splitDivider.trailingAnchor),
                diffPanel.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor),
                diffPanel.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
                diffPanel.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
            ]
        }

        NSLayoutConstraint.activate(bodyConstraints)
        updatePanelVisibility()
    }

    private func updatePanelVisibility() {
        let split = layoutMode == .split
        splitDivider.isHidden = !split
        filePanel.isHidden = !split && focusedPane == .diff
        diffPanel.isHidden = !split && focusedPane == .fileList
    }

    // MARK: - Filtering & Rendering

    private func applyFilters() {
        let previousPath = selectedFile?.pathForGit
        let filename = filenameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = folderField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let extensions = Set(extensionsField.stringValue
            .split { $0 == "," || $0 == " " || $0 == ";" }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty })

        displayedFiles = allFiles.filter { file in
            let path = file.pathForGit
            if !filename.isEmpty {
                let lastComponent = URL(fileURLWithPath: path).lastPathComponent
                if path.range(of: filename, options: [.caseInsensitive, .diacriticInsensitive]) == nil,
                   lastComponent.range(of: filename, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
                    return false
                }
            }
            if !folder.isEmpty, path != folder, !path.hasPrefix(folder + "/") {
                return false
            }
            if !extensions.isEmpty {
                let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
                if !extensions.contains(ext) { return false }
            }
            return true
        }

        if let previousPath,
           let preservedIndex = displayedFiles.firstIndex(where: { $0.pathForGit == previousPath }) {
            selectedFileIndex = preservedIndex
        } else {
            selectedFileIndex = 0
        }
        selectedDiffItem = nil
        selectedHunkNavigationIndex = 0
        selectedLineNavigationIndex = 0
        render()
    }

    private func render() {
        selectedFileIndex = clampFileIndex(selectedFileIndex)
        renderFileList()
        renderDiff()
        setStatus(statusSummary)
        updatePanelVisibility()
    }

    private func renderFileList() {
        fileStackView.arrangedSubviews.forEach { view in
            fileStackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        fileRowViews.removeAll(keepingCapacity: true)

        guard !displayedFiles.isEmpty else {
            let empty = paddedLabel(allFiles.isEmpty ? "No unstaged changes." : "No files match the current filter.", color: .secondaryLabelColor)
            fileStackView.addArrangedSubview(empty)
            return
        }

        for item in makeFileListItems() {
            switch item {
            case .folder(let id, let name, let depth):
                let row = GitDiffFolderRowView(id: id, title: name, depth: depth)
                fileStackView.addArrangedSubview(row)
            case .file(let index, let file, let depth):
                let row = GitDiffFileRowView(
                    file: file,
                    depth: depth,
                    changeColor: changeColor(for: file.change)
                )
                row.isSelected = index == selectedFileIndex
                row.onMouseDown = { [weak self] in
                    guard let self else { return }
                    self.delegate?.gitDiffViewDidRequestFocus(self)
                    self.window?.makeFirstResponder(self)
                    self.selectFile(at: index, reveal: false, openDiff: true)
                }
                fileRowViews[index] = row
                fileStackView.addArrangedSubview(row)
            }
        }
    }

    private func renderDiff() {
        diffStackView.arrangedSubviews.forEach { view in
            diffStackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        diffSelectionViews.removeAll(keepingCapacity: true)
        rebuildHunkSelectionItems()

        renderDiffHeader(for: selectedFile)

        guard let file = selectedFile else {
            let empty = paddedLabel(allFiles.isEmpty ? "No unstaged changes." : "Select a file to view its diff.", color: .secondaryLabelColor)
            diffStackView.addArrangedSubview(empty)
            return
        }

        if file.isBinary {
            diffStackView.addArrangedSubview(paddedLabel("Binary file not shown", color: .secondaryLabelColor))
        } else if file.hunks.isEmpty {
            diffStackView.addArrangedSubview(paddedLabel("No text hunks to show.", color: .secondaryLabelColor))
        } else {
            for (hunkIndex, hunk) in file.hunks.enumerated() {
                diffStackView.addArrangedSubview(makeHunkView(file: file, fileIndex: selectedFileIndex, hunk: hunk, hunkIndex: hunkIndex))
            }
        }

        refreshDiffSelectionHighlight()
    }

    private func renderDiffHeader(for file: DiffFile?) {
        diffHeader.subviews.forEach { $0.removeFromSuperview() }

        let title = NSTextField(labelWithString: file?.displayName ?? "No File Selected")
        title.applyCormacLabelStyle(.captionMedium, color: .labelColor)
        title.lineBreakMode = .byTruncatingMiddle

        var views: [NSView] = [backButton, title]
        if let file {
            let changeBadge = badgeLabel(file.change.displayName, color: changeColor(for: file.change))
            let statsBadge = badgeLabel("+\(file.addedLineCount) -\(file.removedLineCount)", color: .secondaryLabelColor)
            let stage = smallButton("Stage File", action: #selector(stageFilePressed(_:)))
            let stash = smallButton("Stash File", action: #selector(stashFilePressed(_:)))
            let reset = smallButton("Reset File", action: #selector(resetFilePressed(_:)))
            for button in [stage, stash, reset] {
                button.payload = file.pathForGit
            }
            views += [changeBadge, statsBadge, stage, stash, reset]
        }

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        diffHeader.addSubview(stack)
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: diffHeader.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: diffHeader.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: diffHeader.centerYAnchor),
        ])
    }

    private func makeFileListItems() -> [GitDiffFileListItem] {
        guard isTreeMode else {
            return displayedFiles.enumerated().map { index, file in
                .file(index: index, file: file, depth: 0)
            }
        }

        var rows: [GitDiffFileListItem] = []
        var insertedFolders = Set<String>()
        for (index, file) in displayedFiles.enumerated() {
            let components = file.pathForGit.split(separator: "/").map(String.init)
            guard components.count > 1 else {
                rows.append(.file(index: index, file: file, depth: 0))
                continue
            }

            var folderPath = ""
            for (depth, component) in components.dropLast().enumerated() {
                folderPath = folderPath.isEmpty ? component : "\(folderPath)/\(component)"
                if insertedFolders.insert(folderPath).inserted {
                    rows.append(.folder(id: folderPath, name: component, depth: depth))
                }
            }
            rows.append(.file(index: index, file: file, depth: components.count - 1))
        }
        return rows
    }

    private var statusSummary: String {
        let fileCount = displayedFiles.count
        let hunkCount = displayedFiles.reduce(0) { $0 + $1.hunks.count }
        let additions = displayedFiles.reduce(0) { $0 + $1.addedLineCount }
        let deletions = displayedFiles.reduce(0) { $0 + $1.removedLineCount }
        let commentCount = comments.count
        let changeSummary = "+\(additions) -\(deletions)"
        return "\(fileCount) file\(fileCount == 1 ? "" : "s"), \(hunkCount) hunk\(hunkCount == 1 ? "" : "s"), \(changeSummary), \(commentCount) comment\(commentCount == 1 ? "" : "s")"
    }

    private func makeHunkView(file: DiffFile, fileIndex: Int, hunk: DiffHunk, hunkIndex: Int) -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0

        let hunkHeader = NSView()
        hunkHeader.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyHunkHeaderStyle(hunkHeader)

        let title = NSTextField(labelWithString: hunk.header)
        title.applyCormacLabelStyle(.monospaceCaptionMedium, color: .secondaryLabelColor)
        title.lineBreakMode = .byTruncatingMiddle

        let comment = smallButton("Comment", action: #selector(commentHunkPressed(_:)))
        let stage = smallButton("Stage", action: #selector(stageHunkPressed(_:)))
        let stash = smallButton("Stash", action: #selector(stashHunkPressed(_:)))
        let drop = smallButton("Drop", action: #selector(dropHunkPressed(_:)))
        let payload = HunkPayload(file: file, hunk: hunk)
        for button in [comment, stage, stash, drop] {
            button.payload = payload
        }

        let headerStack = NSStackView(views: [title, comment, stage, stash, drop])
        headerStack.orientation = .horizontal
        headerStack.spacing = 8
        headerStack.alignment = .centerY
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        hunkHeader.addSubview(headerStack)
        NSLayoutConstraint.activate([
            hunkHeader.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffHunkHeaderHeight),
            hunkHeader.widthAnchor.constraint(greaterThanOrEqualToConstant: 760),
            headerStack.leadingAnchor.constraint(equalTo: hunkHeader.leadingAnchor, constant: 12),
            headerStack.trailingAnchor.constraint(equalTo: hunkHeader.trailingAnchor, constant: -10),
            headerStack.centerYAnchor.constraint(equalTo: hunkHeader.centerYAnchor),
        ])
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)
        outer.addArrangedSubview(hunkHeader)
        diffSelectionViews[DiffSelectionItem.hunk(fileIndex, hunkIndex).id] = hunkHeader

        for (lineIndex, line) in hunk.lines.enumerated() {
            outer.addArrangedSubview(makeLineView(file: file, fileIndex: fileIndex, hunk: hunk, hunkIndex: hunkIndex, line: line, lineIndex: lineIndex))
        }
        return outer
    }

    private func makeLineView(file: DiffFile, fileIndex: Int, hunk: DiffHunk, hunkIndex: Int, line: DiffLine, lineIndex: Int) -> NSView {
        let row = DiffLineRowView(
            line: line,
            kind: diffLineKind(for: line.type),
            hasComment: comments[location(file: file, hunk: hunk, line: line)] != nil
        )
        row.onMouseDown = { [weak self] in
            guard let self else { return }
            self.delegate?.gitDiffViewDidRequestFocus(self)
            self.window?.makeFirstResponder(self)
            self.focusedPane = .diff
            self.selectDiffItem(.line(fileIndex, hunkIndex, lineIndex), scrollIntoView: false)
        }
        row.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
        ])

        diffSelectionViews[DiffSelectionItem.line(fileIndex, hunkIndex, lineIndex).id] = row
        return row
    }

    private func paddedLabel(_ string: String, color: NSColor) -> NSView {
        let label = NSTextField(labelWithString: string)
        label.applyCormacLabelStyle(.caption, color: color)
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 36),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    // MARK: - Actions

    @objc private func refreshPressed(_ sender: Any?) {
        reload()
    }

    @objc private func filtersChanged(_ sender: Any?) {
        applyFilters()
    }

    @objc private func filenameFilterCommitted(_ sender: Any?) {
        applyFilters()
        if !displayedFiles.isEmpty {
            enterDiffFocus()
        }
    }

    @objc private func treeTogglePressed(_ sender: Any?) {
        isTreeMode = treeToggleButton.state == .on
        renderFileList()
    }

    @objc private func backPressed(_ sender: Any?) {
        focusFileList()
    }

    @objc private func copyPromptPressed(_ sender: Any?) {
        let prompt = makePrompt()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        setStatus("Copied \(comments.count) comment\(comments.count == 1 ? "" : "s") to the clipboard.")
    }

    @objc private func stageFilePressed(_ sender: PayloadButton) {
        guard let path = sender.payload as? String else { return }
        runOperation("Staging \(path)") { try await self.repository.stageFile(path) }
    }

    @objc private func stashFilePressed(_ sender: PayloadButton) {
        guard let path = sender.payload as? String else { return }
        runOperation("Stashing \(path)") { try await self.repository.stashFile(path) }
    }

    @objc private func resetFilePressed(_ sender: PayloadButton) {
        guard let path = sender.payload as? String else { return }
        confirm("Reset \(path)?", detail: "This discards all unstaged changes in the file.") {
            self.runOperation("Resetting \(path)") { try await self.repository.resetFile(path) }
        }
    }

    @objc private func commentHunkPressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? HunkPayload else { return }
        editComment(location: location(file: payload.file, hunk: payload.hunk, line: nil), code: payload.hunk.header)
    }

    @objc private func stageHunkPressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? HunkPayload else { return }
        runOperation("Staging hunk") {
            try await self.repository.stageHunk(filePath: payload.file.pathForGit, hunkID: payload.hunk.sourceID)
        }
    }

    @objc private func stashHunkPressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? HunkPayload else { return }
        let patch = GitDiffPatchBuilder.patch(for: payload.file, hunk: payload.hunk)
        runPatchOperation("Stashing hunk", patch: patch) {
            try await self.repository.stashPatch($0, message: "Cormac diff card: \(payload.file.pathForGit) \(payload.hunk.header)")
        }
    }

    @objc private func dropHunkPressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? HunkPayload else { return }
        confirm("Drop hunk?", detail: "This discards the selected hunk from the working tree.") {
            self.runOperation("Dropping hunk") {
                try await self.repository.discardHunk(
                    filePath: payload.file.pathForGit,
                    hunkID: payload.hunk.sourceID
                )
            }
        }
    }

    private func runPatchOperation(_ label: String, patch: String, operation: @escaping (String) async throws -> Void) {
        runOperation(label) { try await operation(patch) }
    }

    private func runOperation(_ label: String, operation: @escaping () async throws -> Void) {
        setStatus(label)
        Task {
            do {
                try await operation()
                await MainActor.run {
                    self.reload()
                }
            } catch {
                await MainActor.run {
                    self.setStatus(error.localizedDescription)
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

    private func editComment(location: DiffLocation, code: String) {
        let alert = NSAlert()
        alert.messageText = "Comment"
        alert.informativeText = "\(location.displayString)\n\(code)"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
        input.stringValue = comments[location] ?? ""
        alert.accessoryView = input

        let save: (NSApplication.ModalResponse) -> Void = { response in
            switch response {
            case .alertFirstButtonReturn:
                let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    self.comments.removeValue(forKey: location)
                } else {
                    self.comments[location] = trimmed
                }
                self.render()
            case .alertSecondButtonReturn:
                self.comments.removeValue(forKey: location)
                self.render()
            default:
                break
            }
        }

        if let window {
            alert.beginSheetModal(for: window) { response in
                MainActor.assumeIsolated { save(response) }
            }
        } else {
            save(alert.runModal())
        }
    }

    private func makePrompt() -> String {
        guard !comments.isEmpty else {
            return "Review the current git diff. No inline comments were added."
        }

        var parts: [String] = [
            "Please review the git diff with these inline comments.",
            "Repository: \(repository.rootURL.path)",
            "",
            "Comments:",
        ]
        for (location, comment) in comments.sorted(by: { $0.key.displayString < $1.key.displayString }) {
            parts.append("- \(location.displayString)")
            parts.append("  Hunk: \(location.hunkHeader)")
            parts.append("  Comment: \(comment)")
        }
        return parts.joined(separator: "\n")
    }

    // MARK: - Selection

    private var selectedFile: DiffFile? {
        displayedFiles.indices.contains(selectedFileIndex) ? displayedFiles[selectedFileIndex] : nil
    }

    private var selectedActionItem: DiffSelectionItem? {
        if focusedPane == .diff, let selectedDiffItem, selectedDiffItemIsValid(selectedDiffItem) {
            return selectedDiffItem
        }
        guard displayedFiles.indices.contains(selectedFileIndex) else { return nil }
        return .file(selectedFileIndex)
    }

    private func moveFileSelection(by delta: Int) {
        guard !displayedFiles.isEmpty else { return }
        focusedPane = .fileList
        selectFile(at: selectedFileIndex + delta, reveal: true, openDiff: false)
    }

    private func selectFile(at index: Int, reveal: Bool, openDiff: Bool) {
        guard !displayedFiles.isEmpty else { return }
        selectedFileIndex = clampFileIndex(index)
        selectedDiffItem = nil
        selectedHunkNavigationIndex = 0
        selectedLineNavigationIndex = 0
        diffNavigationMode = .hunk
        renderFileList()
        renderDiff()
        if reveal {
            fileRowViews[selectedFileIndex]?.scrollToVisible(fileRowViews[selectedFileIndex]?.bounds ?? .zero)
        }
        if openDiff {
            enterDiffFocus()
        } else {
            updatePanelVisibility()
        }
    }

    private func enterDiffFocus() {
        guard selectedFile != nil else { return }
        focusedPane = .diff
        updatePanelVisibility()
        window?.makeFirstResponder(self)
    }

    private func focusFileList() {
        focusedPane = .fileList
        updatePanelVisibility()
        window?.makeFirstResponder(self)
        fileRowViews[selectedFileIndex]?.scrollToVisible(fileRowViews[selectedFileIndex]?.bounds ?? .zero)
    }

    private func focusQuickFilter() {
        focusedPane = .fileList
        updatePanelVisibility()
        window?.makeFirstResponder(filenameField)
        filenameField.selectText(nil)
    }

    private func rebuildHunkSelectionItems() {
        hunkSelectionItems = []
        lineSelectionItems = []
        guard let file = selectedFile, !file.isBinary else {
            selectedDiffItem = nil
            selectedHunkNavigationIndex = 0
            selectedLineNavigationIndex = 0
            diffNavigationMode = .hunk
            return
        }

        for hunkIndex in file.hunks.indices {
            hunkSelectionItems.append(.hunk(selectedFileIndex, hunkIndex))
            for lineIndex in file.hunks[hunkIndex].lines.indices {
                lineSelectionItems.append(.line(selectedFileIndex, hunkIndex, lineIndex))
            }
        }

        if diffNavigationMode == .line, lineSelectionItems.isEmpty {
            diffNavigationMode = .hunk
        }

        if diffNavigationMode == .line {
            let index = selectedDiffItem.flatMap { lineNavigationIndex(for: $0) } ?? 0
            selectedLineNavigationIndex = min(max(index, 0), max(0, lineSelectionItems.count - 1))
            selectedDiffItem = lineSelectionItems.indices.contains(selectedLineNavigationIndex)
                ? lineSelectionItems[selectedLineNavigationIndex]
                : nil
        } else if let selectedDiffItem, selectedDiffItemIsValid(selectedDiffItem) {
            selectedHunkNavigationIndex = hunkNavigationIndex(for: selectedDiffItem) ?? 0
        } else {
            selectedDiffItem = hunkSelectionItems.first
            selectedHunkNavigationIndex = 0
        }
    }

    private func moveDiffHunk(by delta: Int) {
        guard !hunkSelectionItems.isEmpty else { return }
        focusedPane = .diff
        selectedHunkNavigationIndex = min(max(selectedHunkNavigationIndex + delta, 0), hunkSelectionItems.count - 1)
        selectedDiffItem = hunkSelectionItems[selectedHunkNavigationIndex]
        refreshDiffSelectionHighlight(centerInView: true)
    }

    private func moveDiffLine(by delta: Int) {
        guard !lineSelectionItems.isEmpty else { return }
        focusedPane = .diff
        selectedLineNavigationIndex = min(max(selectedLineNavigationIndex + delta, 0), lineSelectionItems.count - 1)
        selectedDiffItem = lineSelectionItems[selectedLineNavigationIndex]
        selectedHunkNavigationIndex = selectedDiffItem.flatMap { hunkNavigationIndex(for: $0) } ?? selectedHunkNavigationIndex
        refreshDiffSelectionHighlight(scrollIntoView: true)
    }

    private func moveDiffSelection(by delta: Int) {
        switch diffNavigationMode {
        case .hunk:
            moveDiffHunk(by: delta)
        case .line:
            moveDiffLine(by: delta)
        }
    }

    private func jumpFileSelection(to index: Int) {
        guard !displayedFiles.isEmpty else { return }
        focusedPane = .fileList
        selectFile(at: index, reveal: true, openDiff: false)
    }

    private func jumpDiffHunk(to index: Int) {
        guard !hunkSelectionItems.isEmpty else { return }
        focusedPane = .diff
        selectedHunkNavigationIndex = min(max(index, 0), hunkSelectionItems.count - 1)
        selectedDiffItem = hunkSelectionItems[selectedHunkNavigationIndex]
        refreshDiffSelectionHighlight(centerInView: true)
    }

    private func selectDiffItem(_ item: DiffSelectionItem, scrollIntoView: Bool) {
        guard selectedDiffItemIsValid(item) else { return }
        focusedPane = .diff
        selectedDiffItem = item
        selectedHunkNavigationIndex = hunkNavigationIndex(for: item) ?? selectedHunkNavigationIndex
        selectedLineNavigationIndex = lineNavigationIndex(for: item) ?? selectedLineNavigationIndex
        updatePanelVisibility()
        refreshDiffSelectionHighlight(scrollIntoView: scrollIntoView)
    }

    private func refreshDiffSelectionHighlight(scrollIntoView: Bool = false, centerInView: Bool = false) {
        let selectedID = selectedDiffItem?.id
        for (id, view) in diffSelectionViews {
            let selected = id == selectedID
            if let row = view as? DiffLineRowView {
                row.isSelected = selected
                continue
            }
            view.layer?.shadowColor = selected ? NSColor.controlAccentColor.cgColor : nil
            view.layer?.shadowOpacity = selected ? 0.95 : 0
            view.layer?.shadowRadius = selected ? 4 : 0
            view.layer?.shadowOffset = .zero
        }
        if scrollIntoView, let selectedID, let view = diffSelectionViews[selectedID] {
            view.scrollToVisible(view.bounds)
        } else if centerInView, let selectedID, let view = diffSelectionViews[selectedID] {
            centerDiffView(view)
        }
    }

    private func selectedDiffItemIsValid(_ item: DiffSelectionItem) -> Bool {
        switch item {
        case .file(let fileIndex):
            return displayedFiles.indices.contains(fileIndex)
        case .hunk(let fileIndex, let hunkIndex):
            return displayedFiles.indices.contains(fileIndex)
                && displayedFiles[fileIndex].hunks.indices.contains(hunkIndex)
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            return displayedFiles.indices.contains(fileIndex)
                && displayedFiles[fileIndex].hunks.indices.contains(hunkIndex)
                && displayedFiles[fileIndex].hunks[hunkIndex].lines.indices.contains(lineIndex)
        }
    }

    private func hunkNavigationIndex(for item: DiffSelectionItem) -> Int? {
        switch item {
        case .file:
            return nil
        case .hunk(let fileIndex, let hunkIndex), .line(let fileIndex, let hunkIndex, _):
            return hunkSelectionItems.firstIndex(of: .hunk(fileIndex, hunkIndex))
        }
    }

    private func lineNavigationIndex(for item: DiffSelectionItem) -> Int? {
        switch item {
        case .file:
            return nil
        case .hunk(let fileIndex, let hunkIndex):
            return lineSelectionItems.firstIndex { candidate in
                guard case .line(let candidateFileIndex, let candidateHunkIndex, _) = candidate else { return false }
                return candidateFileIndex == fileIndex && candidateHunkIndex == hunkIndex
            }
        case .line:
            return lineSelectionItems.firstIndex(of: item)
        }
    }

    private func enterDiffLineMode() -> Bool {
        guard focusedPane == .diff, !lineSelectionItems.isEmpty else { return false }
        diffNavigationMode = .line
        selectedLineNavigationIndex = selectedDiffItem.flatMap { lineNavigationIndex(for: $0) } ?? 0
        selectedLineNavigationIndex = min(max(selectedLineNavigationIndex, 0), lineSelectionItems.count - 1)
        selectedDiffItem = lineSelectionItems[selectedLineNavigationIndex]
        selectedHunkNavigationIndex = selectedDiffItem.flatMap { hunkNavigationIndex(for: $0) } ?? selectedHunkNavigationIndex
        refreshDiffSelectionHighlight(scrollIntoView: true)
        return true
    }

    private func exitDiffLineMode(centerSelectedHunk: Bool) -> Bool {
        guard diffNavigationMode == .line else { return false }
        diffNavigationMode = .hunk
        if case .line(let fileIndex, let hunkIndex, _) = selectedDiffItem {
            selectedDiffItem = .hunk(fileIndex, hunkIndex)
            selectedHunkNavigationIndex = hunkNavigationIndex(for: .hunk(fileIndex, hunkIndex)) ?? selectedHunkNavigationIndex
        }
        refreshDiffSelectionHighlight(centerInView: centerSelectedHunk)
        return true
    }

    private func selectedFile(_ index: Int) -> DiffFile? {
        displayedFiles.indices.contains(index) ? displayedFiles[index] : nil
    }

    private func selectedHunk(fileIndex: Int, hunkIndex: Int) -> (file: DiffFile, hunk: DiffHunk)? {
        guard let file = selectedFile(fileIndex), file.hunks.indices.contains(hunkIndex) else { return nil }
        return (file, file.hunks[hunkIndex])
    }

    private func selectedLine(fileIndex: Int, hunkIndex: Int, lineIndex: Int) -> (file: DiffFile, hunk: DiffHunk, line: DiffLine)? {
        guard let pair = selectedHunk(fileIndex: fileIndex, hunkIndex: hunkIndex),
              pair.hunk.lines.indices.contains(lineIndex) else { return nil }
        return (pair.file, pair.hunk, pair.hunk.lines[lineIndex])
    }

    private func stageSelectedItem() -> Bool {
        guard let selectedActionItem else { return false }
        switch selectedActionItem {
        case .file(let fileIndex):
            guard let file = selectedFile(fileIndex) else { return false }
            runOperation("Staging \(file.pathForGit)") { try await self.repository.stageFile(file.pathForGit) }
            return true
        case .hunk(let fileIndex, let hunkIndex):
            guard let pair = selectedHunk(fileIndex: fileIndex, hunkIndex: hunkIndex) else { return false }
            runOperation("Staging hunk") {
                try await self.repository.stageHunk(filePath: pair.file.pathForGit, hunkID: pair.hunk.sourceID)
            }
            return true
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            guard let item = selectedLine(fileIndex: fileIndex, hunkIndex: hunkIndex, lineIndex: lineIndex),
                  item.line.isChange else { return false }
            runOperation("Staging line") {
                try await self.repository.stageLine(
                    filePath: item.file.pathForGit,
                    lineID: item.line.sourceID
                )
            }
            return true
        }
    }

    private func stashSelectedItem() -> Bool {
        guard let selectedActionItem else { return false }
        switch selectedActionItem {
        case .file(let fileIndex):
            guard let file = selectedFile(fileIndex) else { return false }
            runOperation("Stashing \(file.pathForGit)") { try await self.repository.stashFile(file.pathForGit) }
            return true
        case .hunk(let fileIndex, let hunkIndex):
            guard let pair = selectedHunk(fileIndex: fileIndex, hunkIndex: hunkIndex) else { return false }
            let patch = GitDiffPatchBuilder.patch(for: pair.file, hunk: pair.hunk)
            runPatchOperation("Stashing hunk", patch: patch) {
                try await self.repository.stashPatch($0, message: "Cormac diff card: \(pair.file.pathForGit) \(pair.hunk.header)")
            }
            return true
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            guard let item = selectedLine(fileIndex: fileIndex, hunkIndex: hunkIndex, lineIndex: lineIndex),
                  item.line.isChange,
                  let patch = GitDiffPatchBuilder.patch(for: item.file, hunk: item.hunk, line: item.line) else { return false }
            runPatchOperation("Stashing line", patch: patch) {
                try await self.repository.stashPatch($0, message: "Cormac diff card: \(item.file.pathForGit) \(item.line.raw.prefix(60))")
            }
            return true
        }
    }

    private func deleteSelectedItem() -> Bool {
        guard let selectedActionItem else { return false }
        switch selectedActionItem {
        case .file(let fileIndex):
            guard let file = selectedFile(fileIndex) else { return false }
            confirm("Reset \(file.pathForGit)?", detail: "This discards all unstaged changes in the file.") {
                self.runOperation("Resetting \(file.pathForGit)") { try await self.repository.resetFile(file.pathForGit) }
            }
            return true
        case .hunk(let fileIndex, let hunkIndex):
            guard let pair = selectedHunk(fileIndex: fileIndex, hunkIndex: hunkIndex) else { return false }
            confirm("Drop hunk?", detail: "This discards the selected hunk from the working tree.") {
                self.runOperation("Dropping hunk") {
                    try await self.repository.discardHunk(
                        filePath: pair.file.pathForGit,
                        hunkID: pair.hunk.sourceID
                    )
                }
            }
            return true
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            guard let item = selectedLine(fileIndex: fileIndex, hunkIndex: hunkIndex, lineIndex: lineIndex),
                  item.line.isChange else { return false }
            confirm("Drop line?", detail: "This discards the selected line from the working tree.") {
                self.runOperation("Dropping line") {
                    try await self.repository.discardLine(
                        filePath: item.file.pathForGit,
                        lineID: item.line.sourceID
                    )
                }
            }
            return true
        }
    }

    private func commentSelectedItem() -> Bool {
        guard let selectedActionItem else { return false }
        switch selectedActionItem {
        case .file(let fileIndex):
            guard let file = selectedFile(fileIndex) else { return false }
            editComment(
                location: DiffLocation(filePath: file.pathForGit, hunkHeader: "file", oldLine: nil, newLine: nil, kind: "file"),
                code: file.displayName
            )
            return true
        case .hunk(let fileIndex, let hunkIndex):
            guard let pair = selectedHunk(fileIndex: fileIndex, hunkIndex: hunkIndex) else { return false }
            editComment(location: location(file: pair.file, hunk: pair.hunk, line: nil), code: pair.hunk.header)
            return true
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            guard let item = selectedLine(fileIndex: fileIndex, hunkIndex: hunkIndex, lineIndex: lineIndex) else { return false }
            editComment(location: location(file: item.file, hunk: item.hunk, line: item.line), code: item.line.raw)
            return true
        }
    }

    // MARK: - Helpers

    private func handleDirectKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        guard modifiers.isEmpty else { return false }

        switch event.keyCode {
        case 36, 76:
            if focusedPane == .fileList {
                enterDiffFocus()
                return true
            }
        case 53:
            if focusedPane == .diff {
                if exitDiffLineMode(centerSelectedHunk: true) {
                    return true
                }
                focusFileList()
                return true
            }
        default:
            break
        }

        if event.characters == "/" {
            focusQuickFilter()
            return true
        }
        return false
    }

    private func clampFileIndex(_ index: Int) -> Int {
        guard !displayedFiles.isEmpty else { return 0 }
        return min(max(index, 0), displayedFiles.count - 1)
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

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    private func updateRepositoryLabel() {
        var parts = [repository.rootURL.lastPathComponent.isEmpty ? repository.rootURL.path : repository.rootURL.lastPathComponent]
        if let branchName, !branchName.isEmpty {
            parts.append(branchName)
        } else if let headRevision, !headRevision.isEmpty {
            parts.append(String(headRevision.prefix(10)))
        }
        parts.append(repository.rootURL.path)
        repositoryLabel.stringValue = parts.joined(separator: "  •  ")
    }

    private func smallButton(_ title: String, action: Selector) -> PayloadButton {
        let button = PayloadButton(title: title, target: self, action: action)
        button.applyCormacButtonStyle(.toolbarCompact)
        return button
    }

    private func badgeLabel(_ title: String, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: " \(title) ")
        label.applyCormacLabelStyle(.caption, color: color)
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

    private func changeColor(for change: DiffChangeKind) -> NSColor {
        switch change {
        case .added, .untracked:
            return CormacDesign.Color.diffAddedLineForeground
        case .deleted:
            return CormacDesign.Color.diffRemovedLineForeground
        case .renamed, .copied:
            return .systemBlue
        case .conflicted:
            return .systemOrange
        case .modified, .typechange, .unknown:
            return .secondaryLabelColor
        }
    }

    private func diffLineKind(for type: DiffLine.LineType) -> CormacDiffStyling.LineKind {
        switch type {
        case .added: return .added
        case .removed: return .removed
        case .context, .other: return .context
        }
    }
}

@MainActor
extension GitDiffView: VimCommandHandling {
    public var vimCapabilities: VimCapabilities {
        [
            .verticalNavigation,
            .horizontalNavigation,
            .boundaryNavigation,
            .pageNavigation,
            .activation,
            .visualSelection,
            .diffActions,
        ]
    }

    public func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(.down, let count):
            focusedPane == .diff ? moveDiffSelection(by: count) : moveFileSelection(by: count)
            return .handled
        case .move(.up, let count):
            focusedPane == .diff ? moveDiffSelection(by: -count) : moveFileSelection(by: -count)
            return .handled
        case .move(.right, let count):
            if focusedPane == .fileList {
                enterDiffFocus()
            } else {
                scrollBy(x: CGFloat(96 * count), y: 0)
            }
            return .handled
        case .move(.left, let count):
            if focusedPane == .diff {
                scrollBy(x: CGFloat(-96 * count), y: 0)
            }
            return .handled
        case .page(.down, let count):
            if focusedPane == .diff {
                pageDiff(by: 1, count: count)
            } else {
                moveFileSelection(by: visibleFileStep * count)
            }
            return .handled
        case .page(.up, let count):
            if focusedPane == .diff {
                pageDiff(by: -1, count: count)
            } else {
                moveFileSelection(by: -visibleFileStep * count)
            }
            return .handled
        case .jump(.first, let count):
            if focusedPane == .diff {
                jumpDiffHunk(to: (count ?? 1) - 1)
            } else {
                jumpFileSelection(to: (count ?? 1) - 1)
            }
            return .handled
        case .jump(.last, let count):
            if focusedPane == .diff {
                jumpDiffHunk(to: count.map { $0 - 1 } ?? hunkSelectionItems.count - 1)
            } else {
                jumpFileSelection(to: count.map { $0 - 1 } ?? displayedFiles.count - 1)
            }
            return .handled
        case .jump(.lineStart, _):
            scrollBy(x: -diffScrollView.contentView.bounds.width, y: 0)
            return .handled
        case .jump(.lineEnd, _):
            scrollBy(x: diffScrollView.contentView.bounds.width, y: 0)
            return .handled
        case .activate:
            if focusedPane == .fileList {
                enterDiffFocus()
            }
            return .handled
        case .enterVisualMode:
            return enterDiffLineMode() ? .handled : .ignored
        case .exitVisualMode:
            return exitDiffLineMode(centerSelectedHunk: true) ? .handled : .ignored
        case .search:
            focusQuickFilter()
            return .handled
        case .cancel:
            if exitDiffLineMode(centerSelectedHunk: true) {
                return .handled
            } else if focusedPane == .diff {
                focusFileList()
            }
            return .handled
        case .stageSelection:
            return stageSelectedItem() ? .handled : .ignored
        case .stashSelection:
            return stashSelectedItem() ? .handled : .ignored
        case .deleteSelection:
            return deleteSelectedItem() ? .handled : .ignored
        case .commentSelection:
            return commentSelectedItem() ? .handled : .ignored
        case .copySelection:
            copyPromptPressed(nil)
            return .handled
        case .reload:
            reload()
            return .handled
        default:
            return .ignored
        }
    }

    public func vimModeDidChange(to mode: VimMode) {
        if mode != .visual {
            _ = exitDiffLineMode(centerSelectedHunk: false)
        }
    }

    private var visibleFileStep: Int {
        max(1, Int(fileScrollView.contentView.bounds.height / 34))
    }

    private func scrollBy(x: CGFloat, y: CGFloat) {
        guard let documentView = diffScrollView.documentView else { return }
        let visible = diffScrollView.contentView.bounds
        let maxX = max(0, documentView.bounds.width - visible.width)
        let maxY = max(0, documentView.bounds.height - visible.height)
        let point = NSPoint(
            x: min(max(visible.origin.x + x, 0), maxX),
            y: min(max(visible.origin.y + y, 0), maxY)
        )
        diffScrollView.contentView.scroll(to: point)
        diffScrollView.reflectScrolledClipView(diffScrollView.contentView)
    }

    private func pageDiff(by direction: Int, count: Int) {
        let delta = diffScrollView.contentView.bounds.height * 0.9 * CGFloat(direction * max(1, count))
        scrollBy(x: 0, y: delta)
        selectDiffItemNearestVisibleCenter()
    }

    private func centerDiffView(_ view: NSView) {
        guard let documentView = diffScrollView.documentView else {
            view.scrollToVisible(view.bounds)
            return
        }

        let visible = diffScrollView.contentView.bounds
        let rect = view.convert(view.bounds, to: documentView)
        let maxX = max(0, documentView.bounds.width - visible.width)
        let maxY = max(0, documentView.bounds.height - visible.height)
        let point = NSPoint(
            x: min(max(visible.origin.x, 0), maxX),
            y: min(max(rect.midY - visible.height / 2, 0), maxY)
        )
        diffScrollView.contentView.scroll(to: point)
        diffScrollView.reflectScrolledClipView(diffScrollView.contentView)
    }

    private func selectDiffItemNearestVisibleCenter() {
        guard let documentView = diffScrollView.documentView else { return }
        let items = diffNavigationMode == .line ? lineSelectionItems : hunkSelectionItems
        guard !items.isEmpty else { return }

        let centerY = diffScrollView.contentView.bounds.midY
        let nearest = items.min { lhs, rhs in
            distanceFromVisibleCenter(lhs, centerY: centerY, documentView: documentView)
                < distanceFromVisibleCenter(rhs, centerY: centerY, documentView: documentView)
        }
        guard let nearest else { return }
        selectedDiffItem = nearest
        selectedHunkNavigationIndex = hunkNavigationIndex(for: nearest) ?? selectedHunkNavigationIndex
        selectedLineNavigationIndex = lineNavigationIndex(for: nearest) ?? selectedLineNavigationIndex
        refreshDiffSelectionHighlight()
    }

    private func distanceFromVisibleCenter(
        _ item: DiffSelectionItem,
        centerY: CGFloat,
        documentView: NSView
    ) -> CGFloat {
        guard let view = diffSelectionViews[item.id] else { return .greatestFiniteMagnitude }
        let rect = view.convert(view.bounds, to: documentView)
        return abs(rect.midY - centerY)
    }
}

private enum GitDiffFileListItem {
    case folder(id: String, name: String, depth: Int)
    case file(index: Int, file: DiffFile, depth: Int)
}

private enum DiffSelectionItem: Equatable {
    case file(Int)
    case hunk(Int, Int)
    case line(Int, Int, Int)

    var id: String {
        switch self {
        case .file(let fileIndex):
            return "file:\(fileIndex)"
        case .hunk(let fileIndex, let hunkIndex):
            return "hunk:\(fileIndex):\(hunkIndex)"
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            return "line:\(fileIndex):\(hunkIndex):\(lineIndex)"
        }
    }
}

private final class HunkPayload: NSObject {
    let file: DiffFile
    let hunk: DiffHunk

    init(file: DiffFile, hunk: DiffHunk) {
        self.file = file
        self.hunk = hunk
    }
}

private final class PayloadButton: NSButton {
    var payload: Any?
}

@MainActor
private final class GitDiffQuickFilterField: NSTextField {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76:
            onCommit?()
        case 53:
            onCancel?()
        default:
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
private final class GitDiffFolderRowView: NSView {
    init(id: String, title: String, depth: Int) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        let label = NSTextField(labelWithString: title)
        label.applyCormacLabelStyle(.captionMedium, color: .tertiaryLabelColor)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10 + CGFloat(depth * 16)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        _ = id
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
private final class GitDiffFileRowView: NSView {
    var onMouseDown: (() -> Void)?
    var isSelected = false {
        didSet {
            updateSelectionAppearance()
        }
    }

    init(file: DiffFile, depth: Int, changeColor: NSColor) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true

        let title = NSTextField(labelWithString: file.displayName)
        title.applyCormacLabelStyle(.captionMedium, color: .labelColor)
        title.lineBreakMode = .byTruncatingMiddle
        title.translatesAutoresizingMaskIntoConstraints = false

        let change = Self.badge(file.change.displayName, color: changeColor)
        let stats = Self.badge("+\(file.addedLineCount) -\(file.removedLineCount)", color: .secondaryLabelColor)

        let stack = NSStackView(views: [title, change, stats])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10 + CGFloat(depth * 16)),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateSelectionAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }

    private func updateSelectionAppearance() {
        layer?.backgroundColor = isSelected
            ? NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
            : NSColor.clear.cgColor
        layer?.borderColor = isSelected
            ? NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
            : NSColor.clear.cgColor
        layer?.borderWidth = isSelected ? 1 : 0
    }

    private static func badge(_ title: String, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: " \(title) ")
        label.applyCormacLabelStyle(.caption, color: color)
        label.alignment = .center
        label.applyCormacLayer(
            backgroundColor: color.withAlphaComponent(0.10),
            cornerRadius: 5,
            borderColor: color.withAlphaComponent(0.22),
            borderWidth: 1
        )
        label.setContentHuggingPriority(.required, for: .horizontal)
        return label
    }
}

@MainActor
private final class DiffLineRowView: NSView {
    var onMouseDown: (() -> Void)?
    var isSelected = false {
        didSet {
            needsDisplay = true
        }
    }

    private let line: DiffLine
    private let kind: CormacDiffStyling.LineKind
    private let hasComment: Bool
    private let content: NSAttributedString
    private let contentWidth: CGFloat
    private let lineFont: NSFont
    private let lineItalicFont: NSFont
    private let numberFont: NSFont

    override var isFlipped: Bool { true }

    init(line: DiffLine, kind: CormacDiffStyling.LineKind, hasComment: Bool) {
        self.line = line
        self.kind = kind
        self.hasComment = hasComment
        self.lineFont = CormacLabelStyle.monospaceBody.font
        self.lineItalicFont = NSFontManager.shared.convert(lineFont, toHaveTrait: .italicFontMask)
        self.numberFont = CormacLabelStyle.monospaceDigitSmall.font
        self.content = Self.makeContent(line: line, kind: kind, font: lineFont, italicFont: lineItalicFont)
        self.contentWidth = ceil(content.size().width)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(760, Metrics.contentX + contentWidth + Metrics.trailingPadding), height: CormacDesign.Size.diffLineHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rowBounds = self.bounds
        CormacDiffStyling.backgroundColor(for: kind).setFill()
        rowBounds.fill()

        CormacDesign.Color.diffLineNumberBackground.setFill()
        NSRect(x: 0, y: 0, width: Metrics.gutterWidth, height: rowBounds.height).fill()

        NSColor.separatorColor.withAlphaComponent(0.22).setFill()
        NSRect(x: Metrics.gutterWidth, y: 0, width: 1, height: rowBounds.height).fill()

        accentColor.setFill()
        NSRect(x: 0, y: 0, width: Metrics.changeStripeWidth, height: rowBounds.height).fill()

        let textY = floor((rowBounds.height - lineFont.ascender + lineFont.descender) / 2)
        drawNumber(line.oldLineNumber, in: NSRect(x: 8, y: textY, width: 36, height: rowBounds.height))
        drawNumber(line.newLineNumber, in: NSRect(x: 50, y: textY, width: 36, height: rowBounds.height))
        drawPrefix(in: NSRect(x: Metrics.prefixX, y: textY, width: Metrics.prefixWidth, height: rowBounds.height))
        content.draw(at: NSPoint(x: Metrics.contentX, y: textY))

        if hasComment {
            CormacDesign.Color.diffCommentIndicator.setFill()
            NSRect(x: rowBounds.maxX - 3, y: 0, width: 3, height: rowBounds.height).fill()
        }

        if isSelected {
            NSColor.controlAccentColor.withAlphaComponent(0.75).setStroke()
            let selectionRect = rowBounds.insetBy(dx: 1.5, dy: 1.5)
            NSBezierPath(roundedRect: selectionRect, xRadius: 4, yRadius: 4).stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }

    private var accentColor: NSColor {
        switch kind {
        case .added:
            return CormacDesign.Color.diffAddedLineForeground.withAlphaComponent(0.72)
        case .removed:
            return CormacDesign.Color.diffRemovedLineForeground.withAlphaComponent(0.72)
        case .context:
            return NSColor.clear
        }
    }

    private func drawNumber(_ value: Int?, in rect: NSRect) {
        guard let value else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        let string = NSString(string: String(value))
        string.draw(
            in: rect,
            withAttributes: [
                .font: numberFont,
                .foregroundColor: NSColor.tertiaryLabelColor,
                .paragraphStyle: style,
            ]
        )
    }

    private func drawPrefix(in rect: NSRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        NSString(string: line.prefix).draw(
            in: rect,
            withAttributes: [
                .font: lineFont,
                .foregroundColor: CormacDiffStyling.textColor(for: kind),
                .paragraphStyle: style,
            ]
        )
    }

    private static func makeContent(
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

    private enum Metrics {
        static let gutterWidth: CGFloat = 94
        static let changeStripeWidth: CGFloat = 3
        static let prefixX: CGFloat = 100
        static let prefixWidth: CGFloat = 18
        static let contentX: CGFloat = 126
        static let trailingPadding: CGFloat = 24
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
