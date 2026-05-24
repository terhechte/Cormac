import AppKit
import CormacDesignSystem
import GridLinked
import RighterKit
import SwiftUI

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

        for (key, entry) in entries where !key.isEmpty {
            let workspace = URL(fileURLWithPath: key, isDirectory: true)
            entry.cached = Self.filtered(conversations, workspace: workspace)
            entry.loadedAt = Date()
            for (_, block) in entry.observers { block(entry.cached, nil) }
        }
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

        if !force,
           let workspace,
           e.loadedAt == nil,
           e.inflight == nil {
            let global = entry(for: nil)
            if global.loadedAt != nil {
                e.cached = Self.filtered(global.cached, workspace: workspace)
                e.loadedAt = Date()
                for (_, block) in e.observers { block(e.cached, nil) }
                return
            }
        }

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
                let found = await GridLinked.sessionsAsync(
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

    private static func filtered(_ conversations: [Conversation], workspace: URL) -> [Conversation] {
        let target = workspace.resolvingSymlinksInPath().standardizedFileURL.path
        return conversations
            .filter { conversation in
                guard let path = conversation.workspace?.resolvingSymlinksInPath().standardizedFileURL.path else {
                    return false
                }
                return path == target || path.hasPrefix(target + "/")
            }
            .sorted { lhs, rhs in
                let lhsDate = lhs.endedAt ?? lhs.startedAt ?? .distantPast
                let rhsDate = rhs.endedAt ?? rhs.startedAt ?? .distantPast
                if lhsDate != rhsDate { return lhsDate > rhsDate }
                return (lhs.title ?? "") < (rhs.title ?? "")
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
    static let contentWidth: CGFloat = 720
    static let contentHeight: CGFloat = 580

    private let viewModel = WorkspaceSearchViewModel()
    private let contentView: WorkspaceSearchContentView
    private weak var activeHost: WorkspaceOverlayHost?

    override init() {
        contentView = WorkspaceSearchContentView(
            frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight),
            viewModel: viewModel
        )
        super.init()
        viewModel.onDismiss = { [weak self] in self?.dismiss() }
    }

    func show(
        workspace: Workspace?,
        in host: WorkspaceOverlayHost?,
        terminalSnapshotProvider: ((SearchScope) -> [WorkspaceWindowController.TerminalSurfaceSnapshot])? = nil,
        webViewSnapshotProvider: ((SearchScope) async -> [WorkspaceWindowController.WebViewContentSnapshot])? = nil,
        onActivateTerminal: ((Workspace.ID, WorkspaceEntry.ID, PaneID) -> Void)? = nil,
        onActivateWebView: ((Workspace.ID, WorkspaceEntry.ID, PaneID, String?) -> Void)? = nil,
        workspaceTitleLookup: ((Workspace.ID) -> String?)? = nil,
        onResumeSession: ((Conversation) -> Void)? = nil
    ) {
        guard let host else { return }
        viewModel.bind(
            workspace: workspace,
            terminalSnapshotProvider: terminalSnapshotProvider,
            webViewSnapshotProvider: webViewSnapshotProvider,
            onActivateTerminal: onActivateTerminal,
            onActivateWebView: onActivateWebView,
            workspaceTitleLookup: workspaceTitleLookup,
            onResumeSession: onResumeSession
        )

        activeHost = host
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.present(contentView, width: Self.contentWidth, height: Self.contentHeight)
        host.window?.makeFirstResponder(contentView)

        // Subscribe to the shared cache: the first ⌘F triggers a scan; every
        // subsequent open gets the cached snapshot instantly. Cache entries
        // are keyed by workspace, so connectors can push the workspace filter
        // down to the filesystem layer for a much cheaper scan.
        let cache = WorkspaceSessionCache.shared
        let workspaceURL = workspace?.rootFolder
        cache.addObserver(
            id: ObjectIdentifier(self).debugDescription,
            workspace: workspaceURL
        ) { [weak self] sessions, progress in
            self?.viewModel.handleCacheUpdate(sessions: sessions, progress: progress)
        }
        cache.ensureLoaded(workspace: workspaceURL)
        if !cache.isLoaded(workspace: workspaceURL) {
            viewModel.statusText = "Loading sessions…"
        }
    }

    func dismiss() {
        activeHost?.dismiss()
    }

    private func handleHostDismiss() {
        WorkspaceSessionCache.shared.removeObserver(
            id: ObjectIdentifier(self).debugDescription,
            workspace: viewModel.workspaceURL
        )
        viewModel.unbind()
        activeHost = nil
    }
}

/// Root content view for the Workspace Search. Hosts the SwiftUI search
/// panel on top of a translucent overlay surface. Escape and ⌘W are
/// intercepted by the hosting `WorkspaceWindow` so this view only needs
/// to be a plain first-responder-accepting container that forwards focus
/// into the SwiftUI tree.
@MainActor
final class WorkspaceSearchContentView: CormacOverlayPanelView {
    private let hostingController: NSHostingController<WorkspaceSearchView>
    private let viewModel: WorkspaceSearchViewModel

    init(frame frameRect: NSRect, viewModel: WorkspaceSearchViewModel) {
        self.viewModel = viewModel
        hostingController = NSHostingController(
            rootView: WorkspaceSearchView(model: viewModel)
        )
        super.init(frame: frameRect)

        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        if let window {
            return window.makeFirstResponder(hostingController.view)
        }
        return super.becomeFirstResponder()
    }

    override func cancelOperation(_ sender: Any?) {
        viewModel.onDismiss?()
    }
}

enum FileSearchMode: String, CaseIterable, Identifiable, Sendable {
    case project
    case files
    case contents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .project: return "Project"
        case .files: return "Files"
        case .contents: return "Contents"
        }
    }

    var placeholder: String {
        switch self {
        case .project: return "Filter project files..."
        case .files: return "Search files..."
        case .contents: return "Search file contents..."
        }
    }
}

