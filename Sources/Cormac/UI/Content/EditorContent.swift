import AppKit
import ConversationView
import CormacDesignSystem
import CormacVimBindings
import VikerKit

typealias EditorLocation = VikerEditorLocation

@MainActor
final class EditorContent: NSObject, WorkspaceEntryContent {
    private let component: VikerEditorComponent
    private let exposesHeaderControls: Bool
    private let vimBindingsEnabled: Bool
    private var workspaceRootURL: URL?
    private var vimModePollTimer: Timer?
    private var lastNotifiedVimMode: VimMode?
    private var actionLspWorkspace: VikerLspWorkspace?
    private var actionLspWorkspaceRootURL: URL?
    private var actionLspDocument: VikerLspDocument?
    private var pendingWorkspaceSymbolsRequestID: UInt64?
    private weak var editorActionMenuAnchorView: NSView?

    private(set) var title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onOpenFile: ((URL) -> Void)?
    var onOpenLocation: ((EditorLocation) -> Void)?
    var onFileURLChange: ((URL) -> Void)?
    var onVimModeChange: ((VimMode) -> Void)?

    var currentDocumentURL: URL? { component.currentDocumentURL }
    var view: NSView { component.view }
    var isProcessAlive: Bool { component.isProcessAlive }
    var showsHeaderVimModeControl: Bool { exposesHeaderControls && vimBindingsEnabled }
    var headerVimMode: VimMode { currentHeaderVimMode() }

    init(
        url: URL,
        showsToolbar: Bool = true,
        autosaves: Bool = false,
        autosaveDelay: TimeInterval = 0.7,
        forcedSyntaxLanguage: VikerSyntaxLanguage? = nil,
        workspaceRootURL: URL? = nil,
        loadsLSPs: Bool = true,
        vimBindingsEnabled: Bool = AppPreferences.shared.vimBindingsEnabled
    ) throws {
        let standardizedWorkspaceRootURL = workspaceRootURL?.standardizedFileURL
        let configuration = VikerEditorConfiguration(
            colorScheme: .dark,
            showsStatusBar: true,
            toolbarItems: [],
            loadsLSPs: loadsLSPs,
            initialMode: .normal,
            disablesNormalMode: !vimBindingsEnabled,
            showsLineNumbers: true,
            autosaves: autosaves,
            autosaveDelay: autosaveDelay,
            forcedSyntaxLanguage: forcedSyntaxLanguage,
            workspaceRootURL: standardizedWorkspaceRootURL,
            enablesAutosuggestions: true,
            enablesMentionSuggestions: true
        )
        self.exposesHeaderControls = showsToolbar
        self.vimBindingsEnabled = vimBindingsEnabled
        self.workspaceRootURL = standardizedWorkspaceRootURL
        self.component = try VikerEditorComponent(url: url, configuration: configuration)
        self.title = component.title
        super.init()

        component.contextSuggestionProvider = { request in
            Self.pathContextSuggestions(for: request)
        }

        component.onTitleChange = { [weak self] newTitle in
            self?.title = newTitle
            self?.onTitleChange?(newTitle)
        }
        component.onBecomeActive = { [weak self] in
            self?.onBecomeActive?()
        }
        component.onOpenFile = { [weak self] url in
            self?.onOpenFile?(url)
        }
        component.onOpenLocation = { [weak self] location in
            self?.onOpenLocation?(location)
        }
        component.onFileURLChange = { [weak self] url in
            self?.resetActionLspDocument()
            self?.onFileURLChange?(url)
        }

        startVimModePollingIfNeeded()
    }

    func makeFirstResponder() {
        component.makeFirstResponder()
    }

    func viewportDidChange() {
        component.viewportDidChange()
    }

    func willClose() {
        vimModePollTimer?.invalidate()
        vimModePollTimer = nil
        resetActionLspWorkspace()
        component.willClose()
    }


    func flushPendingAutosave() {
        component.flushPendingAutosave()
    }

    func setWorkspaceRoot(_ rootURL: URL?) {
        workspaceRootURL = rootURL?.standardizedFileURL
        resetActionLspWorkspace()
        component.setWorkspaceRoot(rootURL)
    }

    func jumpTo(row: UInt64, column: UInt64) {
        component.jumpTo(row: row, column: column)
    }

