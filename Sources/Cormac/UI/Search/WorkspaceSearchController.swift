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
    /// Shared on-disk parse cache. Injected from `CormacApp` once at
    /// startup; connectors consult it per file so unchanged sessions skip
    /// the parse step entirely. `nil` only in the brief window between
    /// app launch and the initial attachment.
    private var diskCache: SessionDiskCache?

    /// Install the shared disk cache. Called once from the startup eager
    /// indexer so every subsequent ⌘F scan benefits from cached parses.
    func attach(diskCache: SessionDiskCache) {
        self.diskCache = diskCache
    }

    /// Seed the process-wide entry (workspace = nil) with the result of the
    /// startup pre-index so the "All workspaces" tab on the first ⌘F hit
    /// renders instantly. Per-workspace entries still scan on-demand the
    /// first time they're opened, but they reuse the disk cache under the
    /// hood and so the per-file parse cost is near-zero.
    func seedGlobalResult(_ conversations: [Conversation]) {
        let e = entry(for: nil)
        e.cached = conversations
        e.loadedAt = Date()
        for (_, block) in e.observers { block(e.cached, nil) }
    }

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

        let cache = diskCache
        e.inflight = Task.detached(priority: .userInitiated) { [weak self] in
            var all: [Conversation] = []
            for provider in Provider.allCases {
                // Before each provider runs, flush whatever we've accumulated
                // so far and tell observers what's about to be scanned. On
                // the first iteration `all` is empty — just a progress ping.
                await self?.publishPartial(
                    accumulated: all,
                    message: "Scanning \(Self.label(provider))…",
                    workspace: workspace
                )
                let found = GridLinked.sessions(
                    forWorkspace: workspace,
                    providers: [provider],
                    cache: cache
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
        } else if e.inflight != nil, !e.cached.isEmpty {
            // A scan is in progress and already has results from earlier
            // providers — deliver them immediately instead of making the
            // observer wait for the next provider boundary.
            block(e.cached, "Scanning…")
        }
    }

    func removeObserver(id: String, workspace: URL?) {
        let e = entry(for: workspace)
        e.observers.removeAll { $0.0 == id }
    }

    /// Fold accumulated session results into the entry's cache and fan
    /// them out to every observer with an optional progress message.
    /// Used to push results progressively, one provider at a time, so
    /// the UI can render matches as they arrive instead of waiting for
    /// the last (slowest) provider.
    private func publishPartial(
        accumulated: [Conversation],
        message: String?,
        workspace: URL?
    ) {
        let e = entry(for: workspace)
        e.cached = accumulated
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

/// Where ⌘F should look. The user picks this with the scope segmented
/// control at the top of the overlay; it controls *both* how many live
/// terminal surfaces we read and — for "This card" — whether we filter
/// past sessions down to the active entry.
enum SearchScope: Int, CaseIterable {
    case thisCard = 0
    case thisWorkspace = 1
    case allWorkspaces = 2

    var title: String {
        switch self {
        case .thisCard: return "This card"
        case .thisWorkspace: return "This workspace"
        case .allWorkspaces: return "All workspaces"
        }
    }
}

/// Source toggles (live terminals vs. webviews vs. recorded agent
/// sessions). All on by default — unchecking one hides that group entirely.
struct SearchSources {
    var liveTerminals: Bool = true
    var webViews: Bool = true
    var pastSessions: Bool = true
}

/// Coarse time buckets for filtering past agent sessions. Resolved to
/// absolute `Date` windows relative to `now` at query time.
enum SearchTimeFilter: Int, CaseIterable {
    case any = 0
    case today = 1
    case lastWeek = 2
    case lastMonth = 3

    var title: String {
        switch self {
        case .any: return "Any time"
        case .today: return "Today"
        case .lastWeek: return "Last 7 days"
        case .lastMonth: return "Last 30 days"
        }
    }

    /// Returns the cutoff date — sessions with `endedAt ?? startedAt`
    /// older than this are excluded. `nil` means "no filter."
    func cutoff(now: Date = Date()) -> Date? {
        switch self {
        case .any: return nil
        case .today: return Calendar.current.startOfDay(for: now)
        case .lastWeek: return now.addingTimeInterval(-7 * 24 * 3600)
        case .lastMonth: return now.addingTimeInterval(-30 * 24 * 3600)
        }
    }
}

/// A single row in the ⌘F results list. Hits from recorded coding-agent
/// sessions carry a `SearchMatch` and open the file in Finder; hits from
/// live terminal buffers carry their own locator so we can focus the
/// right pane instead. Headers are non-selectable group dividers.
enum WorkspaceSearchRow {
    case header(String)
    case session(SearchMatch)
    case terminal(TerminalHit)
    case webview(WebViewHit)

    struct TerminalHit {
        let workspaceID: Workspace.ID
        let entryID: WorkspaceEntry.ID
        let paneID: PaneID
        let title: String
        /// When the scope spans multiple workspaces, the display layer
        /// annotates the row with which workspace owns the pane.
        let workspaceTitle: String?
        /// Short excerpt around the first match.
        let snippet: String
        /// Character offset of the match inside `snippet` — used to
        /// render highlight range. `nil` means "empty query; no match
        /// to highlight."
        let matchRangeInSnippet: NSRange?
        /// Last-updated stamp when we captured the snapshot — for the time column.
        let capturedAt: Date
    }

    struct WebViewHit {
        let workspaceID: Workspace.ID
        let entryID: WorkspaceEntry.ID
        let paneID: PaneID
        let title: String
        let url: URL?
        let workspaceTitle: String?
        let snippet: String
        let matchRangeInSnippet: NSRange?
        let capturedAt: Date
    }

    var isHeader: Bool {
        if case .header = self { return true }
        return false
    }
}

@MainActor
final class WorkspaceSearchController: NSObject {
    private let panel: WorkspaceSearchPanel
    private let overlay = CardView()
    private let searchIcon = NSImageView()
    private let searchField = NSTextField()
    private let queryHintBadge = KeybindBadge(keyEquivalent: "⌘F")
    private let scopeControl = ScopePillSelector()
    private let liveTerminalsToggle = FilterPillToggle(title: "Live terminals")
    private let webViewsToggle = FilterPillToggle(title: "Web views")
    private let pastSessionsToggle = FilterPillToggle(title: "Past agent sessions")
    private let providerChip = FilterPopupChip(title: "All providers")
    private let timeChip = FilterPopupChip(title: "Any time")
    private let statusLabel = NSTextField(labelWithString: "")
    private let footerHints = FooterHintRow()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var results: [WorkspaceSearchRow] = []
    private var sessions: [Conversation] = []
    private var terminalSnapshots: [WorkspaceWindowController.TerminalSurfaceSnapshot] = []
    private var webViewSnapshots: [WorkspaceWindowController.WebViewContentSnapshot] = []
    /// Token bumped on each `show()` / scope change — async web-view
    /// reads check this before writing back, so late responses from a
    /// previous scope don't stomp the current state.
    private var webViewLoadToken: Int = 0
    private var workspaceURL: URL?
    private var workspace: Workspace?
    private var scope: SearchScope = .thisWorkspace
    private var sources = SearchSources()
    private var providerFilter: Provider? = nil
    private var timeFilter: SearchTimeFilter = .any
    private weak var previousKeyWindow: NSWindow?
    private var terminalSnapshotProvider: ((SearchScope) -> [WorkspaceWindowController.TerminalSurfaceSnapshot])?
    private var webViewSnapshotProvider: ((SearchScope) async -> [WorkspaceWindowController.WebViewContentSnapshot])?
    private var onActivateTerminal: ((Workspace.ID, WorkspaceEntry.ID, PaneID) -> Void)?
    private var onActivateWebView: ((Workspace.ID, WorkspaceEntry.ID, PaneID, String?) -> Void)?
    private var workspaceTitleLookup: ((Workspace.ID) -> String?)?

    override init() {
        let contentRect = NSRect(x: 0, y: 0, width: 720, height: 580)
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

    func show(
        workspace: Workspace?,
        over window: NSWindow?,
        terminalSnapshotProvider: ((SearchScope) -> [WorkspaceWindowController.TerminalSurfaceSnapshot])? = nil,
        webViewSnapshotProvider: ((SearchScope) async -> [WorkspaceWindowController.WebViewContentSnapshot])? = nil,
        onActivateTerminal: ((Workspace.ID, WorkspaceEntry.ID, PaneID) -> Void)? = nil,
        onActivateWebView: ((Workspace.ID, WorkspaceEntry.ID, PaneID, String?) -> Void)? = nil,
        workspaceTitleLookup: ((Workspace.ID) -> String?)? = nil
    ) {
        previousKeyWindow = window
        self.workspace = workspace
        workspaceURL = workspace?.rootFolder
        self.terminalSnapshotProvider = terminalSnapshotProvider
        self.webViewSnapshotProvider = webViewSnapshotProvider
        self.onActivateTerminal = onActivateTerminal
        self.onActivateWebView = onActivateWebView
        self.workspaceTitleLookup = workspaceTitleLookup
        scope = .thisWorkspace
        sources = SearchSources()
        providerFilter = nil
        timeFilter = .any
        scopeControl.selectedSegment = scope.rawValue
        liveTerminalsToggle.isOn = sources.liveTerminals
        webViewsToggle.isOn = sources.webViews
        pastSessionsToggle.isOn = sources.pastSessions
        providerChip.menuTitle = "All providers"
        timeChip.menuTitle = "Any time"
        // Capture a snapshot of every live terminal in scope once on
        // open. Reads are cheap (a few MB total), no need to cache, and the
        // user expects "what's on screen right now."
        terminalSnapshots = terminalSnapshotProvider?(scope) ?? []
        webViewSnapshots = []
        sessions = []
        searchField.stringValue = ""
        // Render terminal results immediately — they're the "right now"
        // data the user is most likely hunting for. Webviews and past
        // sessions stream in via their async providers and merge into
        // the list as they arrive.
        refreshResults()
        reloadWebViewSnapshots()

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
        // Cache entries are pre-filtered by workspace at scan time, so
        // `sessions` is already scoped to the active workspace. Apply
        // partial results unconditionally so rows trickle in as each
        // provider completes; override the status label with the in-flight
        // progress message so the user sees *which* provider is pending.
        self.sessions = sessions
        refreshResults()
        if let progress {
            statusLabel.stringValue = progress
        }
    }

    private func summaryStatus() -> String {
        let contentRows = results.filter { !$0.isHeader }.count
        let terminalCount = terminalSnapshots.count
        let webViewCount = webViewSnapshots.count
        let sessionCount = sessions.count

        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            if contentRows == 0 {
                return "No matches for \u{201C}\(query)\u{201D}"
            }
            return "\(contentRows) match\(contentRows == 1 ? "" : "es") · \(scope.title.lowercased())"
        }

        if sessionCount == 0, terminalCount == 0, webViewCount == 0 {
            return workspaceURL == nil
                ? "No sessions on disk"
                : "No sessions for this folder"
        }
        var parts: [String] = []
        if terminalCount > 0 { parts.append("\(terminalCount) terminal\(terminalCount == 1 ? "" : "s")") }
        if webViewCount > 0 { parts.append("\(webViewCount) web view\(webViewCount == 1 ? "" : "s")") }
        if sessionCount > 0 { parts.append("\(sessionCount) session\(sessionCount == 1 ? "" : "s")") }
        var base = parts.joined(separator: " · ")
        if let age = WorkspaceSessionCache.shared.age(workspace: workspaceURL), age > 30 {
            if age < 60 {
                base += " · cached"
            } else {
                base += " · cached \(Int(age / 60))m ago"
            }
        }
        return base
    }

    private func setupViews() {
        guard let contentView = panel.contentView else { return }

        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor

        overlay.fill = Theme.surfaceElevated
        overlay.cornerRadius = Theme.Radius.panel
        overlay.borderColor = Theme.accent(.search).withAlphaComponent(0.85)
        overlay.borderWidth = Theme.Stroke.active
        overlay.cardShadow = Theme.Shadows.overlay
        overlay.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(overlay)

        // --- Query row ---
        let searchIconConfig = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(searchIconConfig)
        searchIcon.contentTintColor = Theme.accent(.search)
        searchIcon.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(searchIcon)

        searchField.placeholderString = "Search live terminals and past agent sessions…"
        searchField.font = Typography.title(16, weight: .semibold)
        searchField.textColor = Theme.textPrimary
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.drawsBackground = false
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(searchField)

        queryHintBadge.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(queryHintBadge)

        let queryDivider = HairlineDivider(color: Theme.borderQuiet)
        queryDivider.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(queryDivider)

        // --- Scope control ---
        scopeControl.setSegments(SearchScope.allCases.map { (title: $0.title, subtitle: nil) })
        scopeControl.selectedSegment = SearchScope.thisWorkspace.rawValue
        scopeControl.target = self
        scopeControl.action = #selector(scopeChanged)
        overlay.addSubview(scopeControl)

        // --- Filter chips ---
        liveTerminalsToggle.translatesAutoresizingMaskIntoConstraints = false
        webViewsToggle.translatesAutoresizingMaskIntoConstraints = false
        pastSessionsToggle.translatesAutoresizingMaskIntoConstraints = false
        liveTerminalsToggle.onChange = { [weak self] _ in self?.sourcesChanged(nil) }
        webViewsToggle.onChange = { [weak self] _ in self?.sourcesChanged(nil) }
        pastSessionsToggle.onChange = { [weak self] _ in self?.sourcesChanged(nil) }
        overlay.addSubview(liveTerminalsToggle)
        overlay.addSubview(webViewsToggle)
        overlay.addSubview(pastSessionsToggle)

        providerChip.translatesAutoresizingMaskIntoConstraints = false
        providerChip.addItem(title: "All providers", representedObject: nil)
        for provider in Provider.allCases {
            providerChip.addItem(title: Self.providerLabel(provider), representedObject: provider)
        }
        providerChip.onSelect = { [weak self] obj in
            self?.providerFilter = obj as? Provider
            self?.refreshResults()
        }
        overlay.addSubview(providerChip)

        timeChip.translatesAutoresizingMaskIntoConstraints = false
        for filter in SearchTimeFilter.allCases {
            timeChip.addItem(title: filter.title, representedObject: filter)
        }
        timeChip.onSelect = { [weak self] obj in
            self?.timeFilter = (obj as? SearchTimeFilter) ?? .any
            self?.refreshResults()
        }
        overlay.addSubview(timeChip)

        let filtersDivider = HairlineDivider(color: Theme.borderQuiet)
        filtersDivider.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(filtersDivider)

        // --- Results table ---
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.rowHeight = 62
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
        overlay.addSubview(scrollView)

        let footerDivider = HairlineDivider(color: Theme.borderQuiet)
        footerDivider.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(footerDivider)

        statusLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        statusLabel.textColor = Theme.textTertiary
        statusLabel.alignment = .left
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(statusLabel)

        footerHints.translatesAutoresizingMaskIntoConstraints = false
        footerHints.setHints([
            ("↵", "jump"),
            ("⌘↵", "open"),
            ("⎋", "close"),
        ])
        overlay.addSubview(footerHints)

        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: contentView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            searchIcon.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 18),
            searchIcon.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            searchIcon.widthAnchor.constraint(equalToConstant: 18),
            searchIcon.heightAnchor.constraint(equalToConstant: 18),

            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: queryHintBadge.leadingAnchor, constant: -10),
            searchField.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 18),
            searchField.heightAnchor.constraint(equalToConstant: 34),

            queryHintBadge.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -18),
            queryHintBadge.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),

            queryDivider.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            queryDivider.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            queryDivider.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 14),

            scopeControl.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 16),
            scopeControl.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -16),
            scopeControl.topAnchor.constraint(equalTo: queryDivider.bottomAnchor, constant: 14),

            liveTerminalsToggle.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 16),
            liveTerminalsToggle.topAnchor.constraint(equalTo: scopeControl.bottomAnchor, constant: 12),

            webViewsToggle.leadingAnchor.constraint(equalTo: liveTerminalsToggle.trailingAnchor, constant: 6),
            webViewsToggle.centerYAnchor.constraint(equalTo: liveTerminalsToggle.centerYAnchor),

            pastSessionsToggle.leadingAnchor.constraint(equalTo: webViewsToggle.trailingAnchor, constant: 6),
            pastSessionsToggle.centerYAnchor.constraint(equalTo: liveTerminalsToggle.centerYAnchor),

            timeChip.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -16),
            timeChip.centerYAnchor.constraint(equalTo: liveTerminalsToggle.centerYAnchor),

            providerChip.trailingAnchor.constraint(equalTo: timeChip.leadingAnchor, constant: -6),
            providerChip.centerYAnchor.constraint(equalTo: liveTerminalsToggle.centerYAnchor),

            filtersDivider.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            filtersDivider.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            filtersDivider.topAnchor.constraint(equalTo: liveTerminalsToggle.bottomAnchor, constant: 12),

            scrollView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: filtersDivider.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerDivider.topAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -10),

            statusLabel.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: footerHints.leadingAnchor, constant: -10),
            statusLabel.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -14),

            footerHints.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -16),
            footerHints.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
        ])
    }

    @objc private func scopeChanged() {
        guard let newScope = SearchScope(rawValue: scopeControl.selectedSegment) else { return }
        scope = newScope
        // Re-snapshot terminals for the new scope. Past sessions are cached
        // globally for the workspace (see `WorkspaceSessionCache`) so we just
        // re-filter in memory via `refreshResults`.
        terminalSnapshots = terminalSnapshotProvider?(scope) ?? []
        webViewSnapshots = []
        reloadWebViewSnapshots()
        // Past sessions can't be scoped to a single card — grey the toggle
        // so it's obvious why the group disappeared.
        pastSessionsToggle.isEnabled = scope != .thisCard
        refreshResults()
    }

    // Deprecated stubs kept in case anything still reaches for them from an
    // older callsite — new flow uses FilterPopupChip callbacks directly.
    @objc private func providerFilterChanged() {}
    @objc private func timeFilterChanged() {}

    private func sourcesChanged(_ sender: Any?) {
        sources.liveTerminals = liveTerminalsToggle.isOn
        sources.webViews = webViewsToggle.isOn
        sources.pastSessions = pastSessionsToggle.isOn
        refreshResults()
    }

    /// Fire an async read of the WebView snapshots for the current scope.
    /// Web views return their text asynchronously (WKWebView JS bridge),
    /// so results arrive after the panel is already on-screen; refresh
    /// the list when they land.
    private func reloadWebViewSnapshots() {
        guard let provider = webViewSnapshotProvider else { return }
        webViewLoadToken &+= 1
        let token = webViewLoadToken
        let capturedScope = scope
        Task { @MainActor [weak self] in
            let snaps = await provider(capturedScope)
            guard let self, self.webViewLoadToken == token else { return }
            self.webViewSnapshots = snaps
            self.refreshResults()
        }
    }

    private static func providerLabel(_ provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .piAgent: return "Pi"
        case .openCode: return "OpenCode"
        }
    }

    private func refreshResults() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        let now = Date()

        // Build the two groups independently, then merge with section
        // headers. Empty groups are omitted entirely (no "OPEN NOW" header
        // when the user unchecked "Live terminals").
        let terminalRows: [WorkspaceSearchRow] = sources.liveTerminals
            ? buildTerminalRows(query: query, capturedAt: now)
            : []
        let webViewRows: [WorkspaceSearchRow] = sources.webViews
            ? buildWebViewRows(query: query, capturedAt: now)
            : []
        let sessionRows: [WorkspaceSearchRow] = sources.pastSessions
            ? buildSessionRows(query: query)
            : []

        var merged: [WorkspaceSearchRow] = []
        if !terminalRows.isEmpty || !webViewRows.isEmpty {
            merged.append(.header("OPEN NOW"))
            merged.append(contentsOf: terminalRows)
            merged.append(contentsOf: webViewRows)
        }
        if !sessionRows.isEmpty {
            merged.append(.header("PAST AGENT SESSIONS"))
            merged.append(contentsOf: sessionRows)
        }
        // Snapshot the previously-selected row so we can try to preserve
        // selection across progressive updates (e.g. session rows
        // arriving after terminals). Terminals and webviews appear
        // first in the merged list in a stable order, so keeping the
        // same index usually keeps the user on the same row.
        let previouslySelected = tableView.selectedRow
        results = merged
        tableView.reloadData()

        let targetRow: Int? = {
            if results.indices.contains(previouslySelected), !results[previouslySelected].isHeader {
                return previouslySelected
            }
            return results.firstIndex(where: { !$0.isHeader })
        }()
        if let target = targetRow {
            tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            tableView.scrollRowToVisible(target)
        }
        statusLabel.stringValue = summaryStatus()
    }

    private func buildTerminalRows(query: String, capturedAt: Date) -> [WorkspaceSearchRow] {
        let filtered = filteredTerminals()
        if query.isEmpty {
            return filtered.map { snap in
                .terminal(WorkspaceSearchRow.TerminalHit(
                    workspaceID: snap.workspaceID,
                    entryID: snap.entryID,
                    paneID: snap.paneID,
                    title: snap.title,
                    workspaceTitle: crossWorkspaceTitle(for: snap.workspaceID),
                    snippet: Self.previewLine(snap.text),
                    matchRangeInSnippet: nil,
                    capturedAt: capturedAt
                ))
            }
        }
        let needle = query.lowercased()
        var out: [WorkspaceSearchRow] = []
        for snap in filtered {
            let haystack = snap.text.lowercased()
            guard let range = haystack.range(of: needle) else { continue }
            let offset = haystack.distance(from: haystack.startIndex, to: range.lowerBound)
            let (snippet, matchRange) = snap.text.snippetWithMatch(
                around: offset,
                needleLength: needle.count,
                context: 60
            )
            out.append(.terminal(WorkspaceSearchRow.TerminalHit(
                workspaceID: snap.workspaceID,
                entryID: snap.entryID,
                paneID: snap.paneID,
                title: snap.title,
                workspaceTitle: crossWorkspaceTitle(for: snap.workspaceID),
                snippet: snippet,
                matchRangeInSnippet: matchRange,
                capturedAt: capturedAt
            )))
        }
        return out
    }

    private func buildWebViewRows(query: String, capturedAt: Date) -> [WorkspaceSearchRow] {
        if query.isEmpty {
            return webViewSnapshots.map { snap in
                .webview(WorkspaceSearchRow.WebViewHit(
                    workspaceID: snap.workspaceID,
                    entryID: snap.entryID,
                    paneID: snap.paneID,
                    title: snap.title,
                    url: snap.url,
                    workspaceTitle: crossWorkspaceTitle(for: snap.workspaceID),
                    snippet: Self.previewLine(snap.text),
                    matchRangeInSnippet: nil,
                    capturedAt: capturedAt
                ))
            }
        }
        let needle = query.lowercased()
        var out: [WorkspaceSearchRow] = []
        for snap in webViewSnapshots {
            let haystack = snap.text.lowercased()
            guard let range = haystack.range(of: needle) else { continue }
            let offset = haystack.distance(from: haystack.startIndex, to: range.lowerBound)
            let (snippet, matchRange) = snap.text.snippetWithMatch(
                around: offset,
                needleLength: needle.count,
                context: 60
            )
            out.append(.webview(WorkspaceSearchRow.WebViewHit(
                workspaceID: snap.workspaceID,
                entryID: snap.entryID,
                paneID: snap.paneID,
                title: snap.title,
                url: snap.url,
                workspaceTitle: crossWorkspaceTitle(for: snap.workspaceID),
                snippet: snippet,
                matchRangeInSnippet: matchRange,
                capturedAt: capturedAt
            )))
        }
        return out
    }

    private func buildSessionRows(query: String) -> [WorkspaceSearchRow] {
        // Past agent sessions can't be scoped to "this card" — they aren't
        // tied to a specific terminal. "This card" hides them entirely.
        guard scope != .thisCard else { return [] }
        let filtered = filteredSessions()
        if query.isEmpty {
            return filtered.map { conv in
                .session(SearchMatch(
                    conversation: conv,
                    messageIndex: 0,
                    snippet: conv.messages.first.map { Self.previewLine($0.content) } ?? "",
                    contentOffset: 0
                ))
            }
        }
        return GridLinked.search(query, in: filtered).map { .session($0) }
    }

    private func filteredSessions() -> [Conversation] {
        let cutoff = timeFilter.cutoff()
        return sessions.filter { conv in
            if let providerFilter, conv.provider != providerFilter { return false }
            if let cutoff {
                let ts = conv.endedAt ?? conv.startedAt ?? .distantPast
                if ts < cutoff { return false }
            }
            return true
        }
    }

    /// Narrow `terminalSnapshots` to what the current scope asks for. The
    /// provider already returned scope-appropriate snapshots at `show()`
    /// / scope-change time — this only filters further for "This card,"
    /// which is cheap to re-derive from the full workspace snapshot.
    private func filteredTerminals() -> [WorkspaceWindowController.TerminalSurfaceSnapshot] {
        terminalSnapshots
    }

    private func crossWorkspaceTitle(for workspaceID: Workspace.ID) -> String? {
        guard scope == .allWorkspaces else { return nil }
        return workspaceTitleLookup?(workspaceID)
    }

    private static func previewLine(_ content: String) -> String {
        let firstLine = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? content
        return String(firstLine.prefix(160))
    }

    @objc private func runSelected() {
        let row = tableView.selectedRow
        guard results.indices.contains(row) else { return }
        let selection = results[row]
        switch selection {
        case .header:
            return
        case .session(let match):
            dismiss()
            NSWorkspace.shared.activateFileViewerSelecting([match.conversation.sourcePath])
        case .terminal(let hit):
            dismiss()
            onActivateTerminal?(hit.workspaceID, hit.entryID, hit.paneID)
        case .webview(let hit):
            let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
            dismiss()
            onActivateWebView?(hit.workspaceID, hit.entryID, hit.paneID, query.isEmpty ? nil : query)
        }
    }

    /// Secondary action (⌘↵): session rows open the JSONL in the default
    /// app; WebView rows open the page URL in the system browser;
    /// terminal rows fall back to jumping to the pane.
    private func runSelectedAlternate() {
        let row = tableView.selectedRow
        guard results.indices.contains(row) else { return }
        switch results[row] {
        case .header:
            return
        case .session(let match):
            dismiss()
            NSWorkspace.shared.open(match.conversation.sourcePath)
        case .terminal(let hit):
            dismiss()
            onActivateTerminal?(hit.workspaceID, hit.entryID, hit.paneID)
        case .webview(let hit):
            dismiss()
            if let url = hit.url {
                NSWorkspace.shared.open(url)
            } else {
                onActivateWebView?(hit.workspaceID, hit.entryID, hit.paneID, nil)
            }
        }
    }

    /// Update the footer hint row based on the selected row type.
    private func updateKeyHint() {
        let row = tableView.selectedRow
        guard results.indices.contains(row) else {
            footerHints.setHints([("↵", "jump"), ("⎋", "close")])
            return
        }
        switch results[row] {
        case .header:
            footerHints.setHints([("⎋", "close")])
        case .terminal:
            footerHints.setHints([("↵", "jump to pane"), ("⎋", "close")])
        case .webview:
            footerHints.setHints([
                ("↵", "jump to page"),
                ("⌘↵", "open in browser"),
                ("⎋", "close"),
            ])
        case .session:
            footerHints.setHints([
                ("↵", "reveal in Finder"),
                ("⌘↵", "open file"),
                ("⎋", "close"),
            ])
        }
    }

    /// Find the next selectable row in the given direction, stepping over
    /// non-selectable header rows so arrow keys feel right.
    private func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let current = tableView.selectedRow
        var next = current + delta
        while results.indices.contains(next), results[next].isHeader {
            next += delta
        }
        guard results.indices.contains(next) else { return }
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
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
            // ⌘↵ arrives here as `insertNewline:` too; distinguish via the
            // current NSApp event modifiers so ⌘↵ routes to the alternate
            // action while plain ↵ stays the primary.
            if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                runSelectedAlternate()
            } else {
                runSelected()
            }
            return true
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
        switch results[row] {
        case .header(let title):
            let header = WorkspaceSearchGroupHeaderView()
            var count = 0
            var i = row + 1
            while i < results.count, !results[i].isHeader {
                count += 1
                i += 1
            }
            header.configure(title: title, count: count)
            return header
        case .session, .terminal, .webview:
            let cell = WorkspaceSearchResultCellView()
            cell.configure(with: results[row])
            return cell
        }
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard results.indices.contains(row) else { return 56 }
        return results[row].isHeader ? 24 : 56
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard results.indices.contains(row) else { return false }
        return !results[row].isHeader
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        guard results.indices.contains(row) else { return false }
        return results[row].isHeader
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateKeyHint()
    }
}

