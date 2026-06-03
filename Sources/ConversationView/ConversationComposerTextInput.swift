import AppKit
import SwiftUI
import VikerKit

struct ConversationComposerTextInput: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let vimEnabled: Bool
    let maximumHeight: CGFloat
    let workspaceRootURL: URL?
    let extensionItems: [ConversationExtensionItem]
    let skills: [ConversationSkill]
    let focusRequestID: UUID?
    let onExtensionSelected: (ConversationExtensionItem) -> Void
    let onSubmit: () -> Void

    func makeNSView(context: Context) -> ConversationComposerTextInputView {
        let view = ConversationComposerTextInputView()
        view.onTextChange = { text = $0 }
        return view
    }

    func updateNSView(_ view: ConversationComposerTextInputView, context: Context) {
        view.onTextChange = { text = $0 }
        view.configure(
            text: text,
            placeholder: placeholder,
            font: .systemFont(ofSize: fontSize),
            vimEnabled: vimEnabled,
            maximumHeight: maximumHeight,
            workspaceRootURL: workspaceRootURL,
            extensionItems: extensionItems,
            skills: skills,
            onExtensionSelected: onExtensionSelected,
            onSubmit: onSubmit
        )
        view.focusIfNeeded(requestID: focusRequestID)
    }
}

final class ConversationComposerTextInputView: NSView {
    private static let autosuggestionAtSign = UnicodeScalar(64)!
    private static let autosuggestionSlash = UnicodeScalar(47)!
    private static let newlineScalar = UnicodeScalar(10)!
    private static let editorCornerRadius: CGFloat = 8

    private let placeholderLabel = NSTextField(labelWithString: "")
    private let errorLabel = NSTextField(labelWithString: "")
    private var component: VikerEditorComponent?
    private var componentView: NSView?
    private var keyMonitor: Any?
    private var pollTimer: Timer?
    private var lastFocusRequestID: UUID?
    private var measuredWidth: CGFloat = 0
    private var maximumHeight: CGFloat = 126
    private var lastKnownText = ""
    private var currentVimEnabled: Bool?
    private var currentWorkspaceRootURL: URL?
    private var extensionItems: [ConversationExtensionItem] = []
    private var extensionItemsByID: [String: ConversationExtensionItem] = [:]
    private var skills: [ConversationSkill] = []

    var onTextChange: ((String) -> Void)?
    var onExtensionSelected: ((ConversationExtensionItem) -> Void)?
    var onSubmit: (() -> Void)?

