import AppKit
import CormacAI

@MainActor
final class TerminalCommandComposerController: NSObject {
    private enum Mode {
        case editing
        case generating
        case result
    }

    private let contentView = TerminalCommandComposerContentView()
    private let promptScroll = NSScrollView()
    private let promptTextView = TerminalCommandPromptTextView()
    private let responseBox = NSView()
    private let commandField = NSTextField(labelWithString: "")
    private let explanationLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let progressIndicator = NSProgressIndicator()
    private let acceptButton = NSButton(title: "Accept", target: nil, action: nil)
    private let reviseButton = NSButton(title: "Revise", target: nil, action: nil)
    private let closeButton = NSButton(title: "×", target: nil, action: nil)

    private weak var activeTargetView: NSView?
    private var installedConstraints: [NSLayoutConstraint] = []
    private var heightConstraint: NSLayoutConstraint?
    private var modelConfiguration: AIModelConfiguration?
    private var terminalContext = ""
    private var suggestion: TerminalCommandSuggestion?
    private var onAccept: ((String) -> Void)?
    private var task: Task<Void, Never>?
    private var mode: Mode = .editing
    private weak var defaultButtonWindow: NSWindow?
    private let suggester: any TerminalCommandSuggesting

    init(suggester: any TerminalCommandSuggesting = TerminalCommandSuggester.shared) {
        self.suggester = suggester
        super.init()
        setupViews()
    }

