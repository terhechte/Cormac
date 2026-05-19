import AppKit
import CormacAI
import CormacDesignSystem
import SwiftUI

@MainActor
final class TerminalCommandComposerController: NSObject {
    enum Mode {
        case editing
        case generating
        case result
    }

    private let model = TerminalComposerModel()
    private let promptTextView = TerminalCommandPromptTextView()
    private let hostingController: NSHostingController<TerminalComposerView>

    private weak var activeTargetView: NSView?
    private var installedConstraints: [NSLayoutConstraint] = []
    private var heightConstraint: NSLayoutConstraint?
    private var modelConfiguration: AIModelConfiguration?
    private var terminalContext = ""
    private var workingDirectory: URL?
    private var suggestion: TerminalCommandSuggestion?
    private var onAcceptCallback: ((String) -> Void)?
    private var task: Task<Void, Never>?
    private let suggester: any TerminalCommandSuggesting

    init(suggester: any TerminalCommandSuggesting = TerminalCommandSuggester.shared) {
        self.suggester = suggester
        hostingController = NSHostingController(
            rootView: TerminalComposerView(model: model, promptTextView: promptTextView)
        )
        super.init()
        promptTextView.delegate = self
        promptTextView.onSubmit = { [weak self] in self?.submitPrompt() }
        model.onAccept = { [weak self] in self?.accept() }
        model.onRevise = { [weak self] in self?.revise() }
        model.onClose = { [weak self] in self?.dismiss() }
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
        workingDirectory = baseDirectory
        self.onAcceptCallback = onAccept
        promptTextView.pathCompletionBaseDirectory = baseDirectory
        suggestion = nil
        promptTextView.string = ""
        model.commandText = ""
        model.explanationText = ""
        model.statusText = ""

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
        modelConfiguration = nil
        terminalContext = ""
        workingDirectory = nil
        suggestion = nil
        onAcceptCallback = nil
        activeTargetView = nil
        NSLayoutConstraint.deactivate(installedConstraints)
        installedConstraints.removeAll()
        heightConstraint = nil
        hostingController.view.removeFromSuperview()
    }

    func interceptKeyDown(_ event: NSEvent) -> Bool {
        guard hostingController.view.superview != nil else { return false }
        if event.keyCode == 0x35 { // Escape
            dismiss()
            return true
        }
        guard model.mode == .result,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              (event.keyCode == 0x24 || event.keyCode == 0x4C) else {
            return false
        }
        accept()
        return true
    }

    private func install(on targetView: NSView) {
        let view = hostingController.view
        if view.superview !== targetView {
            NSLayoutConstraint.deactivate(installedConstraints)
            installedConstraints.removeAll()
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = false
            targetView.addSubview(view, positioned: .above, relativeTo: nil)

            let height = view.heightAnchor.constraint(equalToConstant: heightFor(mode: model.mode))
            heightConstraint = height
            let width = view.widthAnchor.constraint(equalTo: targetView.widthAnchor, constant: -32)
            width.priority = .defaultHigh
            installedConstraints = [
                view.centerXAnchor.constraint(equalTo: targetView.centerXAnchor),
                view.bottomAnchor.constraint(equalTo: targetView.bottomAnchor, constant: -16),
                view.leadingAnchor.constraint(greaterThanOrEqualTo: targetView.leadingAnchor, constant: 16),
                view.trailingAnchor.constraint(lessThanOrEqualTo: targetView.trailingAnchor, constant: -16),
                view.widthAnchor.constraint(lessThanOrEqualToConstant: 760),
                width,
                height,
            ]
            NSLayoutConstraint.activate(installedConstraints)
        }
        activeTargetView = targetView
    }

    private func setMode(_ mode: Mode) {
        model.mode = mode
        heightConstraint?.constant = heightFor(mode: mode)

        switch mode {
        case .editing:
            promptTextView.isEditable = true
            promptTextView.textColor = .labelColor
        case .generating:
            promptTextView.isEditable = false
            promptTextView.textColor = .secondaryLabelColor
            model.statusText = "Thinking..."
        case .result:
            promptTextView.isEditable = false
            promptTextView.textColor = .secondaryLabelColor
        }
    }

