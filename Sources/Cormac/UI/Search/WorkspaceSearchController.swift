import AppKit
import GridLinked

/// Process-wide cache of parsed GridLinked sessions, keyed by workspace. The
/// initial per-workspace scan is slow (tens of seconds on a large
/// `~/.claude/projects` tree unless the connectors can shortcut via the slug
/// directory), so subsequent ⌘F invocations in the same workspace reuse the
/// cached snapshot. Force-refresh with `invalidate()`.
@MainActor
final class WorkspaceSessionCache {
    static let shared = WorkspaceSessionCache()

    private final class Entry {
        var cached: [Conversation] = []
        var loadedAt: Date?
        var inflight: Task<[Conversation], Never>?
        var observers: [(String, ([Conversation], String?) -> Void)] = []
    }

    private var entries: [String: Entry] = [:]

    private static func key(_ workspace: URL?) -> String {
        guard let workspace else { return "" }
        return workspace.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func entry(for workspace: URL?) -> Entry {
        let k = Self.key(workspace)
        if let e = entries[k] { return e }
        let e = Entry()
        entries[k] = e
        return e
    }

    func isLoaded(workspace: URL?) -> Bool {
        entry(for: workspace).loadedAt != nil
    }

    func age(workspace: URL?) -> TimeInterval? {
        entry(for: workspace).loadedAt.map { Date().timeIntervalSince($0) }
    }

    /// Kick off a scan for `workspace` if nothing is loaded for it (or if
    /// `force` is true). Observers registered against the same workspace
    /// receive per-provider progress messages and the final result.
    func ensureLoaded(workspace: URL?, force: Bool = false) {
        let e = entry(for: workspace)
        if !force, e.loadedAt != nil, e.inflight == nil { return }
        if e.inflight != nil, !force { return }

        if force { e.inflight?.cancel() }

        e.inflight = Task.detached(priority: .userInitiated) { [weak self] in
            var all: [Conversation] = []
            for provider in Provider.allCases {
                await self?.notifyProgress("Scanning \(Self.label(provider))…", workspace: workspace)
                let found = GridLinked.sessions(
                    forWorkspace: workspace,
                    providers: [provider]
                )
                all.append(contentsOf: found)
            }
            return all
        }
        let task = e.inflight!
        Task { [weak self] in
            let result = await task.value
            self?.finish(result: result, workspace: workspace)
        }
    }

    func invalidate(workspace: URL?) {
        let e = entry(for: workspace)
        e.loadedAt = nil
        e.cached = []
        e.inflight?.cancel()
        e.inflight = nil
    }

    func addObserver(
        id: String,
        workspace: URL?,
        block: @escaping @MainActor ([Conversation], String?) -> Void
    ) {
        let e = entry(for: workspace)
        e.observers.removeAll { $0.0 == id }
        e.observers.append((id, block))
        if e.loadedAt != nil {
            block(e.cached, nil)
        }
    }

    func removeObserver(id: String, workspace: URL?) {
        let e = entry(for: workspace)
        e.observers.removeAll { $0.0 == id }
    }

    private func notifyProgress(_ message: String, workspace: URL?) {
        let e = entry(for: workspace)
        for (_, block) in e.observers { block(e.cached, message) }
    }

    private func finish(result: [Conversation], workspace: URL?) {
        let e = entry(for: workspace)
        e.cached = result
        e.loadedAt = Date()
        e.inflight = nil
        for (_, block) in e.observers { block(e.cached, nil) }
    }

    private static func label(_ provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .piAgent: return "Pi"
        case .openCode: return "OpenCode"
        }
    }
}

/// ⌘F overlay that searches project-wide content via `GridLinked` (coding-agent
/// session transcripts scoped to the active workspace's root folder).
///
/// First cut: GridLinked is the only source. Terminal/webview/file search will
/// slot in later as additional collectors behind a shared result protocol.
@MainActor
final class WorkspaceSearchController: NSObject {
    private let panel: WorkspaceSearchPanel
    private let background = NSVisualEffectView()
    private let searchField = NSSearchField()
    private let scopeLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var results: [SearchMatch] = []
    private var sessions: [Conversation] = []
    private var workspaceURL: URL?
    private weak var previousKeyWindow: NSWindow?