    deinit {
        MainActor.assumeIsolated {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
            }
            pollTimer?.invalidate()
            component?.willClose()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        component?.makeFirstResponder()
        return true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: maximumHeight)
    }

    override func layout() {
        super.layout()
        component?.viewportDidChange()
        if abs(bounds.width - measuredWidth) > 0.5 {
            measuredWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    func configure(
        text: String,
        placeholder: String,
        font: NSFont,
        vimEnabled: Bool,
        maximumHeight: CGFloat,
        workspaceRootURL: URL?,
        extensionItems: [ConversationExtensionItem],
        skills: [ConversationSkill],
        onExtensionSelected: @escaping (ConversationExtensionItem) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        self.onSubmit = onSubmit
        self.onExtensionSelected = onExtensionSelected
        self.extensionItems = extensionItems
        self.extensionItemsByID = Dictionary(uniqueKeysWithValues: extensionItems.map { ($0.id, $0) })
        self.skills = skills

        placeholderLabel.font = font
        placeholderLabel.stringValue = placeholder
        if abs(self.maximumHeight - maximumHeight) > 0.5 {
            self.maximumHeight = maximumHeight
            invalidateIntrinsicContentSize()
        }

        let standardizedWorkspaceRootURL = workspaceRootURL?.standardizedFileURL
        let shouldRebuild = component == nil
            || currentVimEnabled != vimEnabled
            || currentWorkspaceRootURL != standardizedWorkspaceRootURL

        if shouldRebuild {
            rebuildComponent(
                initialText: text,
                vimEnabled: vimEnabled,
                workspaceRootURL: standardizedWorkspaceRootURL
            )
            return
        }

        if text != lastKnownText, !isComponentFirstResponder || text.isEmpty {
            setComponentText(text)
        }
    }

    func focusIfNeeded(requestID: UUID?) {
        guard let requestID, requestID != lastFocusRequestID else { return }
        lastFocusRequestID = requestID
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.component?.makeFirstResponder()
        }
    }

    private func setup() {
        setContentHuggingPriority(.defaultLow, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)

        placeholderLabel.textColor = .placeholderTextColor
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false

        errorLabel.textColor = .systemRed
        errorLabel.font = .systemFont(ofSize: 12)
        errorLabel.lineBreakMode = .byTruncatingTail
        errorLabel.isHidden = true
        errorLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(placeholderLabel)
        addSubview(errorLabel)

        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            placeholderLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),

            errorLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        installKeyMonitor()
        startTextPolling()
        updatePlaceholderVisibility()
    }

    private func rebuildComponent(initialText: String, vimEnabled: Bool, workspaceRootURL: URL?) {
        component?.willClose()
        componentView?.removeFromSuperview()
        component = nil
        componentView = nil

        do {
            let editor = VikerEditor.fromText(text: initialText)
            let configuration = VikerEditorConfiguration(
                colorScheme: .dark,
                showsStatusBar: false,
                toolbarItems: [],
                loadsLSPs: false,
                initialMode: .insert,
                disablesNormalMode: !vimEnabled,
                showsLineNumbers: false,
                autosaves: false,
                workspaceRootURL: nil,
                enablesAutosuggestions: true,
                enablesMentionSuggestions: true,
                enablesSlashCommandSuggestions: true
            )
            let newComponent = try VikerEditorComponent(editor: editor, url: nil, configuration: configuration)
            newComponent.contextSuggestionProvider = { [weak self] request in
                self?.pathContextSuggestions(query: request.query) ?? []
            }
            newComponent.slashCommandProvider = { [weak self] request in
                self?.slashCommands(matching: request.query) ?? []
            }
            newComponent.onSlashCommandSelected = { [weak self] command in
                self?.handleSlashCommandSelected(command)
            }

            let view = newComponent.view
            view.translatesAutoresizingMaskIntoConstraints = false
            Self.configureComposerHostView(view)
            addSubview(view, positioned: .below, relativeTo: placeholderLabel)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.trailingAnchor.constraint(equalTo: trailingAnchor),
                view.topAnchor.constraint(equalTo: topAnchor),
                view.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            Self.configureComposerScrollViews(in: view)
            DispatchQueue.main.async {
                Self.configureComposerHostView(view)
                Self.configureComposerScrollViews(in: view)
            }

            component = newComponent
            componentView = view
            currentVimEnabled = vimEnabled
            currentWorkspaceRootURL = workspaceRootURL
            errorLabel.isHidden = true
            setComponentText(initialText)
        } catch {
            errorLabel.stringValue = "Editor unavailable: \(error.localizedDescription)"
            errorLabel.isHidden = false
            lastKnownText = initialText
            updatePlaceholderVisibility()
        }
    }

    private func setComponentText(_ text: String) {
        guard let component else {
            lastKnownText = text
            updatePlaceholderVisibility()
            invalidateIntrinsicContentSize()
            return
        }

        do {
            try component.vikerEditor.setText(text: text)
            let end = Self.endPosition(in: text)
            _ = try component.vikerEditor.setCursor(row: end.row, column: end.column)
            component.viewportDidChange()
            lastKnownText = text
            updatePlaceholderVisibility()
            invalidateIntrinsicContentSize()
            onTextChange?(text)
        } catch {
            errorLabel.stringValue = "Editor update failed: \(error.localizedDescription)"
            errorLabel.isHidden = false
        }
    }

    private func syncTextFromComponent(notify: Bool) {
        guard let component, let text = try? component.vikerEditor.text(), text != lastKnownText else {
            return
        }
        lastKnownText = text
        updatePlaceholderVisibility()
        invalidateIntrinsicContentSize()
        if notify {
            onTextChange?(text)
        }
    }

    private func pathContextSuggestions(query: String) -> [VikerEditorContextSuggestion] {
        guard let currentWorkspaceRootURL else { return [] }
        let completer = ConversationPathMentionCompleter(baseDirectory: currentWorkspaceRootURL)
        return completer.suggestions(for: "@\(query)").map { suggestion in
            VikerEditorContextSuggestion(
                id: "cormac:path:\(suggestion.path)",
                title: suggestion.name,
                subtitle: suggestion.displayPath,
                detail: suggestion.path,
                category: suggestion.kind == .directory ? "Folders" : "Files",
                systemImageName: suggestion.kind == .directory ? "folder" : "doc.text",
                insertText: suggestion.replacementText,
                fileURL: URL(fileURLWithPath: suggestion.path)
            )
        }
    }

    private func slashCommands(matching query: String) -> [VikerEditorSlashCommand] {
        let extensionCommands = extensionItems.map { item in
            VikerEditorSlashCommand(
                id: item.id,
                title: item.title,
                subtitle: item.subtitle,
                category: slashCommandCategory(for: item),
                systemImageName: item.symbolName,
                insertText: slashCommandInsertText(for: item),
                action: item.id.hasPrefix("command:") ? nil : {}
            )
        }

        let skillCommands = skills
            .filter(\.isEnabled)
            .map { skill in
                VikerEditorSlashCommand(
                    id: "skill:\(skill.id)",
                    title: skill.name,
                    subtitle: skill.description,
                    category: "Skills",
                    systemImageName: "sparkles",
                    insertText: "$\(skill.name) "
                )
            }

        return (extensionCommands + skillCommands).filter { command in
            Self.matchesSlashCommand(command, query: query)
        }
    }

    private func slashCommandCategory(for item: ConversationExtensionItem) -> String {
        if item.id.hasPrefix("mode:") {
            return "Modes"
        }
        if item.id.hasPrefix("command:") {
            return "Runtime Commands"
        }
        if item.id.hasPrefix("config:") {
            return "Configuration"
        }
        return "Extensions"
    }

    private func slashCommandInsertText(for item: ConversationExtensionItem) -> String? {
        let prefix = "command:"
        guard item.id.hasPrefix(prefix) else { return nil }
        let commandName = String(item.id.dropFirst(prefix.count))
        return commandName.hasPrefix("/") ? "\(commandName) " : "/\(commandName) "
    }

    private func handleSlashCommandSelected(_ command: VikerEditorSlashCommand) {
        guard !command.id.hasPrefix("command:"),
              let item = extensionItemsByID[command.id] else {
            syncTextFromComponent(notify: true)
            return
        }
        onExtensionSelected?(item)
        syncTextFromComponent(notify: true)
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isComponentFirstResponder else { return event }
            if self.shouldSubmit(for: event) {
                self.syncTextFromComponent(notify: true)
                self.onSubmit?()
                return nil
            }
            DispatchQueue.main.async { [weak self] in
                self?.syncTextFromComponent(notify: true)
            }
            return event
        }
    }

    private func startTextPolling() {
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncTextFromComponent(notify: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func shouldSubmit(for event: NSEvent) -> Bool {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        guard isReturn else { return false }

        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard flags.intersection([.control, .option]).isEmpty else { return false }
        guard !flags.contains(.shift) else { return false }

        if flags.contains(.command) {
            return true
        }

        return !hasMatchingAutosuggestionToken()
    }

    private var isComponentFirstResponder: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder == self || responder.isDescendant(of: self)
    }

    private func hasMatchingAutosuggestionToken() -> Bool {
        guard let component,
              let snapshot = try? component.vikerEditor.snapshot(),
              let token = Self.currentAutosuggestionToken(in: snapshot.text, cursor: snapshot.cursor) else {
            return false
        }

        switch token.trigger {
        case Self.autosuggestionAtSign:
            return !pathContextSuggestions(query: token.query).isEmpty
        case Self.autosuggestionSlash:
            return !slashCommands(matching: token.query).isEmpty
        default:
            return false
        }
    }

    private func updatePlaceholderVisibility() {
        placeholderLabel.isHidden = !lastKnownText.isEmpty
    }

    private static func configureComposerScrollViews(in view: NSView) {
        if let scrollView = view as? NSScrollView {
            scrollView.hasHorizontalScroller = false
            scrollView.hasVerticalScroller = true
            scrollView.autohidesScrollers = true
            scrollView.scrollerStyle = .overlay
            scrollView.horizontalScrollElasticity = .none
            scrollView.verticalScrollElasticity = .none
            scrollView.drawsBackground = true
            scrollView.borderType = .noBorder
        }

        for subview in view.subviews {
            configureComposerScrollViews(in: subview)
        }
    }

    private static func configureComposerHostView(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.cornerRadius = editorCornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
    }

    private static func matchesSlashCommand(_ command: VikerEditorSlashCommand, query: String) -> Bool {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return true }
        return [command.id, command.title, command.subtitle, command.detail, command.category]
            .compactMap { $0 }
            .joined(separator: " ")
            .localizedCaseInsensitiveContains(trimmedQuery)
    }

    private static func endPosition(in text: String) -> VikerPosition {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let lastLine = lines.last else {
            return VikerPosition(row: 0, column: 0)
        }
        return VikerPosition(
            row: UInt64(max(lines.count - 1, 0)),
            column: UInt64(lastLine.unicodeScalars.count)
        )
    }

    private static func currentAutosuggestionToken(
        in text: String,
        cursor: VikerPosition
    ) -> (trigger: UnicodeScalar, query: String)? {
        let cursorOffset = scalarOffset(in: text, row: cursor.row, column: cursor.column)
        let scalars = Array(text.unicodeScalars)
        guard cursorOffset > 0, cursorOffset <= scalars.count else { return nil }

        var start = cursorOffset
        while start > 0 {
            let previous = scalars[start - 1]
            if previous == newlineScalar || CharacterSet.whitespacesAndNewlines.contains(previous) {
                break
            }
            start -= 1
        }

        guard start < cursorOffset,
              scalars[start] == autosuggestionAtSign || scalars[start] == autosuggestionSlash else {
            return nil
        }

        let queryStart = min(start + 1, cursorOffset)
        let query = String(String.UnicodeScalarView(scalars[queryStart..<cursorOffset]))
        return (scalars[start], query)
    }

    private static func scalarOffset(in text: String, row targetRow: UInt64, column targetColumn: UInt64) -> Int {
        var row: UInt64 = 0
        var column: UInt64 = 0
        var offset = 0

        for scalar in text.unicodeScalars {
            if row == targetRow && column >= targetColumn {
                return offset
            }

            offset += 1
            if scalar == newlineScalar {
                row += 1
                column = 0
                if row > targetRow {
                    return offset
                }
            } else {
                column += 1
            }
        }

        return offset
    }
}