    private func heightFor(mode: Mode) -> CGFloat {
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
            model.statusText = "Describe the command you want first."
            return
        }

        suggestion = nil
        model.commandText = ""
        model.explanationText = ""
        setMode(.generating)

        task = Task { [weak self, suggester, modelConfiguration, terminalContext, workingDirectory] in
            do {
                let suggestion = try await suggester.suggestCommand(
                    request: request,
                    terminalContext: terminalContext,
                    workingDirectory: workingDirectory,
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
                    self.model.statusText = error.localizedDescription
                    self.setMode(.editing)
                    self.promptTextView.window?.makeFirstResponder(self.promptTextView)
                }
            }
        }
    }

    private func showSuggestion(_ suggestion: TerminalCommandSuggestion) {
        self.suggestion = suggestion
        model.commandText = suggestion.command
        model.explanationText = suggestion.explanation
        setMode(.result)
    }

    private func accept() {
        guard let suggestion else { return }
        let command = suggestion.command
        let acceptHandler = onAcceptCallback
        dismiss()
        DispatchQueue.main.async {
            acceptHandler?(command)
        }
    }

    private func revise() {
        task?.cancel()
        task = nil
        suggestion = nil
        model.commandText = ""
        model.explanationText = ""
        model.statusText = ""
        setMode(.editing)
        promptTextView.window?.makeFirstResponder(promptTextView)
    }
}

extension TerminalCommandComposerController: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard model.mode == .editing else { return }
        suggestion = nil
    }
}

// MARK: - SwiftUI composer

@Observable
@MainActor
final class TerminalComposerModel {
    var mode: TerminalCommandComposerController.Mode = .editing
    var statusText: String = ""
    var commandText: String = ""
    var explanationText: String = ""

    @ObservationIgnored var onAccept: (() -> Void)?
    @ObservationIgnored var onRevise: (() -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
}

struct TerminalComposerView: View {
    @Bindable var model: TerminalComposerModel
    let promptTextView: TerminalCommandPromptTextView

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            promptRow
            switch model.mode {
            case .editing:
                if !model.statusText.isEmpty {
                    statusRow
                }
            case .generating:
                statusRow
            case .result:
                responseBox
                buttonRow
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: CormacDesign.Color.composerBackground))
        .overlay(
            RoundedRectangle(cornerRadius: CormacDesign.Radius.composer)
                .stroke(Color(nsColor: CormacDesign.Color.composerBorder), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: CormacDesign.Radius.composer))
        .shadow(color: .black.opacity(0.25), radius: 18, y: -4)
    }

    private var promptRow: some View {
        HStack(alignment: .top, spacing: 10) {
            PromptTextEditor(textView: promptTextView, isEditable: model.mode == .editing)
                .frame(height: 74)
                .frame(maxWidth: .infinity)
            Button(action: { model.onClose?() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close")
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            if model.mode == .generating {
                ProgressView()
                    .controlSize(.small)
            }
            Text(model.statusText)
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private var responseBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.commandText)
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(model.explanationText)
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CormacDesign.Radius.overlay)
                .fill(Color(nsColor: CormacDesign.Color.composerResponseBackground))
        )
    }

    private var buttonRow: some View {
        HStack {
            Button("Accept") { model.onAccept?() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .frame(width: 110)
            Spacer()
            Button("Revise") { model.onRevise?() }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(width: 110)
        }
    }
}

/// SwiftUI wrapper around `TerminalCommandPromptTextView`. The text view
/// itself has to stay AppKit because its `complete(_:)`-driven `@path`
/// completion (see `PathMentionCompleter`) hangs off NSTextView APIs that
/// SwiftUI's `TextEditor` can't replicate.
struct PromptTextEditor: NSViewRepresentable {
    let textView: TerminalCommandPromptTextView
    let isEditable: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        CormacComposerStyling.applyPromptScrollStyle(scroll)

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        textView.font = .systemFont(ofSize: 15)
        textView.drawsBackground = false
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        textView.isEditable = isEditable
        textView.textColor = isEditable ? .labelColor : .secondaryLabelColor
    }
}

// MARK: - Prompt text view (AppKit; retains custom completion machinery)

@MainActor
final class TerminalCommandPromptTextView: NSTextView {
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

// MARK: - Path completion plumbing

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
