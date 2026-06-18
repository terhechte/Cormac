import AppKit
import CormacDesignSystem
import GridLinked
import SwiftUI

extension KeyPress {
    var cormacEmacsSelectionDelta: Int? {
        let relevantModifiers = modifiers.intersection([.command, .control, .option, .shift])
        guard relevantModifiers == .control else { return nil }

        switch String(key.character).lowercased() {
        case "n":
            return 1
        case "p":
            return -1
        default:
            break
        }

        switch characters.lowercased() {
        case "n", "\u{0e}":
            return 1
        case "p", "\u{10}":
            return -1
        default:
            return nil
        }
    }
}

extension NSEvent {
    var cormacEmacsSelectionDelta: Int? {
        let relevantModifiers = modifierFlags.intersection([.command, .control, .option, .shift])
        guard relevantModifiers == .control else { return nil }

        switch keyCode {
        case 45: // N
            return 1
        case 35: // P
            return -1
        default:
            return nil
        }
    }
}

// MARK: - View model

/// Backing model for the SwiftUI search panel. Holds every piece of
/// state the panel needs and owns the result-building / snapshot-merging
/// logic that used to live on the controller. The controller is now a
/// thin shell that creates a model, hands it providers, and listens to
/// the shared session cache.
@Observable
@MainActor
final class WorkspaceSearchViewModel {
    var query: String = ""
    var scope: SearchScope = .thisWorkspace
    var sources = SearchSources()
    var providerFilter: Provider? = nil
    var timeFilter: SearchTimeFilter = .any
    var results: [WorkspaceSearchRow] = []
    /// Index into `results`. Header rows are skipped over when the user
    /// moves selection so this never points at one.
    var selection: Int = 0
    var statusText: String = ""
    var keyHintText: String = "↵ jump  ·  ⎋ close"
    /// Bumped whenever the panel is re-shown so SwiftUI can re-focus the
    /// search field and reset scroll position.
    var sessionToken: Int = 0

    @ObservationIgnored var sessions: [Conversation] = []
    @ObservationIgnored var terminalSnapshots: [WorkspaceWindowController.TerminalSurfaceSnapshot] = []
    @ObservationIgnored var webViewSnapshots: [WorkspaceWindowController.WebViewContentSnapshot] = []
    @ObservationIgnored var workspaceURL: URL?
    @ObservationIgnored var workspace: Workspace?
    @ObservationIgnored var terminalSnapshotProvider: ((SearchScope) -> [WorkspaceWindowController.TerminalSurfaceSnapshot])?
    @ObservationIgnored var webViewSnapshotProvider: ((SearchScope) async -> [WorkspaceWindowController.WebViewContentSnapshot])?
    @ObservationIgnored var onActivateTerminal: ((Workspace.ID, WorkspaceEntry.ID, PaneID) -> Void)?
    @ObservationIgnored var onActivateWebView: ((Workspace.ID, WorkspaceEntry.ID, PaneID, String?) -> Void)?
    @ObservationIgnored var workspaceTitleLookup: ((Workspace.ID) -> String?)?
    @ObservationIgnored var onResumeSession: ((Conversation) -> Void)?
    @ObservationIgnored var onDismiss: (() -> Void)?
    /// Token bumped on each `show()` / scope change — async web-view
    /// reads check this before writing back, so late responses from a
    /// previous scope don't stomp the current state.
    @ObservationIgnored var webViewLoadToken: Int = 0

    func bind(
        workspace: Workspace?,
        terminalSnapshotProvider: ((SearchScope) -> [WorkspaceWindowController.TerminalSurfaceSnapshot])?,
        webViewSnapshotProvider: ((SearchScope) async -> [WorkspaceWindowController.WebViewContentSnapshot])?,
        onActivateTerminal: ((Workspace.ID, WorkspaceEntry.ID, PaneID) -> Void)?,
        onActivateWebView: ((Workspace.ID, WorkspaceEntry.ID, PaneID, String?) -> Void)?,
        workspaceTitleLookup: ((Workspace.ID) -> String?)?,
        onResumeSession: ((Conversation) -> Void)?
    ) {
        self.workspace = workspace
        workspaceURL = workspace?.rootFolder
        self.terminalSnapshotProvider = terminalSnapshotProvider
        self.webViewSnapshotProvider = webViewSnapshotProvider
        self.onActivateTerminal = onActivateTerminal
        self.onActivateWebView = onActivateWebView
        self.workspaceTitleLookup = workspaceTitleLookup
        self.onResumeSession = onResumeSession

        scope = .thisWorkspace
        sources = SearchSources()
        providerFilter = nil
        timeFilter = .any
        query = ""
        sessions = []
        webViewSnapshots = []
        terminalSnapshots = terminalSnapshotProvider?(scope) ?? []
        sessionToken &+= 1
        refreshResults()
        reloadWebViewSnapshots()
    }

