import AppKit
import CormacDesignSystem
import RighterKit

@MainActor
final class EditorContent: NSObject, WorkspaceEntryContent {
    private let containerView = NSView()
    private let toolbar = CormacToolbarView()
    private let saveButton = NSButton()
    private let symbolsButton = NSButton()
    private let lspButton = NSButton()
    private let modeLabel = NSTextField.cormacLabel("", style: .monospaceCaptionSemibold)
    private let pathLabel = NSTextField.cormacLabel("", style: .captionMedium, color: .secondaryLabelColor)
    private let statusLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)
    private let scrollView = NSScrollView()
    private let editorView: RighterEditorCanvasView
    private let footerStack = NSStackView()
    private let commandLineView = NSView()
    private let commandLineLabel = NSTextField.cormacLabel("", style: .monospaceCaption, color: .secondaryLabelColor)
    private let errorBar = NSView()
    private let errorLabel = NSTextField.cormacLabel("", style: .caption, color: .systemRed)
    private let copyErrorButton = NSButton()

    private let editor: RighterEditor
    private var snapshot: RighterSnapshot
    private var lspSession: RighterLspWorkspaceSession?
    private var lspDocument: RighterLspDocument?
    private var lspServerStatus: RighterLspServerStatus?
    private var lspDiagnostics: [RighterDiagnostic] = []
    private var lspMessage: String?
    private var lastLspSyncedText: String?
    private var pendingFormatSaveRequestID: UInt64?
    private var pendingWorkspaceSymbolsRequestID: UInt64?
    private var statusOverride: String?
    private var currentFileURL: URL?
    private var workspaceRootURL: URL?
    private var editorErrors: [EditorErrorSource: String] = [:]
    private var mouseSelectionAnchor: EditorMouseCell?
    private var mouseSelectionMode: RighterSelectionMode = .character
    private var isExtendingMouseSelection = false
    private let showsToolbar: Bool
    private let autosaves: Bool
    private let autosaveDelay: TimeInterval
    private var autosaveRequestID: UInt64 = 0
    private var pendingAutosaveRequestID: UInt64?
    private var themeObserverToken: NSObjectProtocol?

    private(set) var title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onOpenFile: ((URL) -> Void)?
    var onOpenLocation: ((EditorLocation) -> Void)?
    var onFileURLChange: ((URL) -> Void)?
    var currentDocumentURL: URL? { currentFileURL }

    init(
        url: URL,
        showsToolbar: Bool = true,
        autosaves: Bool = false,
        autosaveDelay: TimeInterval = 0.7,
        forcedSyntaxLanguage: RighterSyntaxLanguage? = nil
    ) throws {
        let standardizedURL = url.standardizedFileURL
        let openedEditor = try RighterEditor.open(path: standardizedURL.path)
        if let forcedSyntaxLanguage {
            try openedEditor.setLanguage(language: forcedSyntaxLanguage)
        }
        let initialSnapshot = try openedEditor.snapshot()
        var initialRenderError: String?
        let initialRenderState = try Self.makeRenderState(
            editor: openedEditor,
            snapshot: initialSnapshot,
            diagnostics: [],
            renderError: &initialRenderError
        )

        self.editor = openedEditor
        self.snapshot = initialSnapshot
        self.editorView = RighterEditorCanvasView(renderState: initialRenderState)
        self.currentFileURL = initialSnapshot.filePath.map(Self.fileURL(fromPath:)) ?? standardizedURL
        self.title = Self.title(from: initialSnapshot, fallbackURL: standardizedURL)
        self.showsToolbar = showsToolbar
        self.autosaves = autosaves
        self.autosaveDelay = autosaveDelay

        super.init()

        setupViews()
        wireEditorView()
        applySnapshot(initialSnapshot, notifyTitleChange: false, notifyFileURLChange: false)
        setEditorError(initialRenderError, source: .render)
    }

    var view: NSView { containerView }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        editorView.window?.makeFirstResponder(editorView)
    }

    func viewportDidChange() {
        do {
            try updateEditorViewportSize()
            applySnapshot(try editor.snapshot(), notifyTitleChange: false, notifyFileURLChange: false)
        } catch {
            present(error)
        }
    }

    func willClose() {
        flushPendingAutosave()
        lspSession?.closeDocument(editor: editor, owner: self)
        lspSession = nil
        removeThemeObserver()
    }

    func flushPendingAutosave() {
        pendingAutosaveRequestID = nil
        autosaveNowIfNeeded()
    }

    func attachLspSession(_ session: RighterLspWorkspaceSession) throws {
        if lspSession !== session {
            lspSession?.closeDocument(editor: editor, owner: self)
            lspSession = session
        }
        workspaceRootURL = session.rootURL
        updatePathLabel()
        try session.openDocument(editor: editor, owner: self)
        lastLspSyncedText = snapshot.text
        clearEditorError(source: .lsp)
        refreshLspState(message: nil)
    }

    func setWorkspaceRoot(_ rootURL: URL?) {
        workspaceRootURL = rootURL?.standardizedFileURL
        updatePathLabel()
    }

    func presentLspUnavailable(_ error: Error) {
        lspDocument = nil
        lspServerStatus = nil
        lspDiagnostics = []
        lspMessage = "LSP unavailable"
        setEditorError("LSP unavailable: \(error.localizedDescription)", source: .lsp)
        updateStatusLabel()
    }

    func jumpTo(row: UInt64, column: UInt64) {
        do {
            statusOverride = nil
            _ = try editor.setCursor(row: row, column: column)
            refreshSnapshot(syncLsp: false)
            makeFirstResponder()
        } catch {
            present(error)
        }
    }

    private func setupViews() {
        containerView.autoresizingMask = [.width, .height]
        containerView.wantsLayer = true

        saveButton.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "Save")
        saveButton.imagePosition = .imageOnly
        saveButton.applyCormacButtonStyle(.toolbar)
        saveButton.target = self
        saveButton.action = #selector(saveDocument)
        saveButton.toolTip = "Save"

        symbolsButton.image = NSImage(systemSymbolName: "list.bullet.rectangle", accessibilityDescription: "Workspace Symbols")
        symbolsButton.imagePosition = .imageOnly
        symbolsButton.applyCormacButtonStyle(.toolbar)
        symbolsButton.target = self
        symbolsButton.action = #selector(showWorkspaceSymbols)
        symbolsButton.toolTip = "Workspace Symbols"

        lspButton.title = "LSP"
        lspButton.applyCormacButtonStyle(.toolbarCompact)
        lspButton.target = self
        lspButton.action = #selector(showLspMenu)
        lspButton.toolTip = "LSP Off"

        modeLabel.alignment = .center
        modeLabel.applyCormacLayer(
            backgroundColor: NSColor.controlAccentColor.withAlphaComponent(0.16),
            cornerRadius: CormacDesign.Radius.control
        )
        modeLabel.translatesAutoresizingMaskIntoConstraints = false

        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        commandLineView.wantsLayer = true
        commandLineView.isHidden = true
        commandLineView.translatesAutoresizingMaskIntoConstraints = false

        commandLineLabel.lineBreakMode = .byTruncatingTail
        commandLineLabel.translatesAutoresizingMaskIntoConstraints = false
        commandLineView.addSubview(commandLineLabel)

        errorBar.wantsLayer = true
        errorBar.isHidden = true
        errorBar.translatesAutoresizingMaskIntoConstraints = false

        errorLabel.lineBreakMode = .byTruncatingTail
        errorLabel.translatesAutoresizingMaskIntoConstraints = false

        copyErrorButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy Error")
        copyErrorButton.imagePosition = .imageOnly
        copyErrorButton.applyCormacButtonStyle(.toolbar)
        copyErrorButton.target = self
        copyErrorButton.action = #selector(copyEditorError)
        copyErrorButton.toolTip = "Copy error"
        copyErrorButton.translatesAutoresizingMaskIntoConstraints = false

        errorBar.addSubview(errorLabel)
        errorBar.addSubview(copyErrorButton)

        footerStack.orientation = .vertical
        footerStack.spacing = 0
        footerStack.alignment = .width
        footerStack.distribution = .fill
        footerStack.isHidden = true
        footerStack.translatesAutoresizingMaskIntoConstraints = false
        footerStack.addArrangedSubview(commandLineView)
        footerStack.addArrangedSubview(errorBar)

        scrollView.documentView = editorView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(scrollView)
        containerView.addSubview(footerStack)

        var constraints: [NSLayoutConstraint] = [
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerStack.topAnchor),

            footerStack.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            footerStack.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            footerStack.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),

            commandLineView.heightAnchor.constraint(equalToConstant: 26),
            commandLineLabel.leadingAnchor.constraint(equalTo: commandLineView.leadingAnchor, constant: 12),
            commandLineLabel.trailingAnchor.constraint(equalTo: commandLineView.trailingAnchor, constant: -12),
            commandLineLabel.centerYAnchor.constraint(equalTo: commandLineView.centerYAnchor),

            errorBar.heightAnchor.constraint(equalToConstant: 30),
            errorLabel.leadingAnchor.constraint(equalTo: errorBar.leadingAnchor, constant: 12),
            errorLabel.trailingAnchor.constraint(equalTo: copyErrorButton.leadingAnchor, constant: -8),
            errorLabel.centerYAnchor.constraint(equalTo: errorBar.centerYAnchor),
            copyErrorButton.trailingAnchor.constraint(equalTo: errorBar.trailingAnchor, constant: -8),
            copyErrorButton.centerYAnchor.constraint(equalTo: errorBar.centerYAnchor),
            copyErrorButton.widthAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarButtonWidth),
            copyErrorButton.heightAnchor.constraint(equalToConstant: 22),
        ]

        if showsToolbar {
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

            let toolStack = NSStackView(views: [saveButton, symbolsButton, lspButton, modeLabel, pathLabel, spacer, statusLabel])
            toolStack.orientation = .horizontal
            toolStack.spacing = 8
            toolStack.alignment = .centerY
            toolStack.distribution = .fill
            toolStack.translatesAutoresizingMaskIntoConstraints = false
            toolbar.addSubview(toolStack)
            containerView.addSubview(toolbar)

            constraints.append(contentsOf: [
                toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
                toolbar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarHeight),

                toolStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
                toolStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
                toolStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

                saveButton.widthAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarButtonWidth),
                saveButton.heightAnchor.constraint(equalToConstant: 22),
                symbolsButton.widthAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarButtonWidth),
                symbolsButton.heightAnchor.constraint(equalToConstant: 22),
                lspButton.widthAnchor.constraint(equalToConstant: 40),
                lspButton.heightAnchor.constraint(equalToConstant: 22),
                modeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 48),
                modeLabel.heightAnchor.constraint(equalToConstant: 20),
                statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 190),
                scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            ])
        } else {
            constraints.append(scrollView.topAnchor.constraint(equalTo: containerView.topAnchor))
        }

        NSLayoutConstraint.activate(constraints)
        installThemeObserver()
        applyTheme(refreshSnapshot: false)
    }

    private func wireEditorView() {
        editorView.onFocus = { [weak self] in
            self?.onBecomeActive?()
        }
        editorView.onKeyDown = { [weak self] event in
            self?.handleKeyDown(event) ?? false
        }
        editorView.onPaste = { [weak self] text in
            self?.paste(text)
        }
        editorView.onSave = { [weak self] in
            self?.saveDocument()
        }
        editorView.onMouseDown = { [weak self] cell in
            self?.handleMouseDown(cell)
        }
        editorView.onMouseDragged = { [weak self] cell in
            self?.handleMouseDragged(cell)
        }
        editorView.onMouseUp = { [weak self] in
            self?.finishMouseSelection()
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            guard event.charactersIgnoringModifiers?.lowercased() == "s" else { return false }
            saveDocument()
            return true
        }

        guard let keyEvent = Self.righterKeyEvent(from: event) else { return false }

        do {
            statusOverride = nil
            let effects = try editor.processKey(event: keyEvent)
            applyEffects(effects)
            clearEditorError(source: .operation)
            refreshSnapshot()
            scheduleAutosaveIfNeeded()
        } catch {
            present(error)
        }
        return true
    }

    private func paste(_ text: String) {
        guard !text.isEmpty else { return }
        do {
            statusOverride = nil
            let effects = try editor.inputText(text: text)
            applyEffects(effects)
            clearEditorError(source: .operation)
            refreshSnapshot()
            scheduleAutosaveIfNeeded()
        } catch {
            present(error)
        }
    }

    private func handleMouseDown(_ cell: EditorMouseCell) {
        do {
            statusOverride = nil
            mouseSelectionAnchor = nil
            isExtendingMouseSelection = false

            if cell.clickCount >= 3 {
                try selectLine(at: cell)
            } else if cell.clickCount == 2 {
                try selectWord(at: cell)
            } else if cell.modifierFlags.contains(.shift) {
                let position = try position(for: cell)
                _ = try editor.extendSelection(row: position.row, column: position.column)
            } else {
                try editor.clearSelection()
                let position = try position(for: cell)
                _ = try editor.setCursor(row: position.row, column: position.column)
                mouseSelectionAnchor = cell
                mouseSelectionMode = cell.modifierFlags.contains(.option) ? .block : .character
            }

            clearEditorError(source: .operation)
            refreshSnapshot()
        } catch {
            present(error)
        }
    }

    private func handleMouseDragged(_ cell: EditorMouseCell) {
        do {
            statusOverride = nil
            if let anchor = mouseSelectionAnchor, !isExtendingMouseSelection {
                let position = try position(for: anchor)
                _ = try editor.beginSelection(row: position.row, column: position.column, mode: mouseSelectionMode)
                isExtendingMouseSelection = true
            }

            let position = try position(for: cell)
            _ = try editor.extendSelection(row: position.row, column: position.column)
            clearEditorError(source: .operation)
            refreshSnapshot()
        } catch {
            present(error)
        }
    }

    private func finishMouseSelection() {
        mouseSelectionAnchor = nil
        isExtendingMouseSelection = false
    }

    private func selectWord(at cell: EditorMouseCell) throws {
        let position = try position(for: cell)
        if try !editor.selectWordAt(row: position.row, column: position.column) {
            try editor.clearSelection()
            _ = try editor.setCursor(row: position.row, column: position.column)
        }
    }

    private func selectLine(at cell: EditorMouseCell) throws {
        let position = try position(for: cell)
        if try !editor.selectLineAt(row: position.row) {
            try editor.clearSelection()
            _ = try editor.setCursor(row: position.row, column: position.column)
        }
    }

    private func position(for cell: EditorMouseCell) throws -> RighterPosition {
        RighterPosition(row: cell.row, column: try bufferColumn(row: cell.row, displayColumn: cell.column))
    }

    // Righter's ViewCell APIs are viewport-relative. This AppKit canvas renders a
    // full scroll view document, so mouse cells are absolute document rows.
    private func bufferColumn(row: UInt64, displayColumn: UInt64) throws -> UInt64 {
        var lineEnd: UInt64 = 0

        for cell in try editor.displayCells(row: row) {
            let cellStart = cell.cellStart
            let cellWidth = max(cell.cellWidth, 1)
            let cellEnd = cellStart + cellWidth
            lineEnd = max(lineEnd, cell.charEnd)

            if displayColumn <= cellStart {
                return cell.charStart
            }

            if displayColumn < cellEnd {
                return cellWidth > 1 && displayColumn > cellStart ? cell.charEnd : cell.charStart
            }

            if displayColumn == cellEnd {
                return cell.charEnd
            }
        }

        return lineEnd
    }

    @objc private func saveDocument() {
        pendingAutosaveRequestID = nil
        guard pendingFormatSaveRequestID == nil else { return }

        guard let lspSession, isLspRunning else {
            finishSavingDocument()
            return
        }

        do {
            statusOverride = "Formatting"
            updateStatusLabel()
            let request = try lspSession.formatDocumentBeforeSave(editor: editor, owner: self)
            guard let requestID = request.id, !request.completed else {
                refreshSnapshot(syncLsp: false)
                finishSavingDocument()
                return
            }
            pendingFormatSaveRequestID = requestID
            scheduleFormatSaveTimeout(requestID)
        } catch {
            statusOverride = "Format unavailable; saving"
            updateStatusLabel()
            finishSavingDocument()
        }
    }

    func save() {
        saveDocument()
    }

    private func finishSavingDocument() {
        do {
            let effects = try editor.save()
            statusOverride = "Saved"
            applyEffects(effects)
            var didSyncLspOnSave = false
            if let lspSession, isLspRunning {
                do {
                    try lspSession.saveDocument(editor: editor, owner: self)
                    didSyncLspOnSave = true
                    clearEditorError(source: .lsp)
                } catch {
                    statusOverride = "Saved; LSP save failed"
                    lspMessage = "LSP save failed"
                    setEditorError("LSP save failed: \(error.localizedDescription)", source: .lsp)
                }
            }
            clearEditorError(source: .operation)
            refreshSnapshot(syncLsp: false)
            if didSyncLspOnSave {
                lastLspSyncedText = snapshot.text
            }
        } catch {
            present(error)
        }
    }

    private func scheduleAutosaveIfNeeded() {
        guard autosaves, snapshot.modified else { return }
        autosaveRequestID &+= 1
        let requestID = autosaveRequestID
        pendingAutosaveRequestID = requestID

        DispatchQueue.main.asyncAfter(deadline: .now() + autosaveDelay) { [weak self] in
            guard let self, self.pendingAutosaveRequestID == requestID else { return }
            self.pendingAutosaveRequestID = nil
            self.autosaveNowIfNeeded()
        }
    }

    private func autosaveNowIfNeeded() {
        guard autosaves, snapshot.modified else { return }
        saveDocument()
    }

    private func refreshSnapshot(syncLsp: Bool = true) {
        do {
            applySnapshot(try editor.snapshot(), notifyTitleChange: true, notifyFileURLChange: true)
            if syncLsp {
                syncLspDocumentIfNeeded()
            }
        } catch {
            present(error)
        }
    }

    private func applySnapshot(
        _ snapshot: RighterSnapshot,
        notifyTitleChange: Bool,
        notifyFileURLChange: Bool
    ) {
        self.snapshot = snapshot

        do {
            try updateEditorViewportSize()
            var renderError: String?
            editorView.setRenderState(
                try Self.makeRenderState(
                    editor: editor,
                    snapshot: snapshot,
                    diagnostics: lspDiagnostics,
                    renderError: &renderError
                ),
                viewportWidth: scrollView.contentView.bounds.width
            )
            setEditorError(renderError, source: .render)
        } catch {
            present(error)
        }

        let nextTitle = Self.title(from: snapshot, fallbackURL: currentFileURL)
        if nextTitle != title {
            title = nextTitle
            if notifyTitleChange {
                onTitleChange?(nextTitle)
            }
        }

        if let filePath = snapshot.filePath {
            let nextURL = Self.fileURL(fromPath: filePath)
            if nextURL != currentFileURL {
                currentFileURL = nextURL
                if notifyFileURLChange {
                    onFileURLChange?(nextURL)
                }
            }
        }

        updatePathLabel()
        modeLabel.stringValue = Self.label(for: snapshot.mode)
        updateSaveButtonTint()

        updateCommandLine()
        updateLspButtons()
        updateStatusLabel()
    }

    private func applyEffects(_ effects: [RighterEffect]) {
        for effect in effects {
            switch effect.kind {
            case .didSave:
                statusOverride = "Saved"
            case .openFile:
                guard let url = fileURL(from: effect.payload) else { break }
                onOpenFile?(url)
            case .rename, .syncFileUri:
                guard let url = fileURL(from: effect.payload) else { break }
                if url != currentFileURL {
                    currentFileURL = url
                    onFileURLChange?(url)
                    reopenLspDocument()
                }
            case .shellCommand:
                statusOverride = effect.payload ?? "Shell command requested"
            case .formatDocument:
                statusOverride = effect.payload ?? "Format requested"
            case .playMacro:
                statusOverride = effect.payload ?? "Macro requested"
            case .git:
                statusOverride = effect.payload ?? "Git operation requested"
            }
        }
    }

    private func syncLspDocumentIfNeeded() {
        guard let lspSession, isLspRunning, snapshot.text != lastLspSyncedText else { return }
        do {
            try lspSession.syncDocument(editor: editor, owner: self)
            lastLspSyncedText = snapshot.text
            clearEditorError(source: .lsp)
            refreshLspState(message: nil)
        } catch {
            lspMessage = "LSP sync failed"
            setEditorError("LSP sync failed: \(error.localizedDescription)", source: .lsp)
            updateStatusLabel()
        }
    }

    private func reopenLspDocument() {
        guard let lspSession else { return }
        do {
            lspSession.closeDocument(editor: editor, owner: self)
            try lspSession.openDocument(editor: editor, owner: self)
            lastLspSyncedText = snapshot.text
            refreshLspState(message: nil)
        } catch {
            presentLspUnavailable(error)
        }
    }

    private func refreshLspState(message: String?) {
        guard let lspSession else { return }
        do {
            let state = try lspSession.state(for: editor)
            lspDocument = state.document
            lspServerStatus = state.serverStatus
            lspDiagnostics = state.diagnostics
            lspMessage = message ?? state.message
            clearEditorError(source: .lsp)
            applySnapshot(snapshot, notifyTitleChange: false, notifyFileURLChange: false)
        } catch {
            lspMessage = "LSP unavailable"
            setEditorError("LSP unavailable: \(error.localizedDescription)", source: .lsp)
            updateStatusLabel()
        }
    }

    func handleLspWorkspaceEvent(_ event: RighterLspWorkspaceEvent, session: RighterLspWorkspaceSession) {
        guard lspSession === session else { return }

        switch event.kind {
        case .formattingApplied:
            refreshSnapshot(syncLsp: false)
            if event.requestId == pendingFormatSaveRequestID {
                pendingFormatSaveRequestID = nil
                finishSavingDocument()
            } else {
                refreshLspState(message: event.message)
            }
        case .workspaceSymbolsUpdated:
            guard event.requestId == pendingWorkspaceSymbolsRequestID,
                  let requestID = event.requestId else {
                refreshLspState(message: event.message)
                return
            }
            pendingWorkspaceSymbolsRequestID = nil
            do {
                presentWorkspaceSymbols(try session.workspaceSymbols(requestID: requestID))
                statusOverride = nil
                refreshLspState(message: event.message)
            } catch {
                present(error)
            }
        case .diagnosticsUpdated, .ready:
            if statusOverride == "Starting LSP" {
                statusOverride = nil
            }
            refreshLspState(message: event.message)
        case .error:
            if event.requestId == pendingFormatSaveRequestID {
                pendingFormatSaveRequestID = nil
                finishSavingDocument()
            }
            if event.requestId == pendingWorkspaceSymbolsRequestID {
                pendingWorkspaceSymbolsRequestID = nil
            }
            lspMessage = "LSP error"
            setEditorError(event.message ?? "LSP error", source: .lsp)
            updateStatusLabel()
        case .completionUpdated, .hoverUpdated, .referencesUpdated, .renameApplied:
            refreshLspState(message: event.message)
        }
    }

    private func updateStatusLabel() {
        let baseStatus: String
        if let statusOverride {
            baseStatus = statusOverride
            statusLabel.textColor = .secondaryLabelColor
        } else if let message = snapshot.statusMessage, !message.isEmpty {
            baseStatus = message
            statusLabel.textColor = .secondaryLabelColor
        } else {
            baseStatus = snapshot.modified ? "Modified" : "Saved"
            statusLabel.textColor = snapshot.modified ? .controlAccentColor : .tertiaryLabelColor
        }

        if let lspStatus = lspStatusSummary, !lspStatus.isEmpty {
            statusLabel.stringValue = "\(baseStatus) | \(lspStatus)"
        } else {
            statusLabel.stringValue = baseStatus
        }
    }

    private var isLspRunning: Bool {
        lspServerStatus?.running == true
    }

    private var isLspActive: Bool {
        lspServerStatus?.running == true || lspServerStatus?.initialized == true
    }

    private func updateLspButtons() {
        let hasLanguage = (try? editor.syntaxLanguage()) != nil
        lspButton.isEnabled = lspSession != nil && hasLanguage

        if isLspActive {
            lspButton.contentTintColor = .controlAccentColor
            lspButton.toolTip = lspServerStatus?.initialized == true ? "LSP Active" : "LSP Starting"
            symbolsButton.isEnabled = true
            symbolsButton.contentTintColor = .secondaryLabelColor
        } else {
            lspButton.contentTintColor = lspButton.isEnabled ? .secondaryLabelColor : .tertiaryLabelColor
            lspButton.toolTip = lspButton.isEnabled ? "LSP Off" : "No LSP for this file"
            symbolsButton.isEnabled = false
            symbolsButton.contentTintColor = .tertiaryLabelColor
        }
    }

    private func updatePathLabel() {
        let url = snapshot.filePath.map(Self.fileURL(fromPath:)) ?? currentFileURL
        pathLabel.stringValue = Self.displayPath(for: url, relativeTo: workspaceRootURL)
        pathLabel.toolTip = url?.path
    }

    private func updateCommandLine() {
        let text: String?
        switch snapshot.mode {
        case .command:
            text = ":\(snapshot.commandBuffer)"
        case .search:
            text = "/\(snapshot.searchQuery)"
        default:
            text = nil
        }

        commandLineLabel.stringValue = text ?? ""
        commandLineLabel.toolTip = text
        commandLineView.isHidden = text == nil
        updateFooterVisibility()
    }

    private func setEditorError(_ message: String?, source: EditorErrorSource) {
        if let message, !message.isEmpty {
            editorErrors[source] = message
        } else {
            editorErrors.removeValue(forKey: source)
        }
        updateErrorBar()
    }

    private func clearEditorError(source: EditorErrorSource) {
        guard editorErrors[source] != nil else { return }
        editorErrors.removeValue(forKey: source)
        updateErrorBar()
    }

    private func updateErrorBar() {
        let message = activeEditorError
        errorLabel.stringValue = message ?? ""
        errorLabel.toolTip = message
        errorBar.toolTip = message
        copyErrorButton.toolTip = message.map { "Copy error: \($0)" } ?? "Copy error"
        errorBar.isHidden = message == nil
        updateFooterVisibility()
    }

    private var activeEditorError: String? {
        editorErrors[.operation] ?? editorErrors[.render] ?? editorErrors[.lsp]
    }

    private func updateFooterVisibility() {
        footerStack.isHidden = commandLineView.isHidden && errorBar.isHidden
    }

    @objc private func copyEditorError() {
        guard let message = activeEditorError else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message, forType: .string)
    }

    private var lspStatusSummary: String? {
        let errors = lspDiagnostics.filter { $0.severity == 1 }.count
        let warnings = lspDiagnostics.filter { $0.severity == 2 }.count
        if errors > 0 || warnings > 0 {
            if errors > 0 && warnings > 0 {
                return "LSP \(errors)E \(warnings)W"
            }
            if errors > 0 {
                return "LSP \(errors)E"
            }
            return "LSP \(warnings)W"
        }

        if let lspMessage, !lspMessage.isEmpty {
            return "LSP \(lspMessage)"
        }

        if let lspServerStatus {
            if let message = lspServerStatus.message, !message.isEmpty {
                return "LSP \(message)"
            }
            if lspServerStatus.initialized {
                return "LSP ready"
            }
            if lspServerStatus.running {
                return "LSP starting"
            }
        }

        return nil
    }

    private func scheduleFormatSaveTimeout(_ requestID: UInt64) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.pendingFormatSaveRequestID == requestID else { return }
            self.pendingFormatSaveRequestID = nil
            self.statusOverride = "Format timed out; saving"
            self.finishSavingDocument()
        }
    }

    @objc private func showLspMenu() {
        let menu = NSMenu()
        guard let lspSession,
              let language = try? editor.syntaxLanguage() else {
            let item = NSMenuItem(title: "No LSP for this file", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            popUpLspMenu(menu)
            return
        }

        do {
            let state = try lspSession.state(for: editor)
            lspServerStatus = state.serverStatus
            lspDiagnostics = state.diagnostics

            if state.serverStatus?.running == true {
                let status = NSMenuItem(title: "LSP Active", action: nil, keyEquivalent: "")
                status.isEnabled = false
                menu.addItem(status)
                menu.addItem(NSMenuItem.separator())
                menu.addItem(lspMenuItem(title: "Off", action: #selector(turnOffLsp(_:)), payload: EditorLspMenuPayload(language: language)))
                menu.addItem(lspMenuItem(title: "Restart", action: #selector(restartLsp(_:)), payload: EditorLspMenuPayload(language: language)))
            } else if let serverInfo = try lspSession.serverInfo(for: language) {
                let status = NSMenuItem(title: "LSP Off", action: nil, keyEquivalent: "")
                status.isEnabled = false
                menu.addItem(status)
                menu.addItem(NSMenuItem.separator())

                if serverInfo.installed {
                    menu.addItem(lspMenuItem(
                        title: "Start \(serverInfo.name)",
                        action: #selector(startLsp(_:)),
                        payload: EditorLspMenuPayload(language: language, serverInfo: serverInfo)
                    ))
                } else if serverInfo.installable {
                    menu.addItem(lspMenuItem(
                        title: "Install \(serverInfo.name)...",
                        action: #selector(showLspInstall(_:)),
                        payload: EditorLspMenuPayload(language: language, serverInfo: serverInfo)
                    ))
                } else {
                    let item = NSMenuItem(title: "\(serverInfo.name) is not installed", action: nil, keyEquivalent: "")
                    item.isEnabled = false
                    menu.addItem(item)
                }

                if let hint = serverInfo.installHint, !hint.isEmpty {
                    let hintItem = NSMenuItem(title: hint, action: nil, keyEquivalent: "")
                    hintItem.isEnabled = false
                    menu.addItem(hintItem)
                }
            } else {
                let item = NSMenuItem(title: "No LSP server configured", action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            }
        } catch {
            let item = NSMenuItem(title: "LSP unavailable", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            setEditorError("LSP unavailable: \(error.localizedDescription)", source: .lsp)
        }

        popUpLspMenu(menu)
    }

    private func lspMenuItem(title: String, action: Selector, payload: EditorLspMenuPayload) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = payload
        return item
    }

    private func popUpLspMenu(_ menu: NSMenu) {
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: lspButton.bounds.height + 2),
            in: lspButton
        )
    }

    @objc private func startLsp(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? EditorLspMenuPayload else { return }
        startLsp(language: payload.language)
    }

    @objc private func restartLsp(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? EditorLspMenuPayload,
              let lspSession else { return }
        do {
            try lspSession.stopLsp(language: payload.language)
            lspServerStatus = nil
            lspDiagnostics = []
            lastLspSyncedText = nil
            startLsp(language: payload.language)
        } catch {
            setEditorError("LSP restart failed: \(error.localizedDescription)", source: .lsp)
            updateStatusLabel()
        }
    }

    @objc private func turnOffLsp(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? EditorLspMenuPayload,
              let lspSession else { return }
        do {
            try lspSession.stopLsp(language: payload.language)
            lspServerStatus = nil
            lspDiagnostics = []
            lspMessage = nil
            lastLspSyncedText = nil
            statusOverride = nil
            clearEditorError(source: .lsp)
            applySnapshot(snapshot, notifyTitleChange: false, notifyFileURLChange: false)
        } catch {
            setEditorError("LSP stop failed: \(error.localizedDescription)", source: .lsp)
            updateStatusLabel()
        }
    }

    @objc private func showLspInstall(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? EditorLspMenuPayload,
              let serverInfo = payload.serverInfo else { return }

        let installHint = serverInfo.installHint?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = installHint?.isEmpty == false
            ? installHint!
            : "\(serverInfo.command) is not available on PATH."

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(detail, forType: .string)

        statusOverride = "Install hint copied"
        setEditorError("Install \(serverInfo.name): \(detail)", source: .lsp)
        updateStatusLabel()
    }

    private func startLsp(language: RighterSyntaxLanguage) {
        guard let lspSession else { return }
        do {
            statusOverride = "Starting LSP"
            lspMessage = "starting"
            updateStatusLabel()

            let status = try lspSession.startLsp(language: language, owner: self)
            lspServerStatus = status
            lspMessage = status.message ?? "starting"
            lastLspSyncedText = nil
            clearEditorError(source: .lsp)

            try lspSession.syncDocument(editor: editor, owner: self)
            lastLspSyncedText = snapshot.text
            statusOverride = nil
            refreshLspState(message: status.message ?? "starting")
        } catch {
            lspServerStatus = nil
            lspDiagnostics = []
            lspMessage = nil
            setEditorError("LSP start failed: \(error.localizedDescription)", source: .lsp)
            updateStatusLabel()
        }
    }

    @objc private func showWorkspaceSymbols() {
        guard pendingWorkspaceSymbolsRequestID == nil else { return }
        guard let lspSession, isLspRunning else {
            showLspMenu()
            return
        }

        do {
            guard let language = try editor.syntaxLanguage() else {
                statusOverride = "No symbol provider"
                updateStatusLabel()
                return
            }

            statusOverride = "Loading symbols"
            updateStatusLabel()
            let request = try lspSession.requestWorkspaceSymbols(language: language, query: "", owner: self)
            guard let requestID = request.id else {
                statusOverride = nil
                presentWorkspaceSymbols([])
                updateStatusLabel()
                return
            }

            if request.completed {
                pendingWorkspaceSymbolsRequestID = nil
                presentWorkspaceSymbols(try lspSession.workspaceSymbols(requestID: requestID))
                statusOverride = nil
                updateStatusLabel()
            } else {
                pendingWorkspaceSymbolsRequestID = requestID
            }
        } catch {
            present(error)
        }
    }

    private func presentWorkspaceSymbols(_ symbols: [RighterWorkspaceSymbol]) {
        let menu = NSMenu()
        let targets = symbols.compactMap { symbol -> (String, EditorSymbolTarget)? in
            guard let url = Self.fileURL(fromURI: symbol.uri) else { return nil }
            let suffix = symbol.kindLabel.isEmpty ? "" : " - \(symbol.kindLabel)"
            return (
                "\(symbol.name)\(suffix)",
                EditorSymbolTarget(url: url, row: symbol.startLine, column: symbol.startColumn)
            )
        }

        if targets.isEmpty {
            let item = NSMenuItem(title: "No Symbols", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            for (title, target) in targets.prefix(80) {
                let item = NSMenuItem(title: title, action: #selector(openWorkspaceSymbol(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = target
                menu.addItem(item)
            }
        }

        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: symbolsButton.bounds.height + 2),
            in: symbolsButton
        )
    }

    @objc private func openWorkspaceSymbol(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? EditorSymbolTarget else { return }
        if target.url.standardizedFileURL == currentFileURL?.standardizedFileURL {
            jumpTo(row: target.row, column: target.column)
        } else {
            onOpenLocation?(EditorLocation(url: target.url, row: target.row, column: target.column))
        }
    }

    private func fileURL(from payload: String?) -> URL? {
        guard let raw = payload?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }

        if let url = URL(string: raw), url.isFileURL {
            return url.standardizedFileURL
        }

        let expanded: String
        if raw == "~" {
            expanded = FileManager.default.homeDirectoryForCurrentUser.path
        } else if raw.hasPrefix("~/") {
            expanded = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(String(raw.dropFirst(2)))
                .path
        } else {
            expanded = raw
        }

        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }

        let baseURL = currentFileURL?.deletingLastPathComponent()
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        return baseURL.appendingPathComponent(expanded).standardizedFileURL
    }

    private func present(_ error: Error) {
        statusOverride = "Error"
        setEditorError(error.localizedDescription, source: .operation)
        updateStatusLabel()
    }

    private func installThemeObserver() {
        guard themeObserverToken == nil else { return }
        themeObserverToken = NotificationCenter.default.addObserver(
            forName: CormacThemeManager.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyTheme(refreshSnapshot: true)
            }
        }
    }

    private func removeThemeObserver() {
        if let themeObserverToken {
            NotificationCenter.default.removeObserver(themeObserverToken)
            self.themeObserverToken = nil
        }
    }

    private func applyTheme(refreshSnapshot shouldRefreshSnapshot: Bool) {
        containerView.layer?.backgroundColor = CormacDesign.Color.editorBackground.cgColor
        toolbar.applyTheme()
        pathLabel.textColor = CormacDesign.Color.editorToolbarText
        statusLabel.textColor = CormacDesign.Color.editorToolbarText
        commandLineView.layer?.backgroundColor = CormacDesign.Color.editorCommandLineBackground.cgColor
        commandLineLabel.textColor = CormacDesign.Color.editorToolbarText
        errorBar.layer?.backgroundColor = CormacDesign.Color.editorErrorBackground.cgColor
        errorLabel.textColor = CormacDesign.Color.editorErrorForeground
        modeLabel.textColor = CormacDesign.Color.editorModeText
        modeLabel.applyCormacLayer(
            backgroundColor: CormacDesign.Color.editorModeBackground,
            cornerRadius: CormacDesign.Radius.control
        )
        updateSaveButtonTint()

        editorView.applyTheme(viewportWidth: scrollView.contentView.bounds.width)
        scrollView.drawsBackground = true
        scrollView.backgroundColor = CormacDesign.Color.editorBackground
        scrollView.contentView.backgroundColor = CormacDesign.Color.editorBackground
        scrollView.needsDisplay = true

        if shouldRefreshSnapshot {
            refreshSnapshot(syncLsp: false)
        }
    }

    private func updateSaveButtonTint() {
        saveButton.contentTintColor = snapshot.modified
            ? CormacDesign.Color.editorCursor
            : CormacDesign.Color.editorToolbarText
    }

    private func updateEditorViewportSize() throws {
        let size = editorView.viewportGridSize(viewportSize: scrollView.contentView.bounds.size)
        try editor.setViewportSize(width: size.width, height: size.height)
    }

    private static func makeRenderState(
        editor: RighterEditor,
        snapshot: RighterSnapshot,
        diagnostics: [RighterDiagnostic],
        renderError: inout String?
    ) throws -> EditorRenderState {
        let lineCount = max(intClamped(snapshot.lineCount), 1)
        var displayRows: [[RighterDisplayCell]] = []
        displayRows.reserveCapacity(lineCount)
        var lineDisplayWidths: [Int] = []
        lineDisplayWidths.reserveCapacity(lineCount)
        var highlightRows = Array(repeating: [RighterHighlightSpan](), count: lineCount)
        var diagnosticRows = Array(repeating: [RighterDiagnostic](), count: lineCount)

        for row in 0..<lineCount {
            let rowValue = UInt64(row)
            if rowValue < snapshot.lineCount {
                displayRows.append(try editor.displayCells(row: rowValue))
                lineDisplayWidths.append(intClamped(try editor.lineDisplayWidth(row: rowValue)))
            } else {
                displayRows.append([])
                lineDisplayWidths.append(0)
            }
        }

        do {
            for span in try editor.highlightSpans(start: 0, count: UInt64(lineCount)) {
                let row = intClamped(span.row)
                guard highlightRows.indices.contains(row) else { continue }
                highlightRows[row].append(span)
            }
        } catch {
            renderError = "Syntax highlighting failed: \(error.localizedDescription)"
        }

        for diagnostic in diagnostics {
            let startRow = clamped(intClamped(diagnostic.startLine), lowerBound: 0, upperBound: lineCount - 1)
            let endRow = clamped(intClamped(diagnostic.endLine), lowerBound: startRow, upperBound: lineCount - 1)
            for row in startRow...endRow {
                diagnosticRows[row].append(diagnostic)
            }
        }

        let cursorViewCell = Self.viewCell(
            for: snapshot.cursor,
            displayRows: displayRows,
            lineDisplayWidths: lineDisplayWidths
        )
        let visualAnchorViewCell = snapshot.visualAnchor.map {
            Self.viewCell(for: $0, displayRows: displayRows, lineDisplayWidths: lineDisplayWidths)
        }

        return EditorRenderState(
            snapshot: snapshot,
            displayRows: displayRows,
            lineDisplayWidths: lineDisplayWidths,
            highlightRows: highlightRows,
            diagnosticRows: diagnosticRows,
            syntaxLanguage: try editor.syntaxLanguage(),
            cursorViewCell: cursorViewCell,
            visualAnchorViewCell: visualAnchorViewCell
        )
    }

    private static func intClamped(_ value: UInt64) -> Int {
        Int(min(value, UInt64(Int.max)))
    }

    private static func clamped(_ value: Int, lowerBound: Int, upperBound: Int) -> Int {
        min(max(value, lowerBound), upperBound)
    }

    private static func viewCell(
        for position: RighterPosition,
        displayRows: [[RighterDisplayCell]],
        lineDisplayWidths: [Int]
    ) -> RighterViewCell {
        guard !displayRows.isEmpty else {
            return RighterViewCell(row: position.row, column: 0)
        }

        let rowIndex = clamped(intClamped(position.row), lowerBound: 0, upperBound: displayRows.count - 1)
        let lineEnd = lineDisplayWidths.indices.contains(rowIndex) ? UInt64(lineDisplayWidths[rowIndex]) : 0

        for cell in displayRows[rowIndex] {
            let cellWidth = max(cell.cellWidth, 1)
            if position.column <= cell.charStart {
                return RighterViewCell(row: position.row, column: cell.cellStart)
            }

            if position.column < cell.charEnd {
                return RighterViewCell(row: position.row, column: cell.cellStart)
            }

            if position.column == cell.charEnd {
                return RighterViewCell(row: position.row, column: cell.cellStart + cellWidth)
            }
        }

        return RighterViewCell(row: position.row, column: lineEnd)
    }

    private static func righterKeyEvent(from event: NSEvent) -> RighterKeyEvent? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let ctrl = flags.contains(.control)
        let alt = flags.contains(.option)
        let shift = flags.contains(.shift)

        let key: RighterKey
        let text: String?

        switch event.keyCode {
        case 36, 76:
            key = .enter
            text = nil
        case 48:
            key = shift ? .backtab : .tab
            text = nil
        case 51:
            key = .backspace
            text = nil
        case 53:
            key = .escape
            text = nil
        case 123:
            key = .left
            text = nil
        case 124:
            key = .right
            text = nil
        case 125:
            key = .down
            text = nil
        case 126:
            key = .up
            text = nil
        default:
            let characters: String?
            if ctrl || alt {
                characters = event.charactersIgnoringModifiers
            } else {
                characters = event.characters
            }
            guard let characters, !characters.isEmpty else { return nil }
            key = .character
            text = characters
        }

        return RighterKeyEvent(key: key, text: text, ctrl: ctrl, alt: alt)
    }

    private static func title(from snapshot: RighterSnapshot, fallbackURL: URL?) -> String {
        if !snapshot.fileName.isEmpty {
            return snapshot.fileName
        }
        if let fallbackURL {
            let name = fallbackURL.lastPathComponent
            return name.isEmpty ? fallbackURL.path : name
        }
        return "Editor"
    }

    private static func fileURL(fromPath path: String) -> URL {
        URL(fileURLWithPath: NSString(string: path).expandingTildeInPath).standardizedFileURL
    }

    private static func fileURL(fromURI uri: String) -> URL? {
        if let url = URL(string: uri), url.isFileURL {
            return url.standardizedFileURL
        }
        guard uri.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: uri).standardizedFileURL
    }

    private static func displayPath(for url: URL?, relativeTo rootURL: URL?) -> String {
        guard let url else { return "Untitled" }
        let standardizedURL = url.standardizedFileURL

        if let rootURL {
            let rootPath = rootURL.standardizedFileURL.path
            let filePath = standardizedURL.path
            if filePath == rootPath {
                return standardizedURL.lastPathComponent.isEmpty ? "." : standardizedURL.lastPathComponent
            }
            if filePath.hasPrefix(rootPath + "/") {
                return String(filePath.dropFirst(rootPath.count + 1))
            }
        }

        return shortPath(standardizedURL.path)
    }

    private static func shortPath(_ path: String) -> String {
        let standardized = NSString(string: path).expandingTildeInPath
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if standardized == home { return "~" }
        if standardized.hasPrefix(home + "/") {
            return "~" + String(standardized.dropFirst(home.count))
        }
        return standardized
    }

    private static func label(for mode: RighterMode) -> String {
        switch mode {
        case .normal: return "NORM"
        case .insert: return "INS"
        case .replace: return "REP"
        case .visual: return "VIS"
        case .visualLine: return "V-LN"
        case .visualBlock: return "V-BK"
        case .command: return "CMD"
        case .search: return "SRCH"
        }
    }
}

