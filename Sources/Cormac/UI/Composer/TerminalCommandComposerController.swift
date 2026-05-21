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
        model.onSubmit = { [weak self] in self?.submitPrompt() }
        model.onResultHeightChange = { [weak self] height in
            self?.applyResultHeight(height)
        }
        model.onCopy = { [weak self] in self?.copyCommandToClipboard() }
    }

    /// Writes the current suggestion's command to the general pasteboard so
    /// the user can paste it into another terminal pane or app. Triggered by
    /// the copy button in the result body.
    private func copyCommandToClipboard() {
        guard let suggestion else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(suggestion.command, forType: .string)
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
        promptTextView.needsDisplay = true
        model.promptText = ""
        model.hasPromptText = false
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
            let width = view.widthAnchor.constraint(equalTo: targetView.widthAnchor, constant: -44)
            width.priority = .defaultHigh
            installedConstraints = [
                view.centerXAnchor.constraint(equalTo: targetView.centerXAnchor),
                view.bottomAnchor.constraint(equalTo: targetView.bottomAnchor, constant: -22),
                view.leadingAnchor.constraint(greaterThanOrEqualTo: targetView.leadingAnchor, constant: 22),
                view.trailingAnchor.constraint(lessThanOrEqualTo: targetView.trailingAnchor, constant: -22),
                view.widthAnchor.constraint(lessThanOrEqualToConstant: 1180),
                width,
                height,
            ]
            NSLayoutConstraint.activate(installedConstraints)
        }
        activeTargetView = targetView
    }

    private func setMode(_ mode: Mode) {
        model.mode = mode
        if mode != .result {
            heightConstraint?.constant = heightFor(mode: mode)
        }
        // For .result, the height is driven by the SwiftUI view via
        // `model.onResultHeightChange` so the card matches the measured
        // content height (capped to 200pt collapsed / 500pt expanded).

        switch mode {
        case .editing:
            promptTextView.isEditable = true
            promptTextView.textColor = CormacDesign.Color.composerPrimaryText
        case .generating:
            promptTextView.isEditable = false
            promptTextView.textColor = CormacDesign.Color.composerSecondaryText
            model.statusText = "Thinking..."
        case .result:
            promptTextView.isEditable = false
            promptTextView.textColor = CormacDesign.Color.composerSecondaryText
            model.resultIsExpanded = false
        }
    }

    private func heightFor(mode: Mode) -> CGFloat {
        switch mode {
        case .editing, .generating:
            return 220
        case .result:
            // Initial fallback used until the SwiftUI view reports its
            // measured height through `onResultHeightChange`.
            return 160
        }
    }

    /// Called by the SwiftUI result view whenever its measured/expanded
    /// height changes. We mirror that onto the AppKit height constraint so
    /// the card grows from minimal (just enough for the content) up to the
    /// expanded scroll cap.
    private func applyResultHeight(_ height: CGFloat) {
        guard model.mode == .result else { return }
        heightConstraint?.constant = max(120, min(height, 600))
    }

    private func submitPrompt() {
        guard let modelConfiguration, task == nil else { return }
        let request = promptTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else {
            model.statusText = "Describe the command you want first."
            return
        }

        suggestion = nil
        model.promptText = request
        model.hasPromptText = true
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
        let prompt = promptTextView.string
        model.promptText = prompt
        model.hasPromptText = prompt.containsVisiblePromptText
        model.statusText = ""
    }
}

// MARK: - SwiftUI composer

@Observable
@MainActor
final class TerminalComposerModel {
    var mode: TerminalCommandComposerController.Mode = .editing
    var promptText: String = ""
    var hasPromptText = false
    var statusText: String = ""
    var commandText: String = ""
    var explanationText: String = ""
    /// Whether the result body is expanded to its full (500pt-capped)
    /// height. Toggled by tapping the result content.
    var resultIsExpanded: Bool = false