    override init() {
        let contentRect = NSRect(x: 0, y: 0, width: 720, height: 500)
        panel = WorkspaceSearchPanel(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.isMovableByWindowBackground = true

        setupViews()
    }

    func show(workspace: Workspace?, over window: NSWindow?) {
        previousKeyWindow = window
        workspaceURL = workspace?.rootFolder
        searchField.stringValue = ""
        scopeLabel.stringValue = Self.scopeDescription(for: workspace)
        results = []
        tableView.reloadData()

        if let window {
            let panelFrame = panel.frame
            let target = NSRect(
                x: window.frame.midX - panelFrame.width / 2,
                y: window.frame.midY - panelFrame.height / 2 + 60,
                width: panelFrame.width,
                height: panelFrame.height
            )
            panel.setFrame(target, display: false)
        } else {
            panel.center()
        }

        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)

        // Subscribe to the shared cache: the first ⌘F triggers a scan; every
        // subsequent open gets the cached snapshot instantly. Cache entries
        // are keyed by workspace, so connectors can push the workspace filter
        // down to the filesystem layer for a much cheaper scan.
        let cache = WorkspaceSessionCache.shared
        let workspace = workspaceURL
        cache.addObserver(
            id: ObjectIdentifier(self).debugDescription,
            workspace: workspace
        ) { [weak self] sessions, progress in
            self?.handleCacheUpdate(sessions: sessions, progress: progress)
        }
        cache.ensureLoaded(workspace: workspace)
        if !cache.isLoaded(workspace: workspace) {
            statusLabel.stringValue = "Loading sessions…"
        }
    }

    func dismiss() {
        WorkspaceSessionCache.shared.removeObserver(
            id: ObjectIdentifier(self).debugDescription,
            workspace: workspaceURL
        )
        panel.orderOut(nil)
        previousKeyWindow?.makeKey()
    }

    private func handleCacheUpdate(sessions: [Conversation], progress: String?) {
        if let progress {
            statusLabel.stringValue = progress
            return
        }
        NSLog("[search] cache ready count=\(sessions.count)")
        // Cache entries are pre-filtered by workspace at scan time, so `sessions`
        // is already scoped to the active workspace.
        self.sessions = sessions
        if sessions.isEmpty {
            statusLabel.stringValue = workspaceURL == nil
                ? "No sessions on disk"
                : "No sessions for this folder"
        } else {
            statusLabel.stringValue = ageSuffix(count: sessions.count)
        }
        refreshResults()
    }

    private func ageSuffix(count: Int) -> String {
        let base = "\(count) session\(count == 1 ? "" : "s")"
        guard let age = WorkspaceSessionCache.shared.age(workspace: workspaceURL),
              age > 30 else { return base }
        if age < 60 { return "\(base) · cached" }
        let minutes = Int(age / 60)
        return "\(base) · cached \(minutes)m ago"
    }