private enum EditorErrorSource: Hashable {
    case operation
    case render
    case lsp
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
        containerView.layer?.backgroundColor = CormacDesign.Color.editorBackground.cgColor

        titleLabel.alignment = .center
        titleLabel.textColor = CormacDesign.Color.editorForeground
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.alignment = .center
        detailLabel.textColor = CormacDesign.Color.editorToolbarText
        detailLabel.maximumNumberOfLines = 4
        detailLabel.lineBreakMode = .byWordWrapping
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(titleLabel)
        containerView.addSubview(detailLabel)

        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: containerView.centerYAnchor, constant: -6),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: containerView.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -24),

            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            detailLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 30),
            detailLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -30),
        ])
    }
}

@MainActor
private struct EditorMouseCell {
    let row: UInt64
    let column: UInt64
    let clickCount: Int
    let modifierFlags: NSEvent.ModifierFlags
}

private struct EditorRenderState {
    let snapshot: RighterSnapshot
    let displayRows: [[RighterDisplayCell]]
    let lineDisplayWidths: [Int]
    let highlightRows: [[RighterHighlightSpan]]
    let diagnosticRows: [[RighterDiagnostic]]
    let syntaxLanguage: RighterSyntaxLanguage?
    let cursorViewCell: RighterViewCell?
    let visualAnchorViewCell: RighterViewCell?