struct FileSearchOpenRequest: Sendable {
    let url: URL
    let row: UInt64?
    let column: UInt64?
}

struct FileSearchItem: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let name: String
    let relativePath: String
    let directory: String
    let row: UInt64?
    let column: UInt64?
    let previewText: String?
    let matchedIndices: [UInt64]
    let score: Int64?

    var lineNumberText: String? {
        row.map { String($0 + 1) }
    }
}

@Observable
@MainActor
final class FileSearchViewModel {
    var query: String = ""
    var mode: FileSearchMode = .files
    var results: [FileSearchItem] = []
    var selection: Int = 0
    var statusText: String = ""
    var rootPathText: String = ""
    var sessionToken: Int = 0
    var selectedItem: FileSearchItem? {
        guard results.indices.contains(selection) else { return nil }
        return results[selection]
    }

    @ObservationIgnored var onDismiss: (() -> Void)?
    @ObservationIgnored var onOpen: ((FileSearchOpenRequest) -> Void)?
    @ObservationIgnored private var rootURL: URL?
    @ObservationIgnored private var backend: FileSearchRighterWorkspace?
    @ObservationIgnored private var projectItems: [FileSearchItem] = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var generation = 0

    private let maxVisibleResults: UInt64 = 120

    func bind(rootURL: URL?, onOpen: @escaping (FileSearchOpenRequest) -> Void) {
        loadTask?.cancel()
        searchTask?.cancel()
        generation &+= 1
        let currentGeneration = generation

        self.onOpen = onOpen
        query = ""
        mode = .files
        results = []
        selection = 0
        projectItems = []
        backend = nil
        self.rootURL = rootURL?.standardizedFileURL
        sessionToken &+= 1

        guard let rootURL = self.rootURL else {
            rootPathText = ""
            statusText = "Open a folder or focus a file-backed card first."
            isLoading = false
            return
        }

        rootPathText = Self.displayPath(rootURL)
        statusText = "Loading files..."
        isLoading = true

        loadTask = Task { [weak self, rootURL] in
            let result = await Task.detached(priority: .utility) {
                await FileSearchLoadResult.load(rootURL: rootURL)
            }.value
            guard !Task.isCancelled else { return }
            guard let self, self.generation == currentGeneration else { return }
            self.isLoading = false
            self.backend = result.backend
            self.projectItems = result.items
            if let errorMessage = result.errorMessage {
                self.statusText = errorMessage
                self.results = []
            } else {
                self.refresh()
            }
        }
    }

    func unbind() {
        loadTask?.cancel()
        searchTask?.cancel()
        loadTask = nil
        searchTask = nil
        onOpen = nil
        backend = nil
        rootURL = nil
        projectItems = []
        results = []
        isLoading = false
    }

    func setMode(_ newMode: FileSearchMode) {
        guard mode != newMode else { return }
        mode = newMode
        selection = 0
        refresh()
    }

    func refresh() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !isLoading else {
            statusText = "Loading files..."
            return
        }

        searchTask?.cancel()
        generation &+= 1
        let currentGeneration = generation