    func show(
        attachedTo targetView: NSView,
        modelConfiguration: AIModelConfiguration,
        terminalContext: String,
        baseDirectory: URL?,
        onAccept: @escaping (String) -> Void
    ) {
        task?.cancel()
        self.modelConfiguration = modelConfiguration
        self.terminalContext = terminalContext
        self.onAccept = onAccept
        promptTextView.pathCompletionBaseDirectory = baseDirectory
        suggestion = nil
        promptTextView.string = ""
        commandField.stringValue = ""
        explanationLabel.stringValue = ""
        statusLabel.stringValue = ""

        install(on: targetView)
        setMode(.editing)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.promptTextView.window?.makeFirstResponder(self.promptTextView)
        }
    }

    func dismiss() {
        task?.cancel()
        task = nil
        clearDefaultButton()
        modelConfiguration = nil
        terminalContext = ""
        suggestion = nil
        onAccept = nil
        activeTargetView = nil
        NSLayoutConstraint.deactivate(installedConstraints)
        installedConstraints.removeAll()
        heightConstraint = nil
        contentView.removeFromSuperview()
    }

    func interceptKeyDown(_ event: NSEvent) -> Bool {
        guard contentView.superview != nil else { return false }
        if event.keyCode == 0x35 { // Escape
            dismiss()
            return true
        }
        guard mode == .result,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              (event.keyCode == 0x24 || event.keyCode == 0x4C) else {
            return false
        }
        accept(nil)
        return true
    }

    private func setupViews() {
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = 18
        contentView.layer?.borderWidth = 1
        contentView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.65).cgColor
        contentView.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor
        contentView.layer?.shadowColor = NSColor.black.cgColor
        contentView.layer?.shadowOpacity = 0.25
        contentView.layer?.shadowRadius = 18
        contentView.layer?.shadowOffset = NSSize(width: 0, height: -4)
        contentView.onCancel = { [weak self] in self?.dismiss() }
        contentView.onAccept = { [weak self] in
            guard self?.mode == .result else { return }
            self?.accept(nil)
        }

        configurePromptScroll()
        configureResponseBox()
        configureStatus()
        configureButtons()

        [promptScroll, responseBox, statusLabel, progressIndicator, acceptButton, reviseButton, closeButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            closeButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            closeButton.widthAnchor.constraint(equalToConstant: 28),
            closeButton.heightAnchor.constraint(equalToConstant: 28),

            promptScroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            promptScroll.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -12),
            promptScroll.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            promptScroll.heightAnchor.constraint(equalToConstant: 74),

            responseBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            responseBox.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            responseBox.topAnchor.constraint(equalTo: promptScroll.bottomAnchor, constant: 12),
            responseBox.heightAnchor.constraint(equalToConstant: 78),

            progressIndicator.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            progressIndicator.topAnchor.constraint(equalTo: promptScroll.bottomAnchor, constant: 14),

            statusLabel.leadingAnchor.constraint(equalTo: progressIndicator.trailingAnchor, constant: 8),
            statusLabel.centerYAnchor.constraint(equalTo: progressIndicator.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -18),

            acceptButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            acceptButton.topAnchor.constraint(equalTo: responseBox.bottomAnchor, constant: 12),
            acceptButton.widthAnchor.constraint(equalToConstant: 110),
            acceptButton.heightAnchor.constraint(equalToConstant: 32),

            reviseButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            reviseButton.centerYAnchor.constraint(equalTo: acceptButton.centerYAnchor),
            reviseButton.widthAnchor.constraint(equalToConstant: 110),
            reviseButton.heightAnchor.constraint(equalTo: acceptButton.heightAnchor),
        ])
    }

    private func configurePromptScroll() {
        promptScroll.drawsBackground = false
        promptScroll.hasVerticalScroller = true
        promptScroll.borderType = .noBorder
        promptScroll.wantsLayer = true
        promptScroll.layer?.cornerRadius = 12
        promptScroll.layer?.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.28).cgColor
        promptScroll.layer?.borderWidth = 1
        promptScroll.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor

        promptTextView.minSize = NSSize(width: 0, height: 0)
        promptTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        promptTextView.isVerticallyResizable = true
        promptTextView.isHorizontallyResizable = false
        promptTextView.autoresizingMask = [.width]
        promptTextView.textContainerInset = NSSize(width: 12, height: 10)
        promptTextView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        promptTextView.textContainer?.widthTracksTextView = true
        promptTextView.font = .systemFont(ofSize: 15)
        promptTextView.textColor = .labelColor
        promptTextView.drawsBackground = false
        promptTextView.delegate = self
        promptTextView.onSubmit = { [weak self] in self?.submitPrompt() }
        promptScroll.documentView = promptTextView
    }

    private func configureResponseBox() {
        responseBox.wantsLayer = true
        responseBox.layer?.cornerRadius = 12
        responseBox.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.78).cgColor

        commandField.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
        commandField.textColor = .labelColor
        commandField.lineBreakMode = .byTruncatingMiddle
        commandField.maximumNumberOfLines = 2
        commandField.translatesAutoresizingMaskIntoConstraints = false
        responseBox.addSubview(commandField)

        explanationLabel.font = .systemFont(ofSize: 12)
        explanationLabel.textColor = .secondaryLabelColor
        explanationLabel.lineBreakMode = .byWordWrapping
        explanationLabel.maximumNumberOfLines = 2
        explanationLabel.translatesAutoresizingMaskIntoConstraints = false
        responseBox.addSubview(explanationLabel)

        NSLayoutConstraint.activate([
            commandField.leadingAnchor.constraint(equalTo: responseBox.leadingAnchor, constant: 14),
            commandField.trailingAnchor.constraint(equalTo: responseBox.trailingAnchor, constant: -14),
            commandField.topAnchor.constraint(equalTo: responseBox.topAnchor, constant: 12),

            explanationLabel.leadingAnchor.constraint(equalTo: commandField.leadingAnchor),
            explanationLabel.trailingAnchor.constraint(equalTo: commandField.trailingAnchor),
            explanationLabel.topAnchor.constraint(equalTo: commandField.bottomAnchor, constant: 6),
            explanationLabel.bottomAnchor.constraint(lessThanOrEqualTo: responseBox.bottomAnchor, constant: -10),
        ])
    }

    private func configureStatus() {
        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isDisplayedWhenStopped = false

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
    }

    private func configureButtons() {
        acceptButton.target = self
        acceptButton.action = #selector(accept(_:))
        acceptButton.bezelStyle = .rounded
        acceptButton.controlSize = .large

        reviseButton.target = self
        reviseButton.action = #selector(revise(_:))
        reviseButton.bezelStyle = .rounded
        reviseButton.controlSize = .large

        closeButton.target = self
        closeButton.action = #selector(cancel(_:))
        closeButton.bezelStyle = .circular
        closeButton.isBordered = false
        closeButton.font = .systemFont(ofSize: 22, weight: .semibold)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.toolTip = "Close"
    }

    private func install(on targetView: NSView) {
        if contentView.superview !== targetView {
            NSLayoutConstraint.deactivate(installedConstraints)
            installedConstraints.removeAll()
            contentView.removeFromSuperview()
            contentView.translatesAutoresizingMaskIntoConstraints = false
            targetView.addSubview(contentView, positioned: .above, relativeTo: nil)

            let height = contentView.heightAnchor.constraint(equalToConstant: height(for: mode))
            heightConstraint = height
            let width = contentView.widthAnchor.constraint(equalTo: targetView.widthAnchor, constant: -32)
            width.priority = .defaultHigh
            installedConstraints = [
                contentView.centerXAnchor.constraint(equalTo: targetView.centerXAnchor),
                contentView.bottomAnchor.constraint(equalTo: targetView.bottomAnchor, constant: -16),
                contentView.leadingAnchor.constraint(greaterThanOrEqualTo: targetView.leadingAnchor, constant: 16),
                contentView.trailingAnchor.constraint(lessThanOrEqualTo: targetView.trailingAnchor, constant: -16),
                contentView.widthAnchor.constraint(lessThanOrEqualToConstant: 760),
                width,
                height,
            ]
            NSLayoutConstraint.activate(installedConstraints)
        }
        activeTargetView = targetView
    }

    private func setMode(_ mode: Mode) {
        self.mode = mode
        heightConstraint?.constant = height(for: mode)

        switch mode {
        case .editing:
            clearDefaultButton()
            promptTextView.isEditable = true
            promptTextView.textColor = .labelColor
            responseBox.isHidden = true
            acceptButton.isHidden = true
            reviseButton.isHidden = true
            statusLabel.isHidden = statusLabel.stringValue.isEmpty
            progressIndicator.stopAnimation(nil)
            progressIndicator.isHidden = true

        case .generating:
            clearDefaultButton()
            promptTextView.isEditable = false
            promptTextView.textColor = .secondaryLabelColor
            responseBox.isHidden = true
            acceptButton.isHidden = true
            reviseButton.isHidden = true
            statusLabel.stringValue = "Thinking..."
            statusLabel.isHidden = false
            progressIndicator.isHidden = false
            progressIndicator.startAnimation(nil)

        case .result:
            promptTextView.isEditable = false
            promptTextView.textColor = .secondaryLabelColor
            responseBox.isHidden = false
            acceptButton.isHidden = false
            reviseButton.isHidden = false
            statusLabel.isHidden = true
            progressIndicator.stopAnimation(nil)
            progressIndicator.isHidden = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.installDefaultButton()
                self.contentView.window?.makeFirstResponder(self.contentView)
            }
        }

        contentView.needsLayout = true
    }

    private func height(for mode: Mode) -> CGFloat {
        switch mode {
        case .editing, .generating:
            return 140
        case .result:
            return 232
        }
    }

    private func submitPrompt() {
        guard let modelConfiguration, task == nil else { return }
        let request = promptTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else {
            statusLabel.stringValue = "Describe the command you want first."
            statusLabel.isHidden = false
            return
        }

        suggestion = nil
        commandField.stringValue = ""
        explanationLabel.stringValue = ""
        setMode(.generating)

        task = Task { [weak self, suggester, modelConfiguration, terminalContext] in
            do {
                let suggestion = try await suggester.suggestCommand(
                    request: request,
                    terminalContext: terminalContext,
                    configuration: modelConfiguration
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.task = nil
                    self?.showSuggestion(suggestion)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.task = nil
                    self.statusLabel.stringValue = error.localizedDescription
                    self.setMode(.editing)
                    self.promptTextView.window?.makeFirstResponder(self.promptTextView)
                }
            }
        }
    }

    private func showSuggestion(_ suggestion: TerminalCommandSuggestion) {
        self.suggestion = suggestion
        commandField.stringValue = suggestion.command
        explanationLabel.stringValue = suggestion.explanation
        setMode(.result)
    }

    private func installDefaultButton() {
        guard let window = contentView.window,
              let buttonCell = acceptButton.cell as? NSButtonCell else { return }
        window.defaultButtonCell = buttonCell
        defaultButtonWindow = window
    }

    private func clearDefaultButton() {
        if defaultButtonWindow?.defaultButtonCell === acceptButton.cell {
            defaultButtonWindow?.defaultButtonCell = nil
        }
        defaultButtonWindow = nil
    }

    @objc private func accept(_ sender: Any?) {
        guard let suggestion else { return }
        let command = suggestion.command
        let acceptHandler = onAccept
        dismiss()
        DispatchQueue.main.async {
            acceptHandler?(command)
        }
    }

    @objc private func revise(_ sender: Any?) {
        task?.cancel()
        task = nil
        suggestion = nil
        commandField.stringValue = ""
        explanationLabel.stringValue = ""
        statusLabel.stringValue = ""
        setMode(.editing)
        promptTextView.window?.makeFirstResponder(promptTextView)
    }

    @objc private func cancel(_ sender: Any?) {
        dismiss()
    }
}