    var rowCount: Int {
        max(max(displayRows.count, lineDisplayWidths.count), 1)
    }

    var longestDisplayWidth: Int {
        lineDisplayWidths.max() ?? 0
    }

    func displayCells(row: Int) -> [RighterDisplayCell] {
        guard displayRows.indices.contains(row) else { return [] }
        return displayRows[row]
    }

    func lineDisplayWidth(row: Int) -> Int {
        guard lineDisplayWidths.indices.contains(row) else { return 0 }
        return lineDisplayWidths[row]
    }

    func highlightSpans(row: Int) -> [RighterHighlightSpan] {
        guard highlightRows.indices.contains(row) else { return [] }
        return highlightRows[row]
    }

    func diagnostics(row: Int) -> [RighterDiagnostic] {
        guard diagnosticRows.indices.contains(row) else { return [] }
        return diagnosticRows[row]
    }
}

@MainActor
private final class RighterEditorCanvasView: NSView {
    var onFocus: (() -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?
    var onPaste: ((String) -> Void)?
    var onSave: (() -> Void)?
    var onMouseDown: ((EditorMouseCell) -> Void)?
    var onMouseDragged: ((EditorMouseCell) -> Void)?
    var onMouseUp: (() -> Void)?

    private var renderState: EditorRenderState

    private var font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private var lineNumberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private var textAttributes: [NSAttributedString.Key: Any] = [:]
    private var lineNumberAttributes: [NSAttributedString.Key: Any] = [:]
    private var italicFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private var charWidth: CGFloat = 8

    private var lineHeight: CGFloat {
        ceil(font.ascender - font.descender + font.leading + 4)
    }

    private let gutterWidth: CGFloat = 54
    private let textInsetX: CGFloat = 10
    private let verticalInset: CGFloat = 8

    init(renderState: EditorRenderState) {
        self.renderState = renderState
        super.init(frame: .zero)
        wantsLayer = true
        refreshThemeMetrics()
        layer?.backgroundColor = CormacDesign.Color.editorBackground.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    func setRenderState(_ renderState: EditorRenderState, viewportWidth: CGFloat) {
        self.renderState = renderState
        updateDocumentSize(viewportWidth: viewportWidth)
        needsDisplay = true
        scrollCursorToVisible()
    }

    func applyTheme(viewportWidth: CGFloat) {
        refreshThemeMetrics()
        layer?.backgroundColor = CormacDesign.Color.editorBackground.cgColor
        updateDocumentSize(viewportWidth: viewportWidth)
        needsDisplay = true
    }

    func viewportGridSize(viewportSize: NSSize) -> (width: UInt64, height: UInt64) {
        let textWidth = max(viewportSize.width - gutterWidth - (textInsetX * 2), charWidth)
        let textHeight = max(viewportSize.height - (verticalInset * 2), lineHeight)
        let width = max(Int(floor(textWidth / charWidth)), 1)
        let height = max(Int(floor(textHeight / lineHeight)), 1)
        return (UInt64(width), UInt64(height))
    }

    func updateDocumentSize(viewportWidth: CGFloat) {
        let longestLine = renderState.longestDisplayWidth
        let contentWidth = gutterWidth + (textInsetX * 2) + CGFloat(max(longestLine + 2, 20)) * charWidth
        let contentHeight = verticalInset * 2 + CGFloat(renderState.rowCount) * lineHeight
        let viewportHeight = enclosingScrollView?.contentView.bounds.height ?? bounds.height
        setFrameSize(NSSize(width: max(viewportWidth, contentWidth), height: max(viewportHeight, contentHeight)))
    }

    override func draw(_ dirtyRect: NSRect) {
        CormacDesign.Color.editorBackground.setFill()
        dirtyRect.fill()

        drawGutter(in: dirtyRect)
        drawSelection(in: dirtyRect)
        drawLines(in: dirtyRect)
        drawDiagnostics(in: dirtyRect)
        drawCursor()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onFocus?()
        onMouseDown?(mouseCell(for: event))
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseDragged?(mouseCell(for: event))
    }

    override func mouseUp(with event: NSEvent) {
        onMouseUp?()
    }

    override func becomeFirstResponder() -> Bool {
        onFocus?()
        needsDisplay = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return true
    }

    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              event.charactersIgnoringModifiers?.lowercased() == "s" else {
            return super.performKeyEquivalent(with: event)
        }
        onSave?()
        return true
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        onPaste?(text)
    }

    private func drawGutter(in dirtyRect: NSRect) {
        let gutterRect = NSRect(x: 0, y: dirtyRect.minY, width: gutterWidth, height: dirtyRect.height)
        CormacDesign.Color.editorGutterBackground.setFill()
        gutterRect.fill()
    }

    private func drawLines(in dirtyRect: NSRect) {
        let range = visibleLineRange(in: dirtyRect)
        guard !range.isEmpty else { return }

        let activeRow = renderState.cursorViewCell.map {
            Self.clamped(Self.intClamped($0.row), lowerBound: 0, upperBound: renderState.rowCount - 1)
        } ?? Self.clamped(Self.intClamped(renderState.snapshot.cursor.row), lowerBound: 0, upperBound: renderState.rowCount - 1)
        for index in range {
            let rowY = verticalInset + CGFloat(index) * lineHeight
            if index == activeRow {
                CormacDesign.Color.editorActiveLineBackground.setFill()
                NSRect(x: gutterWidth, y: rowY, width: bounds.width - gutterWidth, height: lineHeight).fill()
            }

            let lineNumber = "\(index + 1)" as NSString
            let numberSize = lineNumber.size(withAttributes: lineNumberAttributes)
            lineNumber.draw(
                at: NSPoint(x: gutterWidth - numberSize.width - 8, y: rowY + 2),
                withAttributes: lineNumberAttributes
            )

            drawLine(renderState.displayCells(row: index), row: index, y: rowY + 2)
        }
    }

    private func drawSelection(in dirtyRect: NSRect) {
        guard let anchor = renderState.visualAnchorViewCell,
              let cursor = renderState.cursorViewCell else {
            return
        }

        let visible = visibleLineRange(in: dirtyRect)
        guard !visible.isEmpty else { return }

        let start: RighterViewCell
        let end: RighterViewCell
        if Self.precedes(cursor, anchor) {
            start = cursor
            end = anchor
        } else {
            start = anchor
            end = cursor
        }

        let startRow = Self.clamped(Self.intClamped(start.row), lowerBound: 0, upperBound: renderState.rowCount - 1)
        let endRow = Self.clamped(Self.intClamped(end.row), lowerBound: 0, upperBound: renderState.rowCount - 1)

        CormacDesign.Color.editorSelectionBackground.setFill()
        for row in visible where row >= startRow && row <= endRow {
            let y = verticalInset + CGFloat(row) * lineHeight
            switch renderState.snapshot.mode {
            case .visualLine:
                fullLineSelectionRect(row: row, y: y).fill()
            case .visualBlock:
                blockSelectionRect(start: start, end: end, row: row, y: y).fill()
            default:
                characterSelectionRect(start: start, end: end, row: row, y: y, startRow: startRow, endRow: endRow).fill()
            }
        }
    }

    private func drawCursor() {
        guard window?.firstResponder === self else { return }
        guard let cursor = renderState.cursorViewCell else { return }
        let row = Self.clamped(Self.intClamped(cursor.row), lowerBound: 0, upperBound: renderState.rowCount - 1)
        let column = max(Self.intClamped(cursor.column), 0)
        let y = verticalInset + CGFloat(row) * lineHeight
        let x = textOriginX + CGFloat(column) * charWidth
        let width: CGFloat = renderState.snapshot.mode == .insert ? 1.5 : max(2, charWidth)

        CormacDesign.Color.editorCursor.setFill()
        NSRect(x: x, y: y + 2, width: width, height: lineHeight - 4).fill()
    }

    private func drawLine(_ cells: [RighterDisplayCell], row: Int, y: CGFloat) {
        for cell in cells where !cell.text.isEmpty {
            let glyph = displayText(for: cell)
            let column = Self.intClamped(cell.cellStart)
            (glyph as NSString).draw(
                at: NSPoint(x: textOriginX + CGFloat(column) * charWidth, y: y),
                withAttributes: textAttributes(for: highlightSpan(for: cell, row: row))
            )
        }
    }

    private func drawDiagnostics(in dirtyRect: NSRect) {
        let range = visibleLineRange(in: dirtyRect)
        guard !range.isEmpty else { return }

        for row in range {
            let diagnostics = renderState.diagnostics(row: row)
            guard !diagnostics.isEmpty else { continue }

            for (offset, diagnostic) in diagnostics.enumerated() {
                guard let displayRange = diagnosticDisplayRange(diagnostic, row: row) else { continue }
                diagnosticColor(for: diagnostic).setStroke()
                let y = verticalInset + CGFloat(row) * lineHeight + lineHeight - 3 - CGFloat(offset % 2) * 2
                let path = NSBezierPath()
                path.lineWidth = 1.2
                path.move(to: NSPoint(x: textOriginX + CGFloat(displayRange.lowerBound) * charWidth, y: y))
                path.line(to: NSPoint(x: textOriginX + CGFloat(displayRange.upperBound) * charWidth, y: y))
                path.stroke()
            }
        }
    }

    private func scrollCursorToVisible() {
        guard let cursor = renderState.cursorViewCell else { return }
        let row = Self.clamped(Self.intClamped(cursor.row), lowerBound: 0, upperBound: renderState.rowCount - 1)
        let column = max(Self.intClamped(cursor.column), 0)
        let rect = NSRect(
            x: textOriginX + CGFloat(column) * charWidth,
            y: verticalInset + CGFloat(row) * lineHeight,
            width: charWidth,
            height: lineHeight
        ).insetBy(dx: -80, dy: -40)
        scrollToVisible(rect)
    }

    private func visibleLineRange(in dirtyRect: NSRect) -> Range<Int> {
        guard renderState.rowCount > 0,
              lineHeight.isFinite,
              lineHeight > 0,
              dirtyRect.minY.isFinite,
              dirtyRect.maxY.isFinite else {
            return 0..<0
        }

        let rawFirst = Int(floor((dirtyRect.minY - verticalInset) / lineHeight))
        let rawLast = Int(ceil((dirtyRect.maxY - verticalInset) / lineHeight)) + 1
        let first = Self.clamped(rawFirst, lowerBound: 0, upperBound: renderState.rowCount)
        let last = Self.clamped(rawLast, lowerBound: first, upperBound: renderState.rowCount)
        return first..<last
    }

    private var textOriginX: CGFloat {
        gutterWidth + textInsetX
    }

    private func mouseCell(for event: NSEvent) -> EditorMouseCell {
        let point = documentPoint(for: event)
        let row = Int(floor((point.y - verticalInset) / lineHeight))
        let column = Int(floor((point.x - textOriginX) / charWidth))
        let clampedRow = Self.clamped(row, lowerBound: 0, upperBound: renderState.rowCount - 1)
        let maxColumn = renderState.lineDisplayWidth(row: clampedRow)
        let clampedColumn = min(max(column, 0), maxColumn)

        return EditorMouseCell(
            row: UInt64(clampedRow),
            column: UInt64(clampedColumn),
            clickCount: event.clickCount,
            modifierFlags: event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        )
    }

    private func documentPoint(for event: NSEvent) -> NSPoint {
        guard let scrollView = enclosingScrollView else {
            return convert(event.locationInWindow, from: nil)
        }

        let clipView = scrollView.contentView
        let visible = clipView.documentVisibleRect
        guard !visible.isEmpty else {
            return convert(event.locationInWindow, from: nil)
        }

        let pointInScrollView = scrollView.convert(event.locationInWindow, from: nil)
        let clipFrame = clipView.frame
        let localX = Self.clamped(
            pointInScrollView.x - clipFrame.minX,
            lowerBound: 0,
            upperBound: clipView.bounds.width
        )
        let localY = Self.clamped(
            pointInScrollView.y - clipFrame.minY,
            lowerBound: 0,
            upperBound: clipView.bounds.height
        )

        let documentY: CGFloat
        if clipView.isFlipped == isFlipped {
            documentY = visible.minY + localY
        } else {
            documentY = visible.maxY - localY
        }

        return NSPoint(
            x: visible.minX + localX,
            y: documentY
        )
    }

    private func fullLineSelectionRect(row: Int, y: CGFloat) -> NSRect {
        let lineWidth = max(renderState.lineDisplayWidth(row: row), 1)
        return NSRect(
            x: textOriginX,
            y: y,
            width: CGFloat(lineWidth) * charWidth,
            height: lineHeight
        )
    }

    private func blockSelectionRect(start: RighterViewCell, end: RighterViewCell, row: Int, y: CGFloat) -> NSRect {
        let startColumn = min(Self.intClamped(start.column), Self.intClamped(end.column))
        let endColumn = max(Self.intClamped(start.column), Self.intClamped(end.column))
        return NSRect(
            x: textOriginX + CGFloat(startColumn) * charWidth,
            y: y,
            width: CGFloat(max(endColumn - startColumn + 1, 1)) * charWidth,
            height: lineHeight
        )
    }

    private func characterSelectionRect(
        start: RighterViewCell,
        end: RighterViewCell,
        row: Int,
        y: CGFloat,
        startRow: Int,
        endRow: Int
    ) -> NSRect {
        let startColumn: Int
        let endColumn: Int

        if startRow == endRow {
            startColumn = min(Self.intClamped(start.column), Self.intClamped(end.column))
            let endpointColumn = max(Self.intClamped(start.column), Self.intClamped(end.column))
            endColumn = selectionEndColumn(row: row, column: endpointColumn)
        } else if row == startRow {
            startColumn = Self.intClamped(start.column)
            endColumn = max(renderState.lineDisplayWidth(row: row), startColumn + 1)
        } else if row == endRow {
            startColumn = 0
            endColumn = selectionEndColumn(row: row, column: Self.intClamped(end.column))
        } else {
            startColumn = 0
            endColumn = max(renderState.lineDisplayWidth(row: row), 1)
        }

        return NSRect(
            x: textOriginX + CGFloat(max(startColumn, 0)) * charWidth,
            y: y,
            width: CGFloat(max(endColumn - startColumn, 1)) * charWidth,
            height: lineHeight
        )
    }

    private func selectionEndColumn(row: Int, column: Int) -> Int {
        for cell in renderState.displayCells(row: row) {
            let start = Self.intClamped(cell.cellStart)
            let width = max(Self.intClamped(cell.cellWidth), 1)
            let end = start + width
            if column >= start && column < end {
                return end
            }
        }
        return max(column + 1, 1)
    }

    private func displayText(for cell: RighterDisplayCell) -> String {
        if cell.text == "\t" {
            return String(repeating: " ", count: max(Self.intClamped(cell.cellWidth), 1))
        }
        return cell.text
    }

    private func highlightSpan(for cell: RighterDisplayCell, row: Int) -> RighterHighlightSpan? {
        let cellStart = cell.charStart
        let cellEnd = max(cell.charEnd, cell.charStart + 1)
        var fallbackSpan: RighterHighlightSpan?

        for span in renderState.highlightSpans(row: row) {
            let spanStart = span.startColumn
            let spanEnd = max(span.endColumn, span.startColumn + 1)
            guard spanStart < cellEnd && spanEnd > cellStart else { continue }
            if spanStart <= cellStart && cellStart < spanEnd {
                return span
            }
            fallbackSpan = fallbackSpan ?? span
        }

        return fallbackSpan
    }

    private func diagnosticDisplayRange(_ diagnostic: RighterDiagnostic, row: Int) -> Range<Int>? {
        let startLine = Self.intClamped(diagnostic.startLine)
        let endLine = Self.intClamped(diagnostic.endLine)
        guard row >= startLine && row <= endLine else { return nil }

        let startColumn: UInt64 = row == startLine ? diagnostic.startColumn : 0
        let endColumn: UInt64
        if row == endLine {
            endColumn = max(diagnostic.endColumn, startColumn + 1)
        } else {
            endColumn = UInt64(max(renderState.lineDisplayWidth(row: row), 1))
        }

        let displayStart = displayColumn(row: row, bufferColumn: startColumn, endpoint: false)
        let displayEnd = max(
            displayColumn(row: row, bufferColumn: endColumn, endpoint: true),
            displayStart + 1
        )
        return displayStart..<displayEnd
    }

    private func displayColumn(row: Int, bufferColumn: UInt64, endpoint: Bool) -> Int {
        let cells = renderState.displayCells(row: row)
        for cell in cells {
            let charStart = cell.charStart
            let charEnd = max(cell.charEnd, cell.charStart + 1)
            let cellStart = Self.intClamped(cell.cellStart)
            let cellWidth = max(Self.intClamped(cell.cellWidth), 1)

            if bufferColumn <= charStart {
                return cellStart
            }

            if bufferColumn < charEnd {
                return endpoint ? cellStart + cellWidth : cellStart
            }

            if bufferColumn == charEnd {
                return cellStart + cellWidth
            }
        }

        return renderState.lineDisplayWidth(row: row)
    }

    private func diagnosticColor(for diagnostic: RighterDiagnostic) -> NSColor {
        switch diagnostic.severity {
        case 1:
            return .systemRed
        case 2:
            return .systemOrange
        default:
            return .systemBlue
        }
    }

    private func refreshThemeMetrics() {
        font = .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceBody, weight: .regular)
        lineNumberFont = .monospacedDigitSystemFont(ofSize: CormacDesign.Typography.monospaceSmall, weight: .regular)
        textAttributes = [
            .font: font,
            .foregroundColor: CormacDesign.Color.editorForeground,
        ]
        lineNumberAttributes = [
            .font: lineNumberFont,
            .foregroundColor: CormacDesign.Color.editorLineNumber,
        ]
        italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        charWidth = (" " as NSString).size(withAttributes: [.font: font]).width
    }