    func unbind() {
        terminalSnapshotProvider = nil
        webViewSnapshotProvider = nil
        onActivateTerminal = nil
        onActivateWebView = nil
        workspaceTitleLookup = nil
        onResumeSession = nil
        sessions = []
        terminalSnapshots = []
        webViewSnapshots = []
        results = []
    }

    /// Triggered by the right-click context menu on a session row.
    /// Dismisses the modal first so the spawned terminal can take focus.
    func resumeSession(_ conversation: Conversation) {
        let resume = onResumeSession
        let dismiss = onDismiss
        dismiss?()
        resume?(conversation)
    }

    /// Reveal in Finder — same as the default Enter behavior on a
    /// session row, exposed as a context-menu item for discoverability.
    func revealSession(_ match: SearchMatch) {
        onDismiss?()
        NSWorkspace.shared.activateFileViewerSelecting([match.conversation.sourcePath])
    }

    /// Open the source JSONL in the user's default app — also already
    /// the secondary action (⌘↵), exposed in the context menu for users
    /// who don't know the chord.
    func openSessionFile(_ match: SearchMatch) {
        onDismiss?()
        NSWorkspace.shared.open(match.conversation.sourcePath)
    }

    func setScope(_ newScope: SearchScope) {
        scope = newScope
        terminalSnapshots = terminalSnapshotProvider?(scope) ?? []
        webViewSnapshots = []
        reloadWebViewSnapshots()
        refreshResults()
    }

    func handleCacheUpdate(sessions: [Conversation], progress: String?) {
        // Cache entries are pre-filtered by workspace at scan time, so
        // `sessions` is already scoped to the active workspace. Apply
        // partial results unconditionally so rows trickle in as each
        // provider completes; override the status label with the in-flight
        // progress message so the user sees *which* provider is pending.
        self.sessions = sessions
        refreshResults()
        if let progress {
            statusText = progress
        }
    }

    /// Fire an async read of the WebView snapshots for the current scope.
    /// Web views return their text asynchronously (WKWebView JS bridge),
    /// so results arrive after the panel is already on-screen; refresh
    /// the list when they land.
    func reloadWebViewSnapshots() {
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

    func refreshResults() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let now = Date()

        let terminalRows: [WorkspaceSearchRow] = sources.liveTerminals
            ? buildTerminalRows(query: trimmed, capturedAt: now)
            : []
        let webViewRows: [WorkspaceSearchRow] = sources.webViews
            ? buildWebViewRows(query: trimmed, capturedAt: now)
            : []
        let sessionRows: [WorkspaceSearchRow] = sources.pastSessions
            ? buildSessionRows(query: trimmed)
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

        let previouslySelected = selection
        results = merged

        if results.indices.contains(previouslySelected), !results[previouslySelected].isHeader {
            // Keep selection where it was when row indices stayed valid.
        } else if let firstSelectable = results.firstIndex(where: { !$0.isHeader }) {
            selection = firstSelectable
        } else {
            selection = 0
        }
        statusText = summaryStatus(query: trimmed)
        updateKeyHint()
    }

    func runSelected() {
        guard results.indices.contains(selection) else { return }
        let row = results[selection]
        switch row {
        case .header:
            return
        case .session(let match):
            onDismiss?()
            NSWorkspace.shared.activateFileViewerSelecting([match.conversation.sourcePath])
        case .terminal(let hit):
            let activate = onActivateTerminal
            onDismiss?()
            activate?(hit.workspaceID, hit.entryID, hit.paneID)
        case .webview(let hit):
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            let activate = onActivateWebView
            onDismiss?()
            activate?(hit.workspaceID, hit.entryID, hit.paneID, trimmed.isEmpty ? nil : trimmed)
        }
    }

