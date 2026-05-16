import AppKit
import CormacDesignSystem
import CormacVimBindings
import Foundation
import RighterKit

@MainActor
public protocol GitDiffViewDelegate: AnyObject {
    func gitDiffViewDidRequestFocus(_ view: GitDiffView)
}

public final class GitDiffView: NSView {
    public weak var delegate: GitDiffViewDelegate?

    private let repository: GitRepository
    private let toolbar = CormacToolbarView()
    private let repositoryLabel = NSTextField(labelWithString: "")
    private let folderField = NSTextField()
    private let extensionsField = NSTextField()
    private let refreshButton = NSButton(title: "Refresh", target: nil, action: nil)
    private let copyPromptButton = NSButton(title: "Copy to Prompt", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()

    private var allFiles: [DiffFile] = []
    private var displayedFiles: [DiffFile] = []
    private var comments: [DiffLocation: String] = [:]
    private var isLoading = false
    private var branchName: String?
    private var headRevision: String?
    private var selectionItems: [DiffSelectionItem] = []
    private var selectionViews: [String: NSView] = [:]
    private var selectedItemIndex = 0

    public init(repositoryURL: URL) {
        self.repository = GitRepository(rootURL: repositoryURL)
        super.init(frame: .zero)
        setupViews()
        reload()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        selectedItem != nil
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

    public override func mouseDown(with event: NSEvent) {
        delegate?.gitDiffViewDidRequestFocus(self)
        super.mouseDown(with: event)
    }

    public override var acceptsFirstResponder: Bool {
        true
    }

    // MARK: - Setup

    private func setupViews() {
        applyCormacLayer(backgroundColor: CormacDesign.Color.stripBackground)
        autoresizingMask = [.width, .height]

        addSubview(toolbar)

        updateRepositoryLabel()
        repositoryLabel.applyCormacLabelStyle(.captionMedium)
        repositoryLabel.textColor = .secondaryLabelColor
        repositoryLabel.lineBreakMode = .byTruncatingMiddle

        configureField(folderField, placeholder: "Folder filter")
        configureField(extensionsField, placeholder: "Types: swift,md")
        folderField.target = self
        folderField.action = #selector(filtersChanged)
        extensionsField.target = self
        extensionsField.action = #selector(filtersChanged)

        refreshButton.target = self
        refreshButton.action = #selector(refreshPressed)
        refreshButton.applyCormacButtonStyle(.toolbarCompact)
        copyPromptButton.target = self
        copyPromptButton.action = #selector(copyPromptPressed)
        copyPromptButton.applyCormacButtonStyle(.toolbarCompact)

        statusLabel.applyCormacLabelStyle(.caption)
        statusLabel.textColor = .tertiaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let filterStack = NSStackView(views: [folderField, extensionsField, refreshButton, copyPromptButton])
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

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = false
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.distribution = .fill
        stackView.spacing = 10
        stackView.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 18, right: 14)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stackView)
        scrollView.documentView = document

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 70),

            toolbarStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolbarStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -10),
            toolbarStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            folderField.widthAnchor.constraint(equalToConstant: 170),
            extensionsField.widthAnchor.constraint(equalToConstant: 130),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: document.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            stackView.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.contentView.widthAnchor),
        ])
    }

    private func configureField(_ field: NSTextField, placeholder: String) {
        field.applyCormacLabelStyle(.caption)
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
    }

    // MARK: - Rendering

    private func applyFilters() {
        let folder = folderField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let extensions = Set(extensionsField.stringValue
            .split { $0 == "," || $0 == " " || $0 == ";" }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty })

        displayedFiles = allFiles.filter { file in
            let path = file.pathForGit
            if !folder.isEmpty, path != folder, !path.hasPrefix(folder + "/") {
                return false
            }
            if !extensions.isEmpty {
                let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
                if !extensions.contains(ext) { return false }
            }
            return true
        }
        render()
    }

    private func render() {
        stackView.arrangedSubviews.forEach { view in
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        selectionViews.removeAll(keepingCapacity: true)
        rebuildSelectionItems()

        guard !displayedFiles.isEmpty else {
            let empty = NSTextField(labelWithString: allFiles.isEmpty ? "No unstaged changes." : "No files match the current filter.")
            empty.applyCormacLabelStyle(.bodyMedium, color: .secondaryLabelColor)
            empty.alignment = .center
            empty.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(empty)
            empty.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
            setStatus(statusSummary)
            return
        }

        for (fileIndex, file) in displayedFiles.enumerated() {
            stackView.addArrangedSubview(makeFileView(file, fileIndex: fileIndex))
        }
        setStatus(statusSummary)
        refreshSelectionHighlight()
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

    private func makeFileView(_ file: DiffFile, fileIndex: Int) -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0
        CormacDiffStyling.applyFileContainerStyle(outer)

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileHeaderStyle(header)

        let title = NSTextField(labelWithString: file.displayName)
        title.applyCormacLabelStyle(.captionMedium, color: .labelColor)
        title.lineBreakMode = .byTruncatingMiddle

        let changeBadge = badgeLabel(file.change.displayName, color: changeColor(for: file.change))
        let statsBadge = badgeLabel("+\(file.addedLineCount) -\(file.removedLineCount)", color: .secondaryLabelColor)

        let stage = smallButton("Stage File", action: #selector(stageFilePressed(_:)))
        let stash = smallButton("Stash File", action: #selector(stashFilePressed(_:)))
        let reset = smallButton("Reset File", action: #selector(resetFilePressed(_:)))
        for button in [stage, stash, reset] {
            button.payload = file.pathForGit
        }

        let headerStack = NSStackView(views: [title, changeBadge, statsBadge, stage, stash, reset])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = 7
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerStack)
        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: max(38, CormacDesign.Size.diffFileHeaderHeight)),
            headerStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            headerStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            headerStack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        outer.addArrangedSubview(header)
        selectionViews[DiffSelectionItem.file(fileIndex).id] = header
        header.widthAnchor.constraint(greaterThanOrEqualToConstant: 760).isActive = true

        if file.isBinary {
            let binary = paddedLabel("Binary file not shown", color: .secondaryLabelColor)
            outer.addArrangedSubview(binary)
        } else {
            for (hunkIndex, hunk) in file.hunks.enumerated() {
                outer.addArrangedSubview(makeHunkView(file: file, fileIndex: fileIndex, hunk: hunk, hunkIndex: hunkIndex))
            }
        }
        return outer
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
            headerStack.leadingAnchor.constraint(equalTo: hunkHeader.leadingAnchor, constant: 12),
            headerStack.trailingAnchor.constraint(equalTo: hunkHeader.trailingAnchor, constant: -10),
            headerStack.centerYAnchor.constraint(equalTo: hunkHeader.centerYAnchor),
        ])
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)
        outer.addArrangedSubview(hunkHeader)
        selectionViews[DiffSelectionItem.hunk(fileIndex, hunkIndex).id] = hunkHeader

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
            if let index = self.selectionItems.firstIndex(of: .line(fileIndex, hunkIndex, lineIndex)) {
                self.jumpSelection(to: index)
            }
        }
        row.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
        ])

        selectionViews[DiffSelectionItem.line(fileIndex, hunkIndex, lineIndex).id] = row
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
            let patch = GitDiffPatchBuilder.patch(for: payload.file, hunk: payload.hunk)
            self.runPatchOperation("Dropping hunk", patch: patch) { try await self.repository.dropPatch($0) }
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

    // MARK: - Vim selection

    private func rebuildSelectionItems() {
        selectionItems = []
        for (fileIndex, file) in displayedFiles.enumerated() {
            selectionItems.append(.file(fileIndex))
            guard !file.isBinary else { continue }
            for (hunkIndex, hunk) in file.hunks.enumerated() {
                selectionItems.append(.hunk(fileIndex, hunkIndex))
                for lineIndex in hunk.lines.indices {
                    selectionItems.append(.line(fileIndex, hunkIndex, lineIndex))
                }
            }
        }
        selectedItemIndex = min(selectedItemIndex, max(0, selectionItems.count - 1))
    }

    private func moveSelection(by delta: Int) {
        guard !selectionItems.isEmpty else { return }
        selectedItemIndex = min(max(selectedItemIndex + delta, 0), selectionItems.count - 1)
        refreshSelectionHighlight(scrollIntoView: true)
    }

    private func jumpSelection(to index: Int) {
        guard !selectionItems.isEmpty else { return }
        selectedItemIndex = min(max(index, 0), selectionItems.count - 1)
        refreshSelectionHighlight(scrollIntoView: true)
    }

    private func refreshSelectionHighlight(scrollIntoView: Bool = false) {
        let selectedID = selectionItems.indices.contains(selectedItemIndex) ? selectionItems[selectedItemIndex].id : nil
        for (id, view) in selectionViews {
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
        if scrollIntoView, let selectedID, let view = selectionViews[selectedID] {
            view.scrollToVisible(view.bounds)
        }
    }

    private var selectedItem: DiffSelectionItem? {
        guard selectionItems.indices.contains(selectedItemIndex) else { return nil }
        return selectionItems[selectedItemIndex]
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
        guard let selectedItem else { return false }
        switch selectedItem {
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
                  item.line.isChange,
                  let patch = GitDiffPatchBuilder.patch(for: item.file, hunk: item.hunk, line: item.line) else { return false }
            runPatchOperation("Staging line", patch: patch) { try await self.repository.stagePatch($0) }
            return true
        }
    }

    private func stashSelectedItem() -> Bool {
        guard let selectedItem else { return false }
        switch selectedItem {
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
        guard let selectedItem else { return false }
        switch selectedItem {
        case .file(let fileIndex):
            guard let file = selectedFile(fileIndex) else { return false }
            confirm("Reset \(file.pathForGit)?", detail: "This discards all unstaged changes in the file.") {
                self.runOperation("Resetting \(file.pathForGit)") { try await self.repository.resetFile(file.pathForGit) }
            }
            return true
        case .hunk(let fileIndex, let hunkIndex):
            guard let pair = selectedHunk(fileIndex: fileIndex, hunkIndex: hunkIndex) else { return false }
            confirm("Drop hunk?", detail: "This discards the selected hunk from the working tree.") {
                let patch = GitDiffPatchBuilder.patch(for: pair.file, hunk: pair.hunk)
                self.runPatchOperation("Dropping hunk", patch: patch) { try await self.repository.dropPatch($0) }
            }
            return true
        case .line(let fileIndex, let hunkIndex, let lineIndex):
            guard let item = selectedLine(fileIndex: fileIndex, hunkIndex: hunkIndex, lineIndex: lineIndex),
                  item.line.isChange,
                  let patch = GitDiffPatchBuilder.patch(for: item.file, hunk: item.hunk, line: item.line) else { return false }
            confirm("Drop line?", detail: "This discards the selected line from the working tree.") {
                self.runPatchOperation("Dropping line", patch: patch) { _ in try await self.repository.dropPatch(patch) }
            }
            return true
        }
    }

    private func commentSelectedItem() -> Bool {
        guard let selectedItem else { return false }
        switch selectedItem {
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
            .diffActions,
        ]
    }

    public func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(.down, let count):
            moveSelection(by: count)
            return .handled
        case .move(.up, let count):
            moveSelection(by: -count)
            return .handled
        case .move(.right, let count):
            scrollBy(x: CGFloat(96 * count), y: 0)
            return .handled
        case .move(.left, let count):
            scrollBy(x: CGFloat(-96 * count), y: 0)
            return .handled
        case .page(.down, let count):
            moveSelection(by: 10 * count)
            return .handled
        case .page(.up, let count):
            moveSelection(by: -10 * count)
            return .handled
        case .jump(.first, let count):
            jumpSelection(to: (count ?? 1) - 1)
            return .handled
        case .jump(.last, let count):
            jumpSelection(to: count.map { $0 - 1 } ?? selectionItems.count - 1)
            return .handled
        case .jump(.lineStart, _):
            scrollBy(x: -scrollView.contentView.bounds.width, y: 0)
            return .handled
        case .jump(.lineEnd, _):
            scrollBy(x: scrollView.contentView.bounds.width, y: 0)
            return .handled
        case .stageSelection:
            return stageSelectedItem() ? .handled : .ignored
        case .stashSelection:
            return stashSelectedItem() ? .handled : .ignored
        case .deleteSelection:
            return deleteSelectedItem() ? .handled : .ignored
        case .commentSelection, .activate:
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

    private func scrollBy(x: CGFloat, y: CGFloat) {
        guard let documentView = scrollView.documentView else { return }
        let visible = scrollView.contentView.bounds
        let maxX = max(0, documentView.bounds.width - visible.width)
        let maxY = max(0, documentView.bounds.height - visible.height)
        let point = NSPoint(
            x: min(max(visible.origin.x + x, 0), maxX),
            y: min(max(visible.origin.y + y, 0), maxY)
        )
        scrollView.contentView.scroll(to: point)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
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

private extension RighterColor {
    var nsColor: NSColor {
        NSColor(
            calibratedRed: CGFloat(red) / 255,
            green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255,
            alpha: 1
        )
    }
}