extension TerminalCommandComposerController: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard mode == .editing else { return }
        suggestion = nil
    }
}

@MainActor
private final class TerminalCommandComposerContentView: NSView {
    var onCancel: (() -> Void)?
    var onAccept: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           (event.keyCode == 0x24 || event.keyCode == 0x4C) {
            onAccept?()
            return
        }
        super.keyDown(with: event)
    }

    override var acceptsFirstResponder: Bool { true }
}

@MainActor
private final class TerminalCommandPromptTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var pathCompletionBaseDirectory: URL?

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76),
           !event.modifierFlags.contains(.shift) {
            onSubmit?()
            return
        }
        super.keyDown(with: event)

        guard shouldRequestPathCompletion(after: event) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.complete(nil)
        }
    }

    override var rangeForUserCompletion: NSRange {
        pathCompletionToken(in: selectedRange().location)?.range ?? super.rangeForUserCompletion
    }

    override func completions(
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>
    ) -> [String]? {
        guard let token = pathCompletionToken(in: selectedRange().location),
              token.range.location == charRange.location,
              token.range.length == charRange.length else {
            return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
        }

        index.pointee = 0
        return PathMentionCompleter(baseDirectory: pathCompletionBaseDirectory)
            .completions(for: token.text)
    }

    private func shouldRequestPathCompletion(after event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let characters = event.characters,
              characters.count == 1,
              let scalar = characters.unicodeScalars.first else {
            return false
        }
        if characters == "@" { return true }
        guard pathCompletionToken(in: selectedRange().location) != nil else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
            || CharacterSet(charactersIn: "/._-~").contains(scalar)
    }

    private func pathCompletionToken(in cursorLocation: Int) -> (range: NSRange, text: String)? {
        let storage = string as NSString
        let cursor = min(max(cursorLocation, 0), storage.length)
        guard cursor <= storage.length else { return nil }

        var start = cursor
        while start > 0 {
            let character = storage.character(at: start - 1)
            if let scalar = UnicodeScalar(UInt32(character)),
               CharacterSet.whitespacesAndNewlines.contains(scalar) {
                break
            }
            start -= 1
        }

        let range = NSRange(location: start, length: cursor - start)
        guard range.length > 0 else { return nil }
        let token = storage.substring(with: range)
        guard token.hasPrefix("@") else { return nil }
        return (range, token)
    }
}