    @ObservationIgnored var onAccept: (() -> Void)?
    @ObservationIgnored var onRevise: (() -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onSubmit: (() -> Void)?
    /// Fires when the user taps the copy button in the result body. The
    /// controller writes the current suggestion's command to the general
    /// pasteboard.
    @ObservationIgnored var onCopy: (() -> Void)?
    /// Fired by `TerminalComposerView` while in `.result` mode whenever the
    /// total card height needs to change (measured content height changed
    /// or the user toggled expansion). The controller binds this to its
    /// `heightConstraint`.
    @ObservationIgnored var onResultHeightChange: ((CGFloat) -> Void)?
}

struct TerminalComposerView: View {
    @Bindable var model: TerminalComposerModel
    let promptTextView: TerminalCommandPromptTextView

    /// Natural height of the result content (command + explanation +
    /// padding), reported up via a PreferenceKey from inside the ScrollView.
    @State private var measuredResultContentHeight: CGFloat = 80

    /// True briefly after the user taps the copy button — swaps the icon
    /// to a checkmark as confirmation feedback.
    @State private var copyDidConfirm: Bool = false

    // MARK: Layout constants for the result body
    private let headerHeight: CGFloat = 42
    private let resultMinBodyHeight: CGFloat = 60
    private let resultCollapsedCap: CGFloat = 200
    private let resultExpandedCap: CGFloat = 500

    /// Visible height of the result ScrollView — content height clamped to
    /// the active cap (collapsed / expanded).
    private var resultBodyHeight: CGFloat {
        let cap = model.resultIsExpanded ? resultExpandedCap : resultCollapsedCap
        return min(max(measuredResultContentHeight, resultMinBodyHeight), cap)
    }

    /// True when content overflows the collapsed cap and the user can
    /// expand the card.
    private var resultCanExpand: Bool {
        measuredResultContentHeight > resultCollapsedCap + 0.5
    }