    private func textAttributes(for span: RighterHighlightSpan?) -> [NSAttributedString.Key: Any] {
        guard let span else { return textAttributes }
        var attributes = textAttributes
        attributes[.foregroundColor] = syntaxColor(for: span.token)
        if span.style.italic {
            attributes[.font] = italicFont
        }
        return attributes
    }

    private func syntaxColor(for token: RighterSyntaxToken) -> NSColor {
        let theme = Self.syntaxTheme(for: token)
        return CormacThemeManager.shared.color(id: theme.id, default: theme.defaultColor)
    }

    private static func syntaxTheme(for token: RighterSyntaxToken) -> (id: String, defaultColor: NSColor) {
        switch token {
        case .text:
            return ("color.editorSyntaxText", CormacThemeDefaults.Color.editorSyntaxText)
        case .keyword:
            return ("color.editorSyntaxKeyword", CormacThemeDefaults.Color.editorSyntaxKeyword)
        case .typeName:
            return ("color.editorSyntaxTypeName", CormacThemeDefaults.Color.editorSyntaxTypeName)
        case .tag:
            return ("color.editorSyntaxTag", CormacThemeDefaults.Color.editorSyntaxTag)
        case .attribute:
            return ("color.editorSyntaxAttribute", CormacThemeDefaults.Color.editorSyntaxAttribute)
        case .constructor:
            return ("color.editorSyntaxConstructor", CormacThemeDefaults.Color.editorSyntaxConstructor)
        case .function:
            return ("color.editorSyntaxFunction", CormacThemeDefaults.Color.editorSyntaxFunction)
        case .method:
            return ("color.editorSyntaxMethod", CormacThemeDefaults.Color.editorSyntaxMethod)
        case .macro:
            return ("color.editorSyntaxMacro", CormacThemeDefaults.Color.editorSyntaxMacro)
        case .stringLiteral:
            return ("color.editorSyntaxString", CormacThemeDefaults.Color.editorSyntaxString)
        case .escape:
            return ("color.editorSyntaxEscape", CormacThemeDefaults.Color.editorSyntaxEscape)
        case .character:
            return ("color.editorSyntaxCharacter", CormacThemeDefaults.Color.editorSyntaxCharacter)
        case .numberLiteral:
            return ("color.editorSyntaxNumber", CormacThemeDefaults.Color.editorSyntaxNumber)
        case .booleanLiteral:
            return ("color.editorSyntaxBoolean", CormacThemeDefaults.Color.editorSyntaxBoolean)
        case .constant:
            return ("color.editorSyntaxConstant", CormacThemeDefaults.Color.editorSyntaxConstant)
        case .comment:
            return ("color.editorSyntaxComment", CormacThemeDefaults.Color.editorSyntaxComment)
        case .variable:
            return ("color.editorSyntaxVariable", CormacThemeDefaults.Color.editorSyntaxVariable)
        case .parameter:
            return ("color.editorSyntaxParameter", CormacThemeDefaults.Color.editorSyntaxParameter)
        case .property:
            return ("color.editorSyntaxProperty", CormacThemeDefaults.Color.editorSyntaxProperty)
        case .module:
            return ("color.editorSyntaxModule", CormacThemeDefaults.Color.editorSyntaxModule)
        case .label:
            return ("color.editorSyntaxLabel", CormacThemeDefaults.Color.editorSyntaxLabel)
        case .punctuation:
            return ("color.editorSyntaxPunctuation", CormacThemeDefaults.Color.editorSyntaxPunctuation)
        case .operatorToken:
            return ("color.editorSyntaxOperator", CormacThemeDefaults.Color.editorSyntaxOperator)
        case .heading:
            return ("color.editorSyntaxHeading", CormacThemeDefaults.Color.editorSyntaxHeading)
        case .rawText:
            return ("color.editorSyntaxRawText", CormacThemeDefaults.Color.editorSyntaxRawText)
        case .link:
            return ("color.editorSyntaxLink", CormacThemeDefaults.Color.editorSyntaxLink)
        case .linkUrl:
            return ("color.editorSyntaxLinkUrl", CormacThemeDefaults.Color.editorSyntaxLinkUrl)
        case .emphasis:
            return ("color.editorSyntaxEmphasis", CormacThemeDefaults.Color.editorSyntaxEmphasis)
        case .strong:
            return ("color.editorSyntaxStrong", CormacThemeDefaults.Color.editorSyntaxStrong)
        case .unknown:
            return ("color.editorSyntaxUnknown", CormacThemeDefaults.Color.editorSyntaxUnknown)
        }
    }