private struct PathMentionCompleter {
    private static let maxCompletions = 80

    let baseDirectory: URL?

    func completions(for token: String) -> [String] {
        guard token.hasPrefix("@") else { return [] }
        let query = String(token.dropFirst())
        let resolved = resolve(query: query)
        guard let directory = resolved.directory else { return [] }

        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        let showHidden = resolved.partialName.hasPrefix(".")
        let matches = contents.compactMap { url -> PathCompletionCandidate? in
            let name = url.lastPathComponent
            guard showHidden || !name.hasPrefix(".") else { return nil }
            guard resolved.partialName.isEmpty || name.localizedCaseInsensitiveContainsPrefix(resolved.partialName) else {
                return nil
            }
            let isDirectory = ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
            return PathCompletionCandidate(name: name, isDirectory: isDirectory)
        }

        return matches
            .sorted()
            .prefix(Self.maxCompletions)
            .map { candidate in
                resolved.replacementPrefix + candidate.name + (candidate.isDirectory ? "/" : "")
            }
    }

    private func resolve(query: String) -> PathCompletionQuery {
        if query.hasPrefix("/") {
            return resolveAbsolute(query)
        }
        if query.hasPrefix("~") {
            return resolveHome(query)
        }
        return resolveRelative(query)
    }

    private func resolveAbsolute(_ query: String) -> PathCompletionQuery {
        let split = splitPath(query)
        let directoryPath = split.parent.isEmpty ? "/" : split.parent
        return PathCompletionQuery(
            directory: URL(fileURLWithPath: directoryPath, isDirectory: true),
            partialName: split.partial,
            replacementPrefix: "@\(split.prefix)"
        )
    }