    /// Total card height that should be applied while in `.result` mode.
    private var totalResultCardHeight: CGFloat {
        headerHeight + 1 + resultBodyHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            dividerLine
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: CormacDesign.Color.composerBackground))
        .overlay(
            RoundedRectangle(cornerRadius: shellCornerRadius)
                .stroke(Color(nsColor: CormacDesign.Color.composerBorder), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: shellCornerRadius))
        .shadow(color: Color(nsColor: CormacDesign.Color.composerShadow), radius: 24, y: -6)
        .onChange(of: totalResultCardHeight) { _, newValue in
            if model.mode == .result {
                model.onResultHeightChange?(newValue)
            }
        }
        .onChange(of: model.mode) { _, newMode in
            if newMode == .result {
                model.onResultHeightChange?(totalResultCardHeight)
            }
        }
    }

    private var shellCornerRadius: CGFloat {
        min(CormacDesign.Radius.composer, 8)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color(nsColor: CormacDesign.Color.composerBorder).opacity(0.55))
            .frame(height: 1)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            headerText
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.mode == .result {
                headerIconButton(systemImage: "pencil", help: "Revise") {
                    model.onRevise?()
                }
            }
            headerIconButton(systemImage: "xmark", help: "Close") {
                model.onClose?()
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: 42)
    }

    @ViewBuilder
    private var headerText: some View {
        switch model.mode {
        case .editing, .generating:
            Text("Ask AI how to achieve something in the cli")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                .lineLimit(1)
                .truncationMode(.tail)
        case .result:
            Text(model.promptText.isEmpty ? promptTextView.string : model.promptText)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func headerIconButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.mode {
        case .editing, .generating:
            editorArea
        case .result:
            resultArea
        }
    }

    private var editorArea: some View {
        ZStack(alignment: .bottomTrailing) {
            PromptTextEditor(textView: promptTextView, mode: model.mode, promptText: model.promptText)
                .padding(.trailing, 78)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !model.statusText.isEmpty || model.mode == .generating {
                statusRow
                    .padding(.leading, 16)
                    .padding(.bottom, 14)
                    .padding(.trailing, 78)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            actionButton(systemImage: "return.left", help: "Generate command") {
                model.onSubmit?()
            }
            .padding(.trailing, 8)
            .padding(.bottom, 8)
            .opacity(model.mode == .generating ? 0.55 : 1)
            .disabled(model.mode == .generating)
        }
        .background(Color(nsColor: CormacDesign.Color.composerPromptBackground))
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            if model.mode == .generating {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color(nsColor: CormacDesign.Color.composerPrimaryButtonBackground))
            }
            Text(model.statusText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
    }

    private var resultArea: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView(.vertical, showsIndicators: model.resultIsExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.commandText)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(model.explanationText)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 18)
                .padding(.trailing, 124)
                .padding(.top, 18)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ResultContentHeightKey.self,
                            value: proxy.size.height
                        )
                    }
                        .background(Color(nsColor: CormacDesign.Color.composerResponseBackground))
                )
            }
            .frame(height: resultBodyHeight)
            .scrollDisabled(!resultCanExpand || !model.resultIsExpanded)
            .contentShape(Rectangle())
            .onTapGesture {
                guard resultCanExpand else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.resultIsExpanded.toggle()
                }
            }
            .overlay(alignment: .bottom) {
                if resultCanExpand {
                    expandHintChip
                        .padding(.bottom, 8)
                        .padding(.trailing, 124)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 6) {
                copyButton
                actionButton(systemImage: "return.left", help: "Run command") {
                    model.onAccept?()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.trailing, 12)
            .padding(.bottom, 12)
        }
        .onPreferenceChange(ResultContentHeightKey.self) { value in
            measuredResultContentHeight = value
        }
    }

    /// Secondary button to the left of the accept/run button — copies the
    /// generated command to the clipboard. Shows a brief checkmark on tap.
    private var copyButton: some View {
        Button {
            model.onCopy?()
            withAnimation(.easeInOut(duration: 0.15)) {
                copyDidConfirm = true
            }
            // Reset the confirmation icon after a short delay.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                withAnimation(.easeInOut(duration: 0.2)) {
                    copyDidConfirm = false
                }
            }
        } label: {
            Image(systemName: copyDidConfirm ? "checkmark" : "doc.on.doc")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerButtonForeground))
                .frame(width: 42, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: CormacDesign.Color.composerButtonBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: CormacDesign.Color.composerButtonBorder), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(copyDidConfirm ? "Copied!" : "Copy command to clipboard")
    }

    /// Small chevron pill shown when content overflows; signals to the user
    /// that the card is tappable for more.
    private var expandHintChip: some View {
        HStack {
            Spacer()
            Image(systemName: model.resultIsExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color(nsColor: CormacDesign.Color.composerButtonBackground))
                )
        }
    }

    private func actionButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryButtonForeground))
                .frame(width: 42, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: CormacDesign.Color.composerPrimaryButtonBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: CormacDesign.Color.composerPrimaryButtonBorder), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// SwiftUI wrapper around `TerminalCommandPromptTextView`. The text view
/// itself has to stay AppKit because its `complete(_:)`-driven `@path`
/// completion (see `PathMentionCompleter`) hangs off NSTextView APIs that
/// SwiftUI's `TextEditor` can't replicate.
struct PromptTextEditor: NSViewRepresentable {
    let textView: TerminalCommandPromptTextView
    let mode: TerminalCommandComposerController.Mode
    let promptText: String

    func makeNSView(context: Context) -> PromptTextEditorContainerView {
        let container = PromptTextEditorContainerView()
        let scroll = container.scrollView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.backgroundColor = NSColor.clear.cgColor

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        textView.font = Self.font(for: mode)
        textView.insertionPointColor = CormacDesign.Color.composerCursor
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        scroll.documentView = textView
        return container
    }

