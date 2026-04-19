import AppKit
import Foundation

@MainActor
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate {
    private let runtime: GhosttyRuntime
    private let store: WorkspaceStore
    private let workspaceID: Workspace.ID

    private let stripView = EntryStripView(frame: .zero)
    private var paneContents: [PaneID: any WorkspaceEntryContent] = [:]
    private var containers: [WorkspaceEntry.ID: EntryContainerView] = [:]

    init(runtime: GhosttyRuntime, store: WorkspaceStore, workspaceID: Workspace.ID) {
        self.runtime = runtime
        self.store = store
        self.workspaceID = workspaceID

        let rect = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window = WorkspaceWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        window.title = "Cormac"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        window.firstResponderDidChange = { [weak self] responder in
            self?.handleFirstResponderChange(responder)
        }

        installContentView()
        rebuildEntries()
        updateWindowTitleForActiveEntry()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Public

    var workspace: Workspace? {
        store.workspaces.first(where: { $0.id == workspaceID })
    }

    func showWindow() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func activeEntryID() -> WorkspaceEntry.ID? {
        workspace?.activeEntryID ?? workspace?.entries.first?.id
    }

    // MARK: - Command API (called from menu items / AppDelegate)

    @objc func newEntryAfterActive(_ sender: Any?) {
        insertNewTerminalEntry(position: .afterActive)
    }

    @objc func newEntryAtEnd(_ sender: Any?) {
        insertNewTerminalEntry(position: .atEnd)
    }

    @objc func closeActiveEntry(_ sender: Any?) {
        guard let id = activeEntryID() else { return }
        closeEntry(id)
    }

    @objc func focusNextEntry(_ sender: Any?) {
        moveFocus(by: 1)
    }

    @objc func focusPreviousEntry(_ sender: Any?) {
        moveFocus(by: -1)
    }

    @objc func moveActiveEntryLeft(_ sender: Any?) {
        moveActiveEntry(by: -1)
    }

    @objc func moveActiveEntryRight(_ sender: Any?) {
        moveActiveEntry(by: 1)
    }

    // MARK: - Entry operations

    enum InsertPosition {
        case afterActive
        case atEnd
    }

    func insertNewTerminalEntry(position: InsertPosition, inheritedConfiguration: GhosttySurfaceConfiguration? = nil) {
        guard let workspace else { return }
        guard runtime.isReady else { return }

        var configuration = inheritedConfiguration ?? GhosttySurfaceConfiguration()
        if inheritedConfiguration == nil, let root = workspace.rootFolder {
            configuration.workingDirectory = root.path
        }

        let newEntry = WorkspaceEntry.terminal()
        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeID = workspace.activeEntryID,
               let idx = workspace.entries.firstIndex(where: { $0.id == activeID }) {
                insertIndex = idx + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { ws in
            ws.entries.insert(newEntry, at: insertIndex)
            ws.activeEntryID = newEntry.id
        }

        let paneID = newEntry.splitTree.firstPaneID
        let content = makeTerminalContent(configuration: configuration)
        paneContents[paneID] = content

        let container = makeContainerView(for: newEntry, content: content)
        containers[newEntry.id] = container
        stripView.stripContent.addContainer(container, at: insertIndex)
        refreshIndices()

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, scroll: true)
        }
    }

    func closeEntry(_ entryID: WorkspaceEntry.ID) {
        guard let workspace, let entry = workspace.entry(with: entryID) else { return }
        let paneIDs = entry.splitTree.allPaneIDs()
        let shouldConfirmClose = paneIDs.contains { paneID in
            paneContents[paneID]?.isProcessAlive == true
        }

        if shouldConfirmClose {
            confirmCloseEntry(entryID)
            return
        }

        performCloseEntry(entryID, entry: entry)
    }

    private func performCloseEntry(_ entryID: WorkspaceEntry.ID, entry: WorkspaceEntry) {
        let paneIDs = entry.splitTree.allPaneIDs()

        for paneID in paneIDs {
            if let content = paneContents.removeValue(forKey: paneID) {
                content.willClose()
            }
        }

        if let container = containers.removeValue(forKey: entryID) {
            stripView.stripContent.removeContainer(container)
        }

        var fallbackID: WorkspaceEntry.ID?
        store.update(workspaceID) { ws in
            let removedIndex = ws.entries.firstIndex(where: { $0.id == entryID })
            ws.entries.removeAll(where: { $0.id == entryID })
            if ws.activeEntryID == entryID {
                if let removedIndex, !ws.entries.isEmpty {
                    let nextIndex = min(removedIndex, ws.entries.count - 1)
                    ws.activeEntryID = ws.entries[nextIndex].id
                } else {
                    ws.activeEntryID = ws.entries.first?.id
                }
            }
            fallbackID = ws.activeEntryID
        }

        refreshIndices()

        if let fallbackID {
            activateEntry(fallbackID, scroll: true)
        } else {
            window?.performClose(nil)
        }
    }

    private func confirmCloseEntry(_ entryID: WorkspaceEntry.ID) {
        guard let workspace, let entry = workspace.entry(with: entryID) else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Close terminal?"
        alert.informativeText = "This entry still has a running terminal process. Closing it may terminate that process."
        alert.addButton(withTitle: "Close Entry")
        alert.addButton(withTitle: "Cancel")

        if let window {
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated {
                    self?.performCloseEntry(entryID, entry: entry)
                }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            performCloseEntry(entryID, entry: entry)
        }
    }

    private func moveFocus(by delta: Int) {
        guard let workspace, !workspace.entries.isEmpty else { return }
        let currentIndex = workspace.activeEntryID.flatMap { id in
            workspace.entries.firstIndex(where: { $0.id == id })
        } ?? 0
        let newIndex = (currentIndex + delta + workspace.entries.count) % workspace.entries.count
        let target = workspace.entries[newIndex].id
        activateEntry(target, scroll: true)
    }

    private func moveActiveEntry(by delta: Int) {
        guard let workspace, workspace.entries.count > 1, let activeID = workspace.activeEntryID else { return }
        guard let currentIndex = workspace.entries.firstIndex(where: { $0.id == activeID }) else { return }
        let newIndex = min(max(0, currentIndex + delta), workspace.entries.count - 1)
        guard newIndex != currentIndex else { return }

        store.update(workspaceID) { ws in
            let moved = ws.entries.remove(at: currentIndex)
            ws.entries.insert(moved, at: newIndex)
        }

        stripView.stripContent.moveContainer(from: currentIndex, to: newIndex)
        refreshIndices()
        activateEntry(activeID, scroll: true)
    }

    // MARK: - Activation

    private func activateEntry(_ id: WorkspaceEntry.ID, scroll: Bool) {
        guard let workspace = workspace, let entry = workspace.entry(with: id) else { return }

        store.update(workspaceID) { ws in
            ws.activeEntryID = id
        }

        for (entryID, container) in containers {
            container.setActive(entryID == id)
        }

        let paneID = entry.splitTree.firstPaneID
        if let content = paneContents[paneID] {
            content.makeFirstResponder()
        }

        if scroll {
            stripView.scrollEntryIntoView(id, animated: true)
        }

        updateWindowTitleForActiveEntry()
    }

    private func handleFirstResponderChange(_ responder: NSResponder?) {
        guard let responder else { return }
        var view: NSView? = (responder as? NSView) ?? (responder as? NSWindow)?.contentView
        while let current = view {
            if let container = current as? EntryContainerView {
                if workspace?.activeEntryID != container.entryIdentifier {
                    activateEntry(container.entryIdentifier, scroll: false)
                } else {
                    // Still make sure UI highlight reflects current responder.
                    for (entryID, c) in containers {
                        c.setActive(entryID == container.entryIdentifier)
                    }
                }
                return
            }
            view = current.superview
        }
    }

    private func refreshIndices() {
        guard let workspace else { return }
        for (index, entry) in workspace.entries.enumerated() {
            containers[entry.id]?.updateIndex(index)
        }
        stripView.stripContent.relayout()
    }

    private func updateWindowTitleForActiveEntry() {
        guard let workspace else { return }
        let title: String
        if let active = workspace.activeEntry(), !active.title.isEmpty {
            title = "\(workspace.title) · \(active.title)"
        } else {
            title = workspace.title
        }
        window?.title = title
    }

    // MARK: - Setup

    private func installContentView() {
        guard let window else { return }

        guard runtime.isReady else {
            installErrorView(in: window, message: runtime.lastError ?? "Ghostty failed to initialize.")
            return
        }

        stripView.stripContent.entryWidthLookup = { [weak self] id in
            guard let self, let workspace = self.workspace, let entry = workspace.entry(with: id) else {
                return WorkspaceEntry.defaultWidth
            }
            return CGFloat(entry.width)
        }
        stripView.autoresizingMask = [.width, .height]
        stripView.frame = window.contentLayoutRect
        window.contentView = stripView
    }

    private func rebuildEntries() {
        guard runtime.isReady, let workspace else { return }

        for entry in workspace.entries {
            let paneID = entry.splitTree.firstPaneID
            let content: any WorkspaceEntryContent
            if let existing = paneContents[paneID] {
                content = existing
            } else {
                switch entry.kind {
                case .terminal:
                    var configuration = GhosttySurfaceConfiguration()
                    if let root = workspace.rootFolder {
                        configuration.workingDirectory = root.path
                    }
                    content = makeTerminalContent(configuration: configuration)
                case .webView, .image, .fileList:
                    content = PlaceholderContent(title: entry.title, message: "Not implemented yet")
                }
                paneContents[paneID] = content
            }

            let container = makeContainerView(for: entry, content: content)
            containers[entry.id] = container
            stripView.stripContent.addContainer(container)
        }

        refreshIndices()

        if let active = workspace.activeEntryID {
            DispatchQueue.main.async { [weak self] in
                self?.activateEntry(active, scroll: false)
            }
        }
    }

    private func makeTerminalContent(configuration: GhosttySurfaceConfiguration) -> TerminalContent {
        TerminalContent(runtime: runtime, configuration: configuration)
    }

    private func makeContainerView(for entry: WorkspaceEntry, content: any WorkspaceEntryContent) -> EntryContainerView {
        let container = EntryContainerView(
            entryID: entry.id,
            kind: entry.kind,
            title: content.title.isEmpty ? entry.title : content.title,
            index: 0,
            content: content
        )

        container.entryWidthProvider = { [weak self] in
            guard let self, let ws = self.workspace, let entry = ws.entry(with: entry.id) else {
                return WorkspaceEntry.defaultWidth
            }
            return CGFloat(entry.width)
        }
        container.guideContainerProvider = { [weak self] in
            self?.stripView.stripContent
        }
        container.onResizeCommit = { [weak self] delta in
            self?.applyResize(entryID: entry.id, delta: CGFloat(delta))
        }
        container.onActivate = { [weak self] in
            self?.activateEntry(entry.id, scroll: false)
        }
        container.onSplitRequest = {
            NSSound.beep()
        }
        container.onCloseRequest = { [weak self] in
            self?.closeEntry(entry.id)
        }

        return container
    }

    private func applyResize(entryID: WorkspaceEntry.ID, delta: CGFloat) {
        guard abs(delta) > 0.5 else { return }
        guard let beforeWorkspace = workspace,
              let index = beforeWorkspace.entries.firstIndex(where: { $0.id == entryID }) else { return }

        let beforeWidth = CGFloat(beforeWorkspace.entries[index].width)
        let afterWidth = max(WorkspaceEntry.minimumWidth, min(WorkspaceEntry.maximumWidth, beforeWidth + delta))
        let appliedDelta = afterWidth - beforeWidth

        debugLogResizeState(
            phase: "before",
            workspace: beforeWorkspace,
            entryID: entryID,
            requestedDelta: delta,
            appliedDelta: appliedDelta,
            preserveFollowingEntries: false
        )

        store.update(workspaceID) { ws in
            guard let index = ws.entries.firstIndex(where: { $0.id == entryID }) else { return }
            let newWidth = Double(CGFloat(ws.entries[index].width) + delta)
            let clamped = max(WorkspaceEntry.minimumWidth, min(WorkspaceEntry.maximumWidth, newWidth))
            ws.entries[index].width = clamped
        }
        stripView.stripContent.relayout()

        if let afterRelayoutWorkspace = workspace {
            debugLogResizeState(
                phase: "after relayout",
                workspace: afterRelayoutWorkspace,
                entryID: entryID,
                requestedDelta: delta,
                appliedDelta: appliedDelta,
                preserveFollowingEntries: false
            )
        }

        if let activeID = workspace?.activeEntryID,
           activeID == entryID,
           index == beforeWorkspace.entries.count - 1 {
            stripView.scrollEntryIntoView(activeID, animated: false)
        }

        if let finalWorkspace = workspace {
            debugLogResizeState(
                phase: "after viewport",
                workspace: finalWorkspace,
                entryID: entryID,
                requestedDelta: delta,
                appliedDelta: appliedDelta,
                preserveFollowingEntries: false
            )
        }
    }

    private func installErrorView(in window: NSWindow, message: String) {
        let label = NSTextField(labelWithString: message)
        label.alignment = .center
        label.textColor = .secondaryLabelColor
        label.frame = window.contentLayoutRect.insetBy(dx: 32, dy: 32)
        label.autoresizingMask = [.width, .height]
        window.contentView = label
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        for content in paneContents.values {
            content.willClose()
        }
        paneContents.removeAll()
        containers.removeAll()
    }

    private func debugLogResizeState(
        phase: String,
        workspace: Workspace,
        entryID: WorkspaceEntry.ID,
        requestedDelta: CGFloat,
        appliedDelta: CGFloat,
        preserveFollowingEntries: Bool
    ) {
#if DEBUG
        let visible = stripView.scrollView.contentView.documentVisibleRect
        let contentFrame = stripView.stripContent.frame
        let widths = workspace.entries.map { entry in
            "\(shortID(entry.id)):\(format(entry.width))"
        }.joined(separator: ", ")
        let frames = workspace.entries.map { entry in
            let frame = containers[entry.id]?.frame ?? .zero
            return "\(shortID(entry.id)):\(format(frame))"
        }.joined(separator: ", ")
        let targetFrame = containers[entryID]?.frame ?? .zero

        print(
            "[EntryResize] phase=\(phase) target=\(shortID(entryID)) " +
            "requestedDelta=\(format(requestedDelta)) appliedDelta=\(format(appliedDelta)) " +
            "preserveFollowing=\(preserveFollowingEntries) " +
            "visibleRect=\(format(visible)) contentFrame=\(format(contentFrame)) " +
            "targetFrame=\(format(targetFrame)) widths=[\(widths)] frames=[\(frames)]"
        )
#endif
    }

    private func format(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    private func format(_ value: CGFloat) -> String {
        String(format: "%.1f", value)
    }

    private func format(_ rect: NSRect) -> String {
        "{x:\(format(rect.origin.x)), y:\(format(rect.origin.y)), w:\(format(rect.size.width)), h:\(format(rect.size.height))}"
    }

    private func shortID(_ id: WorkspaceEntry.ID) -> String {
        String(id.uuidString.prefix(6))
    }
}

@MainActor
private final class PlaceholderContent: WorkspaceEntryContent {
    let label: NSTextField
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    init(title: String, message: String) {
        self.label = NSTextField(labelWithString: "\(title) — \(message)")
        self.label.alignment = .center
        self.label.textColor = .secondaryLabelColor
    }

    var view: NSView { label }
    var title: String { label.stringValue }
    var isProcessAlive: Bool { false }
    func makeFirstResponder() {}
    func willClose() {}
}