    /// Secondary action (⌘↵): session rows open the JSONL in the default
    /// app; WebView rows open the page URL in the system browser;
    /// terminal rows fall back to jumping to the pane.
    func runSelectedAlternate() {
        guard results.indices.contains(selection) else { return }
        switch results[selection] {
        case .header:
            return
        case .session(let match):
            onDismiss?()
            NSWorkspace.shared.open(match.conversation.sourcePath)
        case .terminal(let hit):
            let activate = onActivateTerminal
            onDismiss?()
            activate?(hit.workspaceID, hit.entryID, hit.paneID)
        case .webview(let hit):
            onDismiss?()
            if let url = hit.url {
                NSWorkspace.shared.open(url)
            } else {
                onActivateWebView?(hit.workspaceID, hit.entryID, hit.paneID, nil)
            }
        }
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        var next = selection + delta
        while results.indices.contains(next), results[next].isHeader {
            next += delta
        }
        guard results.indices.contains(next) else { return }
        selection = next
        updateKeyHint()
    }

    func updateKeyHint() {
        guard results.indices.contains(selection) else {
            keyHintText = "↵ jump  ·  ⎋ close"
            return
        }
        switch results[selection] {
        case .header:
            keyHintText = "⎋ close"
        case .terminal:
            keyHintText = "↵ jump to pane  ·  ⎋ close"
        case .webview:
            keyHintText = "↵ jump to page  ·  ⌘↵ open in browser  ·  ⎋ close"
        case .session:
            keyHintText = "↵ reveal in Finder  ·  ⌘↵ open file  ·  ⎋ close"
        }
    }

    var pastSessionsToggleEnabled: Bool { scope != .thisCard }

    // MARK: - Result building