        switch mode {
        case .project:
            applyProjectFiles(query: trimmed)
        case .files:
            guard !trimmed.isEmpty else {
                results = Array(projectItems.prefix(Int(maxVisibleResults)))
                selection = 0
                updateStatusText(query: trimmed)
                return
            }
            runRighterSearch(query: trimmed, mode: mode, generation: currentGeneration)
        case .contents:
            guard !trimmed.isEmpty else {
                results = []
                selection = 0
                statusText = "Type to search file contents."
                return
            }
            runRighterSearch(query: trimmed, mode: mode, generation: currentGeneration)
        }
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selection = max(0, min(results.count - 1, selection + delta))
    }

    func openSelected() {
        guard results.indices.contains(selection) else { return }
        let item = results[selection]
        let dismiss = onDismiss
        let open = onOpen
        dismiss?()
        open?(FileSearchOpenRequest(url: item.url, row: item.row, column: item.column))
    }

    private func applyProjectFiles(query: String) {
        if query.isEmpty {
            results = Array(projectItems.prefix(Int(maxVisibleResults)))
        } else {
            var scored: [(FileSearchItem, Int)] = []
            scored.reserveCapacity(projectItems.count)
            for item in projectItems {
                let target = "\(item.relativePath) \(item.name)"
                guard let score = FuzzyMatcher.score(query: query, target: target) else { continue }
                scored.append((item, score))
            }
            scored.sort { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.relativePath.localizedStandardCompare(rhs.0.relativePath) == .orderedAscending
            }
            results = scored.prefix(Int(maxVisibleResults)).map(\.0)
        }
        selection = min(selection, max(0, results.count - 1))
        updateStatusText(query: query)
    }

    private func runRighterSearch(query: String, mode: FileSearchMode, generation: Int) {
        guard let backend, let rootURL else {
            statusText = "File search is not ready."
            results = []
            return
        }

        statusText = "Searching..."
        let limit = maxVisibleResults
        searchTask = Task { [weak self, backend, rootURL, query, mode, generation, limit] in
            let outcome = await Task.detached(priority: .utility) {
                await FileSearchOperationResult.search(
                    backend: backend,
                    rootURL: rootURL,
                    query: query,
                    mode: mode,
                    limit: limit
                )
            }.value
            guard !Task.isCancelled else { return }
            guard let self, self.generation == generation else { return }
            self.results = outcome.items
            self.selection = min(self.selection, max(0, outcome.items.count - 1))
            if let errorMessage = outcome.errorMessage {
                self.statusText = errorMessage
            } else {
                self.updateStatusText(query: query)
            }
        }
    }

    private func updateStatusText(query: String) {
        if isLoading {
            statusText = "Loading files..."
        } else if backend == nil {
            statusText = "File search is not ready."
        } else if projectItems.isEmpty {
            statusText = "No files found."
        } else if results.isEmpty {
            statusText = mode == .contents
                ? "No content matches \(query)."
                : "No files match \(query)."
        } else {
            statusText = ""
        }
    }

    private static func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~/" + String(path.dropFirst(home.count + 1))
        }
        return path
    }
}

@MainActor
final class FileSearchController: NSObject {
    static let contentWidth: CGFloat = 920
    static let contentHeight: CGFloat = 560

    private let viewModel = FileSearchViewModel()
    private let contentView: FileSearchContentView
    private weak var activeHost: WorkspaceOverlayHost?

    override init() {
        contentView = FileSearchContentView(
            frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight),
            viewModel: viewModel
        )
        super.init()
        viewModel.onDismiss = { [weak self] in self?.dismiss() }
    }

    func show(rootURL: URL?, in host: WorkspaceOverlayHost?, onOpen: @escaping (FileSearchOpenRequest) -> Void) {
        guard let host else { return }
        viewModel.bind(rootURL: rootURL, onOpen: onOpen)

        activeHost = host
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.present(contentView, width: Self.contentWidth, height: Self.contentHeight)
        host.window?.makeFirstResponder(contentView)
    }

    func dismiss() {
        activeHost?.dismiss()
    }

    private func handleHostDismiss() {
        viewModel.unbind()
        activeHost = nil
    }
}

@MainActor
final class FileSearchContentView: CormacOverlayPanelView {
    private let hostingController: NSHostingController<FileSearchView>
    private let viewModel: FileSearchViewModel

    init(frame frameRect: NSRect, viewModel: FileSearchViewModel) {
        self.viewModel = viewModel
        hostingController = NSHostingController(
            rootView: FileSearchView(model: viewModel)
        )
        super.init(frame: frameRect)

        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        if let window {
            return window.makeFirstResponder(hostingController.view)
        }
        return super.becomeFirstResponder()
    }

    override func cancelOperation(_ sender: Any?) {
        viewModel.onDismiss?()
    }
}