    func save() {
        component.save()
    }

    func toggleVimMode() {
        guard showsHeaderVimModeControl else { return }

        do {
            let mode = try component.vikerEditor.mode()
            if Self.headerVimMode(for: mode) == .insert {
                _ = try component.vikerEditor.processKey(
                    event: VikerKeyEvent(key: .escape, text: nil, ctrl: false, alt: false)
                )
            } else {
                if mode != .normal {
                    _ = try component.vikerEditor.processKey(
                        event: VikerKeyEvent(key: .escape, text: nil, ctrl: false, alt: false)
                    )
                }
                _ = try component.vikerEditor.processKey(
                    event: VikerKeyEvent(key: .character, text: "i", ctrl: false, alt: false)
                )
            }
            component.viewportDidChange()
            component.makeFirstResponder()
            notifyVimModeChangeIfNeeded(force: true)
        } catch {
            presentEditorActionError("Could not switch editor mode: \(error.localizedDescription)")
        }
    }

    func showEditorActionsMenu(from anchorView: NSView?) {
        editorActionMenuAnchorView = anchorView

        let menu = NSMenu()
        let symbolsItem = NSMenuItem(
            title: "Workspace Symbols",
            action: #selector(showWorkspaceSymbolsFromMenu(_:)),
            keyEquivalent: ""
        )
        symbolsItem.target = self
        menu.addItem(symbolsItem)

        menu.addItem(NSMenuItem.separator())

        let lspItem = NSMenuItem(title: "LSP", action: nil, keyEquivalent: "")
        let lspMenu = NSMenu(title: "LSP")
        populateLspMenu(lspMenu)
        menu.addItem(lspItem)
        menu.setSubmenu(lspMenu, for: lspItem)

        let installItem = NSMenuItem(
            title: "Install LSP",
            action: #selector(copyLspInstallHintFromMenu(_:)),
            keyEquivalent: ""
        )
        installItem.target = self
        installItem.representedObject = makeCurrentLspPayload(command: .install)
        installItem.isEnabled = (installItem.representedObject as? EditorLspActionPayload)?.serverInfo?.installed == false
        menu.addItem(installItem)

        popUp(menu, from: anchorView)
    }

    private func startVimModePollingIfNeeded() {
        guard showsHeaderVimModeControl else { return }
        // Block-based with a weak capture: a target/selector timer would
        // retain self via the run loop and keep the editor alive forever if
        // the entry is torn down without willClose(). If self is gone the
        // timer invalidates itself, so no deinit backstop is needed.
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                self.notifyVimModeChangeIfNeeded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        vimModePollTimer = timer
    }

    private func notifyVimModeChangeIfNeeded(force: Bool = false) {
        guard showsHeaderVimModeControl else { return }
        let mode = currentHeaderVimMode()
        guard force || mode != lastNotifiedVimMode else { return }
        lastNotifiedVimMode = mode
        onVimModeChange?(mode)
    }

    private func currentHeaderVimMode() -> VimMode {
        guard let mode = try? component.vikerEditor.mode() else {
            return .insert
        }
        return Self.headerVimMode(for: mode)
    }

    private static func headerVimMode(for mode: VikerMode) -> VimMode {
        switch mode {
        case .insert, .replace:
            return .insert
        case .normal, .visual, .visualLine, .visualBlock, .command, .search:
            return .normal
        }
    }

    private func populateLspMenu(_ menu: NSMenu) {
        guard let language = try? component.vikerEditor.syntaxLanguage() else {
            addDisabledMenuItem("No LSP for this file", to: menu)
            return
        }

        let workspace: VikerLspWorkspace
        do {
            workspace = try ensureActionLspWorkspace()
        } catch {
            addDisabledMenuItem("LSP unavailable", to: menu)
            return
        }

        let serverInfo = lspServerInfo(for: language, workspace: workspace)
        let status = lspStatus(for: language, workspace: workspace)
        let isRunning = status?.running == true
        let statusTitle: String
        if isRunning {
            statusTitle = status?.initialized == true ? "LSP Active" : "LSP Starting"
        } else {
            statusTitle = "LSP Off"
        }
        addDisabledMenuItem(statusTitle, to: menu)
        menu.addItem(NSMenuItem.separator())

        if isRunning {
            addLspAction("Turn Off LSP", command: .stop, language: language, serverInfo: serverInfo, to: menu)
            addLspAction("Restart LSP", command: .restart, language: language, serverInfo: serverInfo, to: menu)
            return
        }

        if let serverInfo, serverInfo.installed {
            addLspAction("Start \(serverInfo.name)", command: .start, language: language, serverInfo: serverInfo, to: menu)
        } else if let serverInfo, !serverInfo.installed {
            addDisabledMenuItem("\(serverInfo.name) is not installed", to: menu)
            addLspAction("Install LSP", command: .install, language: language, serverInfo: serverInfo, to: menu)
        } else {
            addDisabledMenuItem("No LSP server configured", to: menu)
        }
    }