    func updateNSView(_ container: PromptTextEditorContainerView, context: Context) {
        let scroll = container.scrollView
        let isEditable = mode == .editing
        textView.isEditable = isEditable
        textView.font = Self.font(for: mode)
        textView.textColor = isEditable
            ? CormacDesign.Color.composerPrimaryText
            : CormacDesign.Color.composerSecondaryText
        textView.textContainerInset = NSSize(width: 16, height: 16)
        textView.backgroundColor = .clear
        scroll.layer?.backgroundColor = NSColor.clear.cgColor
    }

    private static func font(for mode: TerminalCommandComposerController.Mode) -> NSFont {
        .systemFont(ofSize: 15, weight: .regular)
    }
}

@MainActor
final class PromptTextEditorContainerView: NSView {
    let scrollView = NSScrollView()

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
    }
}

// MARK: - Prompt text view (AppKit; retains custom completion machinery)

@MainActor
final class TerminalCommandPromptTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var pathCompletionBaseDirectory: URL?

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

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

/// Bubbles the natural height of the result body up from inside the
/// ScrollView so the parent view can size itself just-tall-enough (and the
/// AppKit container can resize its height constraint to match).
private struct ResultContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private extension String {
    var containsVisiblePromptText: Bool {
        unicodeScalars.contains { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar)
                && !CharacterSet.controlCharacters.contains(scalar)
                && scalar.value != 0xFFFC
        }
    }

    func localizedCaseInsensitiveContainsPrefix(_ prefix: String) -> Bool {
        range(of: prefix, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) != nil
    }
}

// MARK: - SwiftUI Previews

@MainActor
private func previewModel(
    mode: TerminalCommandComposerController.Mode,
    promptText: String = "",
    statusText: String = "",
    commandText: String = "",
    explanationText: String = ""
) -> TerminalComposerModel {
    let model = TerminalComposerModel()
    model.mode = mode
    model.promptText = promptText
    model.hasPromptText = !promptText.isEmpty
    model.statusText = statusText
    model.commandText = commandText
    model.explanationText = explanationText
    return model
}

@MainActor
private func previewTextView(_ string: String = "") -> TerminalCommandPromptTextView {
    let textView = TerminalCommandPromptTextView()
    textView.string = string
    textView.font = .systemFont(ofSize: 18, weight: .regular)
    textView.textColor = CormacDesign.Color.composerPrimaryText
    textView.drawsBackground = false
    textView.backgroundColor = .clear
    return textView
}

private struct ComposerPreviewStage<Content: View>: View {
    let title: String
    /// Optional fixed height. `nil` lets the composer size itself, which is
    /// what we want for `.result` previews so the dynamic content / expand
    /// behaviour is visible.
    var fixedHeight: CGFloat?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                .padding(.leading, 6)
            stagedContent
        }
        .padding(24)
    }

    @ViewBuilder
    private var stagedContent: some View {
        if let fixedHeight {
            content().frame(width: 720, height: fixedHeight)
        } else {
            content().frame(width: 720)
        }
    }
}