final class WorkspaceSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class WorkspaceSearchGroupHeaderView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let divider = HairlineDivider(color: Theme.borderQuiet)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        label.font = Typography.mono(Typography.technicalSize, weight: .semibold)
        label.textColor = Theme.textMuted
        label.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = Typography.mono(Typography.technicalSize, weight: .medium)
        countLabel.textColor = Theme.textTertiary
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        addSubview(countLabel)
        addSubview(divider)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 4),
            countLabel.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
            countLabel.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, count: Int? = nil) {
        label.stringValue = title
        if let count {
            countLabel.stringValue = "· \(count)"
            countLabel.isHidden = false
        } else {
            countLabel.isHidden = true
        }
    }
}

@MainActor
private final class WorkspaceSearchResultCellView: NSTableCellView {
    private let kindIconWell = NSView()
    private let kindIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let workspaceChip = NSTextField(labelWithString: "")
    private let snippetLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        kindIconWell.wantsLayer = true
        kindIconWell.layer?.cornerRadius = Theme.Radius.tile
        kindIconWell.layer?.cornerCurve = .continuous
        kindIconWell.layer?.borderWidth = 1
        kindIconWell.translatesAutoresizingMaskIntoConstraints = false
        addSubview(kindIconWell)

        kindIcon.translatesAutoresizingMaskIntoConstraints = false
        kindIconWell.addSubview(kindIcon)