    private static func precedes(_ lhs: RighterViewCell, _ rhs: RighterViewCell) -> Bool {
        lhs.row < rhs.row || (lhs.row == rhs.row && lhs.column < rhs.column)
    }

    private static func intClamped(_ value: UInt64) -> Int {
        Int(min(value, UInt64(Int.max)))
    }

    private static func clamped(_ value: Int, lowerBound: Int, upperBound: Int) -> Int {
        min(max(value, lowerBound), upperBound)
    }

    private static func clamped(_ value: CGFloat, lowerBound: CGFloat, upperBound: CGFloat) -> CGFloat {
        min(max(value, lowerBound), upperBound)
    }
}

struct EditorLocation {
    let url: URL
    let row: UInt64
    let column: UInt64
}

@MainActor
final class RighterLspWorkspaceSession: NSObject {
    let rootURL: URL

    private let workspace: RighterLspWorkspace
    private var documentByEditorID: [ObjectIdentifier: RighterLspDocument] = [:]
    private var ownerByURI: [String: WeakEditorContent] = [:]
    private var pendingOwnerByRequestID: [UInt64: WeakEditorContent] = [:]
    private var pollTimer: Timer?

    init(rootURL: URL) throws {
        self.rootURL = rootURL.standardizedFileURL
        self.workspace = try RighterLspWorkspace.open(rootPath: self.rootURL.path)
        super.init()
    }