#Preview("Composer - Editing (empty)") {
    ComposerPreviewStage(title: "Editing — placeholder", fixedHeight: 220) {
        TerminalComposerView(
            model: previewModel(mode: .editing),
            promptTextView: previewTextView()
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

#Preview("Composer - Editing (typed)") {
    ComposerPreviewStage(title: "Editing — user typed", fixedHeight: 220) {
        TerminalComposerView(
            model: previewModel(
                mode: .editing,
                promptText: "How do I convert a m[p4 to avi with ffmpeg?"
            ),
            promptTextView: previewTextView("How do I convert a m[p4 to avi with ffmpeg?")
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

#Preview("Composer - Generating") {
    ComposerPreviewStage(title: "Generating", fixedHeight: 220) {
        TerminalComposerView(
            model: previewModel(
                mode: .generating,
                promptText: "How do I convert a m[p4 to avi with ffmpeg?",
                statusText: "Thinking..."
            ),
            promptTextView: previewTextView("How do I convert a m[p4 to avi with ffmpeg?")
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

#Preview("Composer - Result") {
    ComposerPreviewStage(title: "Result") {
        TerminalComposerView(
            model: previewModel(
                mode: .result,
                promptText: "How do I convert a m[p4 to avi with ffmpeg?",
                commandText: "ffmpeg -n -i input.mp4 -c:v libmp3lame -q:a 4 output.avi blah blah blah multiline important",
                explanationText: "Converts input.mp4 to output.avi and refuses to overwrite an existing file."
            ),
            promptTextView: previewTextView("How do I convert a m[p4 to avi with ffmpeg?")
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

#Preview("Composer - Both States") {
    VStack(spacing: 20) {
        TerminalComposerView(
            model: previewModel(
                mode: .editing,
                promptText: "How do I convert a m[p4 to avi with ffmpeg?"
            ),
            promptTextView: previewTextView("How do I convert a m[p4 to avi with ffmpeg?")
        )
//        .frame(width: 720, height: 220)

        TerminalComposerView(
            model: previewModel(
                mode: .result,
                promptText: "How do I convert a m[p4 to avi with ffmpeg?",
                commandText: "ffmpeg -n -i input.mp4 -c:v libmp3lame -q:a 4 output.avi blah blah blah multiline important",
                explanationText: "Converts input.mp4 to output.avi and refuses to overwrite an existing file."
            ),
            promptTextView: previewTextView("How do I convert a m[p4 to avi with ffmpeg?")
        )
//        .frame(width: 720, height: 260)
    }
    .padding(30)
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

// MARK: Previews for the expandable result

private let longCommandText = """
ffmpeg -n -i input.mp4 \\
  -c:v libx264 -preset slow -crf 20 -pix_fmt yuv420p \\
  -c:a aac -b:a 192k -ac 2 \\
  -vf "scale=1920:1080:flags=lanczos,format=yuv420p" \\
  -movflags +faststart \\
  -metadata title="Converted via Cormac" \\
  output.avi
"""

private let longExplanationText = """
Re-encodes input.mp4 into output.avi with high-quality settings: H.264 video \
(slow preset, CRF 20), AAC stereo audio at 192 kbit/s, scaled to 1080p with \
Lanczos resampling, and faststart metadata so the AVI can start playing \
before it's fully downloaded. The -n flag tells ffmpeg to refuse the \
operation if output.avi already exists, so nothing is overwritten silently.
"""

#Preview("Composer - Result (short)") {
    ComposerPreviewStage(title: "Result — short content fits naturally (< 200pt)") {
        TerminalComposerView(
            model: previewModel(
                mode: .result,
                promptText: "How do I convert mp4 to avi with ffmpeg?",
                commandText: "ffmpeg -n -i input.mp4 -c:v libmp3lame -q:a 4 output.avi",
                explanationText: "Converts input.mp4 to output.avi and refuses to overwrite."
            ),
            promptTextView: previewTextView("How do I convert mp4 to avi with ffmpeg?")
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

#Preview("Composer - Result (overflow, collapsed)") {
    ComposerPreviewStage(title: "Result — overflow: capped at 200pt, tap to expand") {
        TerminalComposerView(
            model: previewModel(
                mode: .result,
                promptText: "Re-encode this video at high quality",
                commandText: longCommandText,
                explanationText: longExplanationText
            ),
            promptTextView: previewTextView("Re-encode this video at high quality")
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}

#Preview("Composer - Result (expanded)") {
    ComposerPreviewStage(title: "Result — expanded to 500pt cap with scroll") {
        let m = previewModel(
            mode: .result,
            promptText: "Re-encode this video at high quality",
            commandText: longCommandText,
            explanationText: longExplanationText
        )
        let _ = { m.resultIsExpanded = true }()
        TerminalComposerView(
            model: m,
            promptTextView: previewTextView("Re-encode this video at high quality")
        )
    }
    .background(Color(nsColor: CormacDesign.Color.appBackground))
}