private actor FileSearchRighterWorkspace {
    private let workspace: RighterLspWorkspace

    init(rootURL: URL) throws {
        workspace = try RighterLspWorkspace.open(rootPath: rootURL.standardizedFileURL.path)
    }

    func projectFiles() throws -> [String] {
        try workspace.projectFiles()
    }

    func searchFiles(query: String, limit: UInt64) throws -> [RighterFileSearchResult] {
        try workspace.searchFiles(query: query, limit: limit)
    }

    func searchFileContents(query: String, limit: UInt64) throws -> [RighterFileContentSearchResult] {
        try workspace.searchFileContents(query: query, limit: limit)
    }
}

private struct FileSearchLoadResult: Sendable {
    let backend: FileSearchRighterWorkspace?
    let items: [FileSearchItem]
    let errorMessage: String?

    static func load(rootURL: URL) async -> FileSearchLoadResult {
        do {
            let backend = try FileSearchRighterWorkspace(rootURL: rootURL)
            let paths = try await backend.projectFiles()
            let items = paths.enumerated().map { index, path in
                FileSearchItem.make(path: path, rootURL: rootURL, idSuffix: "\(index)")
            }
            return FileSearchLoadResult(backend: backend, items: items, errorMessage: nil)
        } catch {
            return FileSearchLoadResult(
                backend: nil,
                items: [],
                errorMessage: "File search unavailable: \(error.localizedDescription)"
            )
        }
    }
}

private struct FileSearchOperationResult: Sendable {
    let items: [FileSearchItem]
    let errorMessage: String?

    static func search(
        backend: FileSearchRighterWorkspace,
        rootURL: URL,
        query: String,
        mode: FileSearchMode,
        limit: UInt64
    ) async -> FileSearchOperationResult {
        do {
            switch mode {
            case .project:
                return FileSearchOperationResult(items: [], errorMessage: nil)
            case .files:
                let results = try await backend.searchFiles(query: query, limit: limit)
                let items = results.enumerated().map { index, result in
                    FileSearchItem.make(
                        path: result.path,
                        rootURL: rootURL,
                        idSuffix: "\(index)",
                        matchedIndices: result.matchedIndices,
                        score: result.score
                    )
                }
                return FileSearchOperationResult(items: items, errorMessage: nil)
            case .contents:
                let results = try await backend.searchFileContents(query: query, limit: limit)
                let items = results.enumerated().map { index, result in
                    FileSearchItem.make(
                        path: result.path,
                        rootURL: rootURL,
                        idSuffix: "\(index)",
                        row: result.row,
                        column: result.column,
                        previewText: result.text,
                        matchedIndices: result.matchedIndices,
                        score: result.score
                    )
                }
                return FileSearchOperationResult(items: items, errorMessage: nil)
            }
        } catch {
            return FileSearchOperationResult(
                items: [],
                errorMessage: "Search failed: \(error.localizedDescription)"
            )
        }
    }
}

private extension FileSearchItem {
    static func make(
        path: String,
        rootURL: URL,
        idSuffix: String,
        row: UInt64? = nil,
        column: UInt64? = nil,
        previewText: String? = nil,
        matchedIndices: [UInt64] = [],
        score: Int64? = nil
    ) -> FileSearchItem {
        let rootURL = rootURL.standardizedFileURL
        let url: URL
        let relativePath: String
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path).standardizedFileURL
            let rootPath = rootURL.path
            relativePath = url.path.hasPrefix(rootPath + "/")
                ? String(url.path.dropFirst(rootPath.count + 1))
                : url.path
        } else {
            relativePath = path
            url = rootURL.appendingPathComponent(path).standardizedFileURL
        }

        let name = url.lastPathComponent.isEmpty ? relativePath : url.lastPathComponent
        let directory: String
        if let separator = relativePath.lastIndex(of: "/") {
            directory = String(relativePath[..<separator])
        } else {
            directory = ""
        }

        let id = row.map { "\(url.path):\($0):\(column ?? 0):\(idSuffix)" } ?? "\(url.path):\(idSuffix)"
        return FileSearchItem(
            id: id,
            url: url,
            name: name,
            relativePath: relativePath,
            directory: directory,
            row: row,
            column: column,
            previewText: previewText,
            matchedIndices: matchedIndices,
            score: score
        )
    }
}

private extension String {
    /// Excerpt `self` around a UTF-8-ish character offset, padding with `context`
    /// chars on each side and collapsing runs of whitespace so the line fits in
    /// the single-line snippet slot. Safely clamps if the offset is past the end.
    func snippet(around offset: Int, needleLength: Int, context: Int) -> String {
        snippetWithMatch(around: offset, needleLength: needleLength, context: context).text
    }
}

extension String {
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