    func openDocument(editor: RighterEditor, owner: EditorContent) throws {
        let document = try workspace.openDocument(editor: editor)
        documentByEditorID[ObjectIdentifier(editor)] = document
        ownerByURI[document.uri] = WeakEditorContent(owner)
        if isLanguageRunning(document.language) {
            ensurePolling()
            pollSoon()
        }
    }

    func closeDocument(editor: RighterEditor, owner: EditorContent) {
        let editorID = ObjectIdentifier(editor)
        guard let document = documentByEditorID.removeValue(forKey: editorID) else { return }
        ownerByURI.removeValue(forKey: document.uri)
        try? workspace.closeDocument(uri: document.uri)
        compactOwners()
        if documentByEditorID.isEmpty {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    func syncDocument(editor: RighterEditor, owner: EditorContent) throws {
        if documentByEditorID[ObjectIdentifier(editor)] == nil {
            try openDocument(editor: editor, owner: owner)
            return
        }

        let document = try workspace.syncDocument(editor: editor)
        documentByEditorID[ObjectIdentifier(editor)] = document
        ownerByURI[document.uri] = WeakEditorContent(owner)
        pollSoon()
    }

    func saveDocument(editor: RighterEditor, owner: EditorContent) throws {
        try syncDocument(editor: editor, owner: owner)
        try workspace.saveDocument(editor: editor)
        pollSoon()
    }

    func formatDocumentBeforeSave(editor: RighterEditor, owner: EditorContent) throws -> RighterLspRequest {
        try syncDocument(editor: editor, owner: owner)
        let request = try workspace.formatDocument(editor: editor)
        if let requestID = request.id {
            pendingOwnerByRequestID[requestID] = WeakEditorContent(owner)
        }
        pollSoon()
        return request
    }

    func requestWorkspaceSymbols(
        language: RighterSyntaxLanguage,
        query: String,
        owner: EditorContent
    ) throws -> RighterLspRequest {
        let request = try workspace.requestWorkspaceSymbols(language: language, query: query)
        if let requestID = request.id {
            pendingOwnerByRequestID[requestID] = WeakEditorContent(owner)
        }
        ensurePolling()
        pollSoon()
        return request
    }

    func workspaceSymbols(requestID: UInt64) throws -> [RighterWorkspaceSymbol] {
        try workspace.workspaceSymbols(requestId: requestID)
    }

    func serverInfo(for language: RighterSyntaxLanguage) throws -> RighterLspServerInfo? {
        try workspace.listLspServers().first { $0.language == language }
    }

    func startLsp(language: RighterSyntaxLanguage, owner: EditorContent) throws -> RighterLspServerStatus {
        let status = try workspace.startLsp(language: language)
        ensurePolling()
        broadcast(RighterLspWorkspaceEvent(
            kind: .ready,
            language: language,
            uri: nil,
            requestId: nil,
            message: status.message ?? "starting"
        ))
        pollSoon()
        return status
    }

    func stopLsp(language: RighterSyntaxLanguage) throws {
        try workspace.stopLsp(language: language)
        broadcast(RighterLspWorkspaceEvent(
            kind: .ready,
            language: language,
            uri: nil,
            requestId: nil,
            message: nil
        ))
        pollSoon()
    }

    fileprivate func state(for editor: RighterEditor) throws -> EditorLspState {
        let editorID = ObjectIdentifier(editor)
        let document = documentByEditorID[editorID]
        let status = try workspace.status()
        let serverStatus = document.flatMap { document in
            status.servers.first { $0.language == document.language }
        }
        let diagnostics: [RighterDiagnostic]
        if document == nil {
            diagnostics = []
        } else {
            diagnostics = (try? workspace.diagnosticsForEditor(editor: editor)) ?? []
        }
        return EditorLspState(
            document: document,
            serverStatus: serverStatus,
            diagnostics: diagnostics,
            message: serverStatus?.message
        )
    }

    private func isLanguageRunning(_ language: RighterSyntaxLanguage) -> Bool {
        guard let status = try? workspace.status() else { return false }
        return status.servers.contains { $0.language == language && $0.running }
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        try? workspace.stopAllLsp()
        documentByEditorID.removeAll()
        ownerByURI.removeAll()
        pendingOwnerByRequestID.removeAll()
    }

    private func ensurePolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.35, target: self, selector: #selector(pollTimerFired(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    @objc private func pollTimerFired(_ timer: Timer) {
        poll()
    }

    private func pollSoon() {
        Task { @MainActor [weak self] in
            self?.poll()
        }
    }

    private func poll() {
        compactOwners()
        do {
            for event in try workspace.pollLsp() {
                dispatch(event)
            }
        } catch {
            let event = RighterLspWorkspaceEvent(
                kind: .error,
                language: nil,
                uri: nil,
                requestId: nil,
                message: error.localizedDescription
            )
            broadcast(event)
        }
    }

    private func dispatch(_ event: RighterLspWorkspaceEvent) {
        var deliveredOwnerIDs = Set<ObjectIdentifier>()

        if let requestID = event.requestId,
           let owner = pendingOwnerByRequestID[requestID]?.value {
            owner.handleLspWorkspaceEvent(event, session: self)
            deliveredOwnerIDs.insert(ObjectIdentifier(owner))
            if isTerminalEvent(event.kind) {
                pendingOwnerByRequestID.removeValue(forKey: requestID)
            }
        }

        if let uri = event.uri,
           let owner = ownerByURI[uri]?.value,
           !deliveredOwnerIDs.contains(ObjectIdentifier(owner)) {
            owner.handleLspWorkspaceEvent(event, session: self)
            deliveredOwnerIDs.insert(ObjectIdentifier(owner))
        }

        if deliveredOwnerIDs.isEmpty {
            broadcast(event)
        }
    }

    private func broadcast(_ event: RighterLspWorkspaceEvent) {
        for owner in liveOwners() {
            owner.handleLspWorkspaceEvent(event, session: self)
        }
    }

    private func liveOwners() -> [EditorContent] {
        var seen = Set<ObjectIdentifier>()
        var owners: [EditorContent] = []
        for weakOwner in Array(ownerByURI.values) + Array(pendingOwnerByRequestID.values) {
            guard let owner = weakOwner.value else { continue }
            let id = ObjectIdentifier(owner)
            guard !seen.contains(id) else { continue }
            seen.insert(id)
            owners.append(owner)
        }
        return owners
    }

    private func compactOwners() {
        ownerByURI = ownerByURI.filter { $0.value.value != nil }
        pendingOwnerByRequestID = pendingOwnerByRequestID.filter { $0.value.value != nil }
    }

    private func isTerminalEvent(_ kind: RighterLspEventKind) -> Bool {
        switch kind {
        case .completionUpdated, .hoverUpdated, .referencesUpdated, .workspaceSymbolsUpdated, .formattingApplied, .renameApplied, .error:
            return true
        case .ready, .diagnosticsUpdated:
            return false
        }
    }
}

fileprivate struct EditorLspState {
    let document: RighterLspDocument?
    let serverStatus: RighterLspServerStatus?
    let diagnostics: [RighterDiagnostic]
    let message: String?
}

private final class WeakEditorContent {
    weak var value: EditorContent?

    init(_ value: EditorContent) {
        self.value = value
    }
}

private final class EditorSymbolTarget: NSObject {
    let url: URL
    let row: UInt64
    let column: UInt64

    init(url: URL, row: UInt64, column: UInt64) {
        self.url = url
        self.row = row
        self.column = column
    }
}

private final class EditorLspMenuPayload: NSObject {
    let language: RighterSyntaxLanguage
    let serverInfo: RighterLspServerInfo?

    init(language: RighterSyntaxLanguage, serverInfo: RighterLspServerInfo? = nil) {
        self.language = language
        self.serverInfo = serverInfo
    }
}