    private func addDisabledMenuItem(_ title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func addLspAction(
        _ title: String,
        command: EditorLspActionCommand,
        language: VikerSyntaxLanguage,
        serverInfo: VikerLspServerInfo?,
        to menu: NSMenu
    ) {
        let action = command == .install
            ? #selector(copyLspInstallHintFromMenu(_:))
            : #selector(performLspActionFromMenu(_:))
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = EditorLspActionPayload(
            command: command,
            language: language,
            serverInfo: serverInfo
        )
        menu.addItem(item)
    }

    private func makeCurrentLspPayload(command: EditorLspActionCommand) -> EditorLspActionPayload? {
        guard let language = try? component.vikerEditor.syntaxLanguage() else { return nil }
        let workspace = try? ensureActionLspWorkspace()
        let serverInfo = workspace.flatMap { lspServerInfo(for: language, workspace: $0) }
            ?? lspServerInfoFromEditor(for: language)
        return EditorLspActionPayload(command: command, language: language, serverInfo: serverInfo)
    }

    @objc private func showWorkspaceSymbolsFromMenu(_ sender: NSMenuItem) {
        showWorkspaceSymbols(from: editorActionMenuAnchorView)
    }

    private func showWorkspaceSymbols(from anchorView: NSView?) {
        guard pendingWorkspaceSymbolsRequestID == nil else { return }
        guard let language = try? component.vikerEditor.syntaxLanguage() else {
            presentEditorActionError("No LSP is available for this file type.")
            return
        }

        do {
            let workspace = try ensureActionLspWorkspace()
            try syncActionLspDocument(in: workspace)

            if lspStatus(for: language, workspace: workspace)?.running != true {
                guard let serverInfo = lspServerInfo(for: language, workspace: workspace),
                      serverInfo.installed else {
                    copyLspInstallHint(lspServerInfo(for: language, workspace: workspace))
                    return
                }
                _ = try workspace.startLsp(language: language)
            }

            let request = try workspace.requestWorkspaceSymbols(language: language, query: "")
            guard let requestID = request.id else {
                presentWorkspaceSymbols([], from: anchorView)
                return
            }

            if request.completed {
                presentWorkspaceSymbols(try workspace.workspaceSymbols(requestId: requestID), from: anchorView)
            } else {
                pendingWorkspaceSymbolsRequestID = requestID
                pollWorkspaceSymbols(requestID: requestID, workspace: workspace, anchorView: anchorView, remainingAttempts: 30)
            }
        } catch {
            presentEditorActionError("Could not load workspace symbols: \(error.localizedDescription)")
        }
    }

    private func pollWorkspaceSymbols(
        requestID: UInt64,
        workspace: VikerLspWorkspace,
        anchorView: NSView?,
        remainingAttempts: Int
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak anchorView] in
            guard let self else { return }
            do {
                let events = try workspace.pollLsp()
                if let errorEvent = events.first(where: { $0.kind == .error && $0.requestId == requestID }) {
                    self.pendingWorkspaceSymbolsRequestID = nil
                    self.presentEditorActionError(errorEvent.message ?? "LSP failed to return workspace symbols.")
                    return
                }
                if events.contains(where: { $0.kind == .workspaceSymbolsUpdated && $0.requestId == requestID }) {
                    self.pendingWorkspaceSymbolsRequestID = nil
                    self.presentWorkspaceSymbols(try workspace.workspaceSymbols(requestId: requestID), from: anchorView)
                    return
                }
                guard remainingAttempts > 0 else {
                    self.pendingWorkspaceSymbolsRequestID = nil
                    self.presentEditorActionError("Timed out while loading workspace symbols.")
                    return
                }
                self.pollWorkspaceSymbols(
                    requestID: requestID,
                    workspace: workspace,
                    anchorView: anchorView,
                    remainingAttempts: remainingAttempts - 1
                )
            } catch {
                self.pendingWorkspaceSymbolsRequestID = nil
                self.presentEditorActionError("Could not load workspace symbols: \(error.localizedDescription)")
            }
        }
    }

    private func presentWorkspaceSymbols(_ symbols: [VikerWorkspaceSymbol], from anchorView: NSView?) {
        let menu = NSMenu()
        let targets = symbols.compactMap { symbol -> (String, EditorWorkspaceSymbolMenuTarget)? in
            guard let url = Self.fileURL(fromURI: symbol.uri) else { return nil }
            let suffix = symbol.kindLabel.isEmpty ? "" : " - \(symbol.kindLabel)"
            return (
                "\(symbol.name)\(suffix)",
                EditorWorkspaceSymbolMenuTarget(url: url, row: symbol.startLine, column: symbol.startColumn)
            )
        }

        if targets.isEmpty {
            addDisabledMenuItem("No Symbols", to: menu)
        } else {
            for (title, target) in targets.prefix(80) {
                let item = NSMenuItem(title: title, action: #selector(openWorkspaceSymbolFromMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = target
                menu.addItem(item)
            }
        }

        popUp(menu, from: anchorView)
    }

    @objc private func openWorkspaceSymbolFromMenu(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? EditorWorkspaceSymbolMenuTarget else { return }
        if target.url.standardizedFileURL == currentDocumentURL?.standardizedFileURL {
            jumpTo(row: target.row, column: target.column)
        } else {
            onOpenLocation?(EditorLocation(url: target.url, row: target.row, column: target.column))
        }
    }

    @objc private func performLspActionFromMenu(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? EditorLspActionPayload,
              let language = payload.language else {
            presentEditorActionError("No LSP is available for this file type.")
            return
        }

        do {
            let workspace = try ensureActionLspWorkspace()
            try syncActionLspDocument(in: workspace)
            switch payload.command {
            case .start:
                _ = try workspace.startLsp(language: language)
            case .restart:
                try workspace.stopLsp(language: language)
                _ = try workspace.startLsp(language: language)
            case .stop:
                try workspace.stopLsp(language: language)
            case .install:
                copyLspInstallHint(payload.serverInfo)
            }
            _ = try? workspace.pollLsp()
        } catch {
            presentEditorActionError("LSP action failed: \(error.localizedDescription)")
        }
    }

    @objc private func copyLspInstallHintFromMenu(_ sender: NSMenuItem) {
        let payload = sender.representedObject as? EditorLspActionPayload
        copyLspInstallHint(payload?.serverInfo)
    }

    private func copyLspInstallHint(_ serverInfo: VikerLspServerInfo?) {
        guard let serverInfo else {
            presentEditorActionError("No LSP install hint is available for this file.")
            return
        }

        let installHint = serverInfo.installHint?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = installHint?.isEmpty == false
            ? installHint!
            : "\(serverInfo.command) is not available on PATH."

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(detail, forType: .string)
    }

    private func ensureActionLspWorkspace() throws -> VikerLspWorkspace {
        guard let rootURL = (workspaceRootURL ?? currentDocumentURL?.deletingLastPathComponent())?.standardizedFileURL else {
            throw NSError(
                domain: "Cormac.EditorContent",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No workspace root is available."]
            )
        }

        if actionLspWorkspace == nil || actionLspWorkspaceRootURL != rootURL {
            actionLspWorkspace = try VikerLspWorkspace.open(rootPath: rootURL.path)
            actionLspWorkspaceRootURL = rootURL
            actionLspDocument = nil
        }
        return actionLspWorkspace!
    }

    private func syncActionLspDocument(in workspace: VikerLspWorkspace) throws {
        if actionLspDocument == nil {
            actionLspDocument = try workspace.openDocument(editor: component.vikerEditor)
        } else {
            actionLspDocument = try workspace.syncDocument(editor: component.vikerEditor)
        }
    }

    private func lspStatus(
        for language: VikerSyntaxLanguage,
        workspace: VikerLspWorkspace
    ) -> VikerLspServerStatus? {
        (try? workspace.status().servers.first { $0.language == language })
    }

    private func lspServerInfo(
        for language: VikerSyntaxLanguage,
        workspace: VikerLspWorkspace
    ) -> VikerLspServerInfo? {
        (try? workspace.listLspServers().first { $0.language == language })
    }

    private func lspServerInfoFromEditor(for language: VikerSyntaxLanguage) -> VikerLspServerInfo? {
        (try? component.vikerEditor.listLspServers().first { $0.language == language })
    }

    private func resetActionLspDocument() {
        actionLspDocument = nil
        pendingWorkspaceSymbolsRequestID = nil
    }

    private func resetActionLspWorkspace() {
        actionLspWorkspace = nil
        actionLspWorkspaceRootURL = nil
        actionLspDocument = nil
        pendingWorkspaceSymbolsRequestID = nil
    }

    private func popUp(_ menu: NSMenu, from anchorView: NSView?) {
        if let anchorView, anchorView.window != nil {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchorView.bounds.height + 2), in: anchorView)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 10, y: component.view.bounds.height - 10), in: component.view)
        }
    }

    private func presentEditorActionError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Editor Action Failed"
        alert.informativeText = message
        alert.alertStyle = .warning
        if let window = component.view.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private static func fileURL(fromURI uri: String) -> URL? {
        if let url = URL(string: uri), url.isFileURL {
            return url.standardizedFileURL
        }
        guard uri.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: uri).standardizedFileURL
    }

    private static func pathContextSuggestions(
        for request: VikerEditorContextSuggestionRequest
    ) -> [VikerEditorContextSuggestion] {
        let baseDirectory = request.workspaceRootURL
            ?? request.currentFileURL?.deletingLastPathComponent().standardizedFileURL
        let completer = ConversationPathMentionCompleter(baseDirectory: baseDirectory)
        let token = "@\(request.query)"
        let includesFiles = request.query.contains("/")
            || request.query.hasPrefix("~")
            || request.query.hasPrefix(".")

        return completer.suggestions(for: token)
            .filter { includesFiles || $0.kind == .directory }
            .map { suggestion in
                VikerEditorContextSuggestion(
                    id: "cormac:path:\(suggestion.path)",
                    title: suggestion.name,
                    subtitle: suggestion.displayPath,
                    detail: suggestion.path,
                    category: suggestion.kind == .directory ? "Folders" : "Paths",
                    systemImageName: suggestion.kind == .directory ? "folder" : "doc.text",
                    insertText: suggestion.replacementText,
                    fileURL: URL(fileURLWithPath: suggestion.path)
                )
            }
    }
}