    private func resolveHome(_ query: String) -> PathCompletionQuery {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let rawRelative = String(query.dropFirst())
        let relative = rawRelative.hasPrefix("/") ? String(rawRelative.dropFirst()) : rawRelative
        let split = splitPath(relative)
        let directory = split.parent.isEmpty
            ? home
            : home.appendingPathComponent(split.parent, isDirectory: true)
        let replacementPrefix = rawRelative.hasPrefix("/")
            ? "@~/\(split.prefix)"
            : "@~\(split.prefix)"
        return PathCompletionQuery(
            directory: directory,
            partialName: split.partial,
            replacementPrefix: replacementPrefix
        )
    }

    private func resolveRelative(_ query: String) -> PathCompletionQuery {
        let base = baseDirectory ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let split = splitPath(query)
        let directory = split.parent.isEmpty
            ? base
            : base.appendingPathComponent(split.parent, isDirectory: true)
        return PathCompletionQuery(
            directory: directory,
            partialName: split.partial,
            replacementPrefix: "@\(split.prefix)"
        )
    }

    private func splitPath(_ path: String) -> (parent: String, partial: String, prefix: String) {
        guard !path.isEmpty else { return ("", "", "") }
        if path.hasSuffix("/") {
            return (String(path.dropLast()), "", path)
        }
        let nsPath = path as NSString
        let parent = nsPath.deletingLastPathComponent
        let partial = nsPath.lastPathComponent
        let normalizedParent = parent == "." ? "" : parent
        let prefix = normalizedParent.isEmpty ? "" : "\(normalizedParent)/"
        return (normalizedParent, partial, prefix)
    }
}

private struct PathCompletionQuery {
    let directory: URL?
    let partialName: String
    let replacementPrefix: String
}

private struct PathCompletionCandidate: Comparable {
    let name: String
    let isDirectory: Bool

    static func < (lhs: PathCompletionCandidate, rhs: PathCompletionCandidate) -> Bool {
        if lhs.isDirectory != rhs.isDirectory {
            return lhs.isDirectory && !rhs.isDirectory
        }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

private extension String {
    func localizedCaseInsensitiveContainsPrefix(_ prefix: String) -> Bool {
        range(of: prefix, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) != nil
    }
}