    private func buildTerminalRows(query: String, capturedAt: Date) -> [WorkspaceSearchRow] {
        if query.isEmpty {
            return terminalSnapshots.map { snap in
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
        for snap in terminalSnapshots {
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

    private func crossWorkspaceTitle(for workspaceID: Workspace.ID) -> String? {
        guard scope == .allWorkspaces else { return nil }
        return workspaceTitleLookup?(workspaceID)
    }

    private func summaryStatus(query: String) -> String {
        let contentRows = results.filter { !$0.isHeader }.count
        let terminalCount = terminalSnapshots.count
        let webViewCount = webViewSnapshots.count
        let sessionCount = sessions.count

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

    private static func previewLine(_ content: String) -> String {
        let firstLine = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? content
        return String(firstLine.prefix(160))
    }
}

// MARK: - Root view

struct WorkspaceSearchView: View {
    @Bindable var model: WorkspaceSearchViewModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            resultsList
            Divider()
            footer
        }
        .background(Color.clear)
        .task(id: model.sessionToken) {
            searchFocused = true
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                TextField(
                    "Search live terminals and past agent sessions…",
                    text: $model.query
                )
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onChange(of: model.query) { _, _ in model.refreshResults() }
                .onKeyPress { press in handleKeyPress(press) }
            }

            Picker("Scope", selection: scopeBinding) {
                ForEach(SearchScope.allCases, id: \.rawValue) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 12) {
                Toggle("Live terminals", isOn: $model.sources.liveTerminals)
                Toggle("Web views", isOn: $model.sources.webViews)
                Toggle("Past agent sessions", isOn: $model.sources.pastSessions)
                    .disabled(!model.pastSessionsToggleEnabled)

                Spacer(minLength: 4)

                Picker("Providers", selection: $model.providerFilter) {
                    Text("All providers").tag(Provider?.none)
                    ForEach(Provider.allCases, id: \.self) { provider in
                        Text(Self.providerLabel(provider)).tag(Optional(provider))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()

                Picker("Time", selection: $model.timeFilter) {
                    ForEach(SearchTimeFilter.allCases, id: \.rawValue) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 11))
            .onChange(of: model.sources.liveTerminals) { _, _ in model.refreshResults() }
            .onChange(of: model.sources.webViews) { _, _ in model.refreshResults() }
            .onChange(of: model.sources.pastSessions) { _, _ in model.refreshResults() }
            .onChange(of: model.providerFilter) { _, _ in model.refreshResults() }
            .onChange(of: model.timeFilter) { _, _ in model.refreshResults() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var scopeBinding: Binding<SearchScope> {
        Binding(
            get: { model.scope },
            set: { model.setScope($0) }
        )
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 0, pinnedViews: []) {
                    ForEach(Array(model.results.enumerated()), id: \.offset) { index, row in
                        rowView(row: row, index: index)
                            .id(index)
                    }
                }
            }
            .onChange(of: model.selection) { _, new in
                withAnimation(.linear(duration: 0.05)) {
                    proxy.scrollTo(new, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func rowView(row: WorkspaceSearchRow, index: Int) -> some View {
        switch row {
        case .header(let title):
            WorkspaceSearchGroupHeader(title: title)
        case .session(let match):
            WorkspaceSearchResultRow(row: row, isSelected: index == model.selection)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    model.selection = index
                    model.runSelected()
                }
                .onTapGesture {
                    model.selection = index
                    model.updateKeyHint()
                }
                .contextMenu {
                    Button("Resume in new terminal pane") {
                        model.resumeSession(match.conversation)
                    }
                    Button("Reveal in Finder") {
                        model.revealSession(match)
                    }
                    Button("Open Session File") {
                        model.openSessionFile(match)
                    }
                }
        case .terminal, .webview:
            WorkspaceSearchResultRow(row: row, isSelected: index == model.selection)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    model.selection = index
                    model.runSelected()
                }
                .onTapGesture {
                    model.selection = index
                    model.updateKeyHint()
                }
        }
    }

    private var footer: some View {
        HStack {
            Text(model.statusText)
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Text(model.keyHintText)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        if let delta = press.cormacEmacsSelectionDelta {
            model.moveSelection(by: delta)
            return .handled
        }

        switch press.key {
        case .upArrow:
            model.moveSelection(by: -1)
            return .handled
        case .downArrow:
            model.moveSelection(by: 1)
            return .handled
        case .return:
            if press.modifiers.contains(.command) {
                model.runSelectedAlternate()
            } else {
                model.runSelected()
            }
            return .handled
        default:
            return .ignored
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
}

// MARK: - Group header

private struct WorkspaceSearchGroupHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Result row

private struct WorkspaceSearchResultRow: View {
    let row: WorkspaceSearchRow
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            providerBadge
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(titleText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    if let workspace = workspaceTitle, !workspace.isEmpty {
                        Text(workspace)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Text(timeText)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                        .frame(minWidth: 50, alignment: .trailing)
                }
                Text(snippetAttributedString)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(rowBackground)
    }

    @ViewBuilder
    private var rowBackground: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .selectedContentBackgroundColor).opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 1)
        }
    }

    private var providerBadge: some View {
        Text(badgeText)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(badgeForeground)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .secondaryLabelColor).opacity(0.15))
            )
            .frame(minWidth: 56, alignment: .center)
            .padding(.top, 1)
    }

    private var badgeText: String {
        switch row {
        case .session(let match):
            switch match.conversation.provider {
            case .claudeCode: return "CLAUDE"
            case .codex: return "CODEX"
            case .piAgent: return "PI"
            case .openCode: return "OPENCODE"
            }
        case .terminal: return "TERMINAL"
        case .webview: return "WEB"
        case .header: return ""
        }
    }

    private var badgeForeground: Color {
        isSelected ? .white : Color(nsColor: .secondaryLabelColor)
    }

    private var titleText: String {
        switch row {
        case .session(let match):
            let conv = match.conversation
            return conv.title ?? conv.sourcePath.lastPathComponent
        case .terminal(let hit):
            return String.sanitizedForAppKit(hit.title.isEmpty ? "Terminal" : hit.title)
        case .webview(let hit):
            let fallback = hit.url?.host ?? "Web"
            return String.sanitizedForAppKit(hit.title.isEmpty ? fallback : hit.title)
        case .header: return ""
        }
    }

    private var titleColor: Color {
        isSelected ? .white : Color(nsColor: .labelColor)
    }

    private var workspaceTitle: String? {
        switch row {
        case .terminal(let hit): return hit.workspaceTitle.map { String.sanitizedForAppKit($0) }
        case .webview(let hit): return hit.workspaceTitle.map { String.sanitizedForAppKit($0) }
        default: return nil
        }
    }

    private var timeText: String {
        switch row {
        case .terminal, .webview: return "live"
        case .session(let match):
            return Self.relativeTime(match.conversation.endedAt ?? match.conversation.startedAt)
        case .header: return ""
        }
    }

    private var snippetAttributedString: AttributedString {
        let snippet: String
        let range: NSRange?
        switch row {
        case .session(let match):
            snippet = match.snippet
            range = match.matchRangeInSnippet
        case .terminal(let hit):
            snippet = hit.snippet
            range = hit.matchRangeInSnippet
        case .webview(let hit):
            snippet = hit.snippet
            range = hit.matchRangeInSnippet
        case .header:
            return AttributedString("")
        }

        var attributed = AttributedString(snippet)
        if let range, range.location != NSNotFound, range.length > 0,
           range.location >= 0, range.location + range.length <= (snippet as NSString).length {
            // Round outward to grapheme boundaries first: a raw UTF-16 offset
            // that lands inside an emoji or combining sequence would fail the
            // index conversion and silently drop the highlight.
            let aligned = (snippet as NSString).rangeOfComposedCharacterSequences(for: range)
            if let stringRange = Range(aligned, in: snippet),
               let attributedRange = Range(stringRange, in: attributed) {
                attributed[attributedRange].backgroundColor = Color.yellow.opacity(0.35)
                attributed[attributedRange].foregroundColor = Color(nsColor: .labelColor)
            }
        }
        return attributed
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

struct FileSearchView: View {
    @Bindable var model: FileSearchViewModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchRow
            Divider()
            resultsArea
            footer
        }
        .background(Color.clear)
        .task(id: model.sessionToken) {
            searchFocused = true
        }
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.secondary)

            TextField(model.mode.placeholder, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onSubmit { model.openSelected() }
                .onChange(of: model.query) { _, _ in model.refresh() }
                .onKeyPress(.upArrow) {
                    model.moveSelection(by: -1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    model.moveSelection(by: 1)
                    return .handled
                }
                .onKeyPress { press in
                    guard let delta = press.cormacEmacsSelectionDelta else { return .ignored }
                    model.moveSelection(by: delta)
                    return .handled
                }

            Picker("", selection: Binding(
                get: { model.mode },
                set: { model.setMode($0) }
            )) {
                ForEach(FileSearchMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 230)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var resultsArea: some View {
        if model.mode == .contents {
            HStack(spacing: 0) {
                resultsList
                    .frame(width: 360)
                Divider()
                FileSearchPreviewPane(item: model.selectedItem)
            }
        } else {
            resultsList
        }
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                        FileSearchResultRow(item: item, isSelected: index == model.selection)
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                model.selection = index
                                model.openSelected()
                            }
                            .onTapGesture {
                                model.selection = index
                            }
                    }
                }
                .padding(.vertical, 4)
            }
            .overlay {
                if model.results.isEmpty {
                    Text(model.statusText)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
            .onChange(of: model.selection) { _, new in
                withAnimation(.linear(duration: 0.05)) {
                    proxy.scrollTo(new, anchor: .center)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(model.rootPathText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if !model.statusText.isEmpty && !model.results.isEmpty {
                Text(model.statusText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text("↵ open  ·  ⎋ close")
                .lineLimit(1)
        }
        .font(.system(size: 11))
        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct FileSearchResultRow: View {
    let item: FileSearchItem
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "doc")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color(nsColor: .secondaryLabelColor))
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(String.sanitizedForAppKit(item.name))
                        .font(.system(size: 13))
                        .foregroundStyle(isSelected ? Color.white : Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let lineNumberText = item.lineNumberText {
                        Text(lineNumberText)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.78) : Color(nsColor: .secondaryLabelColor))
                            .lineLimit(1)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .selectedContentBackgroundColor).opacity(isSelected ? 0.85 : 0))
                .padding(.horizontal, 8)
        )
    }

    private var subtitle: String {
        if let previewText = item.previewText, !previewText.isEmpty {
            return previewText
        }
        return item.directory.isEmpty ? item.relativePath : item.directory
    }
}

private struct FileSearchPreviewPane: View {
    let item: FileSearchItem?
    @State private var preview = FileSearchFilePreview.empty

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let item {
                header(for: item)
                Divider()
                previewBody
            } else {
                Text("No content match selected.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.18))
        .task(id: item?.id) {
            guard let item else {
                preview = .empty
                return
            }
            preview = .loading
            let loadedPreview = await FileSearchFilePreview.load(for: item)
            guard !Task.isCancelled else { return }
            preview = loadedPreview
        }
    }

    @ViewBuilder
    private var previewBody: some View {
        if preview.isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let message = preview.message {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(preview.lines) { line in
                        FileSearchPreviewLineView(line: line)
                    }
                }
                .padding(.vertical, 8)
            }
            .textSelection(.enabled)
        }
    }

    private func header(for item: FileSearchItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(String.sanitizedForAppKit(item.relativePath))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(1)
                .truncationMode(.middle)
            if let lineNumberText = item.lineNumberText {
                let columnText = item.column.map { ", column \($0 + 1)" } ?? ""
                Text("Line \(lineNumberText)\(columnText)")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct FileSearchPreviewLineView: View {
    let line: FileSearchFilePreview.Line

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(line.number)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .frame(width: 44, alignment: .trailing)

            Text(String.sanitizedForAppKit(line.text.isEmpty ? " " : line.text))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(nsColor: .labelColor))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .background(line.isMatch ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.22) : Color.clear)
    }
}

private struct FileSearchFilePreview: Sendable {
    struct Line: Identifiable, Hashable, Sendable {
        let number: Int
        let text: String
        let isMatch: Bool

        var id: Int { number }
    }

    var lines: [Line]
    var message: String?
    var isLoading: Bool

    static let empty = FileSearchFilePreview(lines: [], message: nil, isLoading: false)
    static let loading = FileSearchFilePreview(lines: [], message: nil, isLoading: true)

    static func load(for item: FileSearchItem) async -> FileSearchFilePreview {
        await Task.detached(priority: .utility) {
            loadSynchronously(for: item)
        }.value
    }

    private static func loadSynchronously(for item: FileSearchItem) -> FileSearchFilePreview {
        do {
            let data = try Data(contentsOf: item.url, options: [.mappedIfSafe])
            let maxPreviewBytes = 2 * 1024 * 1024
            let previewData = data.count > maxPreviewBytes ? data.prefix(maxPreviewBytes) : data[...]
            guard let text = String(data: previewData, encoding: .utf8) else {
                return fallbackPreview(for: item, message: "Preview unavailable for this file encoding.")
            }

            let fileLines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
            guard !fileLines.isEmpty else {
                return FileSearchFilePreview(lines: [], message: "This file is empty.", isLoading: false)
            }

            let matchRow = item.row.flatMap(Int.init(exactly:))
            let context = 8
            let start: Int
            let end: Int
            if let matchRow, fileLines.indices.contains(matchRow) {
                start = max(0, matchRow - context)
                end = min(fileLines.count - 1, matchRow + context)
            } else {
                start = 0
                end = min(fileLines.count - 1, 24)
            }

            let lines = (start...end).map { index in
                Line(number: index + 1, text: fileLines[index], isMatch: index == matchRow)
            }

            if lines.isEmpty {
                return fallbackPreview(for: item, message: nil)
            }
            return FileSearchFilePreview(lines: lines, message: nil, isLoading: false)
        } catch {
            return fallbackPreview(for: item, message: "Preview unavailable: \(error.localizedDescription)")
        }
    }

    private static func fallbackPreview(for item: FileSearchItem, message: String?) -> FileSearchFilePreview {
        if let previewText = item.previewText, !previewText.isEmpty {
            let number = item.row.flatMap(Int.init(exactly:)).map { $0 + 1 } ?? 1
            return FileSearchFilePreview(
                lines: [Line(number: number, text: previewText, isMatch: true)],
                message: nil,
                isLoading: false
            )
        }
        return FileSearchFilePreview(lines: [], message: message ?? "No preview available.", isLoading: false)
    }
}