private enum EditorLspActionCommand {
    case start
    case restart
    case stop
    case install
}

private final class EditorLspActionPayload: NSObject {
    let command: EditorLspActionCommand
    let language: VikerSyntaxLanguage?
    let serverInfo: VikerLspServerInfo?

    init(
        command: EditorLspActionCommand,
        language: VikerSyntaxLanguage?,
        serverInfo: VikerLspServerInfo?
    ) {
        self.command = command
        self.language = language
        self.serverInfo = serverInfo
    }
}

private final class EditorWorkspaceSymbolMenuTarget: NSObject {
    let url: URL
    let row: UInt64
    let column: UInt64

    init(url: URL, row: UInt64, column: UInt64) {
        self.url = url
        self.row = row
        self.column = column
    }
}

@MainActor
final class EditorErrorContent: WorkspaceEntryContent {
    private let containerView = NSView()
    private let titleLabel = NSTextField.cormacLabel("Editor unavailable", style: .titleSmall)
    private let detailLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)

    let title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    init(url: URL, error: Error) {
        self.title = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        detailLabel.stringValue = "\(url.path)\n\n\(error.localizedDescription)"
        setupViews()
    }

    var view: NSView { containerView }
    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        containerView.window?.makeFirstResponder(containerView)
    }

    func willClose() {}

    private func setupViews() {
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.alignment = .center
        detailLabel.maximumNumberOfLines = 4
        detailLabel.lineBreakMode = .byWordWrapping
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(titleLabel)
        containerView.addSubview(detailLabel)

        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor, constant: -24),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            detailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: containerView.leadingAnchor, constant: 32),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -32),
            detailLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
        ])
    }
}