    private func setupViews() {
        guard let contentView = panel.contentView else { return }

        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = 12
        contentView.layer?.masksToBounds = true

        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(background)

        searchField.placeholderString = "Search coding-agent sessions…"
        searchField.font = NSFont.systemFont(ofSize: 15)
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.drawsBackground = false
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(searchField)

        scopeLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        scopeLabel.textColor = .secondaryLabelColor
        scopeLabel.lineBreakMode = .byTruncatingMiddle
        scopeLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scopeLabel)

        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = .tertiaryLabelColor
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statusLabel)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(divider)

        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.rowHeight = 56
        tableView.allowsEmptySelection = false
        tableView.allowsMultipleSelection = false
        tableView.target = self
        tableView.doubleAction = #selector(runSelected)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.style = .plain

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            background.topAnchor.constraint(equalTo: contentView.topAnchor),
            background.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            searchField.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            searchField.heightAnchor.constraint(equalToConstant: 32),

            scopeLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            scopeLabel.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 6),
            scopeLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -8),

            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            statusLabel.centerYAnchor.constraint(equalTo: scopeLabel.centerYAnchor),
            statusLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),

            divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            divider.topAnchor.constraint(equalTo: scopeLabel.bottomAnchor, constant: 8),
            divider.heightAnchor.constraint(equalToConstant: 1),

            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    private func refreshResults() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            // Empty query: list every session in the workspace as a browsable
            // result. The snippet falls back to the first message so users get
            // *something* to skim before typing.
            results = sessions.map { conv in
                SearchMatch(
                    conversation: conv,
                    messageIndex: 0,
                    snippet: conv.messages.first.map { Self.previewLine($0.content) } ?? "",
                    contentOffset: 0
                )
            }
        } else {
            results = GridLinked.search(query, in: sessions)
        }
        tableView.reloadData()
        if !results.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
    }

    private static func previewLine(_ content: String) -> String {
        let firstLine = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? content
        return String(firstLine.prefix(160))
    }

    @objc private func runSelected() {
        let row = tableView.selectedRow
        guard results.indices.contains(row) else { return }
        let match = results[row]
        dismiss()
        NSWorkspace.shared.activateFileViewerSelecting([match.conversation.sourcePath])
    }

    private func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let current = tableView.selectedRow
        let next = max(0, min(results.count - 1, current + delta))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    private static func scopeDescription(for workspace: Workspace?) -> String {
        guard let workspace else { return "Scope: all sessions" }
        if let folder = workspace.rootFolder {
            return "Scope: \(folder.path)"
        }
        return "Scope: all sessions (workspace has no root folder)"
    }
}

extension WorkspaceSearchController: NSSearchFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        refreshResults()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1); return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1); return true
        case #selector(NSResponder.insertNewline(_:)):
            runSelected(); return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss(); return true
        default:
            return false
        }
    }
}

extension WorkspaceSearchController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        results.count
    }
}

extension WorkspaceSearchController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let cell = WorkspaceSearchResultCellView()
        cell.configure(with: results[row])
        return cell
    }
}

final class WorkspaceSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class WorkspaceSearchResultCellView: NSTableCellView {
    private let providerBadge = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let snippetLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        providerBadge.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
        providerBadge.textColor = .secondaryLabelColor
        providerBadge.alignment = .center
        providerBadge.wantsLayer = true
        providerBadge.layer?.cornerRadius = 4
        providerBadge.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.15).cgColor
        providerBadge.drawsBackground = false
        providerBadge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(providerBadge)

        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        snippetLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        snippetLabel.textColor = .secondaryLabelColor
        snippetLabel.lineBreakMode = .byTruncatingTail
        snippetLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(snippetLabel)

        timeLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        timeLabel.textColor = .tertiaryLabelColor
        timeLabel.alignment = .right
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(timeLabel)

        NSLayoutConstraint.activate([
            providerBadge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            providerBadge.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            providerBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 48),
            providerBadge.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.leadingAnchor.constraint(equalTo: providerBadge.trailingAnchor, constant: 8),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -8),

            snippetLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            snippetLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            snippetLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),

            timeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            timeLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            timeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 70),
        ])
    }

    func configure(with match: SearchMatch) {
        let conv = match.conversation
        providerBadge.stringValue = " \(Self.shortName(for: conv.provider)) "
        titleLabel.stringValue = conv.title ?? conv.sourcePath.lastPathComponent
        snippetLabel.stringValue = match.snippet
        timeLabel.stringValue = Self.relativeTime(conv.endedAt ?? conv.startedAt)
    }

    private static func shortName(for provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "CLAUDE"
        case .codex: return "CODEX"
        case .piAgent: return "PI"
        case .openCode: return "OPENCODE"
        }
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    private static func relativeTime(_ date: Date?) -> String {
        guard let date else { return "" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}