        titleLabel.font = Typography.body(Typography.bodySize, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        workspaceChip.font = Typography.mono(Typography.technicalSize, weight: .regular)
        workspaceChip.textColor = Theme.textTertiary
        workspaceChip.lineBreakMode = .byTruncatingTail
        workspaceChip.translatesAutoresizingMaskIntoConstraints = false
        addSubview(workspaceChip)

        snippetLabel.font = Typography.body(Typography.secondarySize, weight: .regular)
        snippetLabel.textColor = Theme.textSecondary
        snippetLabel.lineBreakMode = .byTruncatingTail
        snippetLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(snippetLabel)

        timeLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        timeLabel.textColor = Theme.textTertiary
        timeLabel.alignment = .right
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(timeLabel)

        NSLayoutConstraint.activate([
            kindIconWell.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            kindIconWell.centerYAnchor.constraint(equalTo: centerYAnchor),
            kindIconWell.widthAnchor.constraint(equalToConstant: 30),
            kindIconWell.heightAnchor.constraint(equalToConstant: 30),

            kindIcon.centerXAnchor.constraint(equalTo: kindIconWell.centerXAnchor),
            kindIcon.centerYAnchor.constraint(equalTo: kindIconWell.centerYAnchor),
            kindIcon.widthAnchor.constraint(equalToConstant: 16),
            kindIcon.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.leadingAnchor.constraint(equalTo: kindIconWell.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: workspaceChip.leadingAnchor, constant: -8),

            workspaceChip.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            workspaceChip.trailingAnchor.constraint(equalTo: timeLabel.leadingAnchor, constant: -10),

            snippetLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            snippetLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            snippetLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),

            timeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            timeLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
        ])
    }

    func configure(with row: WorkspaceSearchRow) {
        switch row {
        case .header:
            return
        case .session(let match):
            let conv = match.conversation
            applyKind(role: .agent, systemName: "sparkles")
            titleLabel.stringValue = conv.title ?? conv.sourcePath.lastPathComponent
            setSnippet(match.snippet, highlight: match.matchRangeInSnippet)
            setWorkspaceChip(Self.providerName(for: conv.provider))
            timeLabel.stringValue = Self.relativeTime(conv.endedAt ?? conv.startedAt)
        case .terminal(let hit):
            applyKind(role: .terminalRunning, systemName: "terminal")
            titleLabel.stringValue = hit.title.isEmpty ? "Terminal" : hit.title
            setSnippet(hit.snippet, highlight: hit.matchRangeInSnippet)
            setWorkspaceChip(hit.workspaceTitle)
            timeLabel.stringValue = "live"
        case .webview(let hit):
            applyKind(role: .web, systemName: "globe")
            let fallback = hit.url?.host ?? "Web"
            titleLabel.stringValue = hit.title.isEmpty ? fallback : hit.title
            setSnippet(hit.snippet, highlight: hit.matchRangeInSnippet)
            setWorkspaceChip(hit.workspaceTitle)
            timeLabel.stringValue = "live"
        }
    }

    private func applyKind(role: Theme.AccentRole, systemName: String) {
        kindIconWell.layer?.backgroundColor = Theme.tint(role, alpha: 0.18).cgColor
        kindIconWell.layer?.borderColor = Theme.accent(role).withAlphaComponent(0.5).cgColor
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        kindIcon.image = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        kindIcon.contentTintColor = Theme.accent(role)
    }

    private func setWorkspaceChip(_ title: String?) {
        if let title, !title.isEmpty {
            workspaceChip.stringValue = title
            workspaceChip.isHidden = false
        } else {
            workspaceChip.isHidden = true
        }
    }

    private func setSnippet(_ text: String, highlight range: NSRange?) {
        let font = Typography.body(Typography.secondarySize, weight: .regular)
        guard let range, range.location != NSNotFound,
              range.location >= 0, range.location + range.length <= (text as NSString).length
        else {
            snippetLabel.attributedStringValue = NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: Theme.textSecondary,
            ])
            return
        }
        let attr = NSMutableAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: Theme.textSecondary,
        ])
        attr.addAttributes([
            .foregroundColor: Theme.textPrimary,
            .backgroundColor: Theme.accent(.search).withAlphaComponent(0.45),
        ], range: range)
        snippetLabel.attributedStringValue = attr
    }

    private static func providerName(for provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .piAgent: return "Pi"
        case .openCode: return "OpenCode"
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

private extension String {
    /// Excerpt `self` around a UTF-8-ish character offset, padding with `context`
    /// chars on each side and collapsing runs of whitespace so the line fits in
    /// the single-line snippet slot. Safely clamps if the offset is past the end.
    func snippet(around offset: Int, needleLength: Int, context: Int) -> String {
        snippetWithMatch(around: offset, needleLength: needleLength, context: context).text
    }

    /// Same as `snippet(...)` but also returns the NSRange of the match
    /// inside the returned string, so the caller can highlight it. The
    /// range accounts for leading "… " prefix and whitespace collapse.
    func snippetWithMatch(
        around offset: Int,
        needleLength: Int,
        context: Int
    ) -> (text: String, matchRange: NSRange?) {
        let chars = Array(self)
        guard !chars.isEmpty else { return ("", nil) }
        let clampedOffset = max(0, min(offset, chars.count - 1))
        let start = max(0, clampedOffset - context)
        let end = min(chars.count, clampedOffset + needleLength + context)
        let slice = String(chars[start..<end])

        // Walk `slice` twice: once collapsing whitespace, once tracking where
        // the match range lands in the collapsed output.
        var collapsed = ""
        var collapsedMatchStart: Int?
        var collapsedMatchEnd: Int?
        var lastWasSpace = false
        // Offsets into `slice` (as character index) for the match.
        let sliceMatchStart = clampedOffset - start
        let sliceMatchEnd = sliceMatchStart + needleLength

        var sliceIdx = 0
        for ch in slice {
            let isWhite = ch.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) }
            if sliceIdx == sliceMatchStart { collapsedMatchStart = collapsed.count }
            if isWhite {
                if !lastWasSpace { collapsed.append(" ") }
                lastWasSpace = true
            } else {
                collapsed.append(ch)
                lastWasSpace = false
            }
            sliceIdx += 1
            if sliceIdx == sliceMatchEnd { collapsedMatchEnd = collapsed.count }
        }
        // If the match ended exactly at slice end, collapsedMatchEnd wasn't set.
        if collapsedMatchEnd == nil, sliceMatchEnd == sliceIdx {
            collapsedMatchEnd = collapsed.count
        }

        // Trim leading/trailing whitespace while keeping the match offset aligned.
        var leadingTrim = 0
        while leadingTrim < collapsed.count,
              collapsed[collapsed.index(collapsed.startIndex, offsetBy: leadingTrim)] == " "
        {
            leadingTrim += 1
        }
        var trailing = collapsed
        while trailing.hasSuffix(" ") { trailing.removeLast() }
        let trimmed = String(trailing.dropFirst(leadingTrim))

        let prefix = start > 0 ? "… " : ""
        let suffix = end < chars.count ? " …" : ""
        let final = prefix + trimmed + suffix

        var matchRange: NSRange? = nil
        if let ms = collapsedMatchStart, let me = collapsedMatchEnd {
            let adjStart = ms - leadingTrim + prefix.count
            let adjLen = me - ms
            if adjStart >= 0, adjStart + adjLen <= (final as NSString).length {
                matchRange = NSRange(location: adjStart, length: adjLen)
            }
        }
        return (final, matchRange)
    }
}
