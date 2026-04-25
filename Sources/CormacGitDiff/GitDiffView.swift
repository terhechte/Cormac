import AppKit
import Foundation

@MainActor
public protocol GitDiffViewDelegate: AnyObject {
    func gitDiffViewDidRequestFocus(_ view: GitDiffView)
}

public final class GitDiffView: NSView {
    public weak var delegate: GitDiffViewDelegate?

    private let repository: GitRepository
    private let toolbar = NSView()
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
                let text = try await repository.diffText()
                let files = DiffParser.parse(text)
                await MainActor.run {
                    self.isLoading = false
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

    public override func mouseDown(with event: NSEvent) {
        delegate?.gitDiffViewDidRequestFocus(self)
        super.mouseDown(with: event)
    }

    public override var acceptsFirstResponder: Bool {
        true
    }

    // MARK: - Setup

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1).cgColor
        autoresizingMask = [.width, .height]

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.62).cgColor
        addSubview(toolbar)

        repositoryLabel.stringValue = repository.rootURL.path
        repositoryLabel.font = .systemFont(ofSize: 11, weight: .medium)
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
        copyPromptButton.target = self
        copyPromptButton.action = #selector(copyPromptPressed)

        statusLabel.font = .systemFont(ofSize: 11)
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
        stackView.spacing = 12
        stackView.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 18, right: 12)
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
        field.font = .systemFont(ofSize: 12)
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

        guard !displayedFiles.isEmpty else {
            let empty = NSTextField(labelWithString: allFiles.isEmpty ? "No unstaged changes." : "No files match the current filter.")
            empty.font = .systemFont(ofSize: 13, weight: .medium)
            empty.textColor = .secondaryLabelColor
            empty.alignment = .center
            empty.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(empty)
            empty.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
            setStatus(statusSummary)
            return
        }

        for file in displayedFiles {
            stackView.addArrangedSubview(makeFileView(file))
        }
        setStatus(statusSummary)
    }

    private var statusSummary: String {
        let fileCount = displayedFiles.count
        let hunkCount = displayedFiles.reduce(0) { $0 + $1.hunks.count }
        let commentCount = comments.count
        return "\(fileCount) file\(fileCount == 1 ? "" : "s"), \(hunkCount) hunk\(hunkCount == 1 ? "" : "s"), \(commentCount) comment\(commentCount == 1 ? "" : "s")"
    }

    private func makeFileView(_ file: DiffFile) -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0
        outer.wantsLayer = true
        outer.layer?.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1).cgColor
        outer.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        outer.layer?.borderWidth = 1
        outer.layer?.cornerRadius = 6

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.wantsLayer = true
        header.layer?.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 1).cgColor

        let title = NSTextField(labelWithString: file.displayName)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingMiddle

        let stage = smallButton("Stage File", action: #selector(stageFilePressed(_:)))
        let stash = smallButton("Stash File", action: #selector(stashFilePressed(_:)))
        let reset = smallButton("Reset File", action: #selector(resetFilePressed(_:)))
        for button in [stage, stash, reset] {
            button.payload = file.pathForGit
        }

        let headerStack = NSStackView(views: [title, stage, stash, reset])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = 8
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerStack)
        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(equalToConstant: 34),
            headerStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            headerStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            headerStack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        outer.addArrangedSubview(header)
        header.widthAnchor.constraint(greaterThanOrEqualToConstant: 760).isActive = true

        if file.isBinary {
            let binary = paddedLabel("Binary file not shown", color: .secondaryLabelColor)
            outer.addArrangedSubview(binary)
        } else {
            for hunk in file.hunks {
                outer.addArrangedSubview(makeHunkView(file: file, hunk: hunk))
            }
        }
        return outer
    }

    private func makeHunkView(file: DiffFile, hunk: DiffHunk) -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0

        let hunkHeader = NSView()
        hunkHeader.translatesAutoresizingMaskIntoConstraints = false
        hunkHeader.wantsLayer = true
        hunkHeader.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.16).cgColor

        let title = NSTextField(labelWithString: hunk.header)
        title.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        title.textColor = .secondaryLabelColor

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
            hunkHeader.heightAnchor.constraint(equalToConstant: 28),
            headerStack.leadingAnchor.constraint(equalTo: hunkHeader.leadingAnchor, constant: 10),
            headerStack.trailingAnchor.constraint(equalTo: hunkHeader.trailingAnchor, constant: -8),
            headerStack.centerYAnchor.constraint(equalTo: hunkHeader.centerYAnchor),
        ])
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)
        outer.addArrangedSubview(hunkHeader)

        for line in hunk.lines {
            outer.addArrangedSubview(makeLineView(file: file, hunk: hunk, line: line))
        }
        return outer
    }

    private func makeLineView(file: DiffFile, hunk: DiffHunk, line: DiffLine) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true
        row.layer?.backgroundColor = color(for: line.type).cgColor

        let oldNumber = numberLabel(line.oldLineNumber)
        let newNumber = numberLabel(line.newLineNumber)
        let prefix = NSTextField(labelWithString: prefix(for: line.type))
        prefix.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        prefix.textColor = textColor(for: line.type)
        prefix.alignment = .center

        let content = NSTextField(labelWithString: line.content)
        content.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        content.textColor = textColor(for: line.type)
        content.lineBreakMode = .byClipping
        content.maximumNumberOfLines = 1

        let comment = iconButton("Comment", title: "C", action: #selector(commentLinePressed(_:)))
        let stage = iconButton("Stage line", title: "+", action: #selector(stageLinePressed(_:)))
        let stash = iconButton("Stash line", title: "S", action: #selector(stashLinePressed(_:)))
        let drop = iconButton("Drop line", title: "D", action: #selector(dropLinePressed(_:)))
        let payload = LinePayload(file: file, hunk: hunk, line: line)
        for button in [comment, stage, stash, drop] {
            button.payload = payload
        }
        stage.isEnabled = line.isChange
        stash.isEnabled = line.isChange
        drop.isEnabled = line.isChange

        let actions = NSStackView(views: [comment, stage, stash, drop])
        actions.orientation = .horizontal
        actions.spacing = 4
        actions.alignment = .centerY

        let stack = NSStackView(views: [oldNumber, newNumber, prefix, content, actions])
        stack.orientation = .horizontal
        stack.spacing = 0
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 24),
            stack.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            oldNumber.widthAnchor.constraint(equalToConstant: 44),
            newNumber.widthAnchor.constraint(equalToConstant: 44),
            prefix.widthAnchor.constraint(equalToConstant: 22),
            actions.widthAnchor.constraint(equalToConstant: 92),
        ])
        content.setContentHuggingPriority(.defaultLow, for: .horizontal)
        content.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        if comments[location(file: file, hunk: hunk, line: line)] != nil {
            row.layer?.borderColor = NSColor.systemYellow.withAlphaComponent(0.8).cgColor
            row.layer?.borderWidth = 1
        }

        return row
    }

    private func paddedLabel(_ string: String, color: NSColor) -> NSView {
        let label = NSTextField(labelWithString: string)
        label.font = .systemFont(ofSize: 12)
        label.textColor = color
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
        let patch = GitDiffPatchBuilder.patch(for: payload.file, hunk: payload.hunk)
        runPatchOperation("Staging hunk", patch: patch) { try await self.repository.stagePatch($0) }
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

    @objc private func commentLinePressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? LinePayload else { return }
        editComment(
            location: location(file: payload.file, hunk: payload.hunk, line: payload.line),
            code: payload.line.raw
        )
    }

    @objc private func stageLinePressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? LinePayload,
              let patch = GitDiffPatchBuilder.patch(for: payload.file, hunk: payload.hunk, line: payload.line) else { return }
        runPatchOperation("Staging line", patch: patch) { try await self.repository.stagePatch($0) }
    }

    @objc private func stashLinePressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? LinePayload,
              let patch = GitDiffPatchBuilder.patch(for: payload.file, hunk: payload.hunk, line: payload.line) else { return }
        runPatchOperation("Stashing line", patch: patch) {
            try await self.repository.stashPatch($0, message: "Cormac diff card: \(payload.file.pathForGit) \(payload.line.raw.prefix(60))")
        }
    }

    @objc private func dropLinePressed(_ sender: PayloadButton) {
        guard let payload = sender.payload as? LinePayload,
              let patch = GitDiffPatchBuilder.patch(for: payload.file, hunk: payload.hunk, line: payload.line) else { return }
        confirm("Drop line?", detail: "This discards the selected line from the working tree.") {
            self.runPatchOperation("Dropping line", patch: patch) { try await self.repository.dropPatch($0) }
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

    // MARK: - Helpers

    private func location(file: DiffFile, hunk: DiffHunk, line: DiffLine?) -> DiffLocation {
        DiffLocation(
            filePath: file.pathForGit,
            hunkHeader: hunk.header,
            oldLine: line?.oldLineNumber,
            newLine: line?.newLineNumber,
            kind: line.map { prefix(for: $0.type) } ?? "hunk"
        )
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    private func smallButton(_ title: String, action: Selector) -> PayloadButton {
        let button = PayloadButton(title: title, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    private func iconButton(_ tooltip: String, title: String, action: Selector) -> PayloadButton {
        let button = PayloadButton(title: title, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.font = .systemFont(ofSize: 10, weight: .semibold)
        button.toolTip = tooltip
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    private func numberLabel(_ value: Int?) -> NSTextField {
        let label = NSTextField(labelWithString: value.map(String.init) ?? "")
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        label.textColor = .tertiaryLabelColor
        label.alignment = .right
        label.wantsLayer = true
        label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
        return label
    }

    private func prefix(for type: DiffLine.LineType) -> String {
        switch type {
        case .added: return "+"
        case .removed: return "-"
        case .context: return " "
        }
    }

    private func color(for type: DiffLine.LineType) -> NSColor {
        switch type {
        case .added:
            return NSColor.systemGreen.withAlphaComponent(0.16)
        case .removed:
            return NSColor.systemRed.withAlphaComponent(0.17)
        case .context:
            return NSColor(calibratedWhite: 0.10, alpha: 1)
        }
    }

    private func textColor(for type: DiffLine.LineType) -> NSColor {
        switch type {
        case .added:
            return NSColor(calibratedRed: 0.70, green: 0.95, blue: 0.76, alpha: 1)
        case .removed:
            return NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.70, alpha: 1)
        case .context:
            return .labelColor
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

private final class LinePayload: NSObject {
    let file: DiffFile
    let hunk: DiffHunk
    let line: DiffLine

    init(file: DiffFile, hunk: DiffHunk, line: DiffLine) {
        self.file = file
        self.hunk = hunk
        self.line = line
    }
}
