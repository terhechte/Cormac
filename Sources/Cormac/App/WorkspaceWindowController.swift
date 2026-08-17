import AppKit
import CormacACP
import CormacAI
import CormacDesignSystem
import CormacGitDiff
import CormacVimBindings
import Foundation
import GhosttyKit
import GridLinked
import QuartzCore
import VikerKit
import SwiftUI

enum ImageZoomDirection {
    case zoomIn
    case zoomOut
    case reset
}

enum EditorLspAttachmentMode {
    case createIfNeeded
    case existingOnly
}

enum CardMenuAction: String, CaseIterable {
    case copy
    case paste
    case terminalCommandComposer
    case markScrollbackPosition
    case previousScrollbackBookmark
    case nextScrollbackBookmark
    case webBack
    case webForward
    case webReload
    case webFocusAddressBar
    case editorSave
    case fileListGoUp
    case fileListOpenSelected
    case fileListCopySelectedPaths
    case fileListOpenTerminalHere
    case fileListReload
    case gitDiffRefresh
    case gitDiffCopyPromptSummary
    case gitDiffStageSelection
    case gitDiffStashSelection
    case gitDiffDiscardSelection
    case gitDiffCommentSelection
    case imageZoomIn
    case imageZoomOut
    case imageActualSize
    case codingAgentFocusComposer

    var title: String {
        switch self {
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .terminalCommandComposer: return "Command Composer…"
        case .markScrollbackPosition: return "Mark Scrollback Position"
        case .previousScrollbackBookmark: return "Previous Scrollback Bookmark"
        case .nextScrollbackBookmark: return "Next Scrollback Bookmark"
        case .webBack: return "Back"
        case .webForward: return "Forward"
        case .webReload: return "Reload"
        case .webFocusAddressBar: return "Focus Address Bar"
        case .editorSave: return "Save"
        case .fileListGoUp: return "Go Up"
        case .fileListOpenSelected: return "Open Selected Item"
        case .fileListCopySelectedPaths: return "Copy Selected Paths"
        case .fileListOpenTerminalHere: return "Terminal Here"
        case .fileListReload: return "Refresh"
        case .gitDiffRefresh: return "Refresh Diff"
        case .gitDiffCopyPromptSummary: return "Copy Prompt Summary"
        case .gitDiffStageSelection: return "Stage Selection"
        case .gitDiffStashSelection: return "Stash Selection"
        case .gitDiffDiscardSelection: return "Discard Selection"
        case .gitDiffCommentSelection: return "Comment Selection"
        case .imageZoomIn: return "Zoom In"
        case .imageZoomOut: return "Zoom Out"
        case .imageActualSize: return "Actual Size"
        case .codingAgentFocusComposer: return "Focus Composer"
        }
    }
}

struct CardMenuActionItem {
    let action: CardMenuAction
    let group: Int
    let isEnabled: Bool

    static func terminalActions(enabled: Bool) -> [CardMenuActionItem] {
        [
            CardMenuActionItem(action: .copy, group: 0, isEnabled: enabled),
            CardMenuActionItem(action: .paste, group: 0, isEnabled: enabled),
            CardMenuActionItem(action: .terminalCommandComposer, group: 1, isEnabled: enabled),
            CardMenuActionItem(action: .markScrollbackPosition, group: 2, isEnabled: enabled),
            CardMenuActionItem(action: .previousScrollbackBookmark, group: 2, isEnabled: enabled),
            CardMenuActionItem(action: .nextScrollbackBookmark, group: 2, isEnabled: enabled),
        ]
    }
}

private extension NSToolbar.Identifier {
    static let cormacWorkspaceToolbar = NSToolbar.Identifier("Cormac.WorkspaceToolbar")
}

private extension NSToolbarItem.Identifier {
    static let cormacFileNavigatorToggle = NSToolbarItem.Identifier("Cormac.FileNavigatorToggle")
    static let cormacWorkspaceTabs = NSToolbarItem.Identifier("Cormac.WorkspaceTabs")
    static let cormacNewCard = NSToolbarItem.Identifier("Cormac.NewCard")
    static let cormacShortcutOverview = NSToolbarItem.Identifier("Cormac.ShortcutOverview")
    static let cormacWorkNotesToggle = NSToolbarItem.Identifier("Cormac.WorkNotesToggle")
}

@MainActor
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    private let runtime: GhosttyRuntime
    private let store: WorkspaceStore

    private let rootContentView = WorkspaceRootContentView()
    private let workspaceViewport = NSView()
    private let tabBarView = WorkspaceTabBarView()
    private let workspaceToolbar = NSToolbar(identifier: .cormacWorkspaceToolbar)
    private let indexingIndicator = IndexingIndicatorView()
    private let statusBarView = WorkspaceStatusBarView()
    private let fileNavigatorSidebar = WorkspaceFileNavigatorSidebarView()
    private let workNotesSidebar = WorkspaceNotesSidebarView()
    private let fileNavigatorResizeHandle = CormacSidebarResizeHandle(edge: .right)
    private let workNotesResizeHandle = CormacSidebarResizeHandle(edge: .left)
    private let fileNavigatorToggleButton = NSButton()
    private let newCardToolbarButton = NSButton()
    private let shortcutOverviewToolbarButton = NSButton()
    private let workNotesToggleButton = NSButton()
    private var fileNavigatorWidthConstraint: NSLayoutConstraint?
    private var workNotesWidthConstraint: NSLayoutConstraint?
    private var isFileNavigatorVisible = true
    private var isWorkNotesVisible = false
    private var fileNavigatorSidebarWidth = WorkspaceWindowController.defaultFileNavigatorSidebarWidth
    private var workNotesSidebarWidth = WorkspaceWindowController.defaultWorkNotesSidebarWidth
    private var indexingObserverToken: UUID?
    private var statusBarRefreshTask: Task<Void, Never>?
    private var statusBarRefreshGeneration = 0
    private var statusBarWorkingDirectory: URL?
    private var statusBarGitSummary: WorkspaceStatusBarGitSummary?
    private var workspaceTabBranchCache: [Workspace.ID: WorkspaceTabBranchCacheEntry] = [:]
    private var workspaceTabBranchTasks: [Workspace.ID: Task<Void, Never>] = [:]
    private var workspaceTabBranchTaskRoots: [Workspace.ID: URL] = [:]

    private var storeObserverToken: WorkspaceStore.ChangeToken?
    private var displayedWorkspaceID: Workspace.ID?

    private var hostViews: [Workspace.ID: WorkspaceContentHostView] = [:]
    private var stripViews: [Workspace.ID: EntryStripView] = [:]
    private var emptyStateViews: [Workspace.ID: WorkspaceEmptyStateView] = [:]
    private lazy var noWorkspacesView: NoWorkspacesEmptyStateView = {
        let view = NoWorkspacesEmptyStateView(frame: workspaceViewport.bounds)
        view.autoresizingMask = [.width, .height]
        view.onCreateWorkspace = { [weak self] in
            self?.newWorkspace(nil)
        }
        view.onOpenFolder = { [weak self] in
            self?.promptForFolderAndCreateWorkspace()
        }
        view.onOpenRecentFolder = { [weak self] url in
            self?.createWorkspace(rootedAt: url)
        }
        return view
    }()
    private var paneContentsByWorkspace: [Workspace.ID: [PaneID: any WorkspaceEntryContent]] = [:]
    private var containersByWorkspace: [Workspace.ID: [WorkspaceEntry.ID: EntryContainerView]] = [:]
    private var quickTerminalPanels: [Workspace.ID: QuickTerminalPanel] = [:]
    private var historyWindows: [WorkspaceEntry.ID: PaneHistoryWindowController] = [:]
    private let commandComposer = TerminalCommandComposerController()
    private let shortcutOverview = ShortcutOverviewController()
    private let vimEngine = VimEngine()
    private var activeVimTargetID: ObjectIdentifier?
    private var visibleVimHelpEntryID: WorkspaceEntry.ID?
    private var shortcutOverviewHoldWorkItem: DispatchWorkItem?
    private var shortcutOverviewCommandHoldActive = false
    private var shortcutOverviewHoldSuppressedUntilRelease = false
    private var preferencesObserverToken: NSObjectProtocol?
    private var acpClientsObserverToken: NSObjectProtocol?
    private var agentAttentionObserverToken: NSObjectProtocol?
    private var themeObserverToken: NSObjectProtocol?
    private var toolbarSizingConstraintsInstalled = false
    private var tabBarToolbarPreferredWidthConstraint: NSLayoutConstraint?

    private let minimapOverlay = MinimapOverlayView()
    private let workspaceMinimapOverlay = WorkspaceMinimapOverlayView()
    private var minimapRefreshTimer: Timer?
    private var minimapPinned = false
    private var workspaceMinimapPinned = false
    private var minimapScopeTransitionID = 0
    fileprivate var minimapWidthConstraint: NSLayoutConstraint?
    fileprivate var workspaceMinimapWidthConstraint: NSLayoutConstraint?
    fileprivate var workspaceMinimapHeightConstraint: NSLayoutConstraint?
    /// Set when the user presses a card's letter and that card has more
    /// than one pane — we're now waiting for a 1..9/0 keystroke to pick
    /// the pane. Cleared on Escape, on pane pick, or when the minimap is
    /// unpinned.
    private var minimapPendingEntryID: WorkspaceEntry.ID?
    /// Selected workspace while the extended minimap is active. The user
    /// picks this with a digit before choosing a card letter.
    private var workspaceMinimapSelectedWorkspaceID: Workspace.ID?
    private var workspaceMinimapPendingEntryID: WorkspaceEntry.ID?
    /// The responder that held focus when the pinned minimap took over,
    /// so Escape / pane select can hand it back if the user bails out
    /// without picking anything.
    private weak var minimapPreviousResponder: NSResponder?
    private weak var workspaceMinimapPreviousResponder: NSResponder?

    let overlayHost = WorkspaceOverlayHost()
    private var gitReviewScreen: GitReviewScreenView?
    private var gitReviewWorkspaceID: Workspace.ID?
    private var gitReviewRepositoryURL: URL?

    /// Lazily-installed transient HUD that surfaces scrollback-bookmark
    /// captures and step-prev/next previews. Lives in the workspace
    /// viewport above the strip but below the overlay host so ⌘K/⌘F still
    /// take precedence.
    private lazy var bookmarkHUDView = BookmarkHUDView()
    private var bookmarkHUDInstalled = false

    /// Non-nil while ⌃Space is engaged — the active entry is drawn into
    /// this overlay full-viewport, chrome-less. Pane content views are
    /// *reparented* here, not copied, so terminal state persists across
    /// toggles. When the overlay goes away we call `setTree` on the
    /// original container to pull the panes back.
    private var maximizedOverlay: MaximizedEntryOverlay?
    private var maximizedEntryID: WorkspaceEntry.ID?
    private var maximizedWorkspaceID: Workspace.ID?
    private var minimapAutoHideWorkItem: DispatchWorkItem?
    private static let minimapHeight: CGFloat = 140
    private static let workspaceMinimapBottomOffset: CGFloat = 14
    private static let minimapScopeTransitionDuration: TimeInterval = 0.18
    private static let minimapRefreshInterval: TimeInterval = 0.333
    private static let minimapAutoHideDelay: TimeInterval = 0.4
    private static let shortcutOverviewHoldDelay: TimeInterval = 0.55
    private static let defaultFileNavigatorSidebarWidth: CGFloat = 272
    private static let minimumFileNavigatorSidebarWidth: CGFloat = 190
    private static let maximumFileNavigatorSidebarWidth: CGFloat = 520
    private static let defaultWorkNotesSidebarWidth: CGFloat = 320
    private static let minimumWorkNotesSidebarWidth: CGFloat = 220
    private static let maximumWorkNotesSidebarWidth: CGFloat = 560
    private static let statusBarHeight: CGFloat = 24
    private static let toolbarTabBarMinimumWidth: CGFloat = 280
    private static let toolbarTabBarMaximumWidth: CGFloat = 1_200
    private static let toolbarSideChromeAllowance: CGFloat = 224
    private static var toolbarSideChromeAllowanceForCurrentOS: CGFloat {
        if #available(macOS 26.0, *) {
            return 360
        }
        return toolbarSideChromeAllowance
    }

    init(runtime: GhosttyRuntime, store: WorkspaceStore) {
        self.runtime = runtime
        self.store = store

        let rect = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window = WorkspaceWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        window.title = "Cormac"
        window.isReleasedWhenClosed = false
        window.center()
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = false
        window.isMovableByWindowBackground = false
        if #available(macOS 26.0, *) {
            window.toolbarStyle = .unified
        } else {
            window.toolbarStyle = .unifiedCompact
        }
        window.titlebarSeparatorStyle = .none
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.appearance = NSAppearance(named: Self.appearanceName(for: CormacDesign.Color.appBackground))

        super.init(window: window)
        window.delegate = self
        configureSidebarToggleButton(
            fileNavigatorToggleButton,
            symbolName: "sidebar.left",
            accessibilityLabel: "Toggle File Navigator",
            action: #selector(toggleFileNavigatorSidebar(_:))
        )
        configureNewCardToolbarButton()
        configureShortcutOverviewToolbarButton()
        shortcutOverview.onDismiss = { [weak self] in
            self?.setToolbarShortcutOverviewButton(active: self?.shortcutOverview.isPresenting == true)
        }
        configureSidebarToggleButton(
            workNotesToggleButton,
            symbolName: "sidebar.right",
            accessibilityLabel: "Toggle Work Notes",
            action: #selector(toggleWorkNotesSidebar(_:))
        )
        configureToolbar()
        configureStatusBarActions()
        window.firstResponderDidChange = { [weak self] responder in
            self?.handleFirstResponderChange(responder)
        }
        window.overlayKeyInterceptor = { [weak self] event in
            self?.interceptWindowKey(event) ?? false
        }

        preferencesObserverToken = NotificationCenter.default.addObserver(
            forName: AppPreferences.didChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let key = notification.userInfo?[AppPreferences.changedKeyInfoKey] as? String,
                  key == AppPreferences.Key.vimBindingsEnabled.rawValue
                    || key == AppPreferences.Key.showGitBranchInWorkspaceTabs.rawValue else {
                return
            }
            MainActor.assumeIsolated {
                if key == AppPreferences.Key.vimBindingsEnabled.rawValue {
                    self?.applyComposerVimPreferenceToCodingAgents()
                    self?.syncVimTargetForActiveCard()
                } else if key == AppPreferences.Key.showGitBranchInWorkspaceTabs.rawValue {
                    self?.handleWorkspaceTabBranchPreferenceChanged()
                }
            }
        }

        acpClientsObserverToken = NotificationCenter.default.addObserver(
            forName: ACPClientStore.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshCodingAgentPickers()
            }
        }

        agentAttentionObserverToken = NotificationCenter.default.addObserver(
            forName: AgentAttentionCenter.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshAgentAttentionHighlights()
            }
        }

        themeObserverToken = NotificationCenter.default.addObserver(
            forName: CormacThemeManager.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyTheme()
            }
        }

        tabBarView.onSelectWorkspace = { [weak self] workspaceID in
            self?.activateWorkspace(workspaceID)
        }
        tabBarView.onCloseWorkspace = { [weak self] workspaceID in
            self?.closeWorkspace(workspaceID)
        }
        tabBarView.onCreateWorkspace = { [weak self] in
            self?.newWorkspace(nil)
        }
        tabBarView.onEditWorkspace = { [weak self] workspaceID, anchor in
            self?.presentWorkspaceEditor(for: workspaceID, anchor: anchor)
        }
        tabBarView.onReorderWorkspace = { [weak self] workspaceID, targetIndex in
            self?.store.moveWorkspace(workspaceID, to: targetIndex)
        }

        fileNavigatorSidebar.onOpenFile = { [weak self] url in
            self?.insertNewEditorEntry(url: url)
        }
        fileNavigatorSidebar.onFileContextMenu = { [weak self] url, baseDirectory, view, point in
            self?.showFileContextMenu(for: url, baseDirectory: baseDirectory, in: view, at: point)
        }
        fileNavigatorSidebar.onOpenInteraction = { [weak self] conversation in
            self?.resumeAgentSession(conversation)
        }
        fileNavigatorSidebar.onOpenInteractionInAICard = { [weak self] conversation, client in
            self?.resumeAgentSessionInAICard(conversation, client: client)
        }
        fileNavigatorSidebar.onOpenInteractionInEditor = { [weak self] url in
            _ = self?.insertNewEditorEntry(url: url)
        }
        storeObserverToken = store.addObserver { [weak self] _ in
            self?.handleStoreChanged()
        }

        installContentView()
        handleStoreChanged()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Public

    var workspace: Workspace? {
        store.activeWorkspace
    }

    var workspaceCount: Int {
        store.workspaces.count
    }

    func showWindow() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func activeEntryID() -> WorkspaceEntry.ID? {
        workspace?.activeEntryID ?? workspace?.entries.first?.id
    }

    func containsWorkspace(_ workspaceID: Workspace.ID) -> Bool {
        store.workspace(with: workspaceID) != nil
    }

    func activateWorkspace(at index: Int) {
        guard store.workspaces.indices.contains(index) else { return }
        activateWorkspace(store.workspaces[index].id)
    }

    /// Public focus-entry entry-point used by the command palette.
    func focusEntry(
        _ entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID,
        focusPrimaryInput: Bool = false
    ) {
        activateWorkspace(workspaceID)
        activateEntry(
            entryID,
            paneID: nil,
            in: workspaceID,
            scroll: true,
            focusBehavior: focusPrimaryInput ? .primaryInput : .automatic
        )
    }

    /// Focus a specific pane within an entry. Used by ⌘F to jump to a
    /// terminal result.
    func focusPane(
        entryID: WorkspaceEntry.ID,
        paneID: PaneID,
        in workspaceID: Workspace.ID,
        focusPrimaryInput: Bool = false
    ) {
        activateWorkspace(workspaceID)
        activateEntry(
            entryID,
            paneID: paneID,
            in: workspaceID,
            scroll: true,
            focusBehavior: focusPrimaryInput ? .primaryInput : .automatic
        )
    }

    /// Focus a WebView pane and scroll the first occurrence of `query`
    /// into view. Falls back to plain focus when the query is nil/empty
    /// or the resolved pane isn't actually a WebView.
    func focusWebView(
        entryID: WorkspaceEntry.ID,
        paneID: PaneID,
        in workspaceID: Workspace.ID,
        query: String?
    ) {
        focusPane(entryID: entryID, paneID: paneID, in: workspaceID)
        guard let query, !query.isEmpty,
              let web = paneContentsByWorkspace[workspaceID]?[paneID] as? WebViewContent else { return }
        web.scrollToMatch(query)
    }

    func fileSearchRootURL() -> URL? {
        guard let workspaceID = workspace?.id else { return nil }
        return workspaceWorkingDirectory(for: workspaceID)
    }

    func openFileSearchResult(_ request: FileSearchOpenRequest) {
        guard let entryID = openEditorEntry(url: request.url, lspMode: .existingOnly),
              let workspaceID = workspace?.id,
              let paneID = store.workspace(with: workspaceID)?
                .entry(with: entryID)?
                .splitTree
                .firstPaneID,
              let editor = paneContentsByWorkspace[workspaceID]?[paneID] as? EditorContent else {
            return
        }

        if let row = request.row {
            editor.jumpTo(row: row, column: request.column ?? 0)
        }
    }

    func handleBrowserControlRequest(_ request: CormacControlRequest) async -> CormacControlResponse {
        let command = request.command
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")

        do {
            switch command {
            case "open", "open_browser", "new", "new_browser":
                return try await openBrowserCard(for: request)
            case "close", "close_browser", "close_tab":
                return try await closeBrowserCard(for: request)
            case "switch", "switch_browser", "switch_tab":
                return try await switchBrowserCard(for: request)
            case "list", "tabs", "browsers":
                return browserListResult(for: request)
            case "done":
                return .success(CormacBrowserToolResult(message: request.arguments["message"] ?? "Done"))
            default:
                guard let target = browserTarget(for: request) else {
                    return .failure("No browser card is available. Run `cormac browser open [url]` first.")
                }
                let result = try await performBrowserCommand(command, request: request, target: target)
                return .success(enrich(result, with: target))
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    func handleEditorControlRequest(_ request: CormacControlRequest) async -> CormacControlResponse {
        let command = request.command
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")

        switch command {
        case "open", "edit":
            return openEditorCard(for: request)
        default:
            return .failure("Unsupported editor command: \(command).")
        }
    }

    private func openEditorCard(for request: CormacControlRequest) -> CormacControlResponse {
        if let workspaceID = workspaceID(for: request) {
            activateWorkspace(workspaceID)
        }

        guard let rawPath = request.arguments["path"] ?? request.arguments["file"],
              !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure("cedit requires a file path.")
        }

        let url = editorURL(from: rawPath, cwd: request.cwd)
        var isDirectory = ObjCBool(false)
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return .failure("cedit opens files, not folders: \(url.path)")
        }

        guard let entryID = openEditorEntry(url: url, lspMode: .existingOnly),
              let workspaceID = workspace?.id else {
            return .failure("Could not open \(url.path) in the editor.")
        }

        let paneID = store.workspace(with: workspaceID)?
            .entry(with: entryID)?
            .splitTree
            .firstPaneID

        if let paneID,
           let editor = paneContentsByWorkspace[workspaceID]?[paneID] as? EditorContent,
           let line = intArgument("line", "row", in: request.arguments) {
            let column = intArgument("column", "col", in: request.arguments) ?? 1
            editor.jumpTo(
                row: UInt64(max(0, line - 1)),
                column: UInt64(max(0, column - 1))
            )
        }

        return .success(CormacBrowserToolResult(
            message: "Opened editor",
            workspaceID: workspaceID.uuidString,
            entryID: entryID.uuidString,
            paneID: paneID?.uuidString,
            title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
            value: url.path
        ))
    }

    // MARK: - Remote Action Helpers

    func activateWorkspaceForRemote(_ workspaceID: Workspace.ID) -> Bool {
        guard store.workspace(with: workspaceID) != nil else { return false }
        activateWorkspace(workspaceID)
        return true
    }

    func closeWorkspaceForRemote(_ workspaceID: Workspace.ID) -> Bool {
        guard store.workspace(with: workspaceID) != nil else { return false }
        closeWorkspace(workspaceID)
        return true
    }

    func moveWorkspaceForRemote(_ workspaceID: Workspace.ID, to targetIndex: Int) -> Bool {
        guard store.workspace(with: workspaceID) != nil else { return false }
        store.moveWorkspace(workspaceID, to: targetIndex)
        return true
    }

    func updateWorkspaceForRemote(
        _ workspaceID: Workspace.ID,
        title: String?,
        rootFolder: URL?,
        accentColor: WorkspaceAccentColor?
    ) -> Bool {
        guard store.workspace(with: workspaceID) != nil else { return false }
        let didUpdate = store.update(workspaceID) { workspace in
            if let title {
                workspace.title = title
            }
            if let rootFolder {
                workspace.rootFolder = rootFolder
                RecentFolders.shared.record(rootFolder)
            }
            if let accentColor {
                workspace.accentColor = accentColor
            }
        }
        if rootFolder != nil {
            refreshRecentFolders()
            refreshEditorWorkspaceRoots(for: workspaceID)
        }
        return didUpdate
    }

    func workspaceForRemote(index: Int) -> Workspace? {
        guard store.workspaces.indices.contains(index) else { return nil }
        return store.workspaces[index]
    }

    func workspaceForRemote(title: String) -> Workspace? {
        let foldedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.workspaces.first {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == foldedTitle
        }
    }

    func entryIDForRemote(index: Int, in workspaceID: Workspace.ID) -> WorkspaceEntry.ID? {
        guard let workspace = store.workspace(with: workspaceID),
              workspace.entries.indices.contains(index) else { return nil }
        return workspace.entries[index].id
    }

    func entryExistsForRemote(_ entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) -> Bool {
        store.workspace(with: workspaceID)?.entry(with: entryID) != nil
    }

    func paneExistsForRemote(_ paneID: PaneID, entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) -> Bool {
        store.workspace(with: workspaceID)?.entry(with: entryID)?.splitTree.contains(paneID) == true
    }

    func setActiveEntryWidthForRemote(_ width: Double) -> Bool {
        guard let workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entry(with: entryID) else { return false }
        let delta = CGFloat(width - entry.width)
        applyResize(entryID: entryID, in: workspace.id, delta: delta)
        return true
    }

    func setActiveEntryWidthMultiplier(_ multiplier: Double) -> Bool {
        guard let workspace,
              let entryID = activeEntryID(),
              let entry = workspace.entry(with: entryID) else { return false }
        let targetWidth = WorkspaceEntry.defaultWidth * multiplier
        let delta = CGFloat(targetWidth - entry.width)
        applyResize(entryID: entryID, in: workspace.id, delta: delta)
        return true
    }

    func setQuickTerminalHeightForRemote(_ height: Double) -> Bool {
        guard let workspaceID = workspace?.id else { return false }
        let clamped = min(max(height, QuickTerminalState.minimumHeight), QuickTerminalState.maximumHeight)
        store.update(workspaceID) { workspace in
            workspace.quickTerminal.height = clamped
        }
        syncQuickTerminalPresentation(for: workspaceID)
        return true
    }

    func setFileNavigatorSidebarWidthForRemote(_ width: Double) {
        setFileNavigatorSidebarWidth(CGFloat(width))
    }

    func setWorkNotesSidebarWidthForRemote(_ width: Double) {
        setWorkNotesSidebarWidth(CGFloat(width))
    }

    func showActivePaneHistoryForRemote() -> Bool {
        guard let workspace, let entryID = workspace.activeEntryID else { return false }
        showHistory(for: entryID, in: workspace.id)
        return true
    }

    func copyLastHistoryCommandForRemote() -> Bool {
        guard let workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entry(with: entryID) else { return false }

        let paneID = workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil }
            ?? entry.splitTree.firstPaneID
        guard let history = workspace.paneHistories.first(where: { $0.paneID == paneID }),
              let command = PaneHistoryWindowController.extractLastCommand(from: history.text) else {
            return false
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(command, forType: .string)
        return true
    }

    private func editorURL(from rawPath: String, cwd: String?) -> URL {
        let expanded = (rawPath as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }

        let baseURL: URL
        if let cwd, !cwd.isEmpty {
            baseURL = URL(
                fileURLWithPath: (cwd as NSString).expandingTildeInPath,
                isDirectory: true
            )
        } else if let workspaceID = workspace?.id {
            baseURL = workspaceWorkingDirectory(for: workspaceID)
        } else {
            baseURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        }
        return baseURL.appendingPathComponent(expanded).standardizedFileURL
    }

    /// Toggle "maximize card" mode (⌃Space): the active entry takes over
    /// the workspace viewport with no card chrome and other cards hidden
    /// behind it. Same shortcut restores the normal strip view. Pane
    /// content views are reparented into the overlay's `SplitTreeView`
    /// so no terminal state is lost — the Ghostty surface keeps running
    /// because the backing surface pointer lives in the runtime
    /// registry, not the view hierarchy.
    func toggleMaximizeActiveEntry() {
        if maximizedOverlay != nil {
            exitMaximized()
        } else {
            enterMaximized()
        }
    }

    /// Capture the active terminal pane's current screen + scrollback as
    /// a transient bookmark and surface a brief HUD confirming the save.
    /// No-op (with a beep) when the active pane isn't a terminal.
    func markScrollbackPosition() {
        guard let pair = activeTerminalPaneAndID() else {
            NSSound.beep()
            return
        }
        guard let text = pair.terminal.surfaceView.readFullScreenText(), !text.isEmpty else {
            NSSound.beep()
            return
        }
        let bookmark = PaneBookmarkStore.shared.record(paneID: pair.paneID, fullText: text)
        let total = PaneBookmarkStore.shared.bookmarks(for: pair.paneID).count
        showBookmarkHUD(
            title: "Bookmark saved",
            counter: "\(total)/\(total)",
            meta: bookmark.label,
            text: bookmark.text
        )
    }

    /// Step through the active pane's bookmark list. `delta` is +1 for
    /// next, -1 for previous; the cursor wraps at both ends. Beeps when
    /// the active pane has no bookmarks yet.
    func stepScrollbackBookmark(by delta: Int) {
        guard let pair = activeTerminalPaneAndID() else {
            NSSound.beep()
            return
        }
        guard let step = PaneBookmarkStore.shared.step(paneID: pair.paneID, by: delta) else {
            NSSound.beep()
            return
        }
        showBookmarkHUD(
            title: step.bookmark.label,
            counter: "\(step.index + 1)/\(step.total)",
            meta: Self.bookmarkRelativeTime(step.bookmark.capturedAt),
            text: step.bookmark.text
        )
    }

    /// Insert `text` into the currently-focused terminal pane. Used by
    /// the clipboard ring modal to "paste" the picked entry. No-op (with
    /// a beep) when the active pane isn't a terminal.
    func pasteIntoActivePane(_ text: String) {
        guard let terminal = activeTerminalContent() else {
            NSSound.beep()
            return
        }
        terminal.focusThenInsertText(text)
    }

    /// Spawn a new terminal entry rooted at the conversation's recorded
    /// workspace (or a sensible fallback) and pre-fill the surface with
    /// the appropriate `<provider> resume` command. The user is expected
    /// to review and press Return — we don't auto-submit so a stale
    /// session id can't kick off the wrong agent silently.
    func resumeAgentSession(_ conversation: Conversation) {
        var configuration = GhosttySurfaceConfiguration()
        let cwd: URL = {
            if let workspace = conversation.workspace, FileManager.default.fileExists(atPath: workspace.path) {
                return workspace
            }
            if let workspace, let folder = workspace.rootFolder {
                return folder
            }
            return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        }()
        configuration.workingDirectory = cwd.path
        configuration.initialInput = Self.resumeCommandForProvider(
            conversation.provider,
            sessionID: conversation.externalID
        )

        insertNewTerminalEntry(position: .afterActive, inheritedConfiguration: configuration)
    }

    func resumeAgentSessionInAICard(_ conversation: Conversation, client: ACPClientConfiguration) {
        guard let sessionID = conversation.externalID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !sessionID.isEmpty else {
            NSSound.beep()
            return
        }
        insertNewCodingAgentEntry(client: client, sessionID: sessionID)
    }

    private static func resumeCommandForProvider(_ provider: Provider, sessionID: String?) -> String {
        switch provider {
        case .claudeCode:
            if let id = sessionID, !id.isEmpty {
                return "claude --resume \(id) "
            }
            return "claude --continue "
        case .codex:
            if let id = sessionID, !id.isEmpty {
                return "codex resume \(id) "
            }
            return "codex resume "
        case .openCode:
            if let id = sessionID, !id.isEmpty {
                return "opencode resume \(id) "
            }
            return "opencode resume "
        case .piAgent:
            if let id = sessionID, !id.isEmpty {
                return "pi resume \(id) "
            }
            return "pi resume "
        }
    }

    private func activeTerminalPaneAndID() -> (terminal: TerminalContent, paneID: PaneID)? {
        guard let workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entry(with: entryID) else { return nil }
        let paneID = workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil }
            ?? entry.splitTree.firstPaneID
        guard let terminal = paneContentsByWorkspace[workspace.id]?[paneID] as? TerminalContent else {
            return nil
        }
        return (terminal, paneID)
    }

    private func showBookmarkHUD(
        title: String,
        counter: String?,
        meta: String,
        text: String
    ) {
        installBookmarkHUDIfNeeded()
        bookmarkHUDView.show(title: title, counter: counter, meta: meta, text: text)
    }

    private func installBookmarkHUDIfNeeded() {
        guard !bookmarkHUDInstalled else { return }
        bookmarkHUDInstalled = true
        rootContentView.addSubview(bookmarkHUDView, positioned: .below, relativeTo: overlayHost)
        NSLayoutConstraint.activate([
            bookmarkHUDView.centerXAnchor.constraint(equalTo: workspaceViewport.centerXAnchor),
            bookmarkHUDView.topAnchor.constraint(equalTo: workspaceViewport.topAnchor, constant: 24),
        ])
    }

    private static func bookmarkRelativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    /// Force-present the composer with a stub configuration. Used only by
    /// the `--screenshot-overlay composer` harness so the rewrite can be
    /// verified visually without configuring a real AI provider.
    func showTerminalCommandComposerForScreenshot() {
        let stub = AIModelConfiguration.openAICompatible(
            OpenAICompatibleConfiguration(
                baseURL: URL(string: "http://localhost:0")!,
                apiKey: "",
                model: "stub"
            )
        )
        guard let terminal = activeTerminalContent() else { return }
        commandComposer.show(
            attachedTo: terminal.surfaceView,
            modelConfiguration: stub,
            terminalContext: "",
            baseDirectory: workspace?.rootFolder
        ) { _ in }
    }

    func showTerminalCommandComposer() {
        guard let configuration = LocalAIFeatureGate.requireConfiguredModel(featureName: "Command Composer") else {
            return
        }
        guard let terminal = activeTerminalContent() else {
            NSSound.beep()
            return
        }

        let context = terminal.surfaceView.readFullScreenText() ?? ""
        commandComposer.show(
            attachedTo: terminal.surfaceView,
            modelConfiguration: configuration,
            terminalContext: context,
            baseDirectory: workspace?.rootFolder ?? terminal.surfaceView.configuredWorkingDirectoryURL
        ) { [weak terminal] command in
            terminal?.focusThenInsertText(command)
        }
    }

    private func enterMaximized() {
        guard let workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entry(with: entryID) else { return }
        let workspaceID = workspace.id

        let overlay = MaximizedEntryOverlay()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.alphaValue = 0
        overlay.splitTreeView.paneViewProvider = { [weak self] paneID in
            self?.paneContentsByWorkspace[workspaceID]?[paneID]?.view
        }
        overlay.splitTreeView.onDividerDrag = { [weak self] path, dividerIndex, delta, pairLength in
            self?.applyDividerDrag(
                entryID: entryID,
                in: workspaceID,
                path: path,
                dividerIndex: dividerIndex,
                delta: delta,
                pairLength: pairLength
            )
        }

        // Slot the overlay in below the minimap/overlay host so those
        // can still float on top (⌘K/⌘F/⌘. remain usable while maxed).
        rootContentView.addSubview(overlay, positioned: .below, relativeTo: minimapOverlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: workspaceViewport.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: workspaceViewport.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: workspaceViewport.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: workspaceViewport.bottomAnchor),
        ])

        // Suspend the originating container's pane provider so its
        // SplitTreeView won't pull the panes back into itself on the
        // next relayout (e.g. window resize while maximized). We
        // re-install the provider in `exitMaximized` before calling
        // `setTree`, which triggers the reparent home.
        containersByWorkspace[workspaceID]?[entryID]?.paneViewProvider = nil

        overlay.splitTreeView.setTree(entry.splitTree)

        maximizedOverlay = overlay
        maximizedEntryID = entryID
        maximizedWorkspaceID = workspaceID
        refreshMaximizedAgentAttention()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            overlay.animator().alphaValue = 1
        }

        // Hand focus back to whichever pane was active so keystrokes
        // land there once the animation settles.
        if let paneID = workspace.activePaneID,
           let content = paneContentsByWorkspace[workspaceID]?[paneID] {
            DispatchQueue.main.async { content.makeFirstResponder() }
        }
    }

    private func exitMaximized() {
        guard let overlay = maximizedOverlay else { return }
        let workspaceID = maximizedWorkspaceID
        let entryID = maximizedEntryID

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            overlay.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // `completionHandler` fires on the main thread but its
            // closure type is nonisolated-Sendable in Swift 6 concurrency.
            // Hop back to main actor explicitly for the UI teardown.
            MainActor.assumeIsolated {
                self?.finishExitMaximized(overlay: overlay, workspaceID: workspaceID, entryID: entryID)
            }
        })
    }

    private func finishExitMaximized(
        overlay: MaximizedEntryOverlay,
        workspaceID: Workspace.ID?,
        entryID: WorkspaceEntry.ID?
    ) {
        overlay.removeFromSuperview()
        maximizedOverlay = nil
        maximizedEntryID = nil
        maximizedWorkspaceID = nil

        // Pull the pane views back into the originating container's
        // SplitTreeView. We re-install the pane provider first
        // (suspended during enterMaximized) so `setTree`'s recursive
        // layout can look panes up again.
        guard let workspaceID, let entryID,
              let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID),
              let container = containersByWorkspace[workspaceID]?[entryID] else { return }
        container.paneViewProvider = { [weak self] paneID in
            self?.paneContentsByWorkspace[workspaceID]?[paneID]?.view
        }
        container.setTree(entry.splitTree)
        if let paneID = workspace.activePaneID,
           let content = paneContentsByWorkspace[workspaceID]?[paneID] {
            content.makeFirstResponder()
        }
    }

    private func activeTerminalContent() -> TerminalContent? {
        activePaneContent() as? TerminalContent
    }

    /// Currently focused pane's content, regardless of kind. Used by
    /// content-scoped shortcut dispatch (e.g. image-zoom) so the global
    /// key monitor can decide whether to consume an event or let it
    /// pass through to the underlying content.
    func activePaneContent() -> (any WorkspaceEntryContent)? {
        guard let workspace else { return nil }
        let entryID = workspace.activeEntryID ?? workspace.entries.first?.id
        guard let entryID, let entry = workspace.entry(with: entryID) else { return nil }
        let paneID = workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil }
            ?? entry.splitTree.firstPaneID
        return paneContentsByWorkspace[workspace.id]?[paneID]
    }

    func cardMenuItems() -> [CardMenuActionItem] {
        guard let content = activePaneContent() else {
            return CardMenuActionItem.terminalActions(enabled: false)
        }

        switch content {
        case is TerminalContent:
            return CardMenuActionItem.terminalActions(enabled: true)
        case let web as WebViewContent:
            return [
                CardMenuActionItem(action: .copy, group: 0, isEnabled: true),
                CardMenuActionItem(action: .paste, group: 0, isEnabled: true),
                CardMenuActionItem(action: .webBack, group: 1, isEnabled: web.canGoBack),
                CardMenuActionItem(action: .webForward, group: 1, isEnabled: web.canGoForward),
                CardMenuActionItem(action: .webReload, group: 1, isEnabled: true),
                CardMenuActionItem(action: .webFocusAddressBar, group: 2, isEnabled: true),
            ]
        case is EditorContent:
            return [
                CardMenuActionItem(action: .editorSave, group: 0, isEnabled: true),
                CardMenuActionItem(action: .paste, group: 0, isEnabled: true),
            ]
        case let fileList as FileListContent:
            return [
                CardMenuActionItem(action: .fileListGoUp, group: 0, isEnabled: fileList.canGoUp),
                CardMenuActionItem(action: .fileListOpenSelected, group: 0, isEnabled: fileList.hasRows),
                CardMenuActionItem(action: .fileListCopySelectedPaths, group: 0, isEnabled: fileList.hasSelection),
                CardMenuActionItem(action: .fileListOpenTerminalHere, group: 1, isEnabled: true),
                CardMenuActionItem(action: .fileListReload, group: 2, isEnabled: true),
            ]
        case let gitDiff as GitDiffContent:
            return [
                CardMenuActionItem(action: .gitDiffRefresh, group: 0, isEnabled: true),
                CardMenuActionItem(action: .gitDiffCopyPromptSummary, group: 0, isEnabled: true),
                CardMenuActionItem(action: .gitDiffStageSelection, group: 1, isEnabled: gitDiff.hasSelection),
                CardMenuActionItem(action: .gitDiffStashSelection, group: 1, isEnabled: gitDiff.hasSelection),
                CardMenuActionItem(action: .gitDiffDiscardSelection, group: 1, isEnabled: gitDiff.hasSelection),
                CardMenuActionItem(action: .gitDiffCommentSelection, group: 1, isEnabled: gitDiff.hasSelection),
            ]
        case is ImageContent:
            return [
                CardMenuActionItem(action: .imageZoomIn, group: 0, isEnabled: true),
                CardMenuActionItem(action: .imageZoomOut, group: 0, isEnabled: true),
                CardMenuActionItem(action: .imageActualSize, group: 0, isEnabled: true),
            ]
        case is ACPAgentContent:
            return [
                CardMenuActionItem(action: .codingAgentFocusComposer, group: 0, isEnabled: true),
            ]
        default:
            return []
        }
    }

    func canPerformCardMenuAction(_ action: CardMenuAction) -> Bool {
        guard !overlayHost.isPresenting else { return false }

        switch action {
        case .copy:
            return activePaneContent() is TerminalContent || activePaneContent() is WebViewContent
        case .paste:
            return activePaneContent() is TerminalContent || activePaneContent() is WebViewContent || activePaneContent() is EditorContent
        case .terminalCommandComposer, .markScrollbackPosition, .previousScrollbackBookmark, .nextScrollbackBookmark:
            return activeTerminalContent() != nil
        case .webBack:
            return (activePaneContent() as? WebViewContent)?.canGoBack == true
        case .webForward:
            return (activePaneContent() as? WebViewContent)?.canGoForward == true
        case .webReload, .webFocusAddressBar:
            return activePaneContent() is WebViewContent
        case .editorSave:
            return activePaneContent() is EditorContent
        case .fileListGoUp:
            return (activePaneContent() as? FileListContent)?.canGoUp == true
        case .fileListOpenSelected:
            return (activePaneContent() as? FileListContent)?.hasRows == true
        case .fileListCopySelectedPaths:
            return (activePaneContent() as? FileListContent)?.hasSelection == true
        case .fileListOpenTerminalHere, .fileListReload:
            return activePaneContent() is FileListContent
        case .gitDiffRefresh, .gitDiffCopyPromptSummary:
            return activePaneContent() is GitDiffContent
        case .gitDiffStageSelection, .gitDiffStashSelection, .gitDiffDiscardSelection, .gitDiffCommentSelection:
            return (activePaneContent() as? GitDiffContent)?.hasSelection == true
        case .imageZoomIn, .imageZoomOut, .imageActualSize:
            return activePaneContent() is ImageContent
        case .codingAgentFocusComposer:
            return activePaneContent() is ACPAgentContent
        }
    }

    func performCardMenuAction(_ action: CardMenuAction) {
        guard canPerformCardMenuAction(action) else {
            NSSound.beep()
            return
        }

        switch action {
        case .copy:
            sendResponderAction("copy:")
        case .paste:
            sendResponderAction("paste:")
        case .terminalCommandComposer:
            showTerminalCommandComposer()
        case .markScrollbackPosition:
            markScrollbackPosition()
        case .previousScrollbackBookmark:
            stepScrollbackBookmark(by: -1)
        case .nextScrollbackBookmark:
            stepScrollbackBookmark(by: 1)
        case .webBack:
            (activePaneContent() as? WebViewContent)?.goBack()
        case .webForward:
            (activePaneContent() as? WebViewContent)?.goForward()
        case .webReload:
            (activePaneContent() as? WebViewContent)?.reload()
        case .webFocusAddressBar:
            (activePaneContent() as? WebViewContent)?.focusAddressBar()
        case .editorSave:
            (activePaneContent() as? EditorContent)?.save()
        case .fileListGoUp:
            (activePaneContent() as? FileListContent)?.goUp()
        case .fileListOpenSelected:
            (activePaneContent() as? FileListContent)?.openSelectedRow()
        case .fileListCopySelectedPaths:
            (activePaneContent() as? FileListContent)?.copySelectedPaths()
        case .fileListOpenTerminalHere:
            (activePaneContent() as? FileListContent)?.openTerminalHere()
        case .fileListReload:
            (activePaneContent() as? FileListContent)?.reload()
        case .gitDiffRefresh:
            (activePaneContent() as? GitDiffContent)?.reload()
        case .gitDiffCopyPromptSummary:
            (activePaneContent() as? GitDiffContent)?.copyPromptSummary()
        case .gitDiffStageSelection:
            (activePaneContent() as? GitDiffContent)?.stageSelection()
        case .gitDiffStashSelection:
            (activePaneContent() as? GitDiffContent)?.stashSelection()
        case .gitDiffDiscardSelection:
            (activePaneContent() as? GitDiffContent)?.discardSelection()
        case .gitDiffCommentSelection:
            (activePaneContent() as? GitDiffContent)?.commentSelection()
        case .imageZoomIn:
            zoomActiveImage(.zoomIn)
        case .imageZoomOut:
            zoomActiveImage(.zoomOut)
        case .imageActualSize:
            zoomActiveImage(.reset)
        case .codingAgentFocusComposer:
            activePaneContent()?.makeFirstResponder()
        }
    }

    private func sendResponderAction(_ selectorName: String) {
        activePaneContent()?.makeFirstResponder()
        NSApp.sendAction(Selector(selectorName), to: nil, from: self)
    }

    func showShortcutOverview() {
        cancelShortcutOverviewHold(suppressUntilRelease: false)
        showShortcutOverview(presentation: .pinned)
    }

    func toggleShortcutOverview() {
        cancelShortcutOverviewHold(suppressUntilRelease: false)
        if shortcutOverview.isPresenting {
            shortcutOverview.dismiss()
            return
        }
        showShortcutOverview(presentation: .pinned)
    }

    private func showDetachedShortcutOverview() {
        cancelShortcutOverviewHold(suppressUntilRelease: false)
        visibleVimHelpEntryID = nil
        updateVimModeIndicators()
        shortcutOverview.showDetached(
            snapshot: shortcutOverviewSnapshot(),
            near: window
        )
        setToolbarShortcutOverviewButton(active: true)
    }

    func cancelShortcutOverviewHold(suppressUntilRelease: Bool) {
        shortcutOverviewHoldWorkItem?.cancel()
        shortcutOverviewHoldWorkItem = nil
        if suppressUntilRelease {
            shortcutOverviewHoldSuppressedUntilRelease = true
        }
    }

    /// Forward an image-zoom command to the active pane if it's an
    /// `ImageContent`. No-ops otherwise; callers should already have
    /// gated dispatch on `activePaneContent() is ImageContent`.
    func zoomActiveImage(_ direction: ImageZoomDirection) {
        guard let image = activePaneContent() as? ImageContent else { return }
        switch direction {
        case .zoomIn: image.zoomIn()
        case .zoomOut: image.zoomOut()
        case .reset: image.zoomReset()
        }
    }

    private func workspaceWorkingDirectory(for workspaceID: Workspace.ID) -> URL {
        guard let workspace = store.workspace(with: workspaceID) else {
            return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).standardizedFileURL
        }

        if let rootFolder = workspace.rootFolder {
            return rootFolder.standardizedFileURL
        }

        if let activeEntryID = workspace.activeEntryID,
           let activeEntry = workspace.entry(with: activeEntryID) {
            if let url = workingDirectory(for: activeEntry) {
                return url
            }

            let activePaneID = workspace.activePaneID.flatMap { activeEntry.splitTree.contains($0) ? $0 : nil }
                ?? activeEntry.splitTree.firstPaneID
            if let content = paneContentsByWorkspace[workspaceID]?[activePaneID],
               let url = workingDirectory(for: content) {
                return url
            }
        }

        for entry in workspace.entries {
            if let url = workingDirectory(for: entry) {
                return url
            }
        }

        let paneIDs = workspace.entries.flatMap { entry in
            entry.splitTree.allPaneIDs()
        }

        for paneID in paneIDs {
            guard let content = paneContentsByWorkspace[workspaceID]?[paneID],
                  let url = workingDirectory(for: content),
                  !(content is TerminalContent) else {
                continue
            }
            return url
        }

        for paneID in paneIDs {
            guard let content = paneContentsByWorkspace[workspaceID]?[paneID],
                  let url = workingDirectory(for: content) else {
                continue
            }
            return url
        }

        if let url = quickTerminalPanels[workspaceID]?.surfaceView?.configuredWorkingDirectoryURL {
            return url.standardizedFileURL
        }

        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).standardizedFileURL
    }

    private func workingDirectory(for entry: WorkspaceEntry) -> URL? {
        switch entry.kind {
        case .fileList(let url), .gitDiff(let url):
            return url.standardizedFileURL
        case .editor(let url):
            return url.deletingLastPathComponent().standardizedFileURL
        case .image(let url):
            return url?.deletingLastPathComponent().standardizedFileURL
        case .terminal, .webView, .codingAgent:
            return nil
        }
    }

    private func workingDirectory(for content: any WorkspaceEntryContent) -> URL? {
        if let fileList = content as? FileListContent {
            return fileList.currentDirectoryURL.standardizedFileURL
        }

        if let gitDiff = content as? GitDiffContent {
            return gitDiff.repositoryURL.standardizedFileURL
        }

        if let editor = content as? EditorContent {
            return editor.currentDocumentURL?.deletingLastPathComponent().standardizedFileURL
        }

        if let terminal = content as? TerminalContent {
            return terminal.surfaceView.configuredWorkingDirectoryURL?.standardizedFileURL
        }

        return nil
    }

    /// Called whenever the store changes — keeps the maximized overlay
    /// in sync with pane/split changes, and bails out cleanly if the
    /// entry or its workspace disappeared.
    fileprivate func refreshMaximizedOverlayIfNeeded() {
        guard let overlay = maximizedOverlay,
              let entryID = maximizedEntryID,
              let workspaceID = maximizedWorkspaceID else { return }

        // Leave maximized mode if the user moved away from the workspace,
        // switched cards, or the entry is gone altogether.
        guard store.activeWorkspaceID == workspaceID,
              let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID),
              workspace.activeEntryID == entryID else {
            exitMaximized()
            return
        }
        overlay.splitTreeView.setTree(entry.splitTree)
        refreshMaximizedAgentAttention()
    }

    /// Toggle the minimap's pinned state (⌘.). A pinned minimap stays open
    /// until toggled off, overriding the hover-summon behavior. Pinning
    /// also flips the minimap into keyboard-input mode so the user can
    /// jump between cards and panes by typing letters and digits.
    func toggleMinimap() {
        if minimapPinned {
            dismissPinnedMinimap(restoreFocus: true)
        } else if workspaceMinimapPinned {
            transitionToCurrentWorkspaceMinimap()
        } else {
            minimapPinned = true
            showMinimap()
            activateMinimapKeyInput()
        }
    }

    /// Toggle the extended workspace minimap (⌘⇧.). It shows one minimap
    /// row per workspace and uses digit → letter → optional digit
    /// navigation to jump across workspaces.
    func toggleWorkspaceMinimap() {
        if workspaceMinimapPinned {
            dismissWorkspaceMinimap(restoreFocus: true)
        } else if minimapPinned {
            transitionToAllWorkspacesMinimap()
        } else {
            let shouldTransitionFromCurrent = !minimapOverlay.isHidden
            if shouldTransitionFromCurrent {
                transitionToAllWorkspacesMinimap()
            } else {
                workspaceMinimapPinned = true
                workspaceMinimapSelectedWorkspaceID = nil
                workspaceMinimapPendingEntryID = nil
                showWorkspaceMinimap()
                activateWorkspaceMinimapKeyInput()
            }
        }
    }

    /// Snapshot of a live terminal surface for search.
    struct TerminalSurfaceSnapshot {
        let workspaceID: Workspace.ID
        let entryID: WorkspaceEntry.ID
        let paneID: PaneID
        let title: String
        let text: String
    }

    /// Snapshot of a live WebView's visible text content.
    struct WebViewContentSnapshot {
        let workspaceID: Workspace.ID
        let entryID: WorkspaceEntry.ID
        let paneID: PaneID
        let title: String
        let url: URL?
        let text: String
    }

    /// Read every terminal surface in the active workspace as plain text.
    /// Non-terminal entries (webview, image, file list) are skipped since
    /// they aren't backed by a Ghostty grid.
    func snapshotActiveWorkspaceTerminals() -> [TerminalSurfaceSnapshot] {
        guard let workspace = self.workspace else { return [] }
        return snapshotTerminals(in: workspace)
    }

    /// Snapshot *only* the currently focused terminal pane — used when the
    /// search scope is "This card". Returns nil for non-terminal entries
    /// (webview, image, etc.) since there's no grid to read.
    func snapshotActiveCard() -> TerminalSurfaceSnapshot? {
        guard let workspace = self.workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entries.first(where: { $0.id == entryID }),
              let panes = paneContentsByWorkspace[workspace.id] else { return nil }

        let paneID: PaneID = {
            if let active = workspace.activePaneID, entry.splitTree.contains(active) { return active }
            return entry.splitTree.firstPaneID
        }()
        guard let terminal = panes[paneID] as? TerminalContent,
              let text = terminal.surfaceView.readFullScreenText(),
              !text.isEmpty else { return nil }

        return TerminalSurfaceSnapshot(
            workspaceID: workspace.id,
            entryID: entry.id,
            paneID: paneID,
            title: entry.title,
            text: text
        )
    }

    /// Snapshot every terminal pane across every workspace. Heavier than
    /// the active-workspace variant since inactive workspaces' surfaces
    /// still have live scrollback.
    func snapshotAllWorkspaceTerminals() -> [TerminalSurfaceSnapshot] {
        store.workspaces.flatMap { snapshotTerminals(in: $0) }
    }

    /// Resolve a workspace title for display alongside cross-workspace
    /// search results.
    func workspaceTitle(for workspaceID: Workspace.ID) -> String? {
        store.workspaces.first(where: { $0.id == workspaceID })?.title
    }

    /// Read every WebView in the active workspace. Async because
    /// `WKWebView.evaluateJavaScript` is async — each page is queried
    /// in parallel, then results coalesced.
    func snapshotActiveWorkspaceWebViews() async -> [WebViewContentSnapshot] {
        guard let workspace = self.workspace else { return [] }
        return await snapshotWebViews(in: workspace)
    }

    /// Snapshot only the active pane if it's a WebView. Returns nil for
    /// terminal/image/file-list panes.
    func snapshotActiveCardWebView() async -> WebViewContentSnapshot? {
        guard let workspace = self.workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entries.first(where: { $0.id == entryID }),
              let panes = paneContentsByWorkspace[workspace.id] else { return nil }

        let paneID: PaneID = {
            if let active = workspace.activePaneID, entry.splitTree.contains(active) { return active }
            return entry.splitTree.firstPaneID
        }()
        guard let web = panes[paneID] as? WebViewContent else { return nil }
        guard let text = await web.readVisibleText(), !text.isEmpty else { return nil }
        return WebViewContentSnapshot(
            workspaceID: workspace.id,
            entryID: entry.id,
            paneID: paneID,
            title: entry.title,
            url: web.currentPageURL,
            text: text
        )
    }

    /// Snapshot every WebView pane across every workspace.
    func snapshotAllWorkspaceWebViews() async -> [WebViewContentSnapshot] {
        var out: [WebViewContentSnapshot] = []
        for workspace in store.workspaces {
            out.append(contentsOf: await snapshotWebViews(in: workspace))
        }
        return out
    }

    private func snapshotWebViews(in workspace: Workspace) async -> [WebViewContentSnapshot] {
        guard let panes = paneContentsByWorkspace[workspace.id] else { return [] }
        // Collect (entry, paneID, webview) triples synchronously on the
        // MainActor, then fan out reads in parallel via a task group.
        struct Target { let entryID: WorkspaceEntry.ID; let paneID: PaneID; let title: String; let web: WebViewContent }
        var targets: [Target] = []
        for entry in workspace.entries {
            for paneID in entry.splitTree.allPaneIDs() {
                if let web = panes[paneID] as? WebViewContent {
                    targets.append(Target(entryID: entry.id, paneID: paneID, title: entry.title, web: web))
                }
            }
        }
        let workspaceID = workspace.id
        var out: [WebViewContentSnapshot] = []
        for target in targets {
            guard let text = await target.web.readVisibleText(), !text.isEmpty else { continue }
            out.append(WebViewContentSnapshot(
                workspaceID: workspaceID,
                entryID: target.entryID,
                paneID: target.paneID,
                title: target.title,
                url: target.web.currentPageURL,
                text: text
            ))
        }
        return out
    }

    /// Read every live terminal pane's full scrollback and stash it into
    /// `Workspace.paneHistories`. Called once from the app's terminate hook
    /// — never on every debounced save, so a freshly-restored (still-empty)
    /// session can't clobber meaningful history from the previous run.
    /// All live pane contents across every workspace, used at app termination
    /// to give process-owning content (ACP agents) a chance to shut down
    /// cleanly before the process exits.
    func allPaneContents() -> [any WorkspaceEntryContent] {
        paneContentsByWorkspace.values.flatMap { $0.values }
    }

    func captureAllPaneHistories() {
        for workspace in store.workspaces {
            guard let panes = paneContentsByWorkspace[workspace.id] else { continue }
            var captured: [PaneHistory] = []
            for entry in workspace.entries {
                for paneID in entry.splitTree.allPaneIDs() {
                    guard let terminal = panes[paneID] as? TerminalContent else { continue }
                    guard let text = terminal.surfaceView.readFullScreenText(),
                          !text.isEmpty else { continue }
                    captured.append(PaneHistory(paneID: paneID, text: text))
                }
            }
            // Preserve existing history for panes we couldn't read (e.g. the
            // user never opened that workspace this session so its surface
            // was never materialized). Only overwrite per-pane on a
            // successful read.
            let capturedIDs = Set(captured.map(\.paneID))
            let preserved = workspace.paneHistories.filter { !capturedIDs.contains($0.paneID) }
            let merged = captured + preserved
            store.update(workspace.id) { ws in
                ws.paneHistories = merged
            }
        }
    }

    private func snapshotTerminals(in workspace: Workspace) -> [TerminalSurfaceSnapshot] {
        guard let panes = paneContentsByWorkspace[workspace.id] else { return [] }
        var out: [TerminalSurfaceSnapshot] = []
        for entry in workspace.entries {
            for paneID in entry.splitTree.allPaneIDs() {
                guard let terminal = panes[paneID] as? TerminalContent else { continue }
                guard let text = terminal.surfaceView.readFullScreenText(),
                      !text.isEmpty else { continue }
                out.append(TerminalSurfaceSnapshot(
                    workspaceID: workspace.id,
                    entryID: entry.id,
                    paneID: paneID,
                    title: entry.title,
                    text: text
                ))
            }
        }
        return out
    }

    // MARK: - Command API

    @objc func newWorkspace(_ sender: Any?) {
        var newWorkspace = Workspace.empty(
            title: nextWorkspaceTitle(),
            accentColor: .preset(store.workspaces.count)
        )
        newWorkspace.quickTerminal.height = AppPreferences.shared.quickTerminalDefaultHeight
        store.addWorkspace(newWorkspace, activate: true)
    }

    @objc func closeActiveWorkspace(_ sender: Any?) {
        guard let workspace else { return }
        closeWorkspace(workspace.id)
    }

    /// File → Reset Workspaces…: discard every workspace and start over with
    /// a single empty workspace. Always prompts — live terminals or not —
    /// because the action is destructive and a blank slate is only
    /// occasionally what the user wants.
    @objc func resetState(_ sender: Any?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Reset workspaces?"
        alert.informativeText = "This closes every workspace and replaces them with a single empty workspace. Running terminal processes will be terminated. This cannot be undone."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")

        let apply: () -> Void = { [weak self] in
            self?.performReset()
        }

        if let window {
            alert.beginSheetModal(for: window) { response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated { apply() }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            apply()
        }
    }

    private func performReset() {
        for workspace in store.workspaces {
            destroyWorkspaceState(workspace.id)
        }
        var fresh = Workspace.empty(title: "Workspace", accentColor: .preset(0))
        fresh.quickTerminal.height = AppPreferences.shared.quickTerminalDefaultHeight
        store.replaceAll(workspaces: [fresh], activeWorkspaceID: fresh.id)
    }

    @objc func nextWorkspace(_ sender: Any?) {
        moveWorkspaceFocus(by: 1)
    }

    @objc func previousWorkspace(_ sender: Any?) {
        moveWorkspaceFocus(by: -1)
    }

    @objc func newEntryAfterActive(_ sender: Any?) {
        showNewCardPicker(position: .afterActive)
    }

    @objc func openWebViewEntry(_ sender: Any?) {
        insertNewWebViewEntry(url: nil)
    }

    @objc func openImageEntry(_ sender: Any?) {
        insertNewImageEntry(url: nil)
    }

    @objc func openFileListEntry(_ sender: Any?) {
        guard let workspaceID = workspace?.id else { return }
        insertNewFileListEntry(url: workspaceWorkingDirectory(for: workspaceID))
    }

    @objc func openGitDiffEntry(_ sender: Any?) {
        if let rootFolder = workspace?.rootFolder {
            resolveGitRepositoryAndInsert(from: rootFolder, position: .afterActive)
        } else {
            promptForGitRepositoryFolder(position: .afterActive)
        }
    }

    @objc func openCodingAgentEntry(_ sender: Any?) {
        guard let client = ACPClientStore.shared.preferredClient else {
            SettingsWindowController.shared.present(tab: .agents)
            return
        }
        ACPClientStore.shared.selectClient(id: client.id)
        insertNewCodingAgentEntry(client: client)
    }

    @objc func newEntryAtEnd(_ sender: Any?) {
        showNewCardPicker(position: .atEnd)
    }

    @objc func closeActiveEntry(_ sender: Any?) {
        guard let workspaceID = workspace?.id, let entryID = activeEntryID() else { return }
        closeEntry(entryID, in: workspaceID)
    }

    func closeTerminalSurface(_ surfaceView: GhosttySurfaceView, processAlive: Bool?) -> Bool {
        for (workspaceID, paneContents) in paneContentsByWorkspace {
            for (paneID, content) in paneContents {
                guard let terminal = content as? TerminalContent,
                      terminal.surfaceView === surfaceView,
                      let workspace = store.workspace(with: workspaceID),
                      let entry = workspace.entries.first(where: { $0.splitTree.contains(paneID) }) else {
                    continue
                }

                if entry.splitTree.allPaneIDs().count > 1 {
                    closePane(paneID: paneID, entryID: entry.id, in: workspaceID, processAliveOverride: processAlive)
                } else {
                    closeEntry(entry.id, in: workspaceID, processAliveOverride: processAlive)
                }
                return true
            }
        }

        for (workspaceID, panel) in quickTerminalPanels {
            if let panelSurfaceView = panel.surfaceView,
               panelSurfaceView === surfaceView {
                closeQuickTerminal(for: workspaceID)
                return true
            }
        }

        return false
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

    @objc func splitActivePaneVertical(_ sender: Any?) {
        guard let workspace, let entryID = workspace.activeEntryID else { return }
        splitActivePane(axis: .vertical, in: workspace.id, entryID: entryID)
    }

    @objc func splitActivePaneHorizontal(_ sender: Any?) {
        guard let workspace, let entryID = workspace.activeEntryID else { return }
        splitActivePane(axis: .horizontal, in: workspace.id, entryID: entryID)
    }

    @objc func closeActivePane(_ sender: Any?) {
        closeActivePaneIfSplit()
    }

    @objc func focusNextPane(_ sender: Any?) {
        focusNextPaneInActiveEntry(forward: true)
    }

    @objc func focusPreviousPane(_ sender: Any?) {
        focusNextPaneInActiveEntry(forward: false)
    }

    @objc func toggleQuickTerminal(_ sender: Any?) {
        guard let workspace else { return }
        let willOpen = !workspace.quickTerminal.isOpen
        store.update(workspace.id) { ws in
            ws.quickTerminal.isOpen = willOpen
        }

        if willOpen {
            let panel = ensureQuickTerminalPanel(for: workspace.id)
            _ = panel.ensureSurface()
            DispatchQueue.main.async { [weak self] in
                self?.quickTerminalPanels[workspace.id]?.focusSurface()
            }
        } else {
            // Panel closes — hand focus back to the workspace's active pane
            // (which never lost activeEntryID while the quick terminal was
            // focused, because QuickTerminalPanel isn't in the entry walk).
            restoreFocusToActiveEntry(in: workspace.id)
        }
    }

    @objc func toggleFileNavigatorSidebar(_ sender: Any?) {
        setFileNavigatorVisible(!isFileNavigatorVisible, animated: true)
    }

    @objc func showFileNavigatorFiles(_ sender: Any?) {
        fileNavigatorSidebar.showFiles()
        setFileNavigatorVisible(true, animated: true)
    }

    @objc func showFileNavigatorInteractions(_ sender: Any?) {
        fileNavigatorSidebar.showInteractions()
        setFileNavigatorVisible(true, animated: true)
    }

    @objc func toggleWorkNotesSidebar(_ sender: Any?) {
        setWorkNotesVisible(!isWorkNotesVisible, animated: true)
    }

    @objc func toggleGitReviewScreen(_ sender: Any?) {
        if gitReviewScreen != nil {
            exitGitReviewScreen()
        } else {
            enterGitReviewScreen()
        }
    }

    @objc func toggleGitBranchReviewScreen(_ sender: Any?) {
        if gitReviewScreen?.isBranchReviewScreen == true {
            exitGitReviewScreen()
        } else {
            enterGitBranchReviewScreen()
        }
    }

    /// Called from the surface-close notification handler when the quick
    /// terminal's process exits (e.g. `exit`). Closes the panel and clears
    /// its surface so the next open spawns a fresh process.
    func closeQuickTerminal() {
        guard let workspaceID = store.activeWorkspaceID else { return }
        closeQuickTerminal(for: workspaceID)
    }

    func closeQuickTerminal(for workspaceID: Workspace.ID) {
        store.update(workspaceID) { ws in
            ws.quickTerminal.isOpen = false
        }
        quickTerminalPanels[workspaceID]?.tearDownSurface()
        restoreFocusToActiveEntry(in: workspaceID)
    }

    // MARK: - Workspace operations

    private func activateWorkspace(_ workspaceID: Workspace.ID) {
        guard store.activeWorkspaceID != workspaceID else {
            showActiveWorkspaceIfNeeded()
            return
        }
        store.setActiveWorkspace(workspaceID)
    }

    private func moveWorkspaceFocus(by delta: Int) {
        guard !store.workspaces.isEmpty else { return }
        let currentIndex = store.activeWorkspaceID.flatMap { id in
            store.workspaces.firstIndex(where: { $0.id == id })
        } ?? 0
        let newIndex = (currentIndex + delta + store.workspaces.count) % store.workspaces.count
        activateWorkspace(store.workspaces[newIndex].id)
    }

    private func presentWorkspaceEditor(for workspaceID: Workspace.ID, anchor: NSView) {
        guard store.workspace(with: workspaceID) != nil else { return }
        let controller = WorkspaceEditorPopoverController(
            workspaceID: workspaceID,
            store: store,
            window: window
        )
        let popover = NSPopover()
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    private func closeWorkspace(_ workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID) else { return }
        if workspaceHasRunningProcess(workspaceID), !AppPreferences.shared.skipCloseConfirmation {
            confirmCloseWorkspace(workspace)
            return
        }
        performCloseWorkspace(workspaceID)
    }

    private func performCloseWorkspace(_ workspaceID: Workspace.ID) {
        let workspaces = store.workspaces
        let fallbackWorkspaceID: Workspace.ID? = {
            guard let removedIndex = workspaces.firstIndex(where: { $0.id == workspaceID }) else {
                return workspaces.first?.id
            }
            let remaining = workspaces.enumerated().filter { $0.element.id != workspaceID }
            guard !remaining.isEmpty else { return nil }
            return remaining[min(removedIndex, remaining.count - 1)].element.id
        }()

        destroyWorkspaceState(workspaceID)
        store.removeWorkspace(workspaceID)

        if let fallbackWorkspaceID,
           store.workspaces.contains(where: { $0.id == fallbackWorkspaceID }) {
            store.setActiveWorkspace(fallbackWorkspaceID)
        }
    }

    private func confirmCloseWorkspace(_ workspace: Workspace) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Close workspace?"
        alert.informativeText = "This workspace still has running terminal processes. Closing it may terminate those processes."
        alert.addButton(withTitle: "Close Workspace")
        alert.addButton(withTitle: "Cancel")

        if let window {
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated {
                    self?.performCloseWorkspace(workspace.id)
                }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            performCloseWorkspace(workspace.id)
        }
    }

    private func openFolderForActiveWorkspace() {
        guard workspace?.id != nil else { return }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose Folder"

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                self?.rootActiveWorkspace(at: url)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    private func promptForFolderAndCreateWorkspace() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose Folder"

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                self?.createWorkspace(rootedAt: url)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    private func createWorkspace(rootedAt url: URL) {
        RecentFolders.shared.record(url)
        let title = url.lastPathComponent.isEmpty ? nextWorkspaceTitle() : url.lastPathComponent
        let initialEntry = preferredFolderWorkspaceInitialEntry(rootedAt: url)
        var workspace = Workspace(
            title: title,
            rootFolder: url,
            accentColor: .preset(store.workspaces.count),
            entries: [initialEntry],
            activeEntryID: initialEntry.id,
            activePaneID: initialEntry.splitTree.firstPaneID
        )
        workspace.quickTerminal.height = AppPreferences.shared.quickTerminalDefaultHeight
        store.addWorkspace(workspace, activate: true)
        refreshRecentFolders()
    }

    func rootActiveWorkspace(at url: URL) {
        guard let workspaceID = workspace?.id else { return }
        RecentFolders.shared.record(url)

        let initialEntry = store.workspace(with: workspaceID)?.entries.isEmpty == true
            ? preferredFolderWorkspaceInitialEntry(rootedAt: url)
            : nil

        store.update(workspaceID) { workspace in
            workspace.rootFolder = url
            workspace.title = url.lastPathComponent.isEmpty ? workspace.title : url.lastPathComponent
            if let initialEntry {
                workspace.entries = [initialEntry]
                workspace.activeEntryID = initialEntry.id
                workspace.activePaneID = initialEntry.splitTree.firstPaneID
            }
        }

        if initialEntry != nil, let updatedWorkspace = store.workspace(with: workspaceID) {
            materializeExistingEntries(for: updatedWorkspace)
            syncWorkspacePresentation(for: workspaceID)
        }

        refreshRecentFolders()
        refreshEditorWorkspaceRoots(for: workspaceID)
    }

    private func preferredFolderWorkspaceInitialEntry(rootedAt url: URL) -> WorkspaceEntry {
        var entry: WorkspaceEntry
        switch AppPreferences.shared.folderWorkspaceInitialCard {
        case .terminal:
            entry = .terminal()
            entry.width = AppPreferences.shared.entryDefaultWidth
        case .fileList:
            entry = .fileList(url: url)
            entry.width = AppPreferences.shared.entryDefaultWidth
        case .codingAgent:
            if let client = ACPClientStore.shared.preferredClient {
                ACPClientStore.shared.selectClient(id: client.id)
                entry = .codingAgent(configuration: ACPAgentEntryConfiguration(client: client))
                entry.width = max(AppPreferences.shared.entryDefaultWidth, 760)
            } else {
                entry = .terminal()
                entry.width = AppPreferences.shared.entryDefaultWidth
                DispatchQueue.main.async {
                    SettingsWindowController.shared.present(tab: .agents)
                }
            }
        }
        return entry
    }

    private func refreshRecentFolders() {
        let urls = RecentFolders.shared.urls
        for emptyStateView in emptyStateViews.values {
            emptyStateView.updateRecents(urls)
        }
        noWorkspacesView.updateRecents(urls)
    }

    // MARK: - Entry operations

    enum InsertPosition {
        case afterActive
        case atEnd
    }

    private func materializeExistingEntries(for workspace: Workspace) {
        guard runtime.isReady, !workspace.entries.isEmpty else { return }
        _ = ensureStripView(for: workspace.id)
        rebuildEntries(for: workspace)
    }

    private func showNewCardPicker(position: InsertPosition) {
        guard workspace != nil else { return }
        let picker = NewCardPickerView(position: position)
        picker.onDismiss = { [weak self] in
            self?.overlayHost.dismiss()
        }
        picker.onSelect = { [weak self] kind in
            guard let self else { return }
            self.overlayHost.dismiss()
            DispatchQueue.main.async { [weak self] in
                self?.createNewCard(kind, position: position)
            }
        }

        overlayHost.onDismiss = nil
        overlayHost.present(picker, width: NewCardPickerView.contentWidth, height: NewCardPickerView.contentHeight)
        overlayHost.window?.makeFirstResponder(picker)
    }

    private func showNewCardMenu(anchor: NSView) {
        guard workspace != nil else {
            NSSound.beep()
            return
        }

        let menu = NSMenu(title: "New Card")
        menu.autoenablesItems = false

        for kind in NewCardKind.allCases {
            let item = NSMenuItem(
                title: kind.title,
                action: #selector(handleNewCardMenuItem(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = kind
            item.isEnabled = true
            if let image = NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: kind.title) {
                image.isTemplate = true
                item.image = image
            }
            menu.addItem(item)
        }

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: anchor)
    }

    @objc private func handleNewCardMenuItem(_ sender: Any?) {
        guard let item = sender as? NSMenuItem,
              let kind = item.representedObject as? NewCardKind else {
            return
        }
        createNewCard(kind, position: .afterActive)
    }

    private func showFileContextMenu(for url: URL, baseDirectory: URL, in view: NSView, at point: NSPoint) {
        let payload = FileContextMenuPayload(
            url: url.standardizedFileURL,
            baseDirectory: baseDirectory.standardizedFileURL
        )
        let menu = NSMenu()
        menu.autoenablesItems = false

        let openEditorItem = NSMenuItem(title: "Open in Editor", action: #selector(openFileContextItemInEditor(_:)), keyEquivalent: "")
        openEditorItem.target = self
        openEditorItem.representedObject = payload
        menu.addItem(openEditorItem)

        let openTerminalItem = NSMenuItem(title: "Open in Terminal", action: #selector(openFileContextItemInTerminal(_:)), keyEquivalent: "")
        openTerminalItem.target = self
        openTerminalItem.representedObject = payload
        menu.addItem(openTerminalItem)

        let finderItem = NSMenuItem(title: "Show in Finder", action: #selector(showFileContextItemInFinder(_:)), keyEquivalent: "")
        finderItem.target = self
        finderItem.representedObject = payload
        menu.addItem(finderItem)

        menu.addItem(NSMenuItem.separator())

        let deleteItem = NSMenuItem(title: "Delete", action: #selector(deleteFileContextItem(_:)), keyEquivalent: "")
        deleteItem.target = self
        deleteItem.representedObject = payload
        menu.addItem(deleteItem)

        let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(duplicateFileContextItem(_:)), keyEquivalent: "")
        duplicateItem.target = self
        duplicateItem.representedObject = payload
        menu.addItem(duplicateItem)

        let renameItem = NSMenuItem(title: "Rename", action: #selector(renameFileContextItem(_:)), keyEquivalent: "")
        renameItem.target = self
        renameItem.representedObject = payload
        menu.addItem(renameItem)

        let exists = FileManager.default.fileExists(atPath: payload.url.path)
        for item in menu.items where item.action != nil {
            item.isEnabled = exists
        }

        menu.popUp(positioning: openEditorItem, at: point, in: view)
    }

    @objc private func openFileContextItemInEditor(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? FileContextMenuPayload else { return }
        _ = insertNewEditorEntry(url: payload.url)
    }

    @objc private func openFileContextItemInTerminal(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? FileContextMenuPayload else { return }
        let context = terminalInsertionContext(for: payload.url, preferredBaseDirectory: payload.baseDirectory)
        var configuration = GhosttySurfaceConfiguration()
        configuration.workingDirectory = context.workingDirectory.path
        configuration.initialInput = Self.shellQuotedPath(context.relativePath) + " "
        insertNewTerminalEntry(position: .afterActive, inheritedConfiguration: configuration)
    }

    @objc private func showFileContextItemInFinder(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? FileContextMenuPayload else { return }
        NSWorkspace.shared.activateFileViewerSelecting([payload.url])
    }

    @objc private func deleteFileContextItem(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? FileContextMenuPayload else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete \"\(payload.url.lastPathComponent)\"?"
        alert.informativeText = "This moves the item to the Trash."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        let delete: () -> Void = { [weak self] in
            self?.performFileOperation(errorTitle: "Could not delete item") {
                var trashedURL: NSURL?
                try FileManager.default.trashItem(at: payload.url, resultingItemURL: &trashedURL)
            }
        }

        if let window {
            alert.beginSheetModal(for: window) { response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated { delete() }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            delete()
        }
    }

    @objc private func duplicateFileContextItem(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? FileContextMenuPayload else { return }
        promptForFileName(
            title: "Duplicate",
            message: "Enter a name for the duplicate.",
            defaultName: Self.defaultDuplicateName(for: payload.url),
            confirmTitle: "Duplicate"
        ) { [weak self] newName in
            guard let self,
                  let targetURL = self.validatedSiblingURL(named: newName, nextTo: payload.url) else {
                return
            }
            self.performFileOperation(errorTitle: "Could not duplicate item") {
                try FileManager.default.copyItem(at: payload.url, to: targetURL)
            }
        }
    }

    @objc private func renameFileContextItem(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? FileContextMenuPayload else { return }
        promptForFileName(
            title: "Rename",
            message: "Enter a new name.",
            defaultName: payload.url.lastPathComponent,
            confirmTitle: "Rename"
        ) { [weak self] newName in
            guard let self,
                  let targetURL = self.validatedSiblingURL(named: newName, nextTo: payload.url) else {
                return
            }
            guard targetURL.standardizedFileURL != payload.url.standardizedFileURL else { return }
            self.performFileOperation(errorTitle: "Could not rename item") {
                try FileManager.default.moveItem(at: payload.url, to: targetURL)
            }
        }
    }

    private func terminalInsertionContext(
        for url: URL,
        preferredBaseDirectory: URL
    ) -> (workingDirectory: URL, relativePath: String) {
        if let rootFolder = workspace?.rootFolder?.standardizedFileURL,
           let relativePath = Self.relativePath(for: url, under: rootFolder) {
            return (rootFolder, relativePath)
        }

        if let relativePath = Self.relativePath(for: url, under: preferredBaseDirectory) {
            return (preferredBaseDirectory, relativePath)
        }

        return (url.deletingLastPathComponent().standardizedFileURL, url.lastPathComponent)
    }

    private static func relativePath(for url: URL, under baseURL: URL) -> String? {
        let path = url.standardizedFileURL.path
        let basePath = baseURL.standardizedFileURL.path
        if path == basePath { return "." }
        if basePath == "/" {
            return path.hasPrefix("/") ? String(path.dropFirst()) : path
        }
        guard path.hasPrefix(basePath + "/") else { return nil }
        return String(path.dropFirst(basePath.count + 1))
    }

    private static func shellQuotedPath(_ path: String) -> String {
        let safeCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-")
        if path.unicodeScalars.allSatisfy({ safeCharacters.contains($0) }) {
            return path
        }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func defaultDuplicateName(for url: URL) -> String {
        let fileManager = FileManager.default
        let parentURL = url.deletingLastPathComponent()
        let isDirectory = ((try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false)
        let originalName = url.lastPathComponent.isEmpty ? "Untitled" : url.lastPathComponent
        let stem: String
        let pathExtension: String

        if isDirectory || url.pathExtension.isEmpty {
            stem = originalName
            pathExtension = ""
        } else {
            stem = url.deletingPathExtension().lastPathComponent
            pathExtension = url.pathExtension
        }

        func candidateName(suffix: String) -> String {
            pathExtension.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(pathExtension)"
        }

        var candidate = candidateName(suffix: "copy")
        var counter = 2
        while fileManager.fileExists(atPath: parentURL.appendingPathComponent(candidate).path) {
            candidate = candidateName(suffix: "copy \(counter)")
            counter += 1
        }
        return candidate
    }

    private func validatedSiblingURL(named rawName: String, nextTo url: URL) -> URL? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
            presentFileOperationMessage(title: "Invalid name", message: "Enter a filename without path separators.")
            return nil
        }

        let targetURL = url.deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL
        guard !FileManager.default.fileExists(atPath: targetURL.path) else {
            presentFileOperationMessage(title: "Name already exists", message: "An item named \"\(name)\" already exists in this folder.")
            return nil
        }
        return targetURL
    }

    private func promptForFileName(
        title: String,
        message: String,
        defaultName: String,
        confirmTitle: String,
        completion: @escaping (String) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        input.stringValue = defaultName
        alert.accessoryView = input

        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            completion(input.stringValue)
        }

        if let window {
            alert.beginSheetModal(for: window) { response in
                MainActor.assumeIsolated {
                    handleResponse(response)
                }
            }
        } else {
            handleResponse(alert.runModal())
        }
    }

    private func performFileOperation(errorTitle: String, operation: () throws -> Void) {
        do {
            try operation()
            refreshFileBrowsers()
        } catch {
            presentFileOperationError(error, title: errorTitle)
        }
    }

    private func refreshFileBrowsers() {
        fileNavigatorSidebar.reloadFiles()
        for contentsByPane in paneContentsByWorkspace.values {
            for content in contentsByPane.values {
                (content as? FileListContent)?.reload()
            }
        }
        refreshStatusBar()
    }

    private func presentFileOperationError(_ error: Error, title: String) {
        presentFileOperationMessage(title: title, message: error.localizedDescription)
    }

    private func presentFileOperationMessage(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func createNewCard(_ kind: NewCardKind, position: InsertPosition) {
        switch kind {
        case .terminal:
            insertNewTerminalEntry(position: position)
        case .editor:
            promptForEditorFile(position: position)
        case .webView:
            insertNewWebViewEntry(url: nil, position: position)
        case .image:
            insertNewImageEntry(url: nil, position: position)
        case .fileList:
            guard let workspaceID = workspace?.id else { return }
            insertNewFileListEntry(url: workspaceWorkingDirectory(for: workspaceID), position: position)
        case .gitDiff:
            if let rootFolder = workspace?.rootFolder {
                resolveGitRepositoryAndInsert(from: rootFolder, position: position)
            } else {
                promptForGitRepositoryFolder(position: position)
            }
        case .codingAgent:
            guard let client = ACPClientStore.shared.preferredClient else {
                SettingsWindowController.shared.present(tab: .agents)
                return
            }
            ACPClientStore.shared.selectClient(id: client.id)
            insertNewCodingAgentEntry(client: client, position: position)
        }
    }

    @discardableResult
    func insertNewWebViewEntry(url: URL?, position: InsertPosition = .afterActive) -> WorkspaceEntry.ID? {
        guard let workspace else { return nil }
        let workspaceID = workspace.id
        var newEntry: WorkspaceEntry = url.map { WorkspaceEntry.webView(url: $0) } ?? .blankWebView()
        newEntry.width = AppPreferences.shared.entryDefaultWidth
        let focusAddressBar = url == nil

        materializeExistingEntries(for: workspace)

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
        }

        let paneID = newEntry.splitTree.firstPaneID
        let content = makeWebViewContent(url: url, title: newEntry.title, workspaceID: workspaceID, entryID: newEntry.id, paneID: paneID)
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
            if focusAddressBar {
                (self?.paneContentsByWorkspace[workspaceID]?[paneID] as? WebViewContent)?.focusAddressBar()
            }
        }
        return newEntry.id
    }

    func insertNewImageEntry(url: URL?, position: InsertPosition = .afterActive) {
        guard let workspace else { return }
        let workspaceID = workspace.id
        var newEntry = WorkspaceEntry.image(url: url)
        newEntry.width = AppPreferences.shared.entryDefaultWidth

        materializeExistingEntries(for: workspace)

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
            if let url {
                Self.recordRecentDocument(url, in: &workspace)
            }
        }

        let paneID = newEntry.splitTree.firstPaneID
        let recents = store.workspace(with: workspaceID)?.recentDocumentURLs ?? []
        let content = makeImageContent(url: url, recentURLs: recents, workspaceID: workspaceID, entryID: newEntry.id)
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
        }
    }

    func insertNewFileListEntry(url: URL, position: InsertPosition = .afterActive) {
        guard let workspace else { return }
        let workspaceID = workspace.id
        var newEntry = WorkspaceEntry.fileList(url: url)
        newEntry.width = AppPreferences.shared.entryDefaultWidth

        materializeExistingEntries(for: workspace)

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
        }

        let paneID = newEntry.splitTree.firstPaneID
        let content = makeFileListContent(url: url, workspaceID: workspaceID, entryID: newEntry.id)
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
        }
    }

    @discardableResult
    func insertNewEditorEntry(
        url: URL,
        position: InsertPosition = .afterActive,
        lspMode: EditorLspAttachmentMode = .createIfNeeded
    ) -> WorkspaceEntry.ID? {
        guard let workspace else { return nil }

        let standardizedURL = url.standardizedFileURL
        if ((try? standardizedURL.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false) {
            insertNewFileListEntry(url: standardizedURL, position: position)
            return nil
        }

        let workspaceID = workspace.id
        var newEntry = WorkspaceEntry.editor(url: standardizedURL)
        newEntry.width = max(AppPreferences.shared.entryDefaultWidth, 820)

        materializeExistingEntries(for: workspace)

        let content: EditorContent
        do {
            content = try makeEditorContent(
                url: standardizedURL,
                workspaceID: workspaceID,
                entryID: newEntry.id,
                lspMode: lspMode
            )
        } catch {
            presentEditorOpenError(error, url: standardizedURL)
            return nil
        }

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
            Self.recordRecentDocument(standardizedURL, in: &workspace)
        }

        let paneID = newEntry.splitTree.firstPaneID
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
        }

        return newEntry.id
    }

    @discardableResult
    private func openEditorEntry(
        url: URL,
        position: InsertPosition = .afterActive,
        lspMode: EditorLspAttachmentMode = .createIfNeeded
    ) -> WorkspaceEntry.ID? {
        guard let workspace else { return nil }
        let standardizedURL = url.standardizedFileURL
        if let existing = existingEditorContent(for: standardizedURL, in: workspace.id) {
            activateEntry(existing.entryID, paneID: existing.paneID, in: workspace.id, scroll: true)
            return existing.entryID
        }
        return insertNewEditorEntry(url: standardizedURL, position: position, lspMode: lspMode)
    }

    func insertNewGitDiffEntry(repositoryURL: URL, position: InsertPosition = .afterActive) {
        guard let workspace else { return }
        let workspaceID = workspace.id
        var newEntry = WorkspaceEntry.gitDiff(repositoryURL: repositoryURL)
        newEntry.width = max(AppPreferences.shared.entryDefaultWidth, 900)

        materializeExistingEntries(for: workspace)

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
        }

        let paneID = newEntry.splitTree.firstPaneID
        let content = makeGitDiffContent(repositoryURL: repositoryURL, workspaceID: workspaceID, entryID: newEntry.id)
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
        }
    }

    func insertNewCodingAgentEntry(
        client: ACPClientConfiguration,
        position: InsertPosition = .afterActive,
        sessionID: String? = nil
    ) {
        guard let workspace else { return }
        ACPClientStore.shared.selectClient(id: client.id)
        let workspaceID = workspace.id
        let configuration = ACPAgentEntryConfiguration(client: client, sessionID: sessionID)
        var newEntry = WorkspaceEntry.codingAgent(configuration: configuration)
        newEntry.width = max(AppPreferences.shared.entryDefaultWidth, 760)

        materializeExistingEntries(for: workspace)

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
        }

        let paneID = newEntry.splitTree.firstPaneID
        let content = makeCodingAgentContent(configuration: configuration, workspaceID: workspaceID, entryID: newEntry.id)
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)
        refreshRunningIndicator(entryID: newEntry.id, in: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
        }
    }

    private func resolveGitRepositoryAndInsert(from url: URL, position: InsertPosition) {
        Task {
            do {
                let repositoryURL = try await GitRepository.discover(from: url)
                await MainActor.run {
                    self.insertNewGitDiffEntry(repositoryURL: repositoryURL, position: position)
                }
            } catch {
                await MainActor.run {
                    self.promptForGitRepositoryFolder(position: position)
                }
            }
        }
    }

    private func promptForGitRepositoryFolder(position: InsertPosition) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Git Diff"
        panel.message = "Choose a folder inside a Git repository."

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                self?.resolveGitRepositoryAndInsert(from: url, position: position)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    private func promptForEditorFile(position: InsertPosition) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Editor"
        panel.message = "Choose a file to edit."

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                _ = self?.insertNewEditorEntry(url: url, position: position)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    private func promptForImageFile(entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Image / PDF"
        panel.allowedContentTypes = [.image, .pdf]

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                self?.handleImageDocumentSelected(url, entryID: entryID, in: workspaceID)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    func insertNewTerminalEntry(position: InsertPosition, inheritedConfiguration: GhosttySurfaceConfiguration? = nil) {
        guard let workspace else { return }
        guard runtime.isReady else { return }

        let workspaceID = workspace.id
        var configuration = inheritedConfiguration ?? GhosttySurfaceConfiguration()
        if inheritedConfiguration == nil, let rootFolder = workspace.rootFolder {
            configuration.workingDirectory = rootFolder.path
        }

        var newEntry = WorkspaceEntry.terminal()
        newEntry.width = AppPreferences.shared.entryDefaultWidth

        materializeExistingEntries(for: workspace)

        let insertIndex: Int
        switch position {
        case .afterActive:
            if let activeEntryID = workspace.activeEntryID,
               let index = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) {
                insertIndex = index + 1
            } else {
                insertIndex = workspace.entries.count
            }
        case .atEnd:
            insertIndex = workspace.entries.count
        }

        store.update(workspaceID) { workspace in
            workspace.entries.insert(newEntry, at: insertIndex)
            workspace.activeEntryID = newEntry.id
        }

        let paneID = newEntry.splitTree.firstPaneID
        let content = makeTerminalContent(configuration: configuration, workspaceID: workspaceID, paneID: paneID, entryID: newEntry.id)
        setPaneContent(content, paneID: paneID, in: workspaceID)

        let container = makeContainerView(for: newEntry, workspaceID: workspaceID)
        setContainer(container, for: newEntry.id, in: workspaceID)
        container.setTree(newEntry.splitTree)
        ensureStripView(for: workspaceID).stripContent.addContainer(container, at: insertIndex)

        store.update(workspaceID) { workspace in
            workspace.activePaneID = paneID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)
        refreshRunningIndicator(entryID: newEntry.id, in: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(newEntry.id, paneID: paneID, in: workspaceID, scroll: true)
        }
    }

    func closeEntry(_ entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID, processAliveOverride: Bool? = nil) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else {
            return
        }

        let paneIDs = entry.splitTree.allPaneIDs()
        let shouldConfirmClose = processAliveOverride ?? paneIDs.contains { paneID in
            paneContentsByWorkspace[workspaceID]?[paneID]?.isProcessAlive == true
        }

        if shouldConfirmClose, !AppPreferences.shared.skipCloseConfirmation {
            confirmCloseEntry(entryID, in: workspaceID)
            return
        }

        performCloseEntry(entryID, in: workspaceID, entry: entry)
    }

    private func performCloseEntry(_ entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID, entry: WorkspaceEntry) {
        let paneIDs = entry.splitTree.allPaneIDs()
        for paneID in paneIDs {
            removePaneContent(paneID, in: workspaceID)?.willClose()
        }

        if let container = removeContainer(for: entryID, in: workspaceID) {
            stripViews[workspaceID]?.stripContent.removeContainer(container)
        }

        if let historyWindow = historyWindows.removeValue(forKey: entryID) {
            historyWindow.close()
        }

        var fallbackEntryID: WorkspaceEntry.ID?
        let removedPaneIDs = Set(paneIDs)
        store.update(workspaceID) { workspace in
            let removedIndex = workspace.entries.firstIndex(where: { $0.id == entryID })
            workspace.entries.removeAll(where: { $0.id == entryID })
            workspace.paneHistories.removeAll { removedPaneIDs.contains($0.paneID) }

            if workspace.activeEntryID == entryID {
                if let removedIndex, !workspace.entries.isEmpty {
                    let nextIndex = min(removedIndex, workspace.entries.count - 1)
                    workspace.activeEntryID = workspace.entries[nextIndex].id
                } else {
                    workspace.activeEntryID = workspace.entries.first?.id
                }
            }

            fallbackEntryID = workspace.activeEntryID
        }

        refreshIndices(in: workspaceID)
        syncWorkspacePresentation(for: workspaceID)

        if let fallbackEntryID {
            activateEntry(fallbackEntryID, paneID: nil, in: workspaceID, scroll: true)
        } else {
            updateWindowTitleForActiveEntry()
        }
    }

    private func confirmCloseEntry(_ entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else {
            return
        }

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
                    self?.performCloseEntry(entryID, in: workspaceID, entry: entry)
                }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            performCloseEntry(entryID, in: workspaceID, entry: entry)
        }
    }

    private func moveFocus(by delta: Int) {
        guard let workspace, !workspace.entries.isEmpty else { return }

        let currentIndex = workspace.activeEntryID.flatMap { activeEntryID in
            workspace.entries.firstIndex(where: { $0.id == activeEntryID })
        } ?? 0
        let newIndex = (currentIndex + delta + workspace.entries.count) % workspace.entries.count
        activateEntry(workspace.entries[newIndex].id, paneID: nil, in: workspace.id, scroll: true)
    }

    private func moveActiveEntry(by delta: Int) {
        guard let workspace,
              workspace.entries.count > 1,
              let activeEntryID = workspace.activeEntryID,
              let currentIndex = workspace.entries.firstIndex(where: { $0.id == activeEntryID }) else {
            return
        }

        let newIndex = min(max(0, currentIndex + delta), workspace.entries.count - 1)
        guard newIndex != currentIndex else { return }

        store.update(workspace.id) { workspace in
            let movedEntry = workspace.entries.remove(at: currentIndex)
            workspace.entries.insert(movedEntry, at: newIndex)
        }

        stripViews[workspace.id]?.stripContent.moveContainer(from: currentIndex, to: newIndex)
        refreshIndices(in: workspace.id)
        activateEntry(activeEntryID, paneID: nil, in: workspace.id, scroll: true)
    }

    private func moveEntry(
        _ entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID,
        to targetIndexAfterRemoving: Int,
        animated: Bool = false
    ) {
        guard let workspace = store.workspace(with: workspaceID),
              workspace.entries.count > 1,
              let currentIndex = workspace.entries.firstIndex(where: { $0.id == entryID }) else {
            return
        }

        let targetIndex = min(max(0, targetIndexAfterRemoving), workspace.entries.count - 1)
        guard targetIndex != currentIndex else {
            activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
            return
        }

        store.update(workspaceID) { workspace in
            let movedEntry = workspace.entries.remove(at: currentIndex)
            workspace.entries.insert(movedEntry, at: targetIndex)
        }

        stripViews[workspaceID]?.stripContent.moveContainer(from: currentIndex, to: targetIndex, animated: animated)
        refreshIndices(in: workspaceID)
        activateEntry(entryID, paneID: nil, in: workspaceID, scroll: true)
    }

    // MARK: - Activation

    private enum EntryActivationFocusBehavior {
        case automatic
        case primaryInput
    }

    private func activateEntry(
        _ entryID: WorkspaceEntry.ID,
        paneID desiredPaneID: PaneID?,
        in workspaceID: Workspace.ID,
        scroll: Bool,
        focusBehavior: EntryActivationFocusBehavior = .automatic
    ) {
        if store.activeWorkspaceID != workspaceID {
            store.setActiveWorkspace(workspaceID)
        }

        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else {
            return
        }

        let resolvedPaneID: PaneID = {
            if let desiredPaneID, entry.splitTree.contains(desiredPaneID) { return desiredPaneID }
            if let currentActive = workspace.activePaneID, entry.splitTree.contains(currentActive) {
                return currentActive
            }
            return entry.splitTree.firstPaneID
        }()

        if store.workspace(with: workspaceID)?.activeEntryID != entryID || store.workspace(with: workspaceID)?.activePaneID != resolvedPaneID {
            store.update(workspaceID) { workspace in
                workspace.activeEntryID = entryID
                workspace.activePaneID = resolvedPaneID
            }
        }

        updateContainerActivation(in: workspaceID)

        if let content = paneContentsByWorkspace[workspaceID]?[resolvedPaneID] {
            if focusBehavior == .primaryInput {
                content.makeFirstResponder()
            } else if !firstResponderIsWithin(content.view) {
                content.makeFirstResponder()
            }
        }
        syncVimTargetForActiveCard()

        if scroll {
            stripViews[workspaceID]?.scrollEntryIntoView(entryID, animated: true)
        }

        updateWindowTitleForActiveEntry()
        refreshStatusBar()
        AgentAttentionCenter.shared.clearAttention(
            workspaceID: workspaceID,
            entryID: entryID,
            paneID: resolvedPaneID
        )
    }

    private func firstResponderIsWithin(_ rootView: NSView) -> Bool {
        var current = window?.firstResponder as? NSView
        while let view = current {
            if view === rootView { return true }
            current = view.superview
        }
        return false
    }

    /// Called from `WorkspaceWindow.sendEvent` for key and modifier events.
    /// Returns true when the event has been handled so the window suppresses
    /// normal dispatch.
    private func interceptWindowKey(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            return interceptShortcutOverviewModifier(event)
        }
        if event.type == .keyUp {
            return false
        }

        guard event.type == .keyDown else { return false }
        if shortcutOverview.isPresentingHeld {
            shortcutOverview.dismissIfHeld()
            return false
        }
        if event.modifierFlags.intersection([.command]).contains(.command) {
            cancelShortcutOverviewHold(suppressUntilRelease: true)
        }

        if commandComposer.interceptKeyDown(event) {
            return true
        }
        if overlayHost.isPresenting {
            return interceptOverlayKey(event)
        }
        if let gitReviewScreen, gitReviewScreen.handleWindowKeyDown(event) {
            return true
        }
        return interceptVimKey(event)
    }

    private func interceptShortcutOverviewModifier(_ event: NSEvent) -> Bool {
        shortcutOverviewCommandHoldActive = false
        shortcutOverviewHoldSuppressedUntilRelease = false
        shortcutOverviewHoldWorkItem?.cancel()
        shortcutOverviewHoldWorkItem = nil
        if shortcutOverview.isPresentingHeld {
            shortcutOverview.dismissIfHeld()
            return true
        }
        return false
    }

    private func scheduleShortcutOverviewHoldIfNeeded() {
        guard !shortcutOverviewHoldSuppressedUntilRelease,
              shortcutOverviewHoldWorkItem == nil,
              !overlayHost.isPresenting else {
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self,
                      self.shortcutOverviewCommandHoldActive,
                      !self.shortcutOverviewHoldSuppressedUntilRelease,
                      !self.overlayHost.isPresenting else {
                    return
                }
                self.shortcutOverviewHoldWorkItem = nil
                self.showShortcutOverview(presentation: .held)
            }
        }
        shortcutOverviewHoldWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.shortcutOverviewHoldDelay,
            execute: work
        )
    }

    private func interceptOverlayKey(_ event: NSEvent) -> Bool {
        guard overlayHost.isPresenting else { return false }
        if event.keyCode == 0x35 { // Escape
            overlayHost.dismiss()
            return true
        }
        return false
    }

    private func interceptVimKey(_ event: NSEvent) -> Bool {
        if let fieldEditor = window?.firstResponder as? NSTextView, fieldEditor.isFieldEditor {
            return false
        }

        if let acpContent = activePaneContent() as? ACPAgentContent,
           acpContent.containsResponder(window?.firstResponder) {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return false
        }

        if workNotesSidebar.containsResponder(window?.firstResponder) {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return false
        }

        guard AppPreferences.shared.vimBindingsEnabled else {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return false
        }
        guard let target = activeVimTarget() else {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return false
        }
        guard let key = vimKeyStroke(for: event) else { return false }

        let targetID = ObjectIdentifier(target)
        if activeVimTargetID != targetID {
            activeVimTargetID = targetID
            visibleVimHelpEntryID = nil
            _ = vimEngine.reset(to: .insert)
        }

        if vimEngine.mode != .insert, key == .character("?") {
            showShortcutOverview(presentation: .pinned)
            return true
        }

        let result = vimEngine.handle(key, target: target)
        updateVimModeIndicators()
        return result.disposition != .passedThrough
    }

    private func activeVimTarget() -> (any VimCommandHandling)? {
        guard let workspace else { return nil }
        let entryID = workspace.activeEntryID ?? workspace.entries.first?.id
        guard let entryID, let entry = workspace.entry(with: entryID) else { return nil }
        let paneID = workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil }
            ?? entry.splitTree.firstPaneID
        guard let content = paneContentsByWorkspace[workspace.id]?[paneID],
              !(content is TerminalContent) else {
            return nil
        }
        return content as? any VimCommandHandling
    }

    private func vimKeyStroke(for event: NSEvent) -> VimKeyStroke? {
        guard event.type == .keyDown else { return nil }
        let relevantModifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if relevantModifiers == [.control],
           event.charactersIgnoringModifiers == ";" || event.keyCode == 41 {
            return .modeToggle
        }
        if relevantModifiers == [.control] {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "d":
                return .pageDown
            case "u":
                return .pageUp
            default:
                break
            }
        }
        if relevantModifiers.contains(.command) || relevantModifiers.contains(.control) || relevantModifiers.contains(.option) {
            return nil
        }

        switch event.keyCode {
        case 36, 76:
            return .enter
        case 48:
            return .tab
        case 51:
            return .backspace
        case 53:
            return .escape
        case 115:
            return .home
        case 116:
            return .pageUp
        case 117:
            return .delete
        case 119:
            return .end
        case 121:
            return .pageDown
        case 123:
            return .leftArrow
        case 124:
            return .rightArrow
        case 125:
            return .downArrow
        case 126:
            return .upArrow
        default:
            break
        }

        guard let characters = event.characters, characters.count == 1, let character = characters.first else {
            return nil
        }
        guard !character.isNewline, character != "\t" else { return nil }
        return .character(character)
    }

    private func syncVimTargetForActiveCard() {
        guard AppPreferences.shared.vimBindingsEnabled,
              let target = activeVimTarget() else {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return
        }

        let targetID = ObjectIdentifier(target)
        if activeVimTargetID != targetID {
            activeVimTargetID = targetID
            visibleVimHelpEntryID = nil
            _ = vimEngine.reset(to: .insert, notifying: target)
        }
        updateVimModeIndicators()
    }

    private func updateVimModeIndicators() {
        let enabled = AppPreferences.shared.vimBindingsEnabled
        let activeWorkspaceID = store.activeWorkspaceID
        let activeEntryID = store.activeWorkspace?.activeEntryID
        if !enabled || vimEngine.mode == .insert {
            visibleVimHelpEntryID = nil
        }
        for workspace in store.workspaces {
            for entry in workspace.entries {
                guard let container = containersByWorkspace[workspace.id]?[entry.id] else { continue }
                let paneID = workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil }
                    ?? entry.splitTree.firstPaneID
                let content = paneContentsByWorkspace[workspace.id]?[paneID]
                if let editor = content as? EditorContent {
                    container.setVimModeIndicator(
                        isVisible: enabled && editor.showsHeaderVimModeControl,
                        mode: editor.headerVimMode
                    )
                    container.setVimShortcutHelp(isVisible: false, title: "", rows: [])
                    continue
                }
                let isVimCapable = content is any VimCommandHandling && !(content is TerminalContent)
                let isActive = workspace.id == activeWorkspaceID && entry.id == activeEntryID
                let mode: VimMode = isActive && vimEngine.mode != .insert ? .normal : .insert
                container.setVimModeIndicator(isVisible: enabled && isVimCapable, mode: mode)
                let shouldShowHelp = enabled && isVimCapable && isActive && mode == .normal && visibleVimHelpEntryID == entry.id
                let help = vimShortcutHelp(for: content)
                container.setVimShortcutHelp(
                    isVisible: shouldShowHelp,
                    title: help.title,
                    rows: help.rows
                )
            }
        }
    }

    private func toggleVimShortcutHelp() {
        guard let workspace,
              let entryID = workspace.activeEntryID ?? workspace.entries.first?.id else {
            return
        }
        visibleVimHelpEntryID = visibleVimHelpEntryID == entryID ? nil : entryID
        updateVimModeIndicators()
    }

    private func toggleVimMode(for entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        guard AppPreferences.shared.vimBindingsEnabled else { return }

        activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        if let editor = editorContent(for: entryID, in: workspaceID) {
            editor.toggleVimMode()
            updateVimModeIndicators()
            return
        }

        guard let target = activeVimTarget() else {
            updateVimModeIndicators()
            return
        }

        _ = vimEngine.handle(.modeToggle, target: target)
        updateVimModeIndicators()
    }

    private func showShortcutOverview(presentation: ShortcutOverviewPresentation) {
        visibleVimHelpEntryID = nil
        updateVimModeIndicators()
        shortcutOverview.show(
            snapshot: shortcutOverviewSnapshot(),
            in: overlayHost,
            presentation: presentation
        )
        setToolbarShortcutOverviewButton(active: true)
    }

    private func shortcutOverviewSnapshot() -> ShortcutOverviewSnapshot {
        let activeContext = activeShortcutOverviewContext()
        let activeTitle: String
        let activeSubtitle: String?

        if let activeContext {
            let entryTitle = String.sanitizedForAppKit(activeContext.entry.title, maxScalars: 80)
            activeTitle = "\(activeContext.entry.kind.shortcutOverviewTitle): \(entryTitle)"
            activeSubtitle = activeContext.subtitle
        } else {
            activeTitle = "No Active Card"
            activeSubtitle = nil
        }

        return ShortcutOverviewSnapshot(
            title: "Shortcuts",
            activeCardTitle: activeTitle,
            activeCardSubtitle: activeSubtitle,
            globalSections: shortcutOverviewGlobalSections(),
            activeCardSections: shortcutOverviewActiveCardSections(context: activeContext)
        )
    }

    private func activeShortcutOverviewContext() -> (entry: WorkspaceEntry, content: (any WorkspaceEntryContent)?, subtitle: String?)? {
        guard let workspace else { return nil }
        let entryID = workspace.activeEntryID ?? workspace.entries.first?.id
        guard let entryID, let entry = workspace.entry(with: entryID) else { return nil }
        let paneID = workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil }
            ?? entry.splitTree.firstPaneID
        let content = paneContentsByWorkspace[workspace.id]?[paneID]

        let subtitle: String?
        if let content,
           AppPreferences.shared.vimBindingsEnabled,
           content is any VimCommandHandling,
           !(content is TerminalContent) {
            subtitle = "\(vimModeLabel(vimEngine.mode)) Mode"
        } else {
            subtitle = nil
        }
        return (entry, content, subtitle)
    }

    private func shortcutOverviewGlobalSections() -> [ShortcutOverviewSection] {
        let manager = SharedShortcutManagerAccessor.shared
        let sectionOrder: [ShortcutMenuSection] = [.file, .edit, .navigate, .split, .view, .window, .help, .app]

        return sectionOrder.compactMap { section in
            let rows = ShortcutCommand.allCases
                .filter { $0.menuSection == section }
                .filter { !$0.isContentScoped }
                .filter { command in
                    guard let requiredIndex = command.workspaceShortcutIndex else { return true }
                    return requiredIndex < workspaceCount
                }
                .sorted { lhs, rhs in
                    let lhsOrder = lhs.menuPlacement?.order ?? Int.max
                    let rhsOrder = rhs.menuPlacement?.order ?? Int.max
                    if lhsOrder != rhsOrder { return lhsOrder < rhsOrder }
                    return lhs.title < rhs.title
                }
                .compactMap { shortcutOverviewRow(for: $0, using: manager) }
            guard !rows.isEmpty else { return nil }
            return ShortcutOverviewSection(title: section.shortcutOverviewTitle, rows: rows)
        }
    }

    private func shortcutOverviewActiveCardSections(
        context: (entry: WorkspaceEntry, content: (any WorkspaceEntryContent)?, subtitle: String?)?
    ) -> [ShortcutOverviewSection] {
        guard let context else {
            return [ShortcutOverviewSection(title: "Active Card", rows: [])]
        }

        if let content = context.content,
           AppPreferences.shared.vimBindingsEnabled,
           content is any VimCommandHandling,
           !(content is TerminalContent) {
            let help = vimShortcutHelp(for: content)
            return [
                ShortcutOverviewSection(
                    title: help.title,
                    rows: help.rows.map { ShortcutOverviewRow(key: $0.0, action: $0.1) }
                )
            ]
        }

        return [
            ShortcutOverviewSection(
                title: "\(context.entry.kind.shortcutOverviewTitle) Shortcuts",
                rows: appKitShortcutRows(for: context.content)
            )
        ]
    }

    private func appKitShortcutRows(for content: (any WorkspaceEntryContent)?) -> [ShortcutOverviewRow] {
        guard let content else { return [] }
        let manager = SharedShortcutManagerAccessor.shared
        switch content {
        case is TerminalContent:
            var rows = [
                ShortcutOverviewRow(key: "⌘C", action: "Copy"),
                ShortcutOverviewRow(key: "⌘V", action: "Paste"),
            ]
            rows.append(contentsOf: [
                .composeTerminalCommand,
                .markScrollbackPosition,
                .previousScrollbackBookmark,
                .nextScrollbackBookmark,
            ].compactMap { shortcutOverviewRow(for: $0, using: manager) })
            return rows
        case is WebViewContent:
            return [
                ShortcutOverviewRow(key: "⌘C", action: "Copy from page or field"),
                ShortcutOverviewRow(key: "⌘V", action: "Paste into focused field"),
            ]
        case is EditorContent:
            return [
                ShortcutOverviewRow(key: "⌘S", action: "Save document"),
                ShortcutOverviewRow(key: "⌘V", action: "Paste"),
            ]
        case is ImageContent:
            return [
                .zoomImageIn,
                .zoomImageOut,
                .zoomImageReset,
            ].compactMap { shortcutOverviewRow(for: $0, using: manager) }
        default:
            return []
        }
    }

    private func shortcutOverviewRow(
        for command: ShortcutCommand,
        using manager: ShortcutManager
    ) -> ShortcutOverviewRow? {
        let binding = manager.binding(for: command)
        guard !binding.isUnbound else { return nil }
        let key = CommandRouter.formatKeybind(binding)
        guard !key.isEmpty else { return nil }
        return ShortcutOverviewRow(key: key, action: command.title)
    }

    private func vimModeLabel(_ mode: VimMode) -> String {
        switch mode {
        case .insert: return "Insert"
        case .normal: return "Normal"
        case .visual: return "Visual"
        }
    }

    private func vimShortcutHelp(for content: (any WorkspaceEntryContent)?) -> (title: String, rows: [(String, String)]) {
        let common: [(String, String)] = [
            ("Ctrl+;", "Toggle Insert / Normal mode"),
            ("?", "Show shortcut overview"),
            ("i", "Return to Insert mode"),
            ("j / k", "Move or scroll down / up"),
            ("h / l", "Move or scroll left / right"),
            ("gg / G", "Jump to top / bottom"),
            ("0 / $", "Jump to start / end"),
            ("u / d", "Page up / down"),
        ]

        if content is WebViewContent {
            return (
                "Browser Vim Shortcuts",
                common + [
                    ("H / L", "Go back / forward"),
                    ("r", "Reload"),
                    ("o", "Focus address bar"),
                    ("Enter", "Focus address bar"),
                ]
            )
        }

        if content is GitDiffContent {
            return (
                "Git Diff Vim Shortcuts",
                [
                    ("Ctrl+;", "Toggle Insert / Normal mode"),
                    ("?", "Show shortcut overview"),
                    ("j / k", "Move selected file, hunk, or line"),
                    ("/", "Filter files by name"),
                    ("Enter", "Open selected file / focus diff"),
                    ("Esc / Back", "Return to file list"),
                    ("v", "Toggle diff line mode"),
                    ("h / l", "Scroll horizontally"),
                    ("gg / G", "Jump to first / last diff item"),
                    ("0 / $", "Scroll to left / right edge"),
                    ("Ctrl+U / PageUp", "Jump up by a page"),
                    ("Ctrl+D / PageDown", "Jump down by a page"),
                    ("s", "Stage selected file, hunk, or line"),
                    ("S", "Stash selected file, hunk, or line"),
                    ("x / d", "Discard selected file, hunk, or line"),
                    ("c", "Comment selected file, hunk, or line"),
                    ("y", "Copy prompt summary"),
                    ("r", "Refresh diff"),
                    ("i", "Return to Insert mode"),
                ]
            )
        }

        if content is FileListContent {
            return (
                "File List Vim Shortcuts",
                common + [
                    ("h", "Go up a directory"),
                    ("l / Enter", "Open selected item"),
                    ("v", "Start or end row selection"),
                    ("y", "Copy selected paths"),
                ]
            )
        }

        if content is ImageContent {
            return (
                "Image / PDF Vim Shortcuts",
                common + [
                    ("Enter", "Reset zoom"),
                ]
            )
        }

        if content is ACPAgentContent {
            return (
                "Coding Agent Vim Shortcuts",
                common + [
                    ("o / Enter", "Focus composer"),
                ]
            )
        }

        return ("Vim Shortcuts", common)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        // While the palette / search overlay is up, every command that
        // routes through this controller should behave as if the workspace
        // is inert — notably `Close Entry` (⌘W) should not consume the
        // shortcut. Return false here so the menu item is disabled and
        // its key-equivalent doesn't fire.
        if overlayHost.isPresenting {
            return false
        }

        // Disable entry-dependent commands when the active workspace has no
        // entry to operate on. Without this, ⌘W on an empty workspace
        // silently no-ops at the controller, but still consumes the
        // keystroke so nothing else can claim it.
        guard let action = menuItem.action else { return true }
        let requiresActiveEntry: Set<Selector> = [
            #selector(closeActiveEntry(_:)),
            #selector(closeActivePane(_:)),
            #selector(splitActivePaneVertical(_:)),
            #selector(splitActivePaneHorizontal(_:)),
            #selector(focusNextEntry(_:)),
            #selector(focusPreviousEntry(_:)),
            #selector(moveActiveEntryRight(_:)),
            #selector(moveActiveEntryLeft(_:)),
            #selector(focusNextPane(_:)),
            #selector(focusPreviousPane(_:)),
        ]
        if requiresActiveEntry.contains(action), activeEntryID() == nil {
            return false
        }
        return true
    }

    // MARK: - Toolbar

    private func configureToolbar() {
        tabBarView.showsChromeBackground = false
        installToolbarSizingConstraintsIfNeeded()
        updateToolbarTabBarWidth()

        workspaceToolbar.delegate = self
        workspaceToolbar.displayMode = .iconOnly
        workspaceToolbar.sizeMode = .regular
        workspaceToolbar.allowsUserCustomization = false
        workspaceToolbar.autosavesConfiguration = false

        window?.toolbar = workspaceToolbar
    }

    private func installToolbarSizingConstraintsIfNeeded() {
        guard !toolbarSizingConstraintsInstalled else { return }
        toolbarSizingConstraintsInstalled = true

        fileNavigatorToggleButton.translatesAutoresizingMaskIntoConstraints = false
        newCardToolbarButton.translatesAutoresizingMaskIntoConstraints = false
        shortcutOverviewToolbarButton.translatesAutoresizingMaskIntoConstraints = false
        workNotesToggleButton.translatesAutoresizingMaskIntoConstraints = false
        tabBarView.translatesAutoresizingMaskIntoConstraints = false

        let buttonSize = CormacDesign.Size.toolbarIconButton
        let tabBarHeight = WorkspaceTabBarView.preferredToolbarHeight
        let tabBarPreferredWidth = tabBarView.widthAnchor.constraint(equalToConstant: 560)
        tabBarPreferredWidth.priority = .defaultHigh
        tabBarToolbarPreferredWidthConstraint = tabBarPreferredWidth

        NSLayoutConstraint.activate([
            fileNavigatorToggleButton.widthAnchor.constraint(equalToConstant: buttonSize.width),
            fileNavigatorToggleButton.heightAnchor.constraint(equalToConstant: buttonSize.height),
            newCardToolbarButton.widthAnchor.constraint(equalToConstant: buttonSize.width),
            newCardToolbarButton.heightAnchor.constraint(equalToConstant: buttonSize.height),
            shortcutOverviewToolbarButton.widthAnchor.constraint(equalToConstant: buttonSize.width),
            shortcutOverviewToolbarButton.heightAnchor.constraint(equalToConstant: buttonSize.height),
            workNotesToggleButton.widthAnchor.constraint(equalToConstant: buttonSize.width),
            workNotesToggleButton.heightAnchor.constraint(equalToConstant: buttonSize.height),
            tabBarView.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.toolbarTabBarMinimumWidth),
            tabBarPreferredWidth,
            tabBarView.heightAnchor.constraint(equalToConstant: tabBarHeight),
        ])
    }

    private func updateToolbarTabBarWidth() {
        guard let window else { return }
        let availableWidth = window.frame.width - Self.toolbarSideChromeAllowanceForCurrentOS
        tabBarToolbarPreferredWidthConstraint?.constant = min(
            Self.toolbarTabBarMaximumWidth,
            max(Self.toolbarTabBarMinimumWidth, availableWidth)
        )
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .cormacFileNavigatorToggle,
            .cormacWorkspaceTabs,
            .cormacNewCard,
            .cormacShortcutOverview,
            .cormacWorkNotesToggle,
            .flexibleSpace,
            .space,
        ]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .cormacFileNavigatorToggle,
            .cormacWorkspaceTabs,
            .flexibleSpace,
            .cormacNewCard,
            .cormacShortcutOverview,
            .cormacWorkNotesToggle,
        ]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .cormacFileNavigatorToggle:
            return makeToolbarButtonItem(
                identifier: itemIdentifier,
                label: "File Navigator",
                button: fileNavigatorToggleButton
            )
        case .cormacWorkspaceTabs:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "Workspaces"
            item.paletteLabel = "Workspaces"
            item.view = tabBarView
            item.visibilityPriority = .high
            return item
        case .cormacNewCard:
            return makeToolbarButtonItem(
                identifier: itemIdentifier,
                label: "New Card",
                button: newCardToolbarButton
            )
        case .cormacShortcutOverview:
            return makeToolbarButtonItem(
                identifier: itemIdentifier,
                label: "Shortcut Overview",
                button: shortcutOverviewToolbarButton
            )
        case .cormacWorkNotesToggle:
            return makeToolbarButtonItem(
                identifier: itemIdentifier,
                label: "Work Notes",
                button: workNotesToggleButton
            )
        default:
            return nil
        }
    }

    private func makeToolbarButtonItem(
        identifier: NSToolbarItem.Identifier,
        label: String,
        button: NSButton
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.paletteLabel = label
        item.toolTip = button.toolTip
        item.view = button
        item.visibilityPriority = .high
        return item
    }

    private func handleFirstResponderChange(_ responder: NSResponder?) {
        guard let responder else { return }

        if workNotesSidebar.containsResponder(responder) {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return
        }

        if gitReviewScreen?.containsResponder(responder) == true {
            activeVimTargetID = nil
            visibleVimHelpEntryID = nil
            if vimEngine.mode != .insert {
                _ = vimEngine.reset(to: .insert)
            }
            updateVimModeIndicators()
            return
        }

        var view: NSView? = (responder as? NSView) ?? (responder as? NSWindow)?.contentView
        while let current = view {
            if let container = current as? EntryContainerView,
               let workspaceID = store.activeWorkspaceID {
                if workspace?.activeEntryID != container.entryIdentifier {
                    activateEntry(container.entryIdentifier, paneID: nil, in: workspaceID, scroll: false)
                } else {
                    updateContainerActivation(in: workspaceID)
                }
                return
            }
            view = current.superview
        }
    }

    private func updateContainerActivation(in workspaceID: Workspace.ID) {
        let activeEntryID = store.workspace(with: workspaceID)?.activeEntryID
        for (entryID, container) in containersByWorkspace[workspaceID] ?? [:] {
            container.setActive(entryID == activeEntryID)
        }
        applyAgentAttentionHighlights(in: workspaceID)
        updateVimModeIndicators()
    }

    private func refreshAgentAttentionHighlights() {
        updateTabBar()
        applyAgentAttentionHighlights()
        if !minimapOverlay.isHidden {
            updateMinimapContent()
        }
        if !workspaceMinimapOverlay.isHidden {
            updateWorkspaceMinimapContent()
        }
        refreshMaximizedAgentAttention()
    }

    private func applyAgentAttentionHighlights() {
        for workspace in store.workspaces {
            applyAgentAttentionHighlights(in: workspace.id)
        }
        refreshMaximizedAgentAttention()
    }

    private func applyAgentAttentionHighlights(in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID) else { return }
        for entry in workspace.entries {
            let targets = agentAttentionTargets(for: entry, in: workspaceID)
            containersByWorkspace[workspaceID]?[entry.id]?.setAgentAttention(
                highlightWholeCard: targets.highlightWholeCard,
                paneIDs: targets.paneIDs
            )
        }
    }

    private func refreshMaximizedAgentAttention() {
        guard let overlay = maximizedOverlay,
              let workspaceID = maximizedWorkspaceID,
              let entryID = maximizedEntryID,
              let entry = store.workspace(with: workspaceID)?.entry(with: entryID) else {
            return
        }
        let targets = agentAttentionTargets(for: entry, in: workspaceID)
        let highlightedPaneIDs = targets.highlightWholeCard
            ? Set(entry.splitTree.allPaneIDs())
            : targets.paneIDs
        overlay.splitTreeView.setHighlightedPaneIDs(highlightedPaneIDs)
    }

    private func agentAttentionTargets(
        for entry: WorkspaceEntry,
        in workspaceID: Workspace.ID
    ) -> (highlightWholeCard: Bool, paneIDs: Set<PaneID>) {
        let state = AgentAttentionCenter.shared.entryState(workspaceID: workspaceID, entryID: entry.id)
        guard state.hasAnyAttention else { return (false, []) }

        let paneIDs = entry.splitTree.allPaneIDs()
        guard paneIDs.count > 1 else {
            return (true, [])
        }

        var highlightedPaneIDs = Set(paneIDs.filter { state.paneIDs.contains($0) })
        if highlightedPaneIDs.isEmpty {
            highlightedPaneIDs.insert(entry.splitTree.firstPaneID)
        }
        return (false, highlightedPaneIDs)
    }

    // MARK: - Setup

    private func applyTheme() {
        applyThemeAppearance()
        rootContentView.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        workspaceViewport.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        setToolbarSidebarButton(fileNavigatorToggleButton, active: isFileNavigatorVisible)
        newCardToolbarButton.contentTintColor = CormacDesign.Color.sidebarControlInactive
        setToolbarSidebarButton(workNotesToggleButton, active: isWorkNotesVisible)
        tabBarView.applyTheme()
        fileNavigatorSidebar.applyTheme()
        workNotesSidebar.applyTheme()
        gitReviewScreen?.applyTheme()
        statusBarView.applyTheme()
        indexingIndicator.applyTheme()
        noWorkspacesView.applyTheme()
        emptyStateViews.values.forEach { $0.applyTheme() }
        stripViews.values.forEach { $0.applyTheme() }
        for containers in containersByWorkspace.values {
            containers.values.forEach { $0.applyTheme() }
        }
        minimapOverlay.needsDisplay = true
        workspaceMinimapOverlay.needsDisplay = true
        rootContentView.needsLayout = true
        workspaceViewport.needsLayout = true
    }

    private func applyThemeAppearance() {
        guard let window else { return }
        window.appearance = NSAppearance(named: Self.appearanceName(for: CormacDesign.Color.appBackground))
    }

    private static func appearanceName(for backgroundColor: NSColor) -> NSAppearance.Name {
        let color = backgroundColor.usingColorSpace(.sRGB) ?? backgroundColor

        func linearized(_ component: CGFloat) -> CGFloat {
            component <= 0.04045
                ? component / 12.92
                : pow((component + 0.055) / 1.055, 2.4)
        }

        let luminance = 0.2126 * linearized(color.redComponent)
            + 0.7152 * linearized(color.greenComponent)
            + 0.0722 * linearized(color.blueComponent)
        let whiteContrast = 1.05 / (luminance + 0.05)
        let blackContrast = (luminance + 0.05) / 0.05
        return whiteContrast >= blackContrast ? .darkAqua : .aqua
    }

    private func installContentView() {
        guard let window else { return }

        guard runtime.isReady else {
            installErrorView(in: window, message: runtime.lastError ?? "Ghostty failed to initialize.")
            return
        }

        rootContentView.autoresizingMask = [.width, .height]
        rootContentView.frame = window.contentView?.bounds ?? NSRect(origin: .zero, size: window.frame.size)
        rootContentView.wantsLayer = true
        rootContentView.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        window.contentView = rootContentView

        fileNavigatorSidebar.translatesAutoresizingMaskIntoConstraints = false
        rootContentView.addSubview(fileNavigatorSidebar)

        fileNavigatorResizeHandle.translatesAutoresizingMaskIntoConstraints = false
        fileNavigatorResizeHandle.currentWidth = { [weak self] in
            self?.fileNavigatorWidthConstraint?.constant ?? Self.defaultFileNavigatorSidebarWidth
        }
        fileNavigatorResizeHandle.availableWidth = { [weak self] in
            guard let self else { return Self.maximumFileNavigatorSidebarWidth }
            let rightSidebarWidth = self.isWorkNotesVisible ? (self.workNotesWidthConstraint?.constant ?? self.workNotesSidebarWidth) : 0
            return max(
                Self.minimumFileNavigatorSidebarWidth,
                self.rootContentView.bounds.width - rightSidebarWidth - 360
            )
        }
        fileNavigatorResizeHandle.onResize = { [weak self] width in
            self?.setFileNavigatorSidebarWidth(width)
        }

        workNotesSidebar.translatesAutoresizingMaskIntoConstraints = false
        rootContentView.addSubview(workNotesSidebar)

        workNotesResizeHandle.translatesAutoresizingMaskIntoConstraints = false
        workNotesResizeHandle.currentWidth = { [weak self] in
            self?.workNotesWidthConstraint?.constant ?? Self.defaultWorkNotesSidebarWidth
        }
        workNotesResizeHandle.availableWidth = { [weak self] in
            guard let self else { return Self.maximumWorkNotesSidebarWidth }
            let leftSidebarWidth = self.isFileNavigatorVisible ? (self.fileNavigatorWidthConstraint?.constant ?? self.fileNavigatorSidebarWidth) : 0
            return max(
                Self.minimumWorkNotesSidebarWidth,
                self.rootContentView.bounds.width - leftSidebarWidth - 360
            )
        }
        workNotesResizeHandle.onResize = { [weak self] width in
            self?.setWorkNotesSidebarWidth(width)
        }

        workspaceViewport.translatesAutoresizingMaskIntoConstraints = false
        workspaceViewport.wantsLayer = true
        workspaceViewport.layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        rootContentView.addSubview(workspaceViewport)
        rootContentView.addSubview(fileNavigatorResizeHandle, positioned: .above, relativeTo: workspaceViewport)
        rootContentView.addSubview(workNotesResizeHandle, positioned: .above, relativeTo: workspaceViewport)

        statusBarView.translatesAutoresizingMaskIntoConstraints = false
        rootContentView.addSubview(statusBarView)

        let fileNavigatorWidthConstraint = fileNavigatorSidebar.widthAnchor.constraint(
            equalToConstant: fileNavigatorSidebarWidth
        )
        let workNotesWidthConstraint = workNotesSidebar.widthAnchor.constraint(
            equalToConstant: isWorkNotesVisible ? workNotesSidebarWidth : 0
        )
        self.fileNavigatorWidthConstraint = fileNavigatorWidthConstraint
        self.workNotesWidthConstraint = workNotesWidthConstraint

        let constraints = [
            fileNavigatorSidebar.leadingAnchor.constraint(equalTo: rootContentView.leadingAnchor),
            fileNavigatorSidebar.topAnchor.constraint(equalTo: rootContentView.topAnchor),
            fileNavigatorSidebar.bottomAnchor.constraint(equalTo: statusBarView.topAnchor),
            fileNavigatorWidthConstraint,

            fileNavigatorResizeHandle.leadingAnchor.constraint(equalTo: fileNavigatorSidebar.trailingAnchor, constant: -CormacSidebarResizeHandle.hitThickness / 2),
            fileNavigatorResizeHandle.widthAnchor.constraint(equalToConstant: CormacSidebarResizeHandle.hitThickness),
            fileNavigatorResizeHandle.topAnchor.constraint(equalTo: fileNavigatorSidebar.topAnchor),
            fileNavigatorResizeHandle.bottomAnchor.constraint(equalTo: fileNavigatorSidebar.bottomAnchor),

            workNotesSidebar.trailingAnchor.constraint(equalTo: rootContentView.trailingAnchor),
            workNotesSidebar.topAnchor.constraint(equalTo: rootContentView.topAnchor),
            workNotesSidebar.bottomAnchor.constraint(equalTo: statusBarView.topAnchor),
            workNotesWidthConstraint,

            workNotesResizeHandle.leadingAnchor.constraint(equalTo: workNotesSidebar.leadingAnchor, constant: -CormacSidebarResizeHandle.hitThickness / 2),
            workNotesResizeHandle.widthAnchor.constraint(equalToConstant: CormacSidebarResizeHandle.hitThickness),
            workNotesResizeHandle.topAnchor.constraint(equalTo: workNotesSidebar.topAnchor),
            workNotesResizeHandle.bottomAnchor.constraint(equalTo: workNotesSidebar.bottomAnchor),

            workspaceViewport.leadingAnchor.constraint(equalTo: fileNavigatorSidebar.trailingAnchor),
            workspaceViewport.trailingAnchor.constraint(equalTo: workNotesSidebar.leadingAnchor),
            workspaceViewport.bottomAnchor.constraint(equalTo: statusBarView.topAnchor),
            workspaceViewport.topAnchor.constraint(equalTo: rootContentView.topAnchor),

            statusBarView.leadingAnchor.constraint(equalTo: rootContentView.leadingAnchor),
            statusBarView.trailingAnchor.constraint(equalTo: rootContentView.trailingAnchor),
            statusBarView.bottomAnchor.constraint(equalTo: rootContentView.bottomAnchor),
            statusBarView.heightAnchor.constraint(equalToConstant: Self.statusBarHeight),
        ]
        NSLayoutConstraint.activate(constraints)
        setFileNavigatorVisible(isFileNavigatorVisible, animated: false)
        setWorkNotesVisible(isWorkNotesVisible, animated: false)

        indexingIndicator.translatesAutoresizingMaskIntoConstraints = false
        indexingIndicator.isHidden = true
        rootContentView.addSubview(indexingIndicator, positioned: .above, relativeTo: workspaceViewport)
        NSLayoutConstraint.activate([
            indexingIndicator.trailingAnchor.constraint(equalTo: workspaceViewport.trailingAnchor, constant: -CormacDesign.Margin.WindowChrome.indexingTrailing),
            indexingIndicator.bottomAnchor.constraint(equalTo: statusBarView.topAnchor, constant: -CormacDesign.Margin.WindowChrome.indexingBottom),
        ])

        installMinimap()

        overlayHost.translatesAutoresizingMaskIntoConstraints = false
        rootContentView.addSubview(overlayHost, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            overlayHost.leadingAnchor.constraint(equalTo: rootContentView.leadingAnchor),
            overlayHost.trailingAnchor.constraint(equalTo: rootContentView.trailingAnchor),
            overlayHost.topAnchor.constraint(equalTo: rootContentView.topAnchor),
            overlayHost.bottomAnchor.constraint(equalTo: rootContentView.bottomAnchor),
        ])

        // Subscribe to the shared startup indexer's progress. The block fires
        // once synchronously with the current state, so we render the right
        // thing whether the window opens before, during, or after the scan.
        indexingObserverToken = IndexingStatus.shared.addObserver { [weak self] active, message in
            guard let self else { return }
            self.indexingIndicator.configure(active: active, message: message)
        }
    }

    private func configureSidebarToggleButton(
        _ button: NSButton,
        symbolName: String,
        accessibilityLabel: String,
        action: Selector
    ) {
        button.applyCormacIconButtonStyle(
            symbolName: symbolName,
            accessibilityLabel: accessibilityLabel,
            target: self,
            action: action,
            style: .toolbarToggle
        )
    }

    private func configureNewCardToolbarButton() {
        newCardToolbarButton.applyCormacIconButtonStyle(
            symbolName: "rectangle.portrait.badge.plus",
            accessibilityLabel: "New Card",
            target: self,
            action: #selector(showNewCardMenuFromToolbar(_:)),
            style: .toolbarToggle
        )
        newCardToolbarButton.isEnabled = store.activeWorkspace != nil
    }

    private func configureShortcutOverviewToolbarButton() {
        shortcutOverviewToolbarButton.applyCormacIconButtonStyle(
            symbolName: "questionmark.circle",
            accessibilityLabel: "Shortcut Overview",
            target: self,
            action: #selector(toggleShortcutOverviewFromToolbar(_:)),
            style: .toolbarToggle
        )
        setToolbarShortcutOverviewButton(active: false)
    }

    @objc private func showNewCardMenuFromToolbar(_ sender: Any?) {
        guard let anchor = sender as? NSView else { return }
        showNewCardMenu(anchor: anchor)
    }

    @objc private func toggleShortcutOverviewFromToolbar(_ sender: Any?) {
        let modifiers = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        if modifiers.contains(.shift) {
            showDetachedShortcutOverview()
            return
        }
        toggleShortcutOverview()
    }

    private func setToolbarSidebarButton(_ button: NSButton, active: Bool) {
        button.contentTintColor = active
            ? toolbarSidebarActiveTintColor()
            : CormacDesign.Color.sidebarControlInactive
    }

    private func setToolbarShortcutOverviewButton(active: Bool) {
        shortcutOverviewToolbarButton.contentTintColor = active
            ? toolbarSidebarActiveTintColor()
            : CormacDesign.Color.sidebarControlInactive
    }

    private func toolbarSidebarActiveTintColor() -> NSColor {
        CormacDesign.Color.sidebarControlActive.blended(withFraction: 0.45, of: .labelColor) ?? .labelColor
    }

    private func setFileNavigatorVisible(_ visible: Bool, animated: Bool) {
        isFileNavigatorVisible = visible
        fileNavigatorWidthConstraint?.constant = visible ? fileNavigatorSidebarWidth : 0
        fileNavigatorSidebar.isHidden = !visible
        fileNavigatorResizeHandle.isHidden = !visible
        setToolbarSidebarButton(fileNavigatorToggleButton, active: visible)
        relayoutSidebars(animated: animated)
    }

    private func setFileNavigatorSidebarWidth(_ width: CGFloat) {
        let rightSidebarWidth = isWorkNotesVisible ? (workNotesWidthConstraint?.constant ?? workNotesSidebarWidth) : 0
        let availableWidth = max(
            Self.minimumFileNavigatorSidebarWidth,
            rootContentView.bounds.width - rightSidebarWidth - 360
        )
        let clamped = min(
            max(width, Self.minimumFileNavigatorSidebarWidth),
            min(Self.maximumFileNavigatorSidebarWidth, availableWidth)
        )
        fileNavigatorSidebarWidth = clamped
        fileNavigatorWidthConstraint?.constant = isFileNavigatorVisible ? clamped : 0
        relayoutSidebars(animated: false)
    }

    private func setWorkNotesVisible(_ visible: Bool, animated: Bool) {
        isWorkNotesVisible = visible
        if visible {
            workNotesSidebar.configure(workspace: store.activeWorkspace)
        } else {
            workNotesSidebar.willClose()
        }
        workNotesWidthConstraint?.constant = visible ? workNotesSidebarWidth : 0
        workNotesSidebar.isHidden = !visible
        workNotesResizeHandle.isHidden = !visible
        setToolbarSidebarButton(workNotesToggleButton, active: visible)
        relayoutSidebars(animated: animated)
        if visible {
            workNotesSidebar.viewportDidChange()
            workNotesSidebar.focusEditor()
        }
    }

    private func setWorkNotesSidebarWidth(_ width: CGFloat) {
        let leftSidebarWidth = isFileNavigatorVisible ? (fileNavigatorWidthConstraint?.constant ?? fileNavigatorSidebarWidth) : 0
        let availableWidth = max(
            Self.minimumWorkNotesSidebarWidth,
            rootContentView.bounds.width - leftSidebarWidth - 360
        )
        let clamped = min(
            max(width, Self.minimumWorkNotesSidebarWidth),
            min(Self.maximumWorkNotesSidebarWidth, availableWidth)
        )
        workNotesSidebarWidth = clamped
        workNotesWidthConstraint?.constant = isWorkNotesVisible ? clamped : 0
        relayoutSidebars(animated: false)
        workNotesSidebar.viewportDidChange()
    }

    private func relayoutSidebars(animated: Bool) {
        let updates = {
            self.rootContentView.layoutSubtreeIfNeeded()
            self.updateMinimapWidth()
            self.updateWorkspaceMinimapLayout()
        }

        guard animated else {
            updates()
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            updates()
        }
    }

    private func refreshSidebarsForActiveWorkspace() {
        fileNavigatorSidebar.configure(workspace: store.activeWorkspace)
        if isWorkNotesVisible {
            workNotesSidebar.configure(workspace: store.activeWorkspace)
        } else {
            workNotesSidebar.willClose()
        }
    }

    private func enterGitReviewScreen() {
        guard let workspace else {
            NSSound.beep()
            return
        }

        if maximizedOverlay != nil {
            exitMaximized()
        }

        let workspaceID = workspace.id
        let workingDirectory = workspaceWorkingDirectory(for: workspaceID)
        Task { [weak self, workspaceID, workingDirectory] in
            do {
                let repositoryURL = try await GitRepository.discover(from: workingDirectory)
                await MainActor.run {
                    guard let self,
                          self.store.activeWorkspaceID == workspaceID else {
                        return
                    }
                    self.installGitReviewScreen(repositoryURL: repositoryURL.standardizedFileURL, workspaceID: workspaceID)
                }
            } catch {
                await MainActor.run {
                    self?.presentGitReviewError(error)
                }
            }
        }
    }

    private func enterGitBranchReviewScreen() {
        guard let workspace else {
            NSSound.beep()
            return
        }

        if maximizedOverlay != nil {
            exitMaximized()
        }

        let workspaceID = workspace.id
        let workingDirectory = workspaceWorkingDirectory(for: workspaceID)
        Task { [weak self, workspaceID, workingDirectory] in
            do {
                let repositoryURL = try await GitRepository.discover(from: workingDirectory)
                let repository = GitRepository(rootURL: repositoryURL.standardizedFileURL)
                let status = try await repository.status()
                await MainActor.run {
                    guard let self,
                          self.store.activeWorkspaceID == workspaceID else {
                        return
                    }
                    self.presentGitBranchReviewBasePicker(
                        repositoryURL: repositoryURL.standardizedFileURL,
                        workspaceID: workspaceID,
                        status: status
                    )
                }
            } catch {
                await MainActor.run {
                    self?.presentGitReviewError(error)
                }
            }
        }
    }

    private func installGitReviewScreen(
        repositoryURL: URL,
        workspaceID: Workspace.ID,
        source: GitReviewSource = .workingTree
    ) {
        exitGitReviewScreen()

        let screen = GitReviewScreenView(repositoryURL: repositoryURL, source: source)
        screen.translatesAutoresizingMaskIntoConstraints = false
        screen.onClose = { [weak self] in
            self?.exitGitReviewScreen()
        }
        screen.onCommit = { [weak self] in
            self?.showGitReviewCommit(repositoryURL: repositoryURL)
        }
        screen.onPush = { [weak self] in
            self?.showGitReviewPush(repositoryURL: repositoryURL)
        }
        screen.onRepositoryDidChange = { [weak self] in
            self?.refreshStatusBar()
            self?.refreshSidebarsForActiveWorkspace()
        }

        rootContentView.addSubview(screen, positioned: .below, relativeTo: overlayHost)
        NSLayoutConstraint.activate([
            screen.leadingAnchor.constraint(equalTo: rootContentView.leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: rootContentView.trailingAnchor),
            screen.topAnchor.constraint(equalTo: rootContentView.topAnchor),
            screen.bottomAnchor.constraint(equalTo: statusBarView.topAnchor),
        ])

        gitReviewScreen = screen
        gitReviewWorkspaceID = workspaceID
        gitReviewRepositoryURL = repositoryURL
        screen.reload()
        screen.focusForKeyboardNavigation()
        DispatchQueue.main.async { [weak screen] in
            screen?.focusForKeyboardNavigation()
        }
    }

    private func exitGitReviewScreen() {
        gitReviewScreen?.removeFromSuperview()
        gitReviewScreen = nil
        gitReviewWorkspaceID = nil
        gitReviewRepositoryURL = nil
        if let workspaceID = store.activeWorkspaceID {
            restoreFocusToActiveEntry(in: workspaceID)
        }
    }

    private func refreshGitReviewScreenIfNeeded() {
        guard gitReviewScreen != nil else { return }
        guard let workspaceID = store.activeWorkspaceID else {
            exitGitReviewScreen()
            return
        }
        if gitReviewWorkspaceID != workspaceID {
            exitGitReviewScreen()
            return
        }
    }

    private func presentGitReviewError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Git review unavailable"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func presentGitBranchReviewBasePicker(
        repositoryURL: URL,
        workspaceID: Workspace.ID,
        status: VikerGitStatus
    ) {
        let branches = status.branches
            .filter { !$0.isCurrent }
            .sorted(by: compareBranchReviewBaseOptions)
        guard !branches.isEmpty else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Git branch review unavailable"
            alert.informativeText = "No other local or remote branches are available to compare against."
            alert.addButton(withTitle: "OK")
            if let window {
                alert.beginSheetModal(for: window)
            } else {
                alert.runModal()
            }
            return
        }

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 28), pullsDown: false)
        for branch in branches {
            let suffix = branch.isRemote ? "  remote" : "  local"
            popup.addItem(withTitle: "\(branch.name)\(suffix)")
            popup.lastItem?.representedObject = branch.name
        }
        popup.selectItem(at: preferredBranchReviewBaseIndex(in: branches))

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 52))
        let label = NSTextField.cormacLabel("Base branch", style: .captionMedium)
        label.frame = NSRect(x: 0, y: 32, width: 360, height: 18)
        popup.frame = NSRect(x: 0, y: 0, width: 360, height: 28)
        container.addSubview(label)
        container.addSubview(popup)

        let currentBranch = status.branch ?? "HEAD"
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Review branch changes"
        alert.informativeText = "Choose the base branch to compare against \(currentBranch)."
        alert.accessoryView = container
        alert.addButton(withTitle: "Review")
        alert.addButton(withTitle: "Cancel")

        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self, weak popup] response in
            guard response == .alertFirstButtonReturn,
                  let self,
                  self.store.activeWorkspaceID == workspaceID,
                  let baseBranch = popup?.selectedItem?.representedObject as? String else {
                return
            }
            self.installGitReviewScreen(
                repositoryURL: repositoryURL,
                workspaceID: workspaceID,
                source: .branch(baseBranch: baseBranch)
            )
        }

        if let window {
            alert.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(alert.runModal())
        }
    }

    private func compareBranchReviewBaseOptions(_ lhs: VikerGitBranch, _ rhs: VikerGitBranch) -> Bool {
        let lhsPriority = branchReviewBasePriority(lhs)
        let rhsPriority = branchReviewBasePriority(rhs)
        if lhsPriority != rhsPriority { return lhsPriority < rhsPriority }
        if lhs.isRemote != rhs.isRemote { return !lhs.isRemote && rhs.isRemote }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    private func preferredBranchReviewBaseIndex(in branches: [VikerGitBranch]) -> Int {
        branches.indices.min { branchReviewBasePriority(branches[$0]) < branchReviewBasePriority(branches[$1]) } ?? 0
    }

    private func branchReviewBasePriority(_ branch: VikerGitBranch) -> Int {
        switch branch.name.lowercased() {
        case "main": return 0
        case "master": return 1
        case "develop": return 2
        case "dev": return 3
        case "origin/main": return 4
        case "origin/master": return 5
        default: return branch.isRemote ? 20 : 10
        }
    }

    private func showGitReviewCommit(repositoryURL: URL) {
        guard let git = WorkspaceStatusBarGitSummary.load(workingDirectory: repositoryURL) else {
            NSSound.beep()
            return
        }
        showGitCommitDialog(git: git)
    }

    private func showGitReviewPush(repositoryURL: URL) {
        guard let git = WorkspaceStatusBarGitSummary.load(workingDirectory: repositoryURL) else {
            NSSound.beep()
            return
        }
        showGitPushDialog(git: git)
    }

    private func configureStatusBarActions() {
        statusBarView.onPathClick = { [weak self] anchor in
            self?.showStatusBarPathMenu(anchor: anchor)
        }
        statusBarView.onBranchClick = { [weak self] anchor in
            self?.showStatusBarBranchMenu(anchor: anchor)
        }
        statusBarView.onChangesClick = { [weak self] in
            self?.openStatusBarChanges()
        }
        statusBarView.onTerminalClick = { [weak self] in
            self?.toggleQuickTerminal(nil)
        }
    }

    private func refreshStatusBar() {
        statusBarRefreshGeneration += 1
        let generation = statusBarRefreshGeneration
        statusBarRefreshTask?.cancel()

        guard let workspaceID = store.activeWorkspaceID else {
            let workingDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).standardizedFileURL
            statusBarWorkingDirectory = workingDirectory
            statusBarGitSummary = nil
            statusBarView.configure(
                path: Self.shortenedPath(workingDirectory.path),
                git: nil,
                quickTerminalOpen: false
            )
            return
        }

        let workingDirectory = workspaceWorkingDirectory(for: workspaceID).standardizedFileURL
        let previousGit = statusBarWorkingDirectory == workingDirectory ? statusBarGitSummary : nil
        if statusBarWorkingDirectory != workingDirectory {
            statusBarGitSummary = nil
        }
        statusBarWorkingDirectory = workingDirectory
        let quickTerminalOpen = store.workspace(with: workspaceID)?.quickTerminal.isOpen ?? false
        statusBarView.configure(
            path: Self.shortenedPath(workingDirectory.path),
            git: previousGit,
            quickTerminalOpen: quickTerminalOpen
        )

        statusBarRefreshTask = Task { [weak self, workspaceID, workingDirectory, generation] in
            let git = await Task.detached(priority: .utility) {
                WorkspaceStatusBarGitSummary.load(workingDirectory: workingDirectory)
            }.value

            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.statusBarRefreshGeneration == generation else { return }
                self.statusBarGitSummary = git
                let quickTerminalOpen = self.store.workspace(with: workspaceID)?.quickTerminal.isOpen ?? false
                self.statusBarView.configure(
                    path: Self.shortenedPath(workingDirectory.path),
                    git: git,
                    quickTerminalOpen: quickTerminalOpen
                )
            }
        }
    }

    private func showStatusBarPathMenu(anchor: NSView) {
        guard let url = statusBarWorkingDirectory else {
            NSSound.beep()
            return
        }

        let menu = NSMenu(title: "Workspace Path")
        let openItem = NSMenuItem(title: "Open in Finder", action: #selector(openStatusBarPathInFinder(_:)), keyEquivalent: "")
        openItem.target = self
        openItem.representedObject = url
        menu.addItem(openItem)
        menu.popUp(positioning: openItem, at: NSPoint(x: 0, y: anchor.bounds.height + 2), in: anchor)
    }

    private func showStatusBarBranchMenu(anchor: NSView) {
        guard let git = statusBarGitSummary else {
            NSSound.beep()
            return
        }

        let menu = NSMenu(title: "Git")
        let switchItem = NSMenuItem(title: "Switch Branch...", action: #selector(openStatusBarSwitchBranchDialogFromMenu(_:)), keyEquivalent: "")
        switchItem.target = self
        switchItem.representedObject = git
        menu.addItem(switchItem)

        let commitItem = NSMenuItem(title: "Commit...", action: #selector(openStatusBarCommitDialogFromMenu(_:)), keyEquivalent: "")
        commitItem.target = self
        commitItem.representedObject = git
        menu.addItem(commitItem)

        let pushItem = NSMenuItem(title: "Push...", action: #selector(openStatusBarPushDialogFromMenu(_:)), keyEquivalent: "")
        pushItem.target = self
        pushItem.representedObject = git
        menu.addItem(pushItem)

        menu.addItem(NSMenuItem.separator())
        let changesItem = NSMenuItem(title: "Changes", action: #selector(openStatusBarChangesFromMenu(_:)), keyEquivalent: "")
        changesItem.target = self
        changesItem.representedObject = git.repositoryURL
        menu.addItem(changesItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 2), in: anchor)
    }

    @objc private func openStatusBarPathInFinder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func openStatusBarSwitchBranchDialogFromMenu(_ sender: NSMenuItem) {
        guard let git = sender.representedObject as? WorkspaceStatusBarGitSummary else { return }
        showGitSwitchBranchDialog(git: git)
    }

    @objc private func openStatusBarCommitDialogFromMenu(_ sender: NSMenuItem) {
        guard let git = sender.representedObject as? WorkspaceStatusBarGitSummary else { return }
        showGitCommitDialog(git: git)
    }

    @objc private func openStatusBarPushDialogFromMenu(_ sender: NSMenuItem) {
        guard let git = sender.representedObject as? WorkspaceStatusBarGitSummary else { return }
        showGitPushDialog(git: git)
    }

    @objc private func openStatusBarChangesFromMenu(_ sender: NSMenuItem) {
        if let repositoryURL = sender.representedObject as? URL {
            insertNewGitDiffEntry(repositoryURL: repositoryURL, position: .afterActive)
        } else {
            openStatusBarChanges()
        }
    }

    private func openStatusBarChanges() {
        if let repositoryURL = statusBarGitSummary?.repositoryURL {
            insertNewGitDiffEntry(repositoryURL: repositoryURL, position: .afterActive)
        } else {
            openGitDiffEntry(nil)
        }
    }

    private func showGitSwitchBranchDialog(git: WorkspaceStatusBarGitSummary) {
        let model = WorkspaceGitSwitchBranchModel(
            repositoryURL: git.repositoryURL,
            currentBranch: git.branch,
            onClose: { [weak self] in self?.dismissGitActionOverlay() },
            onComplete: { [weak self] in self?.gitStatusActionDidComplete() }
        )
        let hostingView = NSHostingView(rootView: WorkspaceGitSwitchBranchDialog(model: model))
        overlayHost.onDismiss = { model.cancel() }
        overlayHost.present(hostingView, width: 520, height: 320)
        overlayHost.window?.makeFirstResponder(hostingView)
    }

    private func showGitCommitDialog(git: WorkspaceStatusBarGitSummary) {
        let model = WorkspaceGitCommitModel(
            repositoryURL: git.repositoryURL,
            currentBranch: git.branch,
            composerConfiguration: LocalAIModelSettings.shared.resolvedConfiguration(),
            acpClients: ACPClientStore.shared.clients,
            onClose: { [weak self] in self?.dismissGitActionOverlay() },
            onComplete: { [weak self] in self?.gitStatusActionDidComplete() }
        )
        let hostingView = NSHostingView(rootView: WorkspaceGitCommitDialog(model: model))
        overlayHost.onDismiss = { model.cancel() }
        overlayHost.present(hostingView, width: 640, height: 500)
        overlayHost.window?.makeFirstResponder(hostingView)
    }

    private func showGitPushDialog(git: WorkspaceStatusBarGitSummary) {
        let model = WorkspaceGitPushModel(
            repositoryURL: git.repositoryURL,
            currentBranch: git.branch,
            onClose: { [weak self] in self?.dismissGitActionOverlay() },
            onComplete: { [weak self] in self?.gitStatusActionDidComplete() }
        )
        let hostingView = NSHostingView(rootView: WorkspaceGitPushDialog(model: model))
        overlayHost.onDismiss = { model.cancel() }
        overlayHost.present(hostingView, width: 520, height: 320)
        overlayHost.window?.makeFirstResponder(hostingView)
    }

    private func gitStatusActionDidComplete() {
        refreshStatusBar()
        refreshSidebarsForActiveWorkspace()
        gitReviewScreen?.reload()
    }

    private func dismissGitActionOverlay() {
        overlayHost.onDismiss = nil
        overlayHost.dismiss()
    }

    private static func shortenedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }

    private func handleStoreChanged() {
        pruneRemovedWorkspaceState()

        for workspace in store.workspaces {
            ensureWorkspaceInfrastructure(for: workspace)
            syncWorkspacePresentation(for: workspace.id)
            updateImageRecents(for: workspace.id)
        }

        updateTabBar()
        showActiveWorkspaceIfNeeded()
        updateWindowTitleForActiveEntry()
        if !minimapOverlay.isHidden {
            updateMinimapContent()
        }
        if !workspaceMinimapOverlay.isHidden {
            updateWorkspaceMinimapContent()
        }
        applyAgentAttentionHighlights()
        refreshMaximizedOverlayIfNeeded()
        refreshSidebarsForActiveWorkspace()
        refreshStatusBar()
        refreshGitReviewScreenIfNeeded()
    }

    private func ensureWorkspaceInfrastructure(for workspace: Workspace) {
        if hostViews[workspace.id] == nil {
            let hostView = WorkspaceContentHostView(frame: workspaceViewport.bounds)
            hostView.autoresizingMask = [.width, .height]
            hostViews[workspace.id] = hostView
        }

        if emptyStateViews[workspace.id] == nil {
            let emptyStateView = WorkspaceEmptyStateView(frame: workspaceViewport.bounds)
            emptyStateView.autoresizingMask = [.width, .height]
            emptyStateView.onNewTerminal = { [weak self] in
                self?.activateWorkspace(workspace.id)
                self?.insertNewTerminalEntry(position: .atEnd)
            }
            emptyStateView.onOpenFolder = { [weak self] in
                self?.activateWorkspace(workspace.id)
                self?.openFolderForActiveWorkspace()
            }
            emptyStateView.onOpenRecentFolder = { [weak self] url in
                self?.activateWorkspace(workspace.id)
                self?.rootActiveWorkspace(at: url)
            }
            emptyStateViews[workspace.id] = emptyStateView
        }
        emptyStateViews[workspace.id]?.updateRecents(RecentFolders.shared.urls)

        if stripViews[workspace.id] == nil {
            _ = ensureStripView(for: workspace.id)
            rebuildEntries(for: workspace)
        }
    }

    private func syncWorkspacePresentation(for workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let hostView = hostViews[workspaceID] else {
            return
        }

        if workspace.entries.isEmpty {
            if let emptyStateView = emptyStateViews[workspaceID] {
                hostView.display(emptyStateView)
            }
        } else if let stripView = stripViews[workspaceID] {
            hostView.display(stripView)
            refreshIndices(in: workspaceID)
            updateContainerActivation(in: workspaceID)
        }

        syncQuickTerminalPresentation(for: workspaceID)
    }

    private func syncQuickTerminalPresentation(for workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let hostView = hostViews[workspaceID] else { return }

        if workspace.quickTerminal.isOpen {
            let panel = ensureQuickTerminalPanel(for: workspaceID)
            _ = panel.ensureSurface()
            hostView.setBottomPanel(panel, height: CGFloat(workspace.quickTerminal.height))
        } else {
            hostView.setBottomPanel(nil, height: 0)
        }
    }

    /// Dispatch the ghostty `set_font_size:X` (or `reset_font_size`)
    /// binding action to every live terminal surface — panes in entries
    /// plus the per-workspace quick-terminal surfaces. Pass `0` to
    /// revert every surface to its Ghostty-config default.
    func applyTerminalFontSize(_ newSize: Float) {
        let action: String
        if newSize > 0 {
            action = "set_font_size:\(newSize)"
        } else {
            action = "reset_font_size"
        }

        for panesByID in paneContentsByWorkspace.values {
            for content in panesByID.values {
                guard let terminal = content as? TerminalContent,
                      let surface = terminal.surfaceView.surface else { continue }
                _ = ghostty_surface_binding_action(surface, action, UInt(action.lengthOfBytes(using: .utf8)))
            }
        }

        for panel in quickTerminalPanels.values {
            guard let surface = panel.surfaceView?.surface else { continue }
            _ = ghostty_surface_binding_action(surface, action, UInt(action.lengthOfBytes(using: .utf8)))
        }
    }

    private func ensureQuickTerminalPanel(for workspaceID: Workspace.ID) -> QuickTerminalPanel {
        if let existing = quickTerminalPanels[workspaceID] {
            return existing
        }

        let panel = QuickTerminalPanel(frame: .zero)
        var configuration = GhosttySurfaceConfiguration()
        if let folder = store.workspace(with: workspaceID)?.rootFolder {
            configuration.workingDirectory = folder.path
        }
        let fontPref = AppPreferences.shared.terminalFontSize
        if fontPref > 0 { configuration.fontSize = fontPref }
        configuration.environmentVariables.merge(
            AgentHookBridge.shared.environmentVariables(
                workspaceID: workspaceID,
                entryID: nil,
                paneID: nil,
                terminalRole: "quick-terminal"
            )
        ) { _, new in new }
        panel.configure(runtime: runtime, configuration: configuration)

        panel.onResizeLive = { [weak self] newHeight in
            self?.applyQuickTerminalLiveHeight(newHeight, for: workspaceID)
        }
        panel.onResizeCommit = { [weak self] newHeight in
            self?.commitQuickTerminalHeight(newHeight, for: workspaceID)
        }
        panel.onClose = { [weak self] in
            self?.closeQuickTerminal(for: workspaceID)
        }

        quickTerminalPanels[workspaceID] = panel
        return panel
    }

    private func applyQuickTerminalLiveHeight(_ newHeight: CGFloat, for workspaceID: Workspace.ID) {
        guard let hostView = hostViews[workspaceID],
              let panel = quickTerminalPanels[workspaceID] else { return }
        let clamped = max(
            CGFloat(QuickTerminalState.minimumHeight),
            min(CGFloat(QuickTerminalState.maximumHeight), newHeight)
        )
        hostView.setBottomPanel(panel, height: clamped)
    }

    private func commitQuickTerminalHeight(_ newHeight: CGFloat, for workspaceID: Workspace.ID) {
        let clamped = max(
            CGFloat(QuickTerminalState.minimumHeight),
            min(CGFloat(QuickTerminalState.maximumHeight), newHeight)
        )
        store.update(workspaceID) { ws in
            ws.quickTerminal.height = Double(clamped)
        }
    }

    private func restoreFocusToActiveEntry(in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let entryID = workspace.activeEntryID else { return }
        let paneID = workspace.activePaneID ?? workspace.entry(with: entryID)?.splitTree.firstPaneID
        if let paneID {
            paneContentsByWorkspace[workspaceID]?[paneID]?.makeFirstResponder()
        }
    }

    private func showActiveWorkspaceIfNeeded() {
        if store.workspaces.isEmpty {
            displayedWorkspaceID = nil
            noWorkspacesView.updateRecents(RecentFolders.shared.urls)
            if noWorkspacesView.superview !== workspaceViewport {
                workspaceViewport.subviews.forEach { $0.removeFromSuperview() }
                workspaceViewport.addSubview(noWorkspacesView)
                noWorkspacesView.frame = workspaceViewport.bounds
            }
            return
        }

        guard let activeWorkspaceID = store.activeWorkspaceID,
              let hostView = hostViews[activeWorkspaceID] else {
            displayedWorkspaceID = nil
            workspaceViewport.subviews.forEach { $0.removeFromSuperview() }
            return
        }

        let didSwitchWorkspace = displayedWorkspaceID != activeWorkspaceID || workspaceViewport.subviews.first !== hostView
        if didSwitchWorkspace {
            workspaceViewport.subviews.forEach { $0.removeFromSuperview() }
            workspaceViewport.addSubview(hostView)
            hostView.frame = workspaceViewport.bounds
            displayedWorkspaceID = activeWorkspaceID
        }

        updateContainerActivation(in: activeWorkspaceID)

        if didSwitchWorkspace,
           let workspace = store.workspace(with: activeWorkspaceID),
           let activeEntryID = workspace.activeEntryID,
           !workspace.entries.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.store.activeWorkspaceID == activeWorkspaceID,
                      self.displayedWorkspaceID == activeWorkspaceID else {
                    return
                }
                self.activateEntry(activeEntryID, paneID: nil, in: activeWorkspaceID, scroll: false)
            }
        }
    }

    private func rebuildEntries(for workspace: Workspace) {
        guard runtime.isReady else { return }
        let workspaceID = workspace.id

        for entry in workspace.entries {
            for paneID in entry.splitTree.allPaneIDs() {
                if paneContentsByWorkspace[workspaceID]?[paneID] == nil {
                    let content: any WorkspaceEntryContent
                    switch entry.kind(for: paneID) {
                    case .terminal:
                        var configuration = GhosttySurfaceConfiguration()
                        if let rootFolder = workspace.rootFolder {
                            configuration.workingDirectory = rootFolder.path
                        }
                        content = makeTerminalContent(configuration: configuration, workspaceID: workspaceID, paneID: paneID, entryID: entry.id)
                    case .webView(let url):
                        content = makeWebViewContent(url: url, title: entry.title, workspaceID: workspaceID, entryID: entry.id, paneID: paneID)
                    case .image(let url):
                        content = makeImageContent(url: url, recentURLs: workspace.recentDocumentURLs, workspaceID: workspaceID, entryID: entry.id)
                    case .fileList(let url):
                        content = makeFileListContent(url: url, workspaceID: workspaceID, entryID: entry.id)
                    case .editor(let url):
                        do {
                            content = try makeEditorContent(url: url, workspaceID: workspaceID, entryID: entry.id)
                        } catch {
                            content = EditorErrorContent(url: url, error: error)
                        }
                    case .gitDiff(let url):
                        content = makeGitDiffContent(repositoryURL: url, workspaceID: workspaceID, entryID: entry.id)
                    case .codingAgent(let configuration):
                        content = makeCodingAgentContent(configuration: configuration, workspaceID: workspaceID, entryID: entry.id)
                    }
                    setPaneContent(content, paneID: paneID, in: workspaceID)
                }
            }

            if containersByWorkspace[workspaceID]?[entry.id] == nil {
                let container = makeContainerView(for: entry, workspaceID: workspaceID)
                setContainer(container, for: entry.id, in: workspaceID)
                container.setTree(entry.splitTree)
                stripViews[workspaceID]?.stripContent.addContainer(container)
                refreshRunningIndicator(entryID: entry.id, in: workspaceID)
            }
            containersByWorkspace[workspaceID]?[entry.id]?
                .setHasHistory(entryHasHistory(entry.id, in: workspaceID))
        }

        refreshIndices(in: workspaceID)
    }

    private func makeTerminalContent(
        configuration: GhosttySurfaceConfiguration,
        workspaceID: Workspace.ID,
        paneID: PaneID,
        entryID: WorkspaceEntry.ID
    ) -> TerminalContent {
        var configuration = configuration
        if configuration.fontSize == nil {
            let pref = AppPreferences.shared.terminalFontSize
            if pref > 0 { configuration.fontSize = pref }
        }
        configuration.environmentVariables.merge(
            AgentHookBridge.shared.environmentVariables(
                workspaceID: workspaceID,
                entryID: entryID,
                paneID: paneID,
                terminalRole: "entry"
            )
        ) { _, new in new }
        let content = TerminalContent(runtime: runtime, configuration: configuration)
        content.onTitleChange = { [weak self] newTitle in
            self?.handlePaneTitleChange(newTitle, entryID: entryID, paneID: paneID, in: workspaceID)
        }
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: paneID, in: workspaceID, scroll: false)
        }
        return content
    }

    private func makeWebViewContent(
        url: URL?,
        title: String,
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID,
        paneID: PaneID
    ) -> WebViewContent {
        let loadURL: URL? = (url?.absoluteString == "about:blank") ? nil : url
        let content = WebViewContent(initialURL: loadURL, title: title)
        content.onTitleChange = { [weak self] newTitle in
            self?.handleEntryTitleChange(newTitle, entryID: entryID, in: workspaceID)
        }
        content.onURLChange = { [weak self] url in
            self?.handleWebViewURLChange(url, entryID: entryID, paneID: paneID, in: workspaceID)
        }
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        }
        return content
    }

    private func makeImageContent(
        url: URL?,
        recentURLs: [URL],
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID
    ) -> ImageContent {
        let content = ImageContent(url: url, recentURLs: recentURLs)
        content.onTitleChange = { [weak self] newTitle in
            self?.handleEntryTitleChange(newTitle, entryID: entryID, in: workspaceID)
        }
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        }
        content.onChooseDocument = { [weak self] in
            self?.promptForImageFile(entryID: entryID, in: workspaceID)
        }
        content.onDocumentSelected = { [weak self] url in
            self?.handleImageDocumentSelected(url, entryID: entryID, in: workspaceID)
        }
        return content
    }

    private func makeFileListContent(
        url: URL,
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID
    ) -> FileListContent {
        let content = FileListContent(url: url)
        content.onTitleChange = { [weak self] newTitle in
            self?.handleEntryTitleChange(newTitle, entryID: entryID, in: workspaceID)
        }
        content.onOpenTerminalHere = { [weak self] folder in
            var configuration = GhosttySurfaceConfiguration()
            configuration.workingDirectory = folder.path
            self?.insertNewTerminalEntry(position: .afterActive, inheritedConfiguration: configuration)
        }
        content.onOpenFile = { [weak self] url in
            self?.insertNewEditorEntry(url: url)
        }
        content.onFileContextMenu = { [weak self] url, baseDirectory, view, point in
            self?.showFileContextMenu(for: url, baseDirectory: baseDirectory, in: view, at: point)
        }
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        }
        return content
    }

    private func makeEditorContent(
        url: URL,
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID,
        lspMode: EditorLspAttachmentMode = .createIfNeeded
    ) throws -> EditorContent {
        let rootURL = editorWorkspaceRootURL(for: workspaceID, documentURL: url)
        let content = try EditorContent(
            url: url,
            workspaceRootURL: rootURL,
            loadsLSPs: lspMode == .createIfNeeded
        )
        content.onTitleChange = { [weak self] newTitle in
            self?.handleEntryTitleChange(newTitle, entryID: entryID, in: workspaceID)
        }
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        }
        content.onOpenFile = { [weak self] url in
            self?.insertNewEditorEntry(url: url)
        }
        content.onOpenLocation = { [weak self] location in
            self?.openEditorLocation(location, in: workspaceID)
        }
        content.onFileURLChange = { [weak self] url in
            self?.handleEditorDocumentURLChange(url, entryID: entryID, in: workspaceID)
        }
        content.onVimModeChange = { [weak self] _ in
            self?.updateVimModeIndicators()
        }
        return content
    }

    private func editorWorkspaceRootURL(for workspaceID: Workspace.ID, documentURL: URL) -> URL {
        (store.workspace(with: workspaceID)?.rootFolder ?? documentURL.deletingLastPathComponent())
            .standardizedFileURL
    }

    private func refreshEditorWorkspaceRoots(for workspaceID: Workspace.ID) {
        let editors = (paneContentsByWorkspace[workspaceID] ?? [:]).values.compactMap { content -> EditorContent? in
            content as? EditorContent
        }
        for editor in editors {
            guard let url = editor.currentDocumentURL else { continue }
            editor.setWorkspaceRoot(editorWorkspaceRootURL(for: workspaceID, documentURL: url))
        }
    }

    private func openEditorLocation(_ location: EditorLocation, in workspaceID: Workspace.ID) {
        if let existing = existingEditorContent(for: location.url, in: workspaceID) {
            activateEntry(existing.entryID, paneID: existing.paneID, in: workspaceID, scroll: true)
            existing.content.jumpTo(row: location.row, column: location.column)
            return
        }

        if store.activeWorkspaceID != workspaceID {
            store.setActiveWorkspace(workspaceID)
        }
        guard let newEntryID = insertNewEditorEntry(url: location.url) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let workspace = self.store.workspace(with: workspaceID),
                  let entry = workspace.entry(with: newEntryID) else {
                return
            }
            let paneID = entry.splitTree.firstPaneID
            self.activateEntry(newEntryID, paneID: paneID, in: workspaceID, scroll: true)
            (self.paneContentsByWorkspace[workspaceID]?[paneID] as? EditorContent)?
                .jumpTo(row: location.row, column: location.column)
        }
    }

    private func existingEditorContent(
        for url: URL,
        in workspaceID: Workspace.ID
    ) -> (entryID: WorkspaceEntry.ID, paneID: PaneID, content: EditorContent)? {
        let targetURL = url.standardizedFileURL
        guard let workspace = store.workspace(with: workspaceID) else { return nil }

        for entry in workspace.entries {
            for paneID in entry.splitTree.allPaneIDs() {
                guard let content = paneContentsByWorkspace[workspaceID]?[paneID] as? EditorContent,
                      content.currentDocumentURL?.standardizedFileURL == targetURL else {
                    continue
                }
                return (entry.id, paneID, content)
            }
        }

        return nil
    }

    private func makeGitDiffContent(
        repositoryURL: URL,
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID
    ) -> GitDiffContent {
        let content = GitDiffContent(repositoryURL: repositoryURL)
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        }
        return content
    }

    private func makeCodingAgentContent(
        configuration: ACPAgentEntryConfiguration,
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID
    ) -> ACPAgentContent {
        let workingDirectory = workspaceWorkingDirectory(for: workspaceID).path
        var configuration = configuration
        configuration.client.environment.merge(
            AgentHookBridge.shared.environmentVariables(
                workspaceID: workspaceID,
                entryID: entryID,
                paneID: nil,
                terminalRole: "coding-agent"
            )
        ) { _, new in new }
        let content = ACPAgentContent(
            configuration: configuration,
            workingDirectory: workingDirectory,
            isVimBindingsEnabled: AppPreferences.shared.vimBindingsEnabled
        )
        content.onTitleChange = { [weak self] newTitle in
            self?.handleEntryTitleChange(newTitle, entryID: entryID, in: workspaceID)
        }
        content.onBecomeActive = { [weak self] in
            self?.activateEntry(entryID, paneID: nil, in: workspaceID, scroll: false)
        }
        content.onSessionIDChange = { [weak self] sessionID in
            self?.handleCodingAgentSessionIDChange(sessionID, entryID: entryID, in: workspaceID)
        }
        content.onPermissionRequest = { [weak content] request in
            let actions = request.options.enumerated().map { index, option in
                let text = "\(option.kind) \(option.name)".lowercased()
                let style: AgentAttentionActionStyle
                if text.contains("deny") || text.contains("reject") || text.contains("cancel") || text.contains("no") {
                    style = .destructive
                } else if index == 0 || text.contains("allow") || text.contains("approve") || text.contains("accept") {
                    style = .primary
                } else {
                    style = .secondary
                }
                return AgentAttentionAction(id: option.optionID, label: option.name, style: style)
            }
            let eventID = "acp-\(request.id)"
            AgentAttentionCenter.shared.submit(
                AgentAttentionEvent(
                    id: eventID,
                    source: .acp,
                    agent: configuration.client.name,
                    eventName: "session/request_permission",
                    kind: .permission,
                    title: "\(configuration.client.name) needs permission",
                    message: request.title,
                    detail: request.detail,
                    workspaceID: workspaceID.uuidString,
                    entryID: entryID.uuidString,
                    cwd: request.cwd ?? workingDirectory,
                    sessionID: configuration.sessionID,
                    toolName: request.risk,
                    command: request.command.joined(separator: " "),
                    actions: actions
                ),
                responseHandler: { response in
                    content?.resolvePermissionRequest(id: request.id, optionID: response.actionID)
                }
            )
        }
        content.onPermissionResolved = { permissionID in
            AgentAttentionCenter.shared.clearEvent(eventID: "acp-\(permissionID)")
        }
        content.onAgentResponse = { alert in
            AgentAttentionCenter.shared.submit(
                AgentAttentionEvent(
                    source: .acp,
                    agent: alert.agentName,
                    eventName: "session/agent_response",
                    kind: .idle,
                    title: alert.title,
                    message: alert.message,
                    detail: alert.detail,
                    workspaceID: workspaceID.uuidString,
                    entryID: entryID.uuidString,
                    cwd: alert.workingDirectory,
                    sessionID: alert.sessionID
                )
            )
        }
        return content
    }

    private func handleCodingAgentSessionIDChange(_ sessionID: String, entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            guard case .codingAgent(var configuration) = workspace.entries[index].kind else { return }
            guard configuration.sessionID != sessionID else { return }
            configuration.sessionID = sessionID
            workspace.entries[index].kind = .codingAgent(configuration)
        }
    }

    private func handleEntryTitleChange(_ newTitle: String, entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            guard workspace.entries[index].title != newTitle else { return }
            workspace.entries[index].title = newTitle
        }
        containersByWorkspace[workspaceID]?[entryID]?.updateTitle(newTitle)
        updateWindowTitleForActiveEntry()
    }

    private func handleWebViewURLChange(_ url: URL, entryID: WorkspaceEntry.ID, paneID: PaneID, in workspaceID: Workspace.ID) {
        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            guard case .webView(let currentURL) = workspace.entries[index].kind(for: paneID) else { return }
            guard currentURL != url else { return }
            workspace.entries[index].setKind(.webView(url), for: paneID)
        }
    }

    private func handleImageDocumentSelected(_ url: URL, entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        let standardizedURL = url.standardizedFileURL
        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            workspace.entries[index].kind = .image(standardizedURL)
            workspace.entries[index].title = standardizedURL.lastPathComponent
            Self.recordRecentDocument(standardizedURL, in: &workspace)
        }

        let recents = store.workspace(with: workspaceID)?.recentDocumentURLs ?? []
        if let paneID = store.workspace(with: workspaceID)?
            .entry(with: entryID)?
            .splitTree
            .firstPaneID,
           let content = paneContentsByWorkspace[workspaceID]?[paneID] as? ImageContent {
            content.displayDocument(standardizedURL, recentURLs: recents)
        }

        containersByWorkspace[workspaceID]?[entryID]?.updateTitle(standardizedURL.lastPathComponent)
        updateImageRecents(for: workspaceID)
        updateWindowTitleForActiveEntry()
        if !minimapOverlay.isHidden {
            updateMinimapContent()
        }
    }

    private func handleEditorDocumentURLChange(
        _ url: URL,
        entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID
    ) {
        let standardizedURL = url.standardizedFileURL
        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            workspace.entries[index].kind = .editor(standardizedURL)
            workspace.entries[index].title = standardizedURL.lastPathComponent.isEmpty
                ? standardizedURL.path
                : standardizedURL.lastPathComponent
            Self.recordRecentDocument(standardizedURL, in: &workspace)
        }

        containersByWorkspace[workspaceID]?[entryID]?.updateTitle(
            standardizedURL.lastPathComponent.isEmpty ? standardizedURL.path : standardizedURL.lastPathComponent
        )
        if let paneID = store.workspace(with: workspaceID)?
            .entry(with: entryID)?
            .splitTree
            .firstPaneID,
           let content = paneContentsByWorkspace[workspaceID]?[paneID] as? EditorContent {
            content.setWorkspaceRoot(editorWorkspaceRootURL(for: workspaceID, documentURL: standardizedURL))
        }
        updateWindowTitleForActiveEntry()
        if !minimapOverlay.isHidden {
            updateMinimapContent()
        }
    }

    private func presentEditorOpenError(_ error: Error, url: URL) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Could not open file"
        alert.informativeText = "\(url.path)\n\n\(error.localizedDescription)"
        alert.addButton(withTitle: "OK")

        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private static func recordRecentDocument(_ url: URL, in workspace: inout Workspace) {
        let standardizedURL = url.standardizedFileURL
        workspace.recentDocumentURLs.removeAll { $0.standardizedFileURL == standardizedURL }
        workspace.recentDocumentURLs.insert(standardizedURL, at: 0)
        if workspace.recentDocumentURLs.count > 10 {
            workspace.recentDocumentURLs = Array(workspace.recentDocumentURLs.prefix(10))
        }
    }

    private func updateImageRecents(for workspaceID: Workspace.ID) {
        guard let recents = store.workspace(with: workspaceID)?.recentDocumentURLs,
              let panes = paneContentsByWorkspace[workspaceID] else { return }
        for content in panes.values {
            (content as? ImageContent)?.updateRecents(recents)
        }
    }

    private func handlePaneTitleChange(_ newTitle: String, entryID: WorkspaceEntry.ID, paneID: PaneID, in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else { return }
        let firstPaneID = entry.splitTree.firstPaneID
        guard paneID == firstPaneID else { return }

        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            guard workspace.entries[index].title != newTitle else { return }
            workspace.entries[index].title = newTitle
        }
        containersByWorkspace[workspaceID]?[entryID]?.updateTitle(newTitle)
        updateWindowTitleForActiveEntry()
    }

    private func makeContainerView(
        for entry: WorkspaceEntry,
        workspaceID: Workspace.ID
    ) -> EntryContainerView {
        let container = EntryContainerView(
            entryID: entry.id,
            kind: entry.kind,
            title: entry.title,
            index: 0
        )
        container.paneViewProvider = { [weak self] paneID in
            self?.paneContentsByWorkspace[workspaceID]?[paneID]?.view
        }
        container.onDividerDrag = { [weak self] path, dividerIndex, delta, pairLength in
            self?.applyDividerDrag(
                entryID: entry.id,
                in: workspaceID,
                path: path,
                dividerIndex: dividerIndex,
                delta: delta,
                pairLength: pairLength
            )
        }

        container.entryWidthProvider = { [weak self] in
            guard let self,
                  let workspace = self.store.workspace(with: workspaceID),
                  let entry = workspace.entry(with: entry.id) else {
                return WorkspaceEntry.defaultWidth
            }
            return CGFloat(entry.width)
        }
        container.guideContainerProvider = { [weak self] in
            self?.stripViews[workspaceID]?.stripContent
        }
        container.onResizeCommit = { [weak self] delta in
            self?.applyResize(entryID: entry.id, in: workspaceID, delta: CGFloat(delta))
        }
        container.onActivate = { [weak self] in
            self?.activateWorkspace(workspaceID)
            self?.activateEntry(entry.id, paneID: nil, in: workspaceID, scroll: false)
        }
        container.onRevealRequest = { [weak self] in
            self?.stripViews[workspaceID]?.scrollEntryIntoView(entry.id, animated: true)
        }
        container.onCardDragStart = { [weak self, weak container] in
            guard let self,
                  let stripContent = self.stripViews[workspaceID]?.stripContent else {
                return
            }

            self.activateWorkspace(workspaceID)
            self.activateEntry(entry.id, paneID: nil, in: workspaceID, scroll: false)
            container?.setCardDragTranslation(0)

            let targetIndex = stripContent.reorderTargetIndex(for: entry.id, translationX: 0)
            stripContent.updateInsertionPreview(draggedEntryID: entry.id, targetIndex: targetIndex)
        }
        container.onCardDragChange = { [weak self, weak container] translationX in
            guard let stripContent = self?.stripViews[workspaceID]?.stripContent else {
                return
            }

            container?.setCardDragTranslation(translationX)
            let targetIndex = stripContent.reorderTargetIndex(for: entry.id, translationX: translationX)
            stripContent.updateInsertionPreview(draggedEntryID: entry.id, targetIndex: targetIndex)
        }
        container.onCardDragEnd = { [weak self, weak container] translationX in
            guard let self else {
                container?.resetCardDragTranslation(animated: true)
                return
            }

            guard let stripContent = self.stripViews[workspaceID]?.stripContent else {
                container?.resetCardDragTranslation(animated: true)
                return
            }

            let targetIndex = stripContent.reorderTargetIndex(for: entry.id, translationX: translationX)
            let visualOriginX = (container?.frame.origin.x ?? 0) + translationX
            if let targetIndex {
                self.moveEntry(entry.id, in: workspaceID, to: targetIndex, animated: true)
            }
            stripContent.clearInsertionPreview(animated: true)
            if let container {
                container.setCardDragTranslation(visualOriginX - container.frame.origin.x)
                container.resetCardDragTranslation(animated: true)
            }
        }
        container.onSplitRequest = { [weak self] in
            self?.splitActivePane(axis: .vertical, in: workspaceID, entryID: entry.id)
        }
        container.onCloseRequest = { [weak self] in
            self?.closeEntry(entry.id, in: workspaceID)
        }
        container.onHistoryRequest = { [weak self] in
            self?.showHistory(for: entry.id, in: workspaceID)
        }
        container.onVimModeToggleRequest = { [weak self] in
            self?.toggleVimMode(for: entry.id, in: workspaceID)
        }
        container.onEditorSaveRequest = { [weak self] in
            self?.editorContent(for: entry.id, in: workspaceID)?.save()
        }
        container.onEditorActionMenuRequest = { [weak self] anchorView in
            self?.editorContent(for: entry.id, in: workspaceID)?.showEditorActionsMenu(from: anchorView)
        }
        container.onCodingAgentPickerSelection = { [weak self] selection in
            switch selection {
            case .client(let clientID):
                self?.switchCodingAgentClient(entryID: entry.id, in: workspaceID, to: clientID)
            case .manage:
                SettingsWindowController.shared.present(tab: .agents)
            }
        }
        container.onCodingAgentPastConversationsRequest = { [weak self] in
            self?.presentPastCodingAgentConversations(entryID: entry.id, in: workspaceID)
        }
        configureCodingAgentPicker(for: entry, in: workspaceID, container: container)

        return container
    }

    private func editorContent(
        for entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID
    ) -> EditorContent? {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else {
            return nil
        }
        let paneID = workspace.activeEntryID == entryID
            ? (workspace.activePaneID.flatMap { entry.splitTree.contains($0) ? $0 : nil } ?? entry.splitTree.firstPaneID)
            : entry.splitTree.firstPaneID
        return paneContentsByWorkspace[workspaceID]?[paneID] as? EditorContent
    }

    private func refreshCodingAgentPickers() {
        for workspace in store.workspaces {
            for entry in workspace.entries {
                guard let container = containersByWorkspace[workspace.id]?[entry.id] else { continue }
                configureCodingAgentPicker(for: entry, in: workspace.id, container: container)
            }
        }
    }

    private func applyComposerVimPreferenceToCodingAgents() {
        let enabled = AppPreferences.shared.vimBindingsEnabled
        for contents in paneContentsByWorkspace.values {
            for content in contents.values {
                (content as? ACPAgentContent)?.setComposerVimBindingsEnabled(enabled)
            }
        }
    }

    private func configureCodingAgentPicker(
        for entry: WorkspaceEntry,
        in workspaceID: Workspace.ID,
        container: EntryContainerView
    ) {
        guard case .codingAgent(let configuration) = entry.kind else {
            container.setCodingAgentPicker(items: [], selectedClientID: nil)
            return
        }

        var items = ACPClientStore.shared.clients.map {
            CodingAgentPickerItem(id: $0.id, title: $0.name)
        }
        if !items.contains(where: { $0.id == configuration.client.id }) {
            items.insert(CodingAgentPickerItem(id: configuration.client.id, title: configuration.client.name), at: 0)
        }
        container.setCodingAgentPicker(items: items, selectedClientID: configuration.client.id)
    }

    private func presentPastCodingAgentConversations(entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID),
              case .codingAgent(let configuration) = entry.kind else { return }

        let paneID = entry.splitTree.allPaneIDs().first { paneID in
            paneContentsByWorkspace[workspaceID]?[paneID] is ACPAgentContent
        } ?? entry.splitTree.firstPaneID

        guard let content = paneContentsByWorkspace[workspaceID]?[paneID] as? ACPAgentContent else { return }

        Task {
            do {
                let conversations = try await content.listPastConversations()
                await MainActor.run {
                    self.showPastCodingAgentConversationsPicker(
                        conversations: conversations,
                        currentSessionID: configuration.sessionID,
                        clientName: configuration.client.name,
                        entryID: entryID,
                        workspaceID: workspaceID
                    )
                }
            } catch {
                await MainActor.run {
                    self.showCodingAgentConversationAlert(
                        title: "Past conversations unavailable",
                        message: error.localizedDescription
                    )
                }
            }
        }
    }

    private func showPastCodingAgentConversationsPicker(
        conversations: [ACPAgentPastConversation],
        currentSessionID: String?,
        clientName: String,
        entryID: WorkspaceEntry.ID,
        workspaceID: Workspace.ID
    ) {
        guard !conversations.isEmpty else {
            showCodingAgentConversationAlert(
                title: "No past conversations",
                message: "\(clientName) did not return any resumable conversations."
            )
            return
        }

        let picker = ACPPastConversationPickerView(
            conversations: conversations,
            currentSessionID: currentSessionID
        )
        let alert = NSAlert()
        alert.messageText = "Resume \(clientName) conversation"
        alert.informativeText = "Choose a previous ACP session to load into this card."
        alert.accessoryView = picker.view
        alert.addButton(withTitle: "Resume")
        alert.addButton(withTitle: "Cancel")

        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let conversation = picker.selectedConversation else { return }
            MainActor.assumeIsolated {
                self?.resumeCodingAgentConversation(
                    conversation,
                    entryID: entryID,
                    in: workspaceID
                )
            }
        }

        if let window {
            alert.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(alert.runModal())
        }
    }

    private func showCodingAgentConversationAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func resumeCodingAgentConversation(
        _ conversation: ACPAgentPastConversation,
        entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID
    ) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID),
              case .codingAgent(let currentConfiguration) = entry.kind else {
            return
        }

        guard currentConfiguration.sessionID != conversation.sessionID else { return }

        let replacementPaneIDs: [PaneID] = {
            let agentPaneIDs = entry.splitTree.allPaneIDs().filter { paneID in
                paneContentsByWorkspace[workspaceID]?[paneID] is ACPAgentContent
            }
            return agentPaneIDs.isEmpty ? [entry.splitTree.firstPaneID] : agentPaneIDs
        }()
        let newConfiguration = ACPAgentEntryConfiguration(
            client: currentConfiguration.client,
            sessionID: conversation.sessionID
        )
        let title = conversation.title

        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            workspace.entries[index].title = title
            workspace.entries[index].kind = .codingAgent(newConfiguration)
            workspace.activeEntryID = entryID
            if workspace.activePaneID == nil {
                workspace.activePaneID = replacementPaneIDs.first
            }
        }

        for paneID in replacementPaneIDs {
            removePaneContent(paneID, in: workspaceID)?.willClose()
            let content = makeCodingAgentContent(
                configuration: newConfiguration,
                workspaceID: workspaceID,
                entryID: entryID
            )
            setPaneContent(content, paneID: paneID, in: workspaceID)
        }

        if let updatedEntry = store.workspace(with: workspaceID)?.entry(with: entryID),
           let container = containersByWorkspace[workspaceID]?[entryID] {
            container.updateTitle(title)
            configureCodingAgentPicker(for: updatedEntry, in: workspaceID, container: container)
            container.setTree(updatedEntry.splitTree)
        }
        refreshRunningIndicator(entryID: entryID, in: workspaceID)
        refreshMaximizedOverlayIfNeeded()
        updateWindowTitleForActiveEntry()

        if let paneID = replacementPaneIDs.first {
            DispatchQueue.main.async { [weak self] in
                self?.activateEntry(entryID, paneID: paneID, in: workspaceID, scroll: false)
            }
        }
    }

    private func switchCodingAgentClient(entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID, to clientID: ACPClientConfiguration.ID) {
        guard let client = ACPClientStore.shared.client(id: clientID),
              let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID),
              case .codingAgent(let currentConfiguration) = entry.kind else {
            return
        }

        ACPClientStore.shared.selectClient(id: clientID)
        guard currentConfiguration.client.id != clientID else {
            if let container = containersByWorkspace[workspaceID]?[entryID] {
                configureCodingAgentPicker(for: entry, in: workspaceID, container: container)
            }
            return
        }

        let replacementPaneIDs: [PaneID] = {
            let agentPaneIDs = entry.splitTree.allPaneIDs().filter { paneID in
                paneContentsByWorkspace[workspaceID]?[paneID] is ACPAgentContent
            }
            return agentPaneIDs.isEmpty ? [entry.splitTree.firstPaneID] : agentPaneIDs
        }()
        let newConfiguration = ACPAgentEntryConfiguration(client: client)

        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            workspace.entries[index].title = client.name
            workspace.entries[index].kind = .codingAgent(newConfiguration)
            workspace.activeEntryID = entryID
            if workspace.activePaneID == nil {
                workspace.activePaneID = replacementPaneIDs.first
            }
        }

        for paneID in replacementPaneIDs {
            removePaneContent(paneID, in: workspaceID)?.willClose()
            let content = makeCodingAgentContent(
                configuration: newConfiguration,
                workspaceID: workspaceID,
                entryID: entryID
            )
            setPaneContent(content, paneID: paneID, in: workspaceID)
        }

        if let updatedEntry = store.workspace(with: workspaceID)?.entry(with: entryID),
           let container = containersByWorkspace[workspaceID]?[entryID] {
            container.updateTitle(client.name)
            configureCodingAgentPicker(for: updatedEntry, in: workspaceID, container: container)
            container.setTree(updatedEntry.splitTree)
        }
        refreshRunningIndicator(entryID: entryID, in: workspaceID)
        refreshMaximizedOverlayIfNeeded()
        updateWindowTitleForActiveEntry()

        if let paneID = replacementPaneIDs.first {
            DispatchQueue.main.async { [weak self] in
                self?.activateEntry(entryID, paneID: paneID, in: workspaceID, scroll: false)
            }
        }
    }

    private func entryHasHistory(_ entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) -> Bool {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID),
              !workspace.paneHistories.isEmpty else { return false }
        let paneIDs = Set(entry.splitTree.allPaneIDs())
        return workspace.paneHistories.contains { paneIDs.contains($0.paneID) }
    }

    private func refreshHistoryButtons(in workspaceID: Workspace.ID) {
        guard let containers = containersByWorkspace[workspaceID] else { return }
        for (entryID, container) in containers {
            container.setHasHistory(entryHasHistory(entryID, in: workspaceID))
        }
    }

    private func showHistory(for entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else { return }
        let paneIDs = entry.splitTree.allPaneIDs()
        let activePaneID = workspace.activePaneID.flatMap { paneIDs.contains($0) ? $0 : nil }
        let history: PaneHistory? = {
            if let activePaneID,
               let match = workspace.paneHistories.first(where: { $0.paneID == activePaneID }) {
                return match
            }
            return workspace.paneHistories.first(where: { paneIDs.contains($0.paneID) })
        }()
        guard let history else { return }

        if let existing = historyWindows[entryID] {
            existing.present(near: window)
            return
        }

        let controller = PaneHistoryWindowController(title: entry.title, text: history.text)
        historyWindows[entryID] = controller
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: controller.window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                _ = self?.historyWindows.removeValue(forKey: entryID)
            }
        }
        controller.present(near: window)
    }

    private func applyDividerDrag(
        entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID,
        path: [Int],
        dividerIndex: Int,
        delta: CGFloat,
        pairLength: CGFloat
    ) {
        guard pairLength > 0 else { return }
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else { return }

        let pair = pairAtPath(in: entry.splitTree, path: path, dividerIndex: dividerIndex)
        guard let (leftRatio, rightRatio) = pair else { return }
        let pairTotal = leftRatio + rightRatio
        let ratioDelta = Double(delta) * pairTotal / Double(pairLength)
        let newLeftRatio = leftRatio + ratioDelta

        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            workspace.entries[index].splitTree = workspace.entries[index].splitTree.updatingRatio(
                path: path,
                dividerIndex: dividerIndex,
                leftRatio: newLeftRatio
            )
        }

        if let newTree = store.workspace(with: workspaceID)?.entry(with: entryID)?.splitTree {
            containersByWorkspace[workspaceID]?[entryID]?.setTree(newTree)
        }
    }

    private func pairAtPath(in tree: SplitTree, path: [Int], dividerIndex: Int) -> (Double, Double)? {
        var current = tree
        for index in path {
            guard case .split(_, let children) = current, index < children.count else { return nil }
            current = children[index].tree
        }
        guard case .split(_, let children) = current,
              dividerIndex + 1 < children.count else { return nil }
        return (children[dividerIndex].ratio, children[dividerIndex + 1].ratio)
    }

    private func refreshRunningIndicator(entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else { return }
        let running = entry.splitTree.allPaneIDs().contains { paneID in
            paneContentsByWorkspace[workspaceID]?[paneID]?.isProcessAlive == true
        }
        containersByWorkspace[workspaceID]?[entryID]?.setRunningState(anyPaneRunning: running)
    }

    // MARK: - Splits

    private func splitActivePane(axis: SplitAxis, in workspaceID: Workspace.ID, entryID: WorkspaceEntry.ID) {
        guard runtime.isReady else { return }
        guard let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else { return }

        let targetPaneID: PaneID = {
            if let activePaneID = workspace.activePaneID, entry.splitTree.contains(activePaneID) {
                return activePaneID
            }
            return entry.splitTree.firstPaneID
        }()

        let newPaneID = UUID()
        var configuration = GhosttySurfaceConfiguration()
        if let rootFolder = workspace.rootFolder {
            configuration.workingDirectory = rootFolder.path
        }

        let newContent = makeTerminalContent(
            configuration: configuration,
            workspaceID: workspaceID,
            paneID: newPaneID,
            entryID: entryID
        )
        setPaneContent(newContent, paneID: newPaneID, in: workspaceID)

        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            workspace.entries[index].splitTree = workspace.entries[index].splitTree.splittingPane(
                targetPaneID,
                axis: axis,
                newPaneID: newPaneID
            )
            workspace.entries[index].setKind(.terminal, for: newPaneID)
            workspace.activePaneID = newPaneID
            workspace.activeEntryID = entryID
        }

        if let newTree = store.workspace(with: workspaceID)?.entry(with: entryID)?.splitTree {
            containersByWorkspace[workspaceID]?[entryID]?.setTree(newTree)
        }
        refreshRunningIndicator(entryID: entryID, in: workspaceID)

        DispatchQueue.main.async { [weak self] in
            self?.activateEntry(entryID, paneID: newPaneID, in: workspaceID, scroll: false)
        }
    }

    private func closeActivePaneIfSplit() {
        guard let workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entry(with: entryID) else {
            return
        }
        let paneIDs = entry.splitTree.allPaneIDs()
        guard paneIDs.count > 1 else { return }
        guard let paneID = workspace.activePaneID, paneIDs.contains(paneID) else { return }

        let workspaceID = workspace.id

        closePane(paneID: paneID, entryID: entryID, in: workspaceID, processAliveOverride: nil)
    }

    private func closePane(
        paneID: PaneID,
        entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID,
        processAliveOverride: Bool?
    ) {
        let shouldConfirmClose = processAliveOverride ?? (paneContentsByWorkspace[workspaceID]?[paneID]?.isProcessAlive == true)
        if shouldConfirmClose, !AppPreferences.shared.skipCloseConfirmation {
            confirmClosePane(paneID: paneID, entryID: entryID, in: workspaceID)
            return
        }
        performClosePane(paneID: paneID, entryID: entryID, in: workspaceID)
    }

    private func confirmClosePane(paneID: PaneID, entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Close pane?"
        alert.informativeText = "This pane still has a running terminal process."
        alert.addButton(withTitle: "Close Pane")
        alert.addButton(withTitle: "Cancel")

        if let window {
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertFirstButtonReturn else { return }
                MainActor.assumeIsolated {
                    self?.performClosePane(paneID: paneID, entryID: entryID, in: workspaceID)
                }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            performClosePane(paneID: paneID, entryID: entryID, in: workspaceID)
        }
    }

    private func performClosePane(paneID: PaneID, entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        removePaneContent(paneID, in: workspaceID)?.willClose()

        var nextActivePane: PaneID?
        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            let currentTree = workspace.entries[index].splitTree
            guard let updated = currentTree.removingPane(paneID) else { return }
            workspace.entries[index].splitTree = updated
            workspace.entries[index].removePaneKind(for: paneID)
            if workspace.activePaneID == paneID {
                nextActivePane = updated.firstPaneID
                workspace.activePaneID = nextActivePane
            }
        }

        if let newTree = store.workspace(with: workspaceID)?.entry(with: entryID)?.splitTree {
            containersByWorkspace[workspaceID]?[entryID]?.setTree(newTree)
        }
        refreshRunningIndicator(entryID: entryID, in: workspaceID)

        if let next = nextActivePane {
            DispatchQueue.main.async { [weak self] in
                self?.activateEntry(entryID, paneID: next, in: workspaceID, scroll: false)
            }
        }
    }

    private func focusNextPaneInActiveEntry(forward: Bool = true) {
        guard let workspace,
              let entryID = workspace.activeEntryID,
              let entry = workspace.entry(with: entryID) else { return }
        let panes = entry.splitTree.allPaneIDs()
        guard panes.count > 1 else { return }
        let currentPaneID = workspace.activePaneID ?? entry.splitTree.firstPaneID
        guard let currentIndex = panes.firstIndex(of: currentPaneID) else { return }
        let step = forward ? 1 : (panes.count - 1)
        let nextIndex = (currentIndex + step) % panes.count
        activateEntry(entryID, paneID: panes[nextIndex], in: workspace.id, scroll: false)
    }

    private func applyResize(entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID, delta: CGFloat) {
        guard abs(delta) > 0.5 else { return }
        guard let beforeWorkspace = store.workspace(with: workspaceID),
              let index = beforeWorkspace.entries.firstIndex(where: { $0.id == entryID }) else {
            return
        }

        let beforeWidth = CGFloat(beforeWorkspace.entries[index].width)
        let afterWidth = max(WorkspaceEntry.minimumWidth, min(WorkspaceEntry.maximumWidth, beforeWidth + delta))
        let appliedDelta = afterWidth - beforeWidth

        debugLogResizeState(
            phase: "before",
            workspace: beforeWorkspace,
            workspaceID: workspaceID,
            entryID: entryID,
            requestedDelta: delta,
            appliedDelta: appliedDelta,
            preserveFollowingEntries: false
        )

        store.update(workspaceID) { workspace in
            guard let index = workspace.entries.firstIndex(where: { $0.id == entryID }) else { return }
            let newWidth = Double(CGFloat(workspace.entries[index].width) + delta)
            workspace.entries[index].width = max(WorkspaceEntry.minimumWidth, min(WorkspaceEntry.maximumWidth, newWidth))
        }
        stripViews[workspaceID]?.stripContent.relayout()

        if let afterRelayoutWorkspace = store.workspace(with: workspaceID) {
            debugLogResizeState(
                phase: "after relayout",
                workspace: afterRelayoutWorkspace,
                workspaceID: workspaceID,
                entryID: entryID,
                requestedDelta: delta,
                appliedDelta: appliedDelta,
                preserveFollowingEntries: false
            )
        }

        if let activeEntryID = store.workspace(with: workspaceID)?.activeEntryID,
           activeEntryID == entryID,
           index == beforeWorkspace.entries.count - 1 {
            stripViews[workspaceID]?.scrollEntryIntoView(activeEntryID, animated: false)
        }

        if let finalWorkspace = store.workspace(with: workspaceID) {
            debugLogResizeState(
                phase: "after viewport",
                workspace: finalWorkspace,
                workspaceID: workspaceID,
                entryID: entryID,
                requestedDelta: delta,
                appliedDelta: appliedDelta,
                preserveFollowingEntries: false
            )
        }
    }

    private func updateTabBar() {
        let items = store.workspaces.map { workspace in
            let display = workspaceTabTitleDisplay(for: workspace)
            let branchName = workspaceTabBranchName(for: workspace, display: display)
            let labels = workspaceTabLabels(for: workspace, display: display, branchName: branchName)
            return WorkspaceTabItem(
                id: workspace.id,
                title: labels.title,
                entryCount: workspace.entries.count,
                branchName: labels.branchName,
                accentColor: workspace.accentColor.nsColor,
                hasAgentAttention: AgentAttentionCenter.shared.hasAttention(workspaceID: workspace.id),
                isActive: workspace.id == store.activeWorkspaceID
            )
        }
        tabBarView.updateTabs(items)
        newCardToolbarButton.isEnabled = store.activeWorkspace != nil
    }

    private func workspaceTabTitleDisplay(for workspace: Workspace) -> WorkspaceTabTitleDisplay {
        if let display = workspace.tabTitleDisplay {
            return display
        }
        return AppPreferences.shared.showGitBranchInWorkspaceTabs ? .folderAndBranch : .folderName
    }

    private func workspaceTabLabels(
        for workspace: Workspace,
        display: WorkspaceTabTitleDisplay,
        branchName: String?
    ) -> (title: String, branchName: String?) {
        let folderTitle = workspaceTabFolderTitle(for: workspace)
        let normalizedBranch = branchName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayableBranch = normalizedBranch?.isEmpty == false ? normalizedBranch : nil

        switch display {
        case .folderName:
            return (folderTitle, nil)
        case .branchName:
            return (displayableBranch ?? folderTitle, nil)
        case .folderAndBranch:
            return (folderTitle, displayableBranch)
        }
    }

    private func workspaceTabFolderTitle(for workspace: Workspace) -> String {
        let title = workspace.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            return title
        }
        if let rootFolder = workspace.rootFolder {
            return rootFolder.lastPathComponent.isEmpty ? rootFolder.path : rootFolder.lastPathComponent
        }
        return "Workspace"
    }

    private func workspaceTabBranchName(for workspace: Workspace, display: WorkspaceTabTitleDisplay) -> String? {
        guard display.showsBranch,
              let rootURL = workspace.rootFolder?.standardizedFileURL else {
            workspaceTabBranchCache.removeValue(forKey: workspace.id)
            workspaceTabBranchTasks.removeValue(forKey: workspace.id)?.cancel()
            workspaceTabBranchTaskRoots.removeValue(forKey: workspace.id)
            return nil
        }

        if let cache = workspaceTabBranchCache[workspace.id],
           cache.rootURL == rootURL {
            return cache.branchName
        }

        if workspaceTabBranchTaskRoots[workspace.id] != rootURL {
            workspaceTabBranchTasks.removeValue(forKey: workspace.id)?.cancel()
            loadWorkspaceTabBranchName(for: workspace.id, rootURL: rootURL)
        }
        return nil
    }

    private func loadWorkspaceTabBranchName(for workspaceID: Workspace.ID, rootURL: URL) {
        workspaceTabBranchTaskRoots[workspaceID] = rootURL
        workspaceTabBranchTasks[workspaceID] = Task { [weak self, workspaceID, rootURL] in
            let branchName = await Task.detached(priority: .utility) {
                WorkspaceStatusBarGitSummary.load(workingDirectory: rootURL)?.branch
            }.value

            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.workspaceTabBranchTaskRoots[workspaceID] == rootURL else {
                    return
                }
                self.workspaceTabBranchTasks[workspaceID] = nil
                self.workspaceTabBranchCache[workspaceID] = WorkspaceTabBranchCacheEntry(rootURL: rootURL, branchName: branchName)
                self.updateTabBar()
            }
        }
    }

    private func handleWorkspaceTabBranchPreferenceChanged() {
        updateTabBar()
    }

    private func updateWindowTitleForActiveEntry() {
        guard let workspace else {
            window?.title = "Cormac"
            return
        }

        let title: String
        if let activeEntry = workspace.activeEntry(), !activeEntry.title.isEmpty {
            title = "\(workspace.title) · \(activeEntry.title)"
        } else {
            title = workspace.title
        }
        window?.title = String.sanitizedForAppKit(title)
    }

    private func installErrorView(in window: NSWindow, message: String) {
        let label = NSTextField(labelWithString: message)
        label.alignment = .center
        label.textColor = .secondaryLabelColor
        label.frame = window.contentLayoutRect.insetBy(dx: 32, dy: 32)
        label.autoresizingMask = [.width, .height]
        window.contentView = label
    }

    private func refreshIndices(in workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID) else { return }
        for (index, entry) in workspace.entries.enumerated() {
            containersByWorkspace[workspaceID]?[entry.id]?.updateIndex(index)
        }
        stripViews[workspaceID]?.stripContent.relayout()
    }

    private func workspaceHasRunningProcess(_ workspaceID: Workspace.ID) -> Bool {
        (paneContentsByWorkspace[workspaceID] ?? [:]).values.contains { $0.isProcessAlive }
    }

    private func nextWorkspaceTitle() -> String {
        "Workspace \(store.workspaces.count + 1)"
    }

    private func pruneRemovedWorkspaceState() {
        let activeIDs = Set(store.workspaces.map(\.id))
        let cachedIDs = Set(hostViews.keys)
        for workspaceID in cachedIDs.subtracting(activeIDs) {
            destroyWorkspaceState(workspaceID)
        }
    }

    private func destroyWorkspaceState(_ workspaceID: Workspace.ID) {
        if let paneContents = paneContentsByWorkspace.removeValue(forKey: workspaceID) {
            for content in paneContents.values {
                content.willClose()
            }
        }
        containersByWorkspace.removeValue(forKey: workspaceID)
        stripViews.removeValue(forKey: workspaceID)?.removeFromSuperview()
        emptyStateViews.removeValue(forKey: workspaceID)?.removeFromSuperview()
        quickTerminalPanels.removeValue(forKey: workspaceID)?.removeFromSuperview()
        hostViews.removeValue(forKey: workspaceID)?.removeFromSuperview()
        workspaceTabBranchCache.removeValue(forKey: workspaceID)
        workspaceTabBranchTaskRoots.removeValue(forKey: workspaceID)
        workspaceTabBranchTasks.removeValue(forKey: workspaceID)?.cancel()
        if displayedWorkspaceID == workspaceID {
            displayedWorkspaceID = nil
        }
    }

    private func ensureStripView(for workspaceID: Workspace.ID) -> EntryStripView {
        if let stripView = stripViews[workspaceID] {
            return stripView
        }

        let stripView = EntryStripView(frame: rootContentView.bounds)
        stripView.frame = workspaceViewport.bounds
        stripView.autoresizingMask = [.width, .height]
        stripView.stripContent.entryWidthLookup = { [weak self] entryID in
            guard let self,
                  let workspace = self.store.workspace(with: workspaceID),
                  let entry = workspace.entry(with: entryID) else {
                return WorkspaceEntry.defaultWidth
            }
            return CGFloat(entry.width)
        }
        stripViews[workspaceID] = stripView
        return stripView
    }

    private func setPaneContent(_ content: any WorkspaceEntryContent, paneID: PaneID, in workspaceID: Workspace.ID) {
        var paneContents = paneContentsByWorkspace[workspaceID] ?? [:]
        paneContents[paneID] = content
        paneContentsByWorkspace[workspaceID] = paneContents
    }

    private func removePaneContent(_ paneID: PaneID, in workspaceID: Workspace.ID) -> (any WorkspaceEntryContent)? {
        var paneContents = paneContentsByWorkspace[workspaceID] ?? [:]
        let removed = paneContents.removeValue(forKey: paneID)
        paneContentsByWorkspace[workspaceID] = paneContents
        // Drop any captured scrollback bookmarks for the pane that's
        // going away — they're identified by paneID and would otherwise
        // leak across pane recycles in the same process.
        PaneBookmarkStore.shared.clear(paneID: paneID)
        return removed
    }

    private func setContainer(_ container: EntryContainerView, for entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) {
        var containers = containersByWorkspace[workspaceID] ?? [:]
        containers[entryID] = container
        containersByWorkspace[workspaceID] = containers
    }

    private func removeContainer(for entryID: WorkspaceEntry.ID, in workspaceID: Workspace.ID) -> EntryContainerView? {
        var containers = containersByWorkspace[workspaceID] ?? [:]
        let removed = containers.removeValue(forKey: entryID)
        containersByWorkspace[workspaceID] = containers
        return removed
    }

    // MARK: - NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        updateToolbarTabBarWidth()
        updateMinimapWidth()
        updateWorkspaceMinimapLayout()
        workNotesSidebar.viewportDidChange()
    }

    func windowWillClose(_ notification: Notification) {
        if let preferencesObserverToken {
            NotificationCenter.default.removeObserver(preferencesObserverToken)
            self.preferencesObserverToken = nil
        }
        if let acpClientsObserverToken {
            NotificationCenter.default.removeObserver(acpClientsObserverToken)
            self.acpClientsObserverToken = nil
        }
        if let agentAttentionObserverToken {
            NotificationCenter.default.removeObserver(agentAttentionObserverToken)
            self.agentAttentionObserverToken = nil
        }
        if let themeObserverToken {
            NotificationCenter.default.removeObserver(themeObserverToken)
            self.themeObserverToken = nil
        }
        if let storeObserverToken {
            store.removeObserver(storeObserverToken)
            self.storeObserverToken = nil
        }
        if let indexingObserverToken {
            IndexingStatus.shared.removeObserver(indexingObserverToken)
            self.indexingObserverToken = nil
        }
        statusBarRefreshTask?.cancel()
        statusBarRefreshTask = nil
        for task in workspaceTabBranchTasks.values {
            task.cancel()
        }
        workspaceTabBranchTasks.removeAll()
        workspaceTabBranchTaskRoots.removeAll()
        workspaceTabBranchCache.removeAll()

        for paneContents in paneContentsByWorkspace.values {
            for content in paneContents.values {
                content.willClose()
            }
        }
        workNotesSidebar.willClose()

        paneContentsByWorkspace.removeAll()
        containersByWorkspace.removeAll()
        hostViews.removeAll()
        stripViews.removeAll()
        emptyStateViews.removeAll()
    }

    private func debugLogResizeState(
        phase: String,
        workspace: Workspace,
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID,
        requestedDelta: CGFloat,
        appliedDelta: CGFloat,
        preserveFollowingEntries: Bool
    ) {
#if DEBUG
        let visibleRect = stripViews[workspaceID]?.scrollView.contentView.documentVisibleRect ?? .zero
        let contentFrame = stripViews[workspaceID]?.stripContent.frame ?? .zero
        let widths = workspace.entries.map { entry in
            "\(shortID(entry.id)):\(format(entry.width))"
        }.joined(separator: ", ")
        let frames = workspace.entries.map { entry in
            let frame = containersByWorkspace[workspaceID]?[entry.id]?.frame ?? .zero
            return "\(shortID(entry.id)):\(format(frame))"
        }.joined(separator: ", ")
        let targetFrame = containersByWorkspace[workspaceID]?[entryID]?.frame ?? .zero

        print(
            "[EntryResize] phase=\(phase) workspace=\(shortID(workspaceID)) target=\(shortID(entryID)) " +
            "requestedDelta=\(format(requestedDelta)) appliedDelta=\(format(appliedDelta)) " +
            "preserveFollowing=\(preserveFollowingEntries) " +
            "visibleRect=\(format(visibleRect)) contentFrame=\(format(contentFrame)) " +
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

    private func shortID(_ id: UUID) -> String {
        String(id.uuidString.prefix(6))
    }
}

@MainActor
// MARK: - Minimap

extension WorkspaceWindowController {
    /// Create the minimap overlay and wire its callbacks. Called once from
    /// `installContentView`.
    fileprivate func installMinimap() {
        minimapOverlay.translatesAutoresizingMaskIntoConstraints = false
        minimapOverlay.isHidden = true
        rootContentView.addSubview(minimapOverlay, positioned: .above, relativeTo: workspaceViewport)
        // Center horizontally and let the width flex: the overlay grows
        // from one compact tile on up to the viewport width minus a 16pt
        // margin on each side. The actual width constant is refreshed in
        // `updateMinimapWidth()` whenever the tile count or viewport
        // changes.
        let widthConstraint = minimapOverlay.widthAnchor.constraint(equalToConstant: 0)
        widthConstraint.priority = .required
        minimapWidthConstraint = widthConstraint
        NSLayoutConstraint.activate([
            minimapOverlay.centerXAnchor.constraint(equalTo: workspaceViewport.centerXAnchor),
            minimapOverlay.bottomAnchor.constraint(equalTo: workspaceViewport.bottomAnchor, constant: -6),
            minimapOverlay.heightAnchor.constraint(equalToConstant: Self.minimapHeight),
            widthConstraint,
        ])

        workspaceMinimapOverlay.translatesAutoresizingMaskIntoConstraints = false
        workspaceMinimapOverlay.isHidden = true
        rootContentView.addSubview(workspaceMinimapOverlay, positioned: .above, relativeTo: minimapOverlay)
        let workspaceWidthConstraint = workspaceMinimapOverlay.widthAnchor.constraint(equalToConstant: 0)
        let workspaceHeightConstraint = workspaceMinimapOverlay.heightAnchor.constraint(equalToConstant: 0)
        workspaceMinimapWidthConstraint = workspaceWidthConstraint
        workspaceMinimapHeightConstraint = workspaceHeightConstraint
        NSLayoutConstraint.activate([
            workspaceMinimapOverlay.centerXAnchor.constraint(equalTo: workspaceViewport.centerXAnchor),
            workspaceMinimapOverlay.bottomAnchor.constraint(
                equalTo: workspaceViewport.bottomAnchor,
                constant: -Self.workspaceMinimapBottomOffset
            ),
            workspaceWidthConstraint,
            workspaceHeightConstraint,
        ])

        minimapOverlay.onSelect = { [weak self] entryID in
            self?.handleMinimapSelect(entryID)
        }
        minimapOverlay.onSelectScope = { [weak self] scope in
            self?.handleMinimapScopeSelection(scope)
        }
        workspaceMinimapOverlay.onSelectWorkspace = { [weak self] workspaceID in
            self?.handleWorkspaceMinimapWorkspaceSelect(workspaceID)
        }
        workspaceMinimapOverlay.onSelectEntry = { [weak self] workspaceID, entryID in
            self?.handleWorkspaceMinimapEntrySelect(entryID, in: workspaceID)
        }
        workspaceMinimapOverlay.onSelectScope = { [weak self] scope in
            self?.handleMinimapScopeSelection(scope)
        }
        minimapOverlay.onMouseInside = { [weak self] inside in
            self?.handleMinimapMouseInside(inside)
        }
    }

    private func showMinimap(transitioningFrom outgoingView: NSView? = nil) {
        let shouldAnimate = outgoingView.map { $0 !== minimapOverlay && !$0.isHidden } ?? false
        if shouldAnimate {
            minimapOverlay.alphaValue = 0
        }
        if minimapOverlay.isHidden {
            minimapOverlay.isHidden = false
            updateMinimapContent()
            startMinimapRefreshTimer()
        } else {
            updateMinimapContent()
        }
        minimapAutoHideWorkItem?.cancel()
        minimapAutoHideWorkItem = nil

        if shouldAnimate, let outgoingView {
            rootContentView.layoutSubtreeIfNeeded()
            animateMinimapScopeTransition(from: outgoingView, to: minimapOverlay)
        } else {
            resetMinimapTransitionAppearance(for: minimapOverlay)
        }
    }

    private func hideMinimap(animated: Bool = false) {
        minimapAutoHideWorkItem?.cancel()
        minimapAutoHideWorkItem = nil
        hideMinimapView(minimapOverlay, animated: animated) { [weak self] in
            guard let self else { return }
            if self.workspaceMinimapOverlay.isHidden {
                self.stopMinimapRefreshTimer()
            }
        }
    }

    private func showWorkspaceMinimap(transitioningFrom outgoingView: NSView? = nil) {
        minimapAutoHideWorkItem?.cancel()
        minimapAutoHideWorkItem = nil

        let shouldAnimate = outgoingView.map { $0 !== workspaceMinimapOverlay && !$0.isHidden } ?? false
        if shouldAnimate {
            workspaceMinimapOverlay.alphaValue = 0
        }
        if workspaceMinimapOverlay.isHidden {
            workspaceMinimapOverlay.isHidden = false
            updateWorkspaceMinimapContent()
            startMinimapRefreshTimer()
        } else {
            updateWorkspaceMinimapContent()
        }

        if shouldAnimate, let outgoingView {
            rootContentView.layoutSubtreeIfNeeded()
            animateMinimapScopeTransition(from: outgoingView, to: workspaceMinimapOverlay)
        } else {
            resetMinimapTransitionAppearance(for: workspaceMinimapOverlay)
        }
    }

    private func hideWorkspaceMinimap(animated: Bool = false) {
        hideMinimapView(workspaceMinimapOverlay, animated: animated) { [weak self] in
            guard let self else { return }
            if self.minimapOverlay.isHidden {
                self.stopMinimapRefreshTimer()
            }
        }
    }

    private func handleMinimapScopeSelection(_ scope: MinimapScope) {
        switch scope {
        case .currentWorkspace:
            if minimapPinned || (!minimapOverlay.isHidden && workspaceMinimapOverlay.isHidden) {
                return
            }
            if workspaceMinimapPinned || !workspaceMinimapOverlay.isHidden {
                transitionToCurrentWorkspaceMinimap()
            } else {
                minimapPinned = true
                showMinimap()
                activateMinimapKeyInput()
            }
        case .allWorkspaces:
            if workspaceMinimapPinned || !workspaceMinimapOverlay.isHidden {
                return
            }
            if minimapPinned || !minimapOverlay.isHidden {
                transitionToAllWorkspacesMinimap()
            } else {
                workspaceMinimapPinned = true
                workspaceMinimapSelectedWorkspaceID = nil
                workspaceMinimapPendingEntryID = nil
                showWorkspaceMinimap()
                activateWorkspaceMinimapKeyInput()
            }
        }
    }

    private func transitionToCurrentWorkspaceMinimap() {
        let previousResponder = workspaceMinimapPreviousResponder
            ?? firstResponder(excluding: workspaceMinimapOverlay)

        workspaceMinimapPinned = false
        workspaceMinimapSelectedWorkspaceID = nil
        workspaceMinimapPendingEntryID = nil
        workspaceMinimapOverlay.setKeyInputEnabled(false)
        workspaceMinimapOverlay.onKey = nil
        workspaceMinimapPreviousResponder = nil

        minimapPinned = true
        minimapPendingEntryID = nil
        withAnimation(.easeInOut(duration: Self.minimapScopeTransitionDuration)) {
            workspaceMinimapOverlay.setSelectedScope(.currentWorkspace)
        }
        showMinimap(transitioningFrom: workspaceMinimapOverlay)
        activateMinimapKeyInput(previousResponder: previousResponder)
    }

    private func transitionToAllWorkspacesMinimap() {
        let previousResponder = minimapPreviousResponder
            ?? firstResponder(excluding: minimapOverlay)

        minimapPinned = false
        minimapPendingEntryID = nil
        minimapOverlay.setKeyInputEnabled(false)
        minimapOverlay.onKey = nil
        minimapPreviousResponder = nil

        workspaceMinimapPinned = true
        workspaceMinimapSelectedWorkspaceID = nil
        workspaceMinimapPendingEntryID = nil
        withAnimation(.easeInOut(duration: Self.minimapScopeTransitionDuration)) {
            minimapOverlay.setSelectedScope(.allWorkspaces)
        }
        showWorkspaceMinimap(transitioningFrom: minimapOverlay)
        activateWorkspaceMinimapKeyInput(previousResponder: previousResponder)
    }

    private func firstResponder(excluding excluded: NSResponder) -> NSResponder? {
        guard let responder = window?.firstResponder, responder !== excluded else {
            return nil
        }
        return responder
    }

    private func animateMinimapScopeTransition(from outgoingView: NSView, to incomingView: NSView) {
        minimapScopeTransitionID += 1
        let transitionID = minimapScopeTransitionID
        resetMinimapTransitionAppearance(for: incomingView)
        resetMinimapTransitionAppearance(for: outgoingView)
        incomingView.alphaValue = 0
        outgoingView.alphaValue = 1

        animateMinimapTranslation(on: incomingView, from: -6, to: 0)
        animateMinimapTranslation(on: outgoingView, from: 0, to: 6)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.minimapScopeTransitionDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            incomingView.animator().alphaValue = 1
            outgoingView.animator().alphaValue = 0
        } completionHandler: { [weak self, weak outgoingView, weak incomingView] in
            MainActor.assumeIsolated {
                guard let self, transitionID == self.minimapScopeTransitionID else { return }
                if let outgoingView {
                    self.finishMinimapTransitionHide(outgoingView)
                }
                if let incomingView {
                    self.resetMinimapTransitionAppearance(for: incomingView)
                }
            }
        }
    }

    private func hideMinimapView(
        _ view: NSView,
        animated: Bool,
        completion: @escaping @MainActor @Sendable () -> Void
    ) {
        guard !view.isHidden else {
            completion()
            return
        }
        if !animated {
            finishMinimapTransitionHide(view)
            completion()
            return
        }

        minimapScopeTransitionID += 1
        let transitionID = minimapScopeTransitionID
        resetMinimapTransitionAppearance(for: view)
        animateMinimapTranslation(on: view, from: 0, to: 5)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.minimapScopeTransitionDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view.animator().alphaValue = 0
        } completionHandler: { [weak self, weak view] in
            MainActor.assumeIsolated {
                guard let self, transitionID == self.minimapScopeTransitionID, let view else { return }
                self.finishMinimapTransitionHide(view)
                completion()
            }
        }
    }

    private func animateMinimapTranslation(on view: NSView, from: CGFloat, to: CGFloat) {
        guard let layer = view.layer else { return }
        layer.removeAnimation(forKey: "minimapScopeTransitionY")
        layer.transform = CATransform3DMakeTranslation(0, to, 0)
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = Self.minimapScopeTransitionDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "minimapScopeTransitionY")
    }

    private func finishMinimapTransitionHide(_ view: NSView) {
        view.isHidden = true
        resetMinimapTransitionAppearance(for: view)
    }

    private func resetMinimapTransitionAppearance(for view: NSView) {
        view.alphaValue = 1
        view.layer?.removeAnimation(forKey: "minimapScopeTransitionY")
        view.layer?.transform = CATransform3DIdentity
    }

    /// Cancel any pending auto-hide and schedule a fresh one. Called on
    /// mouseExit of the minimap itself while it is in an unpinned state.
    private func scheduleMinimapAutoHide() {
        if minimapPinned { return }
        if minimapOverlay.isHidden { return }
        minimapAutoHideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.minimapPinned else { return }
            self.hideMinimap()
        }
        minimapAutoHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.minimapAutoHideDelay, execute: work)
    }

    private func handleMinimapMouseInside(_ inside: Bool) {
        if inside {
            minimapAutoHideWorkItem?.cancel()
            minimapAutoHideWorkItem = nil
        } else {
            scheduleMinimapAutoHide()
        }
    }

    private func handleMinimapSelect(_ entryID: WorkspaceEntry.ID) {
        guard let workspaceID = store.activeWorkspaceID else { return }
        focusEntry(entryID, in: workspaceID, focusPrimaryInput: true)
        if !minimapPinned {
            hideMinimap()
        } else {
            updateMinimapContent()
        }
    }

    private func startMinimapRefreshTimer() {
        stopMinimapRefreshTimer()
        let timer = Timer(timeInterval: Self.minimapRefreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshMinimapPreviews()
            }
        }
        minimapRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopMinimapRefreshTimer() {
        minimapRefreshTimer?.invalidate()
        minimapRefreshTimer = nil
    }

    private func updateMinimapContent() {
        guard let workspace = currentMinimapWorkspace() else {
            minimapOverlay.update([], hasWorkspaceAttention: false, selectedScope: .currentWorkspace)
            updateMinimapWidth()
            return
        }
        let pendingID = minimapPendingEntryID
        // When no pending card is set, digits belong to the currently
        // focused entry so ⌘. then "1" still jumps somewhere useful
        // without a letter hop.
        let digitOwner = pendingID ?? workspace.activeEntryID

        let tiles = minimapTiles(for: workspace, pendingID: pendingID, digitOwner: digitOwner)
        minimapOverlay.update(
            tiles,
            hasWorkspaceAttention: AgentAttentionCenter.shared.hasAttention(workspaceID: workspace.id),
            selectedScope: .currentWorkspace
        )
        updateMinimapWidth()
    }

    private func minimapTiles(
        for workspace: Workspace,
        pendingID: WorkspaceEntry.ID?,
        digitOwner: WorkspaceEntry.ID?
    ) -> [MinimapTileData] {
        let panes = paneContentsByWorkspace[workspace.id] ?? [:]
        let activePaneID = workspace.activePaneID

        return workspace.entries.enumerated().map { (idx, entry) in
            let paneIDs = entry.splitTree.allPaneIDs()
            let attentionState = AgentAttentionCenter.shared.entryState(
                workspaceID: workspace.id,
                entryID: entry.id
            )
            let attentionTargets = agentAttentionTargets(for: entry, in: workspace.id)
            let showsDigits = entry.id == digitOwner && paneIDs.count > 1
            var paneInfos: [PaneID: MinimapTileData.PaneInfo] = [:]
            paneInfos.reserveCapacity(paneIDs.count)
            for (pidx, paneID) in paneIDs.enumerated() {
                let content = panes[paneID]
                paneInfos[paneID] = MinimapTileData.PaneInfo(
                    title: content?.title ?? "",
                    isAlive: content?.isProcessAlive ?? false,
                    digit: showsDigits ? Self.digitLabel(for: pidx) : nil,
                    isActivePane: entry.id == workspace.activeEntryID
                        && paneID == activePaneID,
                    hasAgentAttention: attentionTargets.paneIDs.contains(paneID)
                )
            }
            return MinimapTileData(
                entryID: entry.id,
                index: idx + 1,
                letter: Self.letterLabel(for: idx),
                kind: entry.kind,
                splitTree: entry.splitTree,
                panes: paneInfos,
                isActive: entry.id == workspace.activeEntryID,
                isPending: entry.id == pendingID,
                hasAgentAttention: attentionState.hasAnyAttention
            )
        }
    }

    private func updateWorkspaceMinimapContent() {
        if let selectedID = workspaceMinimapSelectedWorkspaceID,
           store.workspace(with: selectedID) == nil {
            workspaceMinimapSelectedWorkspaceID = nil
            workspaceMinimapPendingEntryID = nil
        }
        if let selectedID = workspaceMinimapSelectedWorkspaceID,
           let pendingEntryID = workspaceMinimapPendingEntryID,
           store.workspace(with: selectedID)?.entry(with: pendingEntryID) == nil {
            workspaceMinimapPendingEntryID = nil
        }

        let selectedWorkspaceID = workspaceMinimapSelectedWorkspaceID
        let activeWorkspaceID = store.activeWorkspaceID
        let rows = store.workspaces.enumerated().map { index, workspace in
            let pendingID = workspace.id == selectedWorkspaceID ? workspaceMinimapPendingEntryID : nil
            return WorkspaceMinimapRowData(
                workspaceID: workspace.id,
                index: index + 1,
                selector: Self.digitLabel(for: index),
                title: workspace.title,
                workingDirectory: Self.shortWorkingDirectoryLabel(for: workspace.rootFolder),
                accentColor: workspace.accentColor.nsColor,
                tiles: minimapTiles(
                    for: workspace,
                    pendingID: pendingID,
                    digitOwner: pendingID
                ),
                isActive: workspace.id == activeWorkspaceID,
                isSelected: workspace.id == selectedWorkspaceID,
                hasAgentAttention: AgentAttentionCenter.shared.hasAttention(workspaceID: workspace.id)
            )
        }

        workspaceMinimapOverlay.update(rows, selectedScope: .allWorkspaces)
        updateWorkspaceMinimapLayout()
    }

    fileprivate func updateWorkspaceMinimapLayout() {
        guard let widthConstraint = workspaceMinimapWidthConstraint,
              let heightConstraint = workspaceMinimapHeightConstraint else {
            return
        }
        let availableWidth = max(0, workspaceViewport.bounds.width - 40)
        if availableWidth > 0 {
            widthConstraint.constant = min(workspaceMinimapOverlay.idealWidth, availableWidth)
        } else {
            widthConstraint.constant = workspaceMinimapOverlay.idealWidth
        }

        let availableHeight = max(110, workspaceViewport.bounds.height - 54)
        heightConstraint.constant = min(workspaceMinimapOverlay.idealHeight, availableHeight)
    }

    private static func shortWorkingDirectoryLabel(for url: URL?) -> String {
        guard let url else { return "No working directory" }
        if !url.isFileURL {
            return String.sanitizedForAppKit(url.absoluteString)
        }

        let path = url.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return String.sanitizedForAppKit(path)
    }

    /// Letter assigned to the Nth entry — `"a"` through `"z"`, then `"A"`
    /// through `"Z"`. Returns `nil` for N ≥ 52 (we've run out of letters
    /// but the mouse still works).
    static func letterLabel(for index: Int) -> String? {
        if index < 0 { return nil }
        if index < 26 {
            return String(UnicodeScalar(UInt8(Character("a").asciiValue! + UInt8(index))))
        }
        if index < 52 {
            return String(UnicodeScalar(UInt8(Character("A").asciiValue! + UInt8(index - 26))))
        }
        return nil
    }

    /// Digit assigned to the Nth pane — `"1"` through `"9"`, then `"0"`
    /// for the tenth pane. `nil` beyond that.
    static func digitLabel(for index: Int) -> String? {
        if index < 0 || index > 9 { return nil }
        if index == 9 { return "0" }
        return String(index + 1)
    }

    /// Resize the minimap so it matches its tile count (target 150 pt per
    /// tile), clamped to the workspace viewport. Called whenever tiles
    /// change or the window resizes.
    fileprivate func updateMinimapWidth() {
        guard let constraint = minimapWidthConstraint else { return }
        let ideal = minimapOverlay.idealWidth
        let available = max(0, workspaceViewport.bounds.width - 32)
        constraint.constant = min(ideal, available)
    }

    private func refreshMinimapPreviews() {
        let regularVisible = !minimapOverlay.isHidden
        let workspaceVisible = !workspaceMinimapOverlay.isHidden
        guard regularVisible || workspaceVisible else { return }
        if regularVisible {
            updateMinimapContent()
        }
        if workspaceVisible {
            updateWorkspaceMinimapContent()
        }
    }

    private func currentMinimapWorkspace() -> Workspace? {
        guard let id = store.activeWorkspaceID else { return nil }
        return store.workspace(with: id)
    }

    // MARK: - Pinned-minimap keyboard input

    /// Wire the overlay as first responder and install the key handler so
    /// pinned-mode keystrokes jump between cards and panes.
    fileprivate func activateMinimapKeyInput(previousResponder: NSResponder? = nil) {
        minimapOverlay.setKeyInputEnabled(true)
        minimapOverlay.onKey = { [weak self] event in
            self?.handleMinimapKeyDown(event) ?? false
        }
        minimapPreviousResponder = previousResponder ?? window?.firstResponder
        _ = window?.makeFirstResponder(minimapOverlay)
    }

    /// Tear down pinned-mode state and optionally move focus back to the
    /// responder that held it before the minimap took over (the common
    /// case when the user hits Escape).
    fileprivate func dismissPinnedMinimap(restoreFocus: Bool) {
        minimapPinned = false
        minimapPendingEntryID = nil
        minimapOverlay.setKeyInputEnabled(false)
        minimapOverlay.onKey = nil
        hideMinimap()

        if restoreFocus,
           let previous = minimapPreviousResponder as? NSView,
           previous.window === window,
           window?.firstResponder === minimapOverlay {
            _ = window?.makeFirstResponder(previous)
        }
        minimapPreviousResponder = nil
    }

    fileprivate func activateWorkspaceMinimapKeyInput(previousResponder: NSResponder? = nil) {
        workspaceMinimapOverlay.setKeyInputEnabled(true)
        workspaceMinimapOverlay.onKey = { [weak self] event in
            self?.handleWorkspaceMinimapKeyDown(event) ?? false
        }
        workspaceMinimapPreviousResponder = previousResponder ?? window?.firstResponder
        _ = window?.makeFirstResponder(workspaceMinimapOverlay)
    }

    fileprivate func dismissWorkspaceMinimap(restoreFocus: Bool) {
        workspaceMinimapPinned = false
        workspaceMinimapSelectedWorkspaceID = nil
        workspaceMinimapPendingEntryID = nil
        workspaceMinimapOverlay.setKeyInputEnabled(false)
        workspaceMinimapOverlay.onKey = nil
        hideWorkspaceMinimap()

        if restoreFocus,
           let previous = workspaceMinimapPreviousResponder as? NSView,
           previous.window === window,
           window?.firstResponder === workspaceMinimapOverlay {
            _ = window?.makeFirstResponder(previous)
        }
        workspaceMinimapPreviousResponder = nil
    }

    /// Dispatch a single keystroke while the minimap is pinned. Returns
    /// `true` to swallow the event, `false` to let the responder chain
    /// have it (e.g. Tab-like navigation keys we don't want to eat).
    fileprivate func handleMinimapKeyDown(_ event: NSEvent) -> Bool {
        if event.keyCode == 0x35 { // Escape
            dismissPinnedMinimap(restoreFocus: true)
            return true
        }
        guard let chars = event.charactersIgnoringModifiers, chars.count == 1 else {
            return false
        }
        let ch = chars.first!
        if let paneIndex = Self.digitIndex(for: ch) {
            return handleMinimapDigit(paneIndex: paneIndex)
        }
        if let entryIndex = Self.letterIndex(for: ch) {
            return handleMinimapLetter(entryIndex: entryIndex)
        }
        return false
    }

    fileprivate func handleWorkspaceMinimapKeyDown(_ event: NSEvent) -> Bool {
        if event.keyCode == 0x35 { // Escape
            dismissWorkspaceMinimap(restoreFocus: true)
            return true
        }
        guard let chars = event.charactersIgnoringModifiers, chars.count == 1 else {
            return false
        }
        let ch = chars.first!
        if let index = Self.digitIndex(for: ch) {
            if workspaceMinimapSelectedWorkspaceID != nil,
               workspaceMinimapPendingEntryID != nil {
                return handleWorkspaceMinimapPaneDigit(paneIndex: index)
            }
            return handleWorkspaceMinimapWorkspaceDigit(workspaceIndex: index)
        }
        if let entryIndex = Self.letterIndex(for: ch) {
            return handleWorkspaceMinimapLetter(entryIndex: entryIndex)
        }
        return false
    }

    private func handleWorkspaceMinimapWorkspaceDigit(workspaceIndex: Int) -> Bool {
        guard store.workspaces.indices.contains(workspaceIndex) else { return true }
        handleWorkspaceMinimapWorkspaceSelect(store.workspaces[workspaceIndex].id)
        return true
    }

    private func handleWorkspaceMinimapWorkspaceSelect(_ workspaceID: Workspace.ID) {
        guard let workspace = store.workspace(with: workspaceID) else { return }
        if workspace.entries.isEmpty {
            activateWorkspace(workspaceID)
            dismissWorkspaceMinimap(restoreFocus: false)
            return
        }
        workspaceMinimapSelectedWorkspaceID = workspaceID
        workspaceMinimapPendingEntryID = nil
        updateWorkspaceMinimapContent()
    }

    private func handleWorkspaceMinimapEntrySelect(
        _ entryID: WorkspaceEntry.ID,
        in workspaceID: Workspace.ID
    ) {
        focusEntry(entryID, in: workspaceID, focusPrimaryInput: true)
        dismissWorkspaceMinimap(restoreFocus: false)
    }

    private func handleWorkspaceMinimapLetter(entryIndex: Int) -> Bool {
        guard let workspaceID = workspaceMinimapSelectedWorkspaceID,
              let workspace = store.workspace(with: workspaceID) else {
            return true
        }
        let entries = workspace.entries
        guard entryIndex < entries.count else { return true }
        let entry = entries[entryIndex]
        let paneIDs = entry.splitTree.allPaneIDs()

        if paneIDs.count <= 1 {
            focusEntry(entry.id, in: workspaceID, focusPrimaryInput: true)
            dismissWorkspaceMinimap(restoreFocus: false)
            return true
        }

        workspaceMinimapPendingEntryID = entry.id
        updateWorkspaceMinimapContent()
        return true
    }

    private func handleWorkspaceMinimapPaneDigit(paneIndex: Int) -> Bool {
        guard let workspaceID = workspaceMinimapSelectedWorkspaceID,
              let entryID = workspaceMinimapPendingEntryID,
              let workspace = store.workspace(with: workspaceID),
              let entry = workspace.entry(with: entryID) else {
            return true
        }
        let paneIDs = entry.splitTree.allPaneIDs()
        guard paneIndex < paneIDs.count else { return true }

        focusPane(entryID: entryID, paneID: paneIDs[paneIndex], in: workspaceID, focusPrimaryInput: true)
        dismissWorkspaceMinimap(restoreFocus: false)
        return true
    }

    private func handleMinimapLetter(entryIndex: Int) -> Bool {
        guard let workspaceID = store.activeWorkspaceID,
              let workspace = store.workspace(with: workspaceID) else { return true }
        let entries = workspace.entries
        guard entryIndex < entries.count else { return true } // eat but ignore
        let entry = entries[entryIndex]
        let paneIDs = entry.splitTree.allPaneIDs()

        if paneIDs.count <= 1 {
            // Single-pane (or non-terminal) card: jump straight to it.
            focusEntry(entry.id, in: workspaceID, focusPrimaryInput: true)
            dismissPinnedMinimap(restoreFocus: false)
            return true
        }

        // Multi-pane card: mark it pending and redraw so its pane rows
        // show their digits. The next digit keystroke picks the pane.
        minimapPendingEntryID = entry.id
        updateMinimapContent()
        return true
    }

    private func handleMinimapDigit(paneIndex: Int) -> Bool {
        guard let workspaceID = store.activeWorkspaceID,
              let workspace = store.workspace(with: workspaceID) else { return true }
        let targetEntryID = minimapPendingEntryID ?? workspace.activeEntryID
        guard let entryID = targetEntryID,
              let entry = workspace.entry(with: entryID) else { return true }
        let paneIDs = entry.splitTree.allPaneIDs()
        guard paneIndex < paneIDs.count else { return true } // eat but ignore

        focusPane(entryID: entryID, paneID: paneIDs[paneIndex], in: workspaceID, focusPrimaryInput: true)
        dismissPinnedMinimap(restoreFocus: false)
        return true
    }

    /// Inverse of `letterLabel(for:)`: 0..25 for a-z, 26..51 for A-Z,
    /// `nil` for anything else. Private because only the key dispatcher
    /// consumes this.
    private static func letterIndex(for ch: Character) -> Int? {
        guard let ascii = ch.asciiValue else { return nil }
        if ascii >= 0x61 && ascii <= 0x7A { return Int(ascii - 0x61) }        // 'a'..'z'
        if ascii >= 0x41 && ascii <= 0x5A { return Int(ascii - 0x41) + 26 }   // 'A'..'Z'
        return nil
    }

    /// Inverse of `digitLabel(for:)`: `"1"..."9"` → 0..8, `"0"` → 9.
    private static func digitIndex(for ch: Character) -> Int? {
        guard let ascii = ch.asciiValue else { return nil }
        if ascii == 0x30 { return 9 }                                          // '0' → tenth pane
        if ascii >= 0x31 && ascii <= 0x39 { return Int(ascii - 0x31) }         // '1'..'9'
        return nil
    }
}

private final class WorkspaceContentHostView: NSView {
    private weak var displayedView: NSView?
    private weak var bottomPanel: NSView?
    private var bottomPanelHeight: CGFloat = 0

    func display(_ view: NSView) {
        guard displayedView !== view else {
            relayoutSubviews()
            return
        }

        displayedView?.removeFromSuperview()
        view.autoresizingMask = []
        addSubview(view, positioned: .below, relativeTo: bottomPanel)
        displayedView = view
        relayoutSubviews()
    }

    func setBottomPanel(_ panel: NSView?, height: CGFloat) {
        if panel !== bottomPanel {
            bottomPanel?.removeFromSuperview()
            if let panel {
                panel.autoresizingMask = []
                addSubview(panel)
            }
            bottomPanel = panel
        }
        bottomPanelHeight = max(0, height)
        relayoutSubviews()
    }

    override func layout() {
        super.layout()
        relayoutSubviews()
    }

    private func relayoutSubviews() {
        let contentHeight = bounds.height - (bottomPanel != nil ? bottomPanelHeight : 0)
        displayedView?.frame = NSRect(
            x: 0,
            y: bounds.height - contentHeight,
            width: bounds.width,
            height: max(0, contentHeight)
        )
        bottomPanel?.frame = NSRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: min(bottomPanelHeight, bounds.height)
        )
    }
}

private struct WorkspaceFileNavigatorSignature: Equatable {
    let workspaceID: Workspace.ID?
    let rootURL: URL?
    let recentDocumentURLs: [URL]
}

private enum WorkspaceGitFileStatus: Sendable {
    case modified
    case added
    case deleted
    case renamed
    case untracked
    case conflicted

    init?(viker file: VikerGitFileStatus) {
        if file.conflicted {
            self = .conflicted
            return
        }
        if file.untracked {
            self = .untracked
            return
        }

        let kind = file.index ?? file.worktree
        switch kind {
        case .added:
            self = .added
        case .deleted:
            self = .deleted
        case .renamed:
            self = .renamed
        case .modified, .typechange:
            self = .modified
        case .conflicted:
            self = .conflicted
        case .untracked:
            self = .untracked
        case .copied:
            self = .added
        case .unknown, nil:
            return nil
        }
    }

    var badge: String {
        switch self {
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .renamed: return "R"
        case .untracked: return "?"
        case .conflicted: return "!"
        }
    }

    var color: NSColor {
        switch self {
        case .modified: return .systemOrange
        case .added: return .systemGreen
        case .deleted: return .systemRed
        case .renamed: return .systemBlue
        case .untracked: return .systemPurple
        case .conflicted: return .systemPink
        }
    }
}

private struct WorkspaceTabBranchCacheEntry {
    let rootURL: URL
    let branchName: String?
}

private struct WorkspaceStatusBarGitSummary: Sendable {
    let repositoryURL: URL
    let branch: String
    let modifiedCount: Int
    let untrackedCount: Int

    static func load(workingDirectory: URL) -> WorkspaceStatusBarGitSummary? {
        do {
            let repositoryPath = try vikerGitDiscoverRepositoryRoot(path: workingDirectory.standardizedFileURL.path)
            let repositoryURL = URL(fileURLWithPath: repositoryPath, isDirectory: true).standardizedFileURL
            let status = try vikerGitStatus(path: repositoryURL.path)
            let branch = status.branch ?? (status.detached ? "detached" : "")
            guard !branch.isEmpty else { return nil }

            var modifiedCount = 0
            var untrackedCount = 0
            for file in status.files {
                if file.untracked {
                    untrackedCount += 1
                } else {
                    modifiedCount += 1
                }
            }

            return WorkspaceStatusBarGitSummary(
                repositoryURL: repositoryURL,
                branch: branch,
                modifiedCount: modifiedCount,
                untrackedCount: untrackedCount
            )
        } catch {
            return nil
        }
    }
}

private struct WorkspaceFileNavigatorNodeData: Sendable {
    let url: URL
    let name: String
    let relativePath: String
    let isDirectory: Bool
    let status: WorkspaceGitFileStatus?
    let modificationDate: Date?
    let children: [WorkspaceFileNavigatorNodeData]
}

private struct WorkspaceFileNavigatorSnapshot: Sendable {
    let rootURL: URL
    let root: WorkspaceFileNavigatorNodeData
    let recentPaths: Set<String>
    let itemCount: Int
    let isTruncated: Bool

    static func build(rootURL: URL, recentDocumentURLs: [URL]) -> WorkspaceFileNavigatorSnapshot {
        let rootURL = rootURL.standardizedFileURL
        let statuses = loadGitStatuses(rootURL: rootURL)
        let ignoreFilter = loadGitIgnoreFilter(rootURL: rootURL)
        var itemCount = 0
        var isTruncated = false
        var recentCandidates: [(path: String, date: Date)] = []

        let root = buildNode(
            url: rootURL,
            rootURL: rootURL,
            relativePath: "",
            statuses: statuses,
            ignoreFilter: ignoreFilter,
            itemCount: &itemCount,
            isTruncated: &isTruncated,
            recentCandidates: &recentCandidates
        ) ?? WorkspaceFileNavigatorNodeData(
            url: rootURL,
            name: rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent,
            relativePath: "",
            isDirectory: true,
            status: nil,
            modificationDate: nil,
            children: []
        )

        var recentPaths = Set(recentDocumentURLs.compactMap { relativePath(for: $0, rootURL: rootURL) })
        let recentlyModified = recentCandidates
            .sorted { lhs, rhs in lhs.date > rhs.date }
            .prefix(40)
            .map(\.path)
        recentPaths.formUnion(recentlyModified)

        return WorkspaceFileNavigatorSnapshot(
            rootURL: rootURL,
            root: root,
            recentPaths: recentPaths,
            itemCount: itemCount,
            isTruncated: isTruncated
        )
    }

    private static func buildNode(
        url: URL,
        rootURL: URL,
        relativePath: String,
        statuses: [String: WorkspaceGitFileStatus],
        ignoreFilter: WorkspaceGitIgnoreFilter,
        itemCount: inout Int,
        isTruncated: inout Bool,
        recentCandidates: inout [(path: String, date: Date)]
    ) -> WorkspaceFileNavigatorNodeData? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        let values = try? url.resourceValues(forKeys: keys)
        let isPackage = values?.isPackage ?? false
        let isDirectory = (values?.isDirectory ?? false) && !isPackage
        let modificationDate = values?.contentModificationDate
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        var children: [WorkspaceFileNavigatorNodeData] = []

        if isDirectory {
            let contents = ((try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            )) ?? []).sorted { lhs, rhs in
                let lhsValues = try? lhs.resourceValues(forKeys: keys)
                let rhsValues = try? rhs.resourceValues(forKeys: keys)
                let lhsDirectory = ((lhsValues?.isDirectory ?? false) && !(lhsValues?.isPackage ?? false))
                let rhsDirectory = ((rhsValues?.isDirectory ?? false) && !(rhsValues?.isPackage ?? false))
                if lhsDirectory != rhsDirectory {
                    return lhsDirectory
                }
                return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
            }

            for childURL in contents {
                let childName = childURL.lastPathComponent
                let childRelativePath = relativePath.isEmpty ? childName : relativePath + "/" + childName
                if shouldSkip(childURL) || ignoreFilter.isIgnored(relativePath: childRelativePath) { continue }

                guard itemCount < 5_000 else {
                    isTruncated = true
                    break
                }

                itemCount += 1
                if let child = buildNode(
                    url: childURL,
                    rootURL: rootURL,
                    relativePath: childRelativePath,
                    statuses: statuses,
                    ignoreFilter: ignoreFilter,
                    itemCount: &itemCount,
                    isTruncated: &isTruncated,
                    recentCandidates: &recentCandidates
                ) {
                    children.append(child)
                }
            }

            children.sort { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory {
                    return lhs.isDirectory
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        } else if let modificationDate, !relativePath.isEmpty {
            recentCandidates.append((relativePath, modificationDate))
        }

        return WorkspaceFileNavigatorNodeData(
            url: url,
            name: name,
            relativePath: relativePath,
            isDirectory: isDirectory,
            status: statuses[relativePath],
            modificationDate: modificationDate,
            children: children
        )
    }

    private static func shouldSkip(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name == ".git" || name == ".build" || name == "DerivedData"
    }

    private static func relativePath(for url: URL, rootURL: URL) -> String? {
        let path = url.standardizedFileURL.path
        let rootPath = rootURL.standardizedFileURL.path
        if path == rootPath { return "" }
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return String(path.dropFirst(rootPath.count + 1))
    }

    private static func loadGitStatuses(rootURL: URL) -> [String: WorkspaceGitFileStatus] {
        do {
            let status = try vikerGitStatus(path: rootURL.path)
            var result: [String: WorkspaceGitFileStatus] = [:]
            for file in status.files {
                guard let status = WorkspaceGitFileStatus(viker: file) else { continue }
                result[file.path] = status
            }
            return result
        } catch {
            return [:]
        }
    }

    private static func loadGitIgnoreFilter(rootURL: URL) -> WorkspaceGitIgnoreFilter {
        do {
            return WorkspaceGitIgnoreFilter(paths: try vikerGitIgnoredPaths(path: rootURL.path))
        } catch {
            return .empty
        }
    }
}

private struct WorkspaceGitIgnoreFilter: Sendable {
    static let empty = WorkspaceGitIgnoreFilter(paths: [String]())

    private let ignoredPaths: Set<String>
    private let ignoredDirectoryPaths: [String]

    init(paths: [String]) {
        var ignoredPaths = Set<String>()
        var ignoredDirectoryPaths: [String] = []

        for path in paths {
            let isDirectory = path.hasSuffix("/")
            var normalized = path
            while normalized.hasSuffix("/") {
                normalized.removeLast()
            }
            guard !normalized.isEmpty else { continue }

            if isDirectory {
                ignoredDirectoryPaths.append(normalized)
            } else {
                ignoredPaths.insert(normalized)
            }
        }

        self.ignoredPaths = ignoredPaths
        self.ignoredDirectoryPaths = ignoredDirectoryPaths
    }

    init(paths: [VikerGitIgnoredPath]) {
        var ignoredPaths = Set<String>()
        var ignoredDirectoryPaths: [String] = []

        for path in paths {
            var normalized = path.path
            while normalized.hasSuffix("/") {
                normalized.removeLast()
            }
            guard !normalized.isEmpty else { continue }

            if path.directory {
                ignoredDirectoryPaths.append(normalized)
            } else {
                ignoredPaths.insert(normalized)
            }
        }

        self.ignoredPaths = ignoredPaths
        self.ignoredDirectoryPaths = ignoredDirectoryPaths
    }

    func isIgnored(relativePath: String) -> Bool {
        guard !relativePath.isEmpty else { return false }
        if ignoredPaths.contains(relativePath) { return true }

        return ignoredDirectoryPaths.contains { directoryPath in
            relativePath == directoryPath || relativePath.hasPrefix(directoryPath + "/")
        }
    }
}

private final class WorkspaceFileNavigatorNode {
    let data: WorkspaceFileNavigatorNodeData
    let children: [WorkspaceFileNavigatorNode]

    init(data: WorkspaceFileNavigatorNodeData, children: [WorkspaceFileNavigatorNode]) {
        self.data = data
        self.children = children
    }

    var isDirectory: Bool { data.isDirectory }
}

@MainActor
private final class WorkspaceFileNavigatorSidebarView: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private enum Mode: Int {
        case files = 0
        case interactions = 1
    }

    var onOpenFile: ((URL) -> Void)?
    var onFileContextMenu: ((URL, URL, NSView, NSPoint) -> Void)?
    var onOpenInteraction: ((Conversation) -> Void)?
    var onOpenInteractionInAICard: ((Conversation, ACPClientConfiguration) -> Void)?
    var onOpenInteractionInEditor: ((URL) -> Void)?

    private let backgroundView = CormacSidebarBackgroundView()
    private let modeControl = NSSegmentedControl(labels: ["Files", "AI"], trackingMode: .selectOne, target: nil, action: nil)
    private let modifiedButton = NSButton()
    private let recentButton = NSButton()
    private let refreshButton = NSButton()
    private let scrollView = NSScrollView()
    private let outlineView = WorkspaceFileNavigatorOutlineView()
    private let interactionScrollView = NSScrollView()
    private let interactionTableView = WorkspaceAIInteractionTableView()
    private let searchField = NSSearchField()
    private let emptyLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)

    private let sessionObserverID = "WorkspaceFileNavigatorSidebarView.\(UUID().uuidString)"
    private var representedSignature: WorkspaceFileNavigatorSignature?
    private var snapshot: WorkspaceFileNavigatorSnapshot?
    private var filteredRoot: WorkspaceFileNavigatorNode?
    private var conversations: [Conversation] = []
    private var sessionProgressMessage: String?
    private var observedSessionWorkspaceURL: URL?
    private var currentWorkspace: Workspace?
    private var loadTask: Task<Void, Never>?
    private var interactionPreviewController: WorkspaceAIInteractionPreviewWindowController?
    private var mode: Mode = .files
    private var isModifiedOnly = false
    private var isRecentOnly = false
    private var emptyMessage = "Open a folder to show files."

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var mouseDownCanMoveWindow: Bool { false }

    deinit {
        loadTask?.cancel()
        let observerID = sessionObserverID
        let workspaceURL = observedSessionWorkspaceURL
        Task { @MainActor in
            WorkspaceSessionCache.shared.removeObserver(id: observerID, workspace: workspaceURL)
        }
    }

    func configure(workspace: Workspace?) {
        currentWorkspace = workspace
        let rootURL = workspace?.rootFolder?.standardizedFileURL
        let recentURLs = workspace?.recentDocumentURLs.map(\.standardizedFileURL) ?? []
        let signature = WorkspaceFileNavigatorSignature(
            workspaceID: workspace?.id,
            rootURL: rootURL,
            recentDocumentURLs: recentURLs
        )

        if mode == .interactions {
            updateSessionObserver(rootURL: rootURL)
        } else if observedSessionWorkspaceURL != rootURL {
            removeSessionObserver()
            conversations = []
            sessionProgressMessage = nil
            interactionTableView.reloadData()
        }

        guard signature != representedSignature else { return }
        representedSignature = signature
        loadTask?.cancel()

        guard let rootURL else {
            snapshot = nil
            filteredRoot = nil
            emptyMessage = "Open a folder to show files."
            outlineView.reloadData()
            interactionTableView.reloadData()
            updateEmptyState()
            return
        }

        emptyMessage = "Loading files..."
        snapshot = nil
        filteredRoot = nil
        outlineView.reloadData()
        updateEmptyState()

        loadTask = Task { [weak self, rootURL, recentURLs] in
            let snapshot = await Task.detached(priority: .utility) {
                WorkspaceFileNavigatorSnapshot.build(rootURL: rootURL, recentDocumentURLs: recentURLs)
            }.value
            guard !Task.isCancelled else { return }
            self?.apply(snapshot)
        }
    }

    func reloadFiles() {
        let workspace = currentWorkspace
        representedSignature = nil
        configure(workspace: workspace)
    }

    func applyTheme() {
        emptyLabel.applyCormacLabelStyle(.caption, color: CormacDesign.Color.sidebarSecondaryText)
        CormacSidebarStyling.applyOutlineView(outlineView)
        CormacSidebarStyling.applyInteractionTableView(interactionTableView)
        updateFilterButtonTint()
        outlineView.reloadData()
        interactionTableView.reloadData()
        needsDisplay = true
    }

    func showFiles() {
        setMode(.files)
    }

    func showInteractions() {
        setMode(.interactions)
    }

    private func setupViews() {
        wantsLayer = true

        addSubview(backgroundView)

        modeControl.selectedSegment = Mode.files.rawValue
        CormacSidebarStyling.applyModeControl(modeControl)
        modeControl.target = self
        modeControl.action = #selector(modeChanged(_:))
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        addSubview(modeControl)

        configureFilterButton(
            modifiedButton,
            symbolName: "pencil",
            toolTip: "Only show modified files",
            action: #selector(toggleModifiedFilter(_:))
        )
        configureFilterButton(
            recentButton,
            symbolName: "clock",
            toolTip: "Only show recent files",
            action: #selector(toggleRecentFilter(_:))
        )
        configureFilterButton(
            refreshButton,
            symbolName: "arrow.clockwise",
            toolTip: "Refresh files",
            action: #selector(refreshFiles(_:))
        )

        let controls = NSStackView(views: [recentButton, refreshButton, modifiedButton])
        controls.orientation = .horizontal
        controls.spacing = CormacDesign.Spacing.xsmall
        controls.alignment = .centerY
        controls.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controls)

        let column = NSTableColumn(identifier: .init("file"))
        column.title = ""
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        CormacSidebarStyling.applyOutlineView(outlineView)
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(outlineDoubleClicked(_:))
        outlineView.onContextMenu = { [weak self] row, event in
            self?.showFileContextMenu(row: row, event: event)
        }

        scrollView.documentView = outlineView
        CormacSidebarStyling.applyScrollView(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        let interactionColumn = NSTableColumn(identifier: .init("interaction"))
        interactionColumn.title = ""
        interactionColumn.width = 252
        interactionColumn.minWidth = 180
        interactionTableView.addTableColumn(interactionColumn)
        interactionTableView.headerView = nil
        CormacSidebarStyling.applyInteractionTableView(interactionTableView)
        interactionTableView.dataSource = self
        interactionTableView.delegate = self
        interactionTableView.target = self
        interactionTableView.doubleAction = #selector(interactionDoubleClicked(_:))
        interactionTableView.onContextMenu = { [weak self] row, event in
            self?.showInteractionContextMenu(row: row, event: event)
        }

        interactionScrollView.documentView = interactionTableView
        CormacSidebarStyling.applyScrollView(interactionScrollView)
        interactionScrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(interactionScrollView)

        searchField.placeholderString = "Search"
        CormacSidebarStyling.applySearchField(searchField)
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(searchField)

        emptyLabel.alignment = .center
        emptyLabel.maximumNumberOfLines = 3
        emptyLabel.lineBreakMode = .byWordWrapping
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),

            modeControl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.Sidebar.controlHorizontal),
            modeControl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.Sidebar.controlHorizontal),
            modeControl.topAnchor.constraint(equalTo: topAnchor, constant: CormacDesign.Padding.Sidebar.controlTop),
            modeControl.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarModeControlHeight),

            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.Sidebar.controlHorizontal),
            controls.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: modeControl.bottomAnchor, constant: CormacDesign.Margin.Sidebar.modeToListGap),
            scrollView.bottomAnchor.constraint(equalTo: searchField.topAnchor, constant: -CormacDesign.Margin.Sidebar.searchToControlsGap),

            interactionScrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            interactionScrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            interactionScrollView.topAnchor.constraint(equalTo: modeControl.bottomAnchor, constant: CormacDesign.Margin.Sidebar.modeToListGap),
            interactionScrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -CormacDesign.Margin.Sidebar.interactionBottom),

            searchField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.Sidebar.searchLeading),
            searchField.trailingAnchor.constraint(equalTo: controls.leadingAnchor, constant: -CormacDesign.Margin.Sidebar.searchToControlsGap),
            searchField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -CormacDesign.Padding.Sidebar.searchBottom),
            searchField.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),

            emptyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.Sidebar.emptyHorizontal),
            emptyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.Sidebar.emptyHorizontal),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        updateFilterButtonTint()
        updateModeVisibility()
        updateEmptyState()
    }

    private func configureFilterButton(
        _ button: NSButton,
        symbolName: String,
        toolTip: String,
        action: Selector
    ) {
        button.applyCormacIconButtonStyle(
            symbolName: symbolName,
            accessibilityLabel: toolTip,
            target: self,
            action: action,
            style: .sidebarControl
        )
        button.constrainToCormacIconButtonSize(.sidebarControl)
    }

    private func updateSessionObserver(rootURL: URL?) {
        let standardizedURL = rootURL?.standardizedFileURL
        if observedSessionWorkspaceURL == standardizedURL {
            if let standardizedURL {
                WorkspaceSessionCache.shared.ensureLoaded(workspace: standardizedURL)
            }
            return
        }

        WorkspaceSessionCache.shared.removeObserver(id: sessionObserverID, workspace: observedSessionWorkspaceURL)
        observedSessionWorkspaceURL = standardizedURL
        conversations = []
        sessionProgressMessage = standardizedURL == nil ? nil : "Loading interactions..."
        interactionTableView.reloadData()

        guard let standardizedURL else {
            updateEmptyState()
            return
        }

        WorkspaceSessionCache.shared.addObserver(id: sessionObserverID, workspace: standardizedURL) { [weak self] conversations, progress in
            self?.apply(conversations: conversations, progress: progress)
        }
        WorkspaceSessionCache.shared.ensureLoaded(workspace: standardizedURL)
        updateEmptyState()
    }

    private func removeSessionObserver() {
        WorkspaceSessionCache.shared.removeObserver(id: sessionObserverID, workspace: observedSessionWorkspaceURL)
        observedSessionWorkspaceURL = nil
    }

    private func apply(conversations: [Conversation], progress: String?) {
        self.conversations = conversations
            .sorted { lhs, rhs in
                let lhsDate = lhs.endedAt ?? lhs.startedAt ?? .distantPast
                let rhsDate = rhs.endedAt ?? rhs.startedAt ?? .distantPast
                if lhsDate != rhsDate { return lhsDate > rhsDate }
                return (lhs.title ?? lhs.sourcePath.lastPathComponent) < (rhs.title ?? rhs.sourcePath.lastPathComponent)
            }
        sessionProgressMessage = progress
        interactionTableView.reloadData()
        updateEmptyState()
    }

    private func updateModeVisibility() {
        let showingFiles = mode == .files
        scrollView.isHidden = !showingFiles
        searchField.isHidden = !showingFiles
        modifiedButton.isHidden = !showingFiles
        recentButton.isHidden = !showingFiles
        refreshButton.isHidden = false
        interactionScrollView.isHidden = showingFiles
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        setMode(Mode(rawValue: sender.selectedSegment) ?? .files)
    }

    private func setMode(_ newMode: Mode) {
        mode = newMode
        modeControl.selectedSegment = newMode.rawValue
        if newMode == .interactions {
            updateSessionObserver(rootURL: currentWorkspace?.rootFolder?.standardizedFileURL)
        }
        updateModeVisibility()
        updateEmptyState()
    }

    private func apply(_ snapshot: WorkspaceFileNavigatorSnapshot) {
        self.snapshot = snapshot
        emptyMessage = snapshot.isTruncated
            ? "Showing the first \(snapshot.itemCount) files. Search or filters can narrow the tree."
            : "No files match the current filters."
        applyFilters(expandTopLevel: true)
    }

    private func applyFilters(expandTopLevel: Bool = false) {
        guard let snapshot else {
            outlineView.reloadData()
            updateEmptyState()
            return
        }

        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        filteredRoot = filter(
            node: snapshot.root,
            query: query,
            recentPaths: snapshot.recentPaths
        )
        outlineView.reloadData()
        if expandTopLevel {
            outlineView.expandItem(nil, expandChildren: false)
        }
        updateEmptyState()
    }

    private func filter(
        node: WorkspaceFileNavigatorNodeData,
        query: String,
        recentPaths: Set<String>
    ) -> WorkspaceFileNavigatorNode? {
        let childNodes = node.children.compactMap {
            filter(node: $0, query: query, recentPaths: recentPaths)
        }
        let queryMatches = query.isEmpty
            || node.name.localizedCaseInsensitiveContains(query)
            || node.relativePath.localizedCaseInsensitiveContains(query)

        if node.isDirectory {
            let hasFileFilter = isModifiedOnly || isRecentOnly
            let includeDirectory = !childNodes.isEmpty || (!hasFileFilter && queryMatches)
            return includeDirectory ? WorkspaceFileNavigatorNode(data: node, children: childNodes) : nil
        }

        if isModifiedOnly, node.status == nil { return nil }
        if isRecentOnly, !recentPaths.contains(node.relativePath) { return nil }
        guard queryMatches else { return nil }
        return WorkspaceFileNavigatorNode(data: node, children: [])
    }

    private func updateEmptyState() {
        let hasRows: Bool
        switch mode {
        case .files:
            hasRows = outlineView.numberOfRows > 0
            emptyLabel.stringValue = emptyMessage
        case .interactions:
            hasRows = !conversations.isEmpty
            if let sessionProgressMessage, conversations.isEmpty {
                emptyLabel.stringValue = sessionProgressMessage
            } else if observedSessionWorkspaceURL == nil {
                emptyLabel.stringValue = "Open a folder to show AI interactions."
            } else {
                emptyLabel.stringValue = "No AI interactions for this folder."
            }
        }
        emptyLabel.isHidden = hasRows
    }

    private func updateFilterButtonTint() {
        modifiedButton.setCormacIconButtonActive(isModifiedOnly)
        recentButton.setCormacIconButtonActive(isRecentOnly)
        refreshButton.setCormacIconButtonActive(false)
    }

    @objc private func toggleModifiedFilter(_ sender: Any?) {
        isModifiedOnly.toggle()
        updateFilterButtonTint()
        applyFilters()
    }

    @objc private func toggleRecentFilter(_ sender: Any?) {
        isRecentOnly.toggle()
        updateFilterButtonTint()
        applyFilters()
    }

    @objc private func refreshFiles(_ sender: Any?) {
        switch mode {
        case .files:
            reloadFiles()
        case .interactions:
            let rootURL = currentWorkspace?.rootFolder?.standardizedFileURL
            updateSessionObserver(rootURL: rootURL)
            guard let rootURL else { return }
            sessionProgressMessage = "Refreshing interactions..."
            updateEmptyState()
            WorkspaceSessionCache.shared.invalidate(workspace: rootURL)
            WorkspaceSessionCache.shared.ensureLoaded(workspace: rootURL, force: true)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilters()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        conversations.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard conversations.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("WorkspaceAIInteractionCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? WorkspaceAIInteractionCellView
            ?? WorkspaceAIInteractionCellView()
        cell.identifier = identifier
        let conversation = conversations[row]
        let title = conversation.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = title?.isEmpty == false
            ? title!
            : conversation.sourcePath.deletingPathExtension().lastPathComponent
        cell.configure(
            title: String.sanitizedForAppKit(displayTitle),
            subtitle: Self.providerLabel(conversation.provider),
            trailingText: Self.shortRelativeTime(conversation.endedAt ?? conversation.startedAt),
            toolTip: conversation.sourcePath.path,
            onPreview: { [weak self] in
                self?.previewInteraction(conversation)
            }
        )
        return cell
    }

    @objc private func interactionDoubleClicked(_ sender: Any?) {
        let row = interactionTableView.clickedRow
        guard conversations.indices.contains(row) else { return }
        onOpenInteraction?(conversations[row])
    }

    private func showInteractionContextMenu(row: Int, event: NSEvent) {
        guard conversations.indices.contains(row) else { return }
        let conversation = conversations[row]
        let payload = WorkspaceAIInteractionMenuPayload(
            conversation: conversation,
            client: matchingACPClient(for: conversation)
        )
        let menu = NSMenu()

        let previewItem = NSMenuItem(title: "Preview", action: #selector(previewInteractionFromMenu(_:)), keyEquivalent: "")
        previewItem.target = self
        previewItem.representedObject = payload
        menu.addItem(previewItem)
        menu.addItem(.separator())

        let cliItem = NSMenuItem(title: "Open in CLI", action: #selector(openInteractionInCLI(_:)), keyEquivalent: "")
        cliItem.target = self
        cliItem.representedObject = payload
        menu.addItem(cliItem)

        let aiTitle: String
        let aiEnabled: Bool
        if payload.client == nil {
            aiTitle = "Open in AI Card (No matching ACP)"
            aiEnabled = false
        } else if (conversation.externalID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            aiTitle = "Open in AI Card (No session ID)"
            aiEnabled = false
        } else {
            aiTitle = "Open in AI Card"
            aiEnabled = true
        }
        let aiItem = NSMenuItem(title: aiTitle, action: #selector(openInteractionInAICard(_:)), keyEquivalent: "")
        aiItem.target = self
        aiItem.representedObject = payload
        aiItem.isEnabled = aiEnabled
        menu.addItem(aiItem)

        let editorItem = NSMenuItem(title: "Open JSON in Editor", action: #selector(openInteractionInEditor(_:)), keyEquivalent: "")
        editorItem.target = self
        editorItem.representedObject = payload
        editorItem.isEnabled = FileManager.default.fileExists(atPath: conversation.sourcePath.path)
        editorItem.toolTip = conversation.sourcePath.path
        menu.addItem(editorItem)

        let point = interactionTableView.convert(event.locationInWindow, from: nil)
        menu.popUp(positioning: previewItem, at: point, in: interactionTableView)
    }

    private func previewInteraction(_ conversation: Conversation) {
        if let existingWindow = interactionPreviewController?.window {
            if let parent = existingWindow.sheetParent {
                parent.endSheet(existingWindow)
            } else {
                existingWindow.close()
            }
        }

        let controller = WorkspaceAIInteractionPreviewWindowController(conversation: conversation)
        interactionPreviewController = controller
        guard let previewWindow = controller.window else { return }

        if let hostWindow = window {
            hostWindow.beginSheet(previewWindow) { [weak self, weak controller] _ in
                guard let self, self.interactionPreviewController === controller else { return }
                self.interactionPreviewController = nil
            }
        } else {
            controller.showWindow(nil)
        }
    }

    @objc private func previewInteractionFromMenu(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? WorkspaceAIInteractionMenuPayload else { return }
        previewInteraction(payload.conversation)
    }

    @objc private func openInteractionInCLI(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? WorkspaceAIInteractionMenuPayload else { return }
        onOpenInteraction?(payload.conversation)
    }

    @objc private func openInteractionInAICard(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? WorkspaceAIInteractionMenuPayload,
              let client = payload.client else { return }
        onOpenInteractionInAICard?(payload.conversation, client)
    }

    @objc private func openInteractionInEditor(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? WorkspaceAIInteractionMenuPayload else { return }
        onOpenInteractionInEditor?(payload.conversation.sourcePath)
    }

    private func matchingACPClient(for conversation: Conversation) -> ACPClientConfiguration? {
        let matcher = ACPClientMatcher(provider: conversation.provider)
        return ACPClientStore.shared.clients.first { matcher.matches($0) }
    }

    private static func providerLabel(_ provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .piAgent: return "Pi"
        case .openCode: return "OpenCode"
        }
    }

    private static func shortRelativeTime(_ date: Date?) -> String {
        guard let date else { return "" }
        let elapsed = max(0, Date().timeIntervalSince(date))
        if elapsed < 60 { return "now" }
        if elapsed < 60 * 60 { return "\(Int(elapsed / 60))m" }
        if elapsed < 24 * 60 * 60 { return "\(Int(elapsed / 3600))h" }
        if elapsed < 7 * 24 * 60 * 60 { return "\(Int(elapsed / 86_400))d" }
        if elapsed < 30 * 24 * 60 * 60 { return "\(Int(elapsed / 604_800))w" }
        if elapsed < 365 * 24 * 60 * 60 { return "\(Int(elapsed / 2_592_000))mo" }
        return "\(Int(elapsed / 31_536_000))y"
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let node = item as? WorkspaceFileNavigatorNode {
            return node.children.count
        }
        return filteredRoot?.children.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let node = item as? WorkspaceFileNavigatorNode {
            return node.children[index]
        }
        return filteredRoot!.children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? WorkspaceFileNavigatorNode else { return false }
        return node.isDirectory && !node.children.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? WorkspaceFileNavigatorNode else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("WorkspaceFileNavigatorCell")
        let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? CormacSidebarFileCellView
            ?? CormacSidebarFileCellView()
        cell.identifier = identifier
        cell.configure(.init(
            title: String.sanitizedForAppKit(node.data.name),
            symbolName: node.isDirectory ? "folder" : "doc",
            symbolAccessibilityDescription: node.isDirectory ? "Folder" : "File",
            symbolTintColor: node.isDirectory
                ? CormacDesign.Color.sidebarFolderIcon
                : CormacDesign.Color.sidebarIcon,
            trailingText: node.data.status?.badge,
            trailingColor: node.data.status?.color ?? CormacDesign.Color.sidebarSecondaryText
        ))
        return cell
    }

    @objc private func outlineDoubleClicked(_ sender: Any?) {
        let row = outlineView.clickedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? WorkspaceFileNavigatorNode else { return }
        if node.isDirectory {
            if outlineView.isItemExpanded(node) {
                outlineView.collapseItem(node)
            } else {
                outlineView.expandItem(node)
            }
        } else {
            onOpenFile?(node.data.url)
        }
    }

    private func showFileContextMenu(row: Int, event: NSEvent) {
        guard row >= 0,
              let node = outlineView.item(atRow: row) as? WorkspaceFileNavigatorNode,
              let baseURL = snapshot?.rootURL else {
            return
        }
        let point = outlineView.convert(event.locationInWindow, from: nil)
        onFileContextMenu?(node.data.url, baseURL, outlineView, point)
    }

}

@MainActor
private final class WorkspaceFileNavigatorOutlineView: NSOutlineView {
    var onContextMenu: ((Int, NSEvent) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        guard row >= 0 else {
            super.rightMouseDown(with: event)
            return
        }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        onContextMenu?(row, event)
    }
}

@MainActor
private final class WorkspaceAIInteractionTableView: NSTableView {
    var onContextMenu: ((Int, NSEvent) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        guard row >= 0 else {
            super.rightMouseDown(with: event)
            return
        }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        onContextMenu?(row, event)
    }
}

@MainActor
private final class WorkspaceAIInteractionCellView: NSTableCellView {
    private let titleField = NSTextField.cormacLabel("", style: .captionMedium)
    private let subtitleField = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)
    private let trailingField = NSTextField.cormacLabel("", style: .captionMedium, color: CormacDesign.Color.sidebarSecondaryText)
    private let previewButton = NSButton()
    private var onPreview: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        title: String,
        subtitle: String,
        trailingText: String,
        toolTip: String?,
        onPreview: @escaping () -> Void
    ) {
        titleField.stringValue = title
        subtitleField.stringValue = subtitle
        trailingField.stringValue = trailingText
        self.toolTip = toolTip
        self.onPreview = onPreview
    }

    private func setup() {
        titleField.lineBreakMode = .byTruncatingTail
        titleField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleField)

        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitleField)

        trailingField.alignment = .right
        trailingField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(trailingField)

        previewButton.applyCormacIconButtonStyle(
            symbolName: "eye",
            accessibilityLabel: "Preview Session",
            target: self,
            action: #selector(previewClicked(_:)),
            style: .sidebarControl
        )
        previewButton.constrainToCormacIconButtonSize(.sidebarControl)
        previewButton.setContentHuggingPriority(.required, for: .horizontal)
        previewButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(previewButton)

        NSLayoutConstraint.activate([
            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.Sidebar.interactionHorizontal),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: trailingField.leadingAnchor, constant: -CormacDesign.Padding.small),
            titleField.topAnchor.constraint(equalTo: topAnchor, constant: CormacDesign.Padding.Sidebar.interactionTop),

            subtitleField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            subtitleField.trailingAnchor.constraint(lessThanOrEqualTo: previewButton.leadingAnchor, constant: -CormacDesign.Padding.small),
            subtitleField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: CormacDesign.Padding.Sidebar.interactionSubtitleGap),

            previewButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.Sidebar.interactionHorizontal),
            previewButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            trailingField.trailingAnchor.constraint(equalTo: previewButton.leadingAnchor, constant: -CormacDesign.Padding.xsmall),
            trailingField.firstBaselineAnchor.constraint(equalTo: titleField.firstBaselineAnchor),
            trailingField.widthAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarMetaWidth),
        ])
    }

    @objc private func previewClicked(_ sender: Any?) {
        onPreview?()
    }
}

private final class WorkspaceAIInteractionMenuPayload: NSObject {
    let conversation: Conversation
    let client: ACPClientConfiguration?

    init(conversation: Conversation, client: ACPClientConfiguration?) {
        self.conversation = conversation
        self.client = client
    }
}

@MainActor
private final class WorkspaceAIInteractionPreviewWindowController: NSWindowController {
    init(conversation: Conversation) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 620),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "AI Session Preview"
        panel.minSize = NSSize(width: 560, height: 420)
        panel.isReleasedWhenClosed = false
        panel.titlebarAppearsTransparent = false

        panel.contentViewController = NSHostingController(
            rootView: WorkspaceAIInteractionPreviewView(conversation: conversation) { [weak panel] in
                guard let panel else { return }
                if let parent = panel.sheetParent {
                    parent.endSheet(panel)
                } else {
                    panel.close()
                }
            }
        )

        super.init(window: panel)
        shouldCascadeWindows = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct WorkspaceAIInteractionPreviewView: View {
    let conversation: Conversation
    let onClose: () -> Void

    private var displayTitle: String {
        let title = conversation.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let title, !title.isEmpty { return title }
        return conversation.sourcePath.deletingPathExtension().lastPathComponent
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    detailsSection
                    if !conversation.metadata.isEmpty {
                        metadataSection
                    }
                    if conversation.messages.isEmpty {
                        emptyMessages
                    } else {
                        ForEach(Array(conversation.messages.enumerated()), id: \.offset) { _, message in
                            WorkspaceAIInteractionMessagePreviewRow(message: message)
                        }
                    }
                }
                .padding(18)
            }
            .textSelection(.enabled)
            Divider()
            footer
        }
        .frame(minWidth: 560, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(String.sanitizedForAppKit(displayTitle))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    WorkspaceAIInteractionPreviewPill(text: WorkspaceAIInteractionPreviewFormatter.providerLabel(conversation.provider))
                    Text(WorkspaceAIInteractionPreviewFormatter.sessionRange(conversation))
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(conversation.messages.count) messages")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(nsColor: .labelColor))
                Text(WorkspaceAIInteractionPreviewFormatter.shortRelativeTime(conversation.endedAt ?? conversation.startedAt))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkspaceAIInteractionPreviewSectionTitle("Session")
            VStack(alignment: .leading, spacing: 6) {
                WorkspaceAIInteractionDetailRow(label: "Workspace", value: conversation.workspace?.path ?? "Unknown")
                if let externalID = conversation.externalID?.trimmingCharacters(in: .whitespacesAndNewlines), !externalID.isEmpty {
                    WorkspaceAIInteractionDetailRow(label: "Session ID", value: externalID)
                }
                WorkspaceAIInteractionDetailRow(label: "Source", value: conversation.sourcePath.path)
            }
        }
    }

    private var metadataSection: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(conversation.metadata.keys.sorted(), id: \.self) { key in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String.sanitizedForAppKit(key))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        WorkspaceAIInteractionCodeBlock(
                            text: WorkspaceAIInteractionPreviewFormatter.renderJSON(conversation.metadata[key] ?? .null),
                            maxHeight: 180
                        )
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            WorkspaceAIInteractionPreviewSectionTitle("Metadata")
        }
        .font(.system(size: 12))
    }

    private var emptyMessages: some View {
        Text("No messages were parsed for this session.")
            .font(.system(size: 12))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 32)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(String.sanitizedForAppKit(conversation.sourcePath.path))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 16)
            Button("Close", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }
}

private struct WorkspaceAIInteractionMessagePreviewRow: View {
    let message: Message

    private var trimmedContent: String {
        message.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                WorkspaceAIInteractionPreviewPill(
                    text: WorkspaceAIInteractionPreviewFormatter.roleLabel(message.role),
                    color: WorkspaceAIInteractionPreviewFormatter.roleColor(message.role)
                )
                if let author = message.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
                    Text(String.sanitizedForAppKit(author))
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
                if let createdAt = message.createdAt {
                    Text(WorkspaceAIInteractionPreviewFormatter.formatDate(createdAt))
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                }
                Spacer(minLength: 8)
                Text("#\(message.idx + 1)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            }

            if trimmedContent.isEmpty {
                Text("No textual content.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .italic()
            } else {
                Text(String.sanitizedForAppKit(trimmedContent))
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !message.invocations.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    WorkspaceAIInteractionPreviewSectionTitle("Tool Calls")
                    ForEach(Array(message.invocations.enumerated()), id: \.offset) { _, invocation in
                        WorkspaceAIInteractionInvocationView(invocation: invocation)
                    }
                }
            }

            if !message.snippets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    WorkspaceAIInteractionPreviewSectionTitle("Snippets")
                    ForEach(Array(message.snippets.enumerated()), id: \.offset) { _, snippet in
                        WorkspaceAIInteractionSnippetView(snippet: snippet)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }
}

private struct WorkspaceAIInteractionInvocationView: View {
    let invocation: Invocation

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                WorkspaceAIInteractionPreviewPill(text: invocation.kind)
                Text(String.sanitizedForAppKit(invocation.name))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if let callID = invocation.callID?.trimmingCharacters(in: .whitespacesAndNewlines), !callID.isEmpty {
                    Text(String.sanitizedForAppKit(callID))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if let rawName = invocation.rawName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawName.isEmpty,
               rawName != invocation.name {
                WorkspaceAIInteractionDetailRow(label: "Raw", value: rawName)
            }
            if let arguments = invocation.arguments, !arguments.isNull {
                WorkspaceAIInteractionCodeBlock(
                    text: WorkspaceAIInteractionPreviewFormatter.renderJSON(arguments),
                    maxHeight: 220
                )
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct WorkspaceAIInteractionSnippetView: View {
    let snippet: Snippet

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(String.sanitizedForAppKit(title))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if let language = snippet.language?.trimmingCharacters(in: .whitespacesAndNewlines), !language.isEmpty {
                    WorkspaceAIInteractionPreviewPill(text: language)
                }
            }

            if let snippetText = snippet.snippetText?.trimmingCharacters(in: .whitespacesAndNewlines), !snippetText.isEmpty {
                WorkspaceAIInteractionCodeBlock(text: snippetText, maxHeight: 240)
            } else {
                Text("No snippet text.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .italic()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var title: String {
        let path = snippet.filePath?.path ?? "Unknown file"
        guard let startLine = snippet.startLine else { return path }
        if let endLine = snippet.endLine, endLine != startLine {
            return "\(path):\(startLine)-\(endLine)"
        }
        return "\(path):\(startLine)"
    }
}

private struct WorkspaceAIInteractionDetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .frame(width: 76, alignment: .leading)
            Text(String.sanitizedForAppKit(value))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}

private struct WorkspaceAIInteractionCodeBlock: View {
    let text: String
    let maxHeight: CGFloat

    var body: some View {
        ScrollView([.vertical, .horizontal], showsIndicators: true) {
            Text(String.sanitizedForAppKit(text))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .labelColor))
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: maxHeight)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }
}

private struct WorkspaceAIInteractionPreviewPill: View {
    var text: String
    var color: Color = Color(nsColor: .controlAccentColor)

    var body: some View {
        Text(String.sanitizedForAppKit(text))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

private struct WorkspaceAIInteractionPreviewSectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            .textCase(.uppercase)
    }
}

private enum WorkspaceAIInteractionPreviewFormatter {
    static func providerLabel(_ provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .piAgent: return "Pi"
        case .openCode: return "OpenCode"
        }
    }

    static func roleLabel(_ role: String) -> String {
        let trimmed = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Message" }
        return trimmed
            .split(separator: "_")
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }

    static func roleColor(_ role: String) -> Color {
        switch role.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "assistant", "agent":
            return Color(nsColor: .systemBlue)
        case "user", "human":
            return Color(nsColor: .systemGreen)
        case "tool", "function":
            return Color(nsColor: .systemPurple)
        case "system":
            return Color(nsColor: .systemOrange)
        default:
            return Color(nsColor: .secondaryLabelColor)
        }
    }

    static func sessionRange(_ conversation: Conversation) -> String {
        switch (conversation.startedAt, conversation.endedAt) {
        case (.some(let start), .some(let end)):
            if Calendar.current.isDate(start, inSameDayAs: end) {
                return "\(formatDate(start)) - \(formatTime(end))"
            }
            return "\(formatDate(start)) - \(formatDate(end))"
        case (.some(let start), .none):
            return "Started \(formatDate(start))"
        case (.none, .some(let end)):
            return "Ended \(formatDate(end))"
        case (.none, .none):
            return "No timestamp"
        }
    }

    static func shortRelativeTime(_ date: Date?) -> String {
        guard let date else { return "" }
        let elapsed = max(0, Date().timeIntervalSince(date))
        if elapsed < 60 { return "now" }
        if elapsed < 60 * 60 { return "\(Int(elapsed / 60))m ago" }
        if elapsed < 24 * 60 * 60 { return "\(Int(elapsed / 3600))h ago" }
        if elapsed < 7 * 24 * 60 * 60 { return "\(Int(elapsed / 86_400))d ago" }
        if elapsed < 30 * 24 * 60 * 60 { return "\(Int(elapsed / 604_800))w ago" }
        return formatDate(date)
    }

    static func formatDate(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }

    private static func formatTime(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }

    static func renderJSON(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else {
            return "\(value)"
        }
        return text
    }
}

private final class FileContextMenuPayload: NSObject {
    let url: URL
    let baseDirectory: URL

    init(url: URL, baseDirectory: URL) {
        self.url = url
        self.baseDirectory = baseDirectory
    }
}

private struct ACPClientMatcher {
    let containsTokens: [String]
    let exactTokens: [String]

    init(provider: Provider) {
        switch provider {
        case .claudeCode:
            containsTokens = ["claude", "claudecode"]
            exactTokens = []
        case .codex:
            containsTokens = ["codex"]
            exactTokens = []
        case .openCode:
            containsTokens = ["opencode"]
            exactTokens = []
        case .piAgent:
            containsTokens = ["piagent"]
            exactTokens = ["pi"]
        }
    }

    func matches(_ client: ACPClientConfiguration) -> Bool {
        let name = Self.normalized(client.name)
        let executable = Self.normalized(URL(fileURLWithPath: client.executablePath).lastPathComponent)
        let command = Self.normalized(client.displayCommand)

        if exactTokens.contains(name) || exactTokens.contains(executable) {
            return true
        }

        return containsTokens.contains { token in
            name.contains(token) || executable.contains(token) || command.contains(token)
        }
    }

    private static func normalized(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            result.unicodeScalars.append(scalar)
        }
        return result
    }
}

@MainActor
private final class WorkspaceNotesSidebarView: NSView {
    private let backgroundView = CormacSidebarBackgroundView()
    private let headerView = NSView()
    private let titleLabel = NSTextField.cormacLabel("Notes", style: .captionMedium, color: CormacDesign.Color.sidebarSecondaryText)
    private let menuButton = NSButton()
    private let contentContainer = NSView()
    private let placeholderLabel = NSTextField.cormacLabel("", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)

    private var representedNotesURL: URL?
    private var editorContent: EditorContent?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(workspace: Workspace?) {
        guard let rootURL = workspace?.rootFolder?.standardizedFileURL else {
            closeEditor()
            representedNotesURL = nil
            updateMenuButton()
            showPlaceholder("No project folder")
            return
        }

        let notesURL = Self.notesURL(for: rootURL)
        if representedNotesURL == notesURL, editorContent != nil {
            editorContent?.viewportDidChange()
            return
        }

        closeEditor()
        representedNotesURL = notesURL

        do {
            try Self.ensureNotesFile(at: notesURL)
            updateMenuButton()
            let content = try EditorContent(
                url: notesURL,
                showsToolbar: false,
                autosaves: true,
                forcedSyntaxLanguage: .markdown,
                workspaceRootURL: rootURL,
                loadsLSPs: false
            )
            installEditor(content)
        } catch {
            updateMenuButton()
            showPlaceholder("Notes unavailable\n\(error.localizedDescription)")
        }
    }

    func focusEditor() {
        editorContent?.makeFirstResponder()
    }

    func viewportDidChange() {
        editorContent?.viewportDidChange()
    }

    func willClose() {
        closeEditor()
    }

    func applyTheme() {
        titleLabel.applyCormacLabelStyle(.captionMedium, color: CormacDesign.Color.sidebarSecondaryText)
        menuButton.contentTintColor = CormacDesign.Color.sidebarControlInactive
        placeholderLabel.applyCormacLabelStyle(.caption, color: CormacDesign.Color.sidebarSecondaryText)
        needsDisplay = true
    }

    func containsResponder(_ responder: NSResponder?) -> Bool {
        var view = responder as? NSView
        while let current = view {
            if current === self { return true }
            view = current.superview
        }
        return false
    }

    private func setupViews() {
        wantsLayer = true

        addSubview(backgroundView)

        headerView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerView)

        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(titleLabel)

        menuButton.applyCormacIconButtonStyle(
            symbolName: "ellipsis",
            accessibilityLabel: "Notes Menu",
            target: self,
            action: #selector(showNotesMenu(_:)),
            style: .sidebarControl
        )
        menuButton.constrainToCormacIconButtonSize(.sidebarControl)
        menuButton.isEnabled = false
        headerView.addSubview(menuButton)

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentContainer)

        placeholderLabel.alignment = .center
        placeholderLabel.maximumNumberOfLines = 0
        placeholderLabel.lineBreakMode = .byWordWrapping
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(placeholderLabel)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            headerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerView.topAnchor.constraint(equalTo: topAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 30),

            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: menuButton.leadingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            menuButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -8),
            menuButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            placeholderLabel.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),
            placeholderLabel.centerYAnchor.constraint(equalTo: contentContainer.centerYAnchor),
            placeholderLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentContainer.leadingAnchor, constant: CormacDesign.Padding.Sidebar.notesPlaceholderHorizontal),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentContainer.trailingAnchor, constant: -CormacDesign.Padding.Sidebar.notesPlaceholderHorizontal),
        ])
    }

    private func installEditor(_ content: EditorContent) {
        editorContent = content
        placeholderLabel.isHidden = true

        let editorView = content.view
        editorView.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(editorView)
        NSLayoutConstraint.activate([
            editorView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            editorView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            editorView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            editorView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
        content.viewportDidChange()
    }

    private func closeEditor() {
        editorContent?.willClose()
        editorContent?.view.removeFromSuperview()
        editorContent = nil
    }

    private func showPlaceholder(_ text: String) {
        placeholderLabel.stringValue = text
        placeholderLabel.isHidden = false
    }

    @objc private func showNotesMenu(_ sender: NSButton) {
        let menu = NSMenu(title: "Notes")
        menu.autoenablesItems = false

        let finderItem = NSMenuItem(title: "Show Notes in Finder", action: #selector(showNotesInFinder(_:)), keyEquivalent: "")
        finderItem.target = self
        finderItem.representedObject = representedNotesURL
        finderItem.isEnabled = notesFileExists
        menu.addItem(finderItem)

        menu.popUp(positioning: finderItem, at: NSPoint(x: 0, y: sender.bounds.height + 2), in: sender)
    }

    @objc private func showNotesInFinder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL,
              FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func updateMenuButton() {
        menuButton.isEnabled = notesFileExists
    }

    private var notesFileExists: Bool {
        guard let representedNotesURL else { return false }
        return FileManager.default.fileExists(atPath: representedNotesURL.path)
    }

    private static func notesURL(for rootURL: URL) -> URL {
        rootURL
            .appendingPathComponent(".cormac", isDirectory: true)
            .appendingPathComponent("notes.md", isDirectory: false)
            .standardizedFileURL
    }

    private static func ensureNotesFile(at url: URL) throws {
        let fileManager = FileManager.default
        let directoryURL = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        if !fileManager.fileExists(atPath: url.path) {
            try Data().write(to: url, options: .atomic)
        }
    }
}

@MainActor
private final class WorkspaceStatusBarView: NSView {
    private let backgroundView = CormacStatusBarChromeView()
    private let pathButton = WorkspaceStatusBarTextButton(style: .caption)
    private let branchButton = WorkspaceStatusBarTextButton(style: .captionMedium)
    private let changesButton = WorkspaceStatusBarTextButton(style: .monospaceCaptionSemibold)
    private let terminalButton = WorkspaceStatusBarTextButton(style: .captionMedium)
    private let gitStack = NSStackView()

    var onPathClick: ((NSView) -> Void)?
    var onBranchClick: ((NSView) -> Void)?
    var onChangesClick: (() -> Void)?
    var onTerminalClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(path: String, git: WorkspaceStatusBarGitSummary?, quickTerminalOpen: Bool) {
        let displayPath = String.sanitizedForAppKit(path)
        pathButton.setStatusTitle(displayPath)
        pathButton.toolTip = displayPath

        guard let git else {
            gitStack.isHidden = true
            branchButton.setStatusTitle("")
            changesButton.setStatusTitle("")
            configureTerminalButton(isOpen: quickTerminalOpen)
            return
        }

        gitStack.isHidden = false
        branchButton.setStatusTitle("branch \(String.sanitizedForAppKit(git.branch))")
        branchButton.toolTip = "Git branch: \(String.sanitizedForAppKit(git.branch))"
        changesButton.setStatusTitle("changes \(git.modifiedCount + git.untrackedCount)")
        changesButton.toolTip = "\(git.modifiedCount) modified, \(git.untrackedCount) untracked"
        configureTerminalButton(isOpen: quickTerminalOpen)
    }

    func applyTheme() {
        backgroundView.applyTheme()
        pathButton.applyStatusTheme()
        branchButton.applyStatusTheme()
        changesButton.applyStatusTheme()
        terminalButton.applyStatusTheme()
    }

    private func setupViews() {
        wantsLayer = true

        addSubview(backgroundView)

        pathButton.target = self
        pathButton.action = #selector(pathButtonPressed(_:))
        pathButton.cell?.lineBreakMode = .byTruncatingMiddle
        pathButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        branchButton.target = self
        branchButton.action = #selector(branchButtonPressed(_:))
        branchButton.cell?.lineBreakMode = .byTruncatingMiddle
        branchButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        branchButton.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true

        changesButton.target = self
        changesButton.action = #selector(changesButtonPressed(_:))

        terminalButton.target = self
        terminalButton.action = #selector(terminalButtonPressed(_:))
        terminalButton.setStatusImage(symbolName: "apple.terminal.fill", accessibilityDescription: "Quick Terminal")
        terminalButton.imagePosition = .imageOnly

        gitStack.orientation = .horizontal
        gitStack.alignment = .centerY
        gitStack.spacing = CormacDesign.Padding.StatusBar.gitItemGap
        gitStack.translatesAutoresizingMaskIntoConstraints = false
        gitStack.setContentHuggingPriority(.required, for: .horizontal)
        gitStack.addArrangedSubview(branchButton)
        gitStack.addArrangedSubview(changesButton)
        gitStack.isHidden = true

        addSubview(pathButton)
        addSubview(gitStack)
        addSubview(terminalButton)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),

            pathButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.StatusBar.horizontal),
            pathButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            pathButton.trailingAnchor.constraint(lessThanOrEqualTo: gitStack.leadingAnchor, constant: -CormacDesign.Padding.StatusBar.pathToGitGap),
            pathButton.trailingAnchor.constraint(lessThanOrEqualTo: terminalButton.leadingAnchor, constant: -CormacDesign.Padding.StatusBar.pathToGitGap),

            gitStack.trailingAnchor.constraint(equalTo: terminalButton.leadingAnchor, constant: -CormacDesign.Padding.StatusBar.gitItemGap),
            gitStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            terminalButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.StatusBar.horizontal),
            terminalButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func configureTerminalButton(isOpen: Bool) {
        terminalButton.setStatusTitle("")
        terminalButton.setAccessibilityLabel("Quick Terminal")
        terminalButton.toolTip = isOpen ? "Close Quick Terminal" : "Open Quick Terminal"
        terminalButton.setEmphasized(isOpen)
    }

    @objc private func pathButtonPressed(_ sender: NSButton) {
        onPathClick?(sender)
    }

    @objc private func branchButtonPressed(_ sender: NSButton) {
        onBranchClick?(sender)
    }

    @objc private func changesButtonPressed(_ sender: NSButton) {
        onChangesClick?()
    }

    @objc private func terminalButtonPressed(_ sender: NSButton) {
        onTerminalClick?()
    }
}

private final class WorkspaceStatusBarTextButton: NSButton {
    private let labelStyle: CormacLabelStyle
    private var statusTitle = ""
    private var emphasized = false

    init(style: CormacLabelStyle) {
        self.labelStyle = style
        super.init(frame: .zero)
        configure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setStatusTitle(_ title: String) {
        statusTitle = title
        setAccessibilityLabel(title)
        applyStatusTheme()
    }

    func setStatusImage(symbolName: String, accessibilityDescription: String) {
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)
        image?.isTemplate = true
        imagePosition = .imageLeading
        imageScaling = .scaleProportionallyDown
        setAccessibilityLabel(accessibilityDescription)
        applyStatusTheme()
    }

    func setEmphasized(_ emphasized: Bool) {
        self.emphasized = emphasized
        applyStatusTheme()
    }

    func applyStatusTheme() {
        let color = emphasized ? NSColor.controlAccentColor : CormacDesign.Color.statusBarText
        attributedTitle = NSAttributedString(
            string: statusTitle,
            attributes: [
                .font: labelStyle.font,
                .foregroundColor: color,
            ]
        )
        contentTintColor = color
        needsDisplay = true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    private func configure() {
        translatesAutoresizingMaskIntoConstraints = false
        setButtonType(.momentaryChange)
        bezelStyle = .inline
        isBordered = false
        focusRingType = .none
        controlSize = .small
        font = labelStyle.font
        cell?.lineBreakMode = .byTruncatingTail
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }
}

private enum WorkspaceGitActionError: LocalizedError, Sendable {
    case git(String)
    case noChanges
    case noStagedChanges
    case noAIProvider
    case acpTimeout(String)
    case acpPermission(String)

    var errorDescription: String? {
        switch self {
        case .git(let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Git did not return a result." : trimmed
        case .noChanges:
            return "There are no changes to commit."
        case .noStagedChanges:
            return "There are no staged changes to commit."
        case .noAIProvider:
            return "Choose a configured Composer AI provider or ACP client first."
        case .acpTimeout(let name):
            return "\(name) did not return a commit message in time."
        case .acpPermission(let name):
            return "\(name) requested tool permission, so Cormac stopped commit message generation."
        }
    }
}

private struct WorkspaceStatusBarGitChangeSummary: Sendable {
    let fileCount: Int
    let insertions: Int
    let deletions: Int
    let stagedFileCount: Int
    let unstagedFileCount: Int
    let untrackedFileCount: Int

    static let empty = WorkspaceStatusBarGitChangeSummary(
        fileCount: 0,
        insertions: 0,
        deletions: 0,
        stagedFileCount: 0,
        unstagedFileCount: 0,
        untrackedFileCount: 0
    )

    var hasAnyChanges: Bool {
        stagedFileCount + unstagedFileCount + untrackedFileCount > 0
    }

    var hasStagedChanges: Bool {
        stagedFileCount > 0
    }

    static func load(repositoryURL: URL, includeUnstaged: Bool) -> WorkspaceStatusBarGitChangeSummary {
        do {
            let status = try vikerGitStatus(path: repositoryURL.path)
            let stagedDiff = try vikerGitDiff(path: repositoryURL.path, mode: .staged, contextLines: 0, pathspecs: [])
            let worktreeDiff = includeUnstaged
                ? try vikerGitDiff(path: repositoryURL.path, mode: .worktree, contextLines: 0, pathspecs: [])
                : nil

            let stagedFileCount = status.files.filter(\.staged).count
            let unstagedFileCount = status.files.filter { $0.unstaged && !$0.untracked }.count
            let untrackedFileCount = status.files.filter(\.untracked).count
            let fileCount = status.files.filter { includeUnstaged ? true : $0.staged }.count

            var insertions = 0
            var deletions = 0
            accumulate(diff: stagedDiff, insertions: &insertions, deletions: &deletions)
            if let worktreeDiff {
                accumulate(diff: worktreeDiff, insertions: &insertions, deletions: &deletions)
            }

            return WorkspaceStatusBarGitChangeSummary(
                fileCount: fileCount,
                insertions: insertions,
                deletions: deletions,
                stagedFileCount: stagedFileCount,
                unstagedFileCount: unstagedFileCount,
                untrackedFileCount: untrackedFileCount
            )
        } catch {
            return .empty
        }
    }

    private static func accumulate(diff: VikerGitDiff, insertions: inout Int, deletions: inout Int) {
        for file in diff.files {
            for hunk in file.hunks {
                insertions += hunk.lines.filter { $0.kind == .addition }.count
                deletions += hunk.lines.filter { $0.kind == .deletion }.count
            }
        }
    }
}

private struct WorkspaceStatusBarGitCommitContext: Sendable {
    let status: String
    let diff: String
    let untrackedFiles: String

    static func load(repositoryURL: URL, includeUnstaged: Bool) throws -> WorkspaceStatusBarGitCommitContext {
        let status = try vikerGitStatus(path: repositoryURL.path)
        let trimmedStatus = shortStatus(from: status)
        guard !trimmedStatus.isEmpty else {
            throw WorkspaceGitActionError.noChanges
        }

        var diffParts: [String] = []
        let cachedDiff = try vikerGitDiff(path: repositoryURL.path, mode: .staged, contextLines: 3, pathspecs: [])
        let cachedPatch = patchText(from: cachedDiff)
        if !cachedPatch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            diffParts.append("Staged diff:\n\(cachedPatch)")
        }

        if includeUnstaged {
            let unstagedDiff = try vikerGitDiff(path: repositoryURL.path, mode: .worktree, contextLines: 3, pathspecs: [])
            let unstagedPatch = patchText(from: unstagedDiff)
            if !unstagedPatch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                diffParts.append("Unstaged diff:\n\(unstagedPatch)")
            }
        }

        let untrackedFiles: String
        if includeUnstaged {
            untrackedFiles = status.files
                .filter(\.untracked)
                .map(\.path)
                .joined(separator: "\n")
        } else {
            untrackedFiles = ""
        }

        return WorkspaceStatusBarGitCommitContext(
            status: trimmedStatus,
            diff: truncate(diffParts.joined(separator: "\n\n"), limit: 24_000),
            untrackedFiles: truncate(untrackedFiles, limit: 4_000)
        )
    }

    private static func truncate(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let end = text.index(text.startIndex, offsetBy: limit)
        return String(text[..<end]) + "\n\n[diff truncated]"
    }

    private static func patchText(from diff: VikerGitDiff) -> String {
        let files = DiffFile.files(from: diff)
        return files.map { file in
            (file.patchHeaderLines + file.hunks.flatMap(\.rawLines)).joined(separator: "\n")
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")
    }

    private static func shortStatus(from status: VikerGitStatus) -> String {
        status.files.map { file in
            let left = file.staged ? statusCode(file.index, fallback: file.conflicted ? "U" : "M") : " "
            let right = file.untracked ? "?" : (file.unstaged ? statusCode(file.worktree, fallback: file.conflicted ? "U" : "M") : " ")
            return "\(left)\(right) \(file.path)"
        }
        .joined(separator: "\n")
    }

    private static func statusCode(_ kind: VikerGitChangeKind?, fallback: String) -> String {
        switch kind {
        case .added, .copied:
            return "A"
        case .deleted:
            return "D"
        case .renamed:
            return "R"
        case .modified, .typechange:
            return "M"
        case .conflicted:
            return "U"
        case .untracked:
            return "?"
        case .unknown, nil:
            return fallback
        }
    }
}

private enum WorkspaceGitCommitAIProvider: Sendable {
    case composer(AIModelConfiguration)
    case acp(ACPClientConfiguration)
}

private struct WorkspaceGitCommitAIOption: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let provider: WorkspaceGitCommitAIProvider
}

@MainActor
private final class WorkspaceGitSwitchBranchModel: ObservableObject {
    let repositoryURL: URL
    let currentBranch: String
    let onClose: () -> Void
    let onComplete: () -> Void

    @Published var branches: [String] = []
    @Published var branchName: String
    @Published var createBranch = false
    @Published var isLoading = false
    @Published var isRunning = false
    @Published var errorMessage: String?

    private var task: Task<Void, Never>?

    init(
        repositoryURL: URL,
        currentBranch: String,
        onClose: @escaping () -> Void,
        onComplete: @escaping () -> Void
    ) {
        self.repositoryURL = repositoryURL
        self.currentBranch = currentBranch
        self.branchName = currentBranch == "detached" ? "" : currentBranch
        self.onClose = onClose
        self.onComplete = onComplete
        loadBranches()
    }

    var canSwitch: Bool {
        !branchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isRunning
    }

    func close() {
        cancel()
        onClose()
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    func loadBranches() {
        task?.cancel()
        isLoading = true
        errorMessage = nil
        let repositoryURL = repositoryURL
        task = Task { [weak self] in
            let result = await Task.detached(priority: .utility) { () -> Result<[String], Error> in
                Result {
                    try vikerGitBranches(path: repositoryURL.path)
                        .filter { !$0.isRemote }
                        .map(\.name)
                        .filter { !$0.isEmpty }
                }
            }.value
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.isLoading = false
            switch result {
            case .success(let names):
                self.branches = names
                if self.branchName.isEmpty {
                    self.branchName = names.first ?? ""
                }
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func switchBranch() {
        let branch = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !branch.isEmpty else { return }
        isRunning = true
        errorMessage = nil
        let repositoryURL = repositoryURL
        let createBranch = createBranch
        task = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Void, Error> in
                Result {
                    if createBranch {
                        _ = try vikerGitCreateBranch(path: repositoryURL.path, name: branch)
                    }
                    _ = try vikerGitCheckoutBranch(path: repositoryURL.path, name: branch)
                }
            }.value
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.isRunning = false
            switch result {
            case .success:
                self.onComplete()
                self.onClose()
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        }
    }
}

@MainActor
private final class WorkspaceGitPushModel: ObservableObject {
    let repositoryURL: URL
    let currentBranch: String
    let onClose: () -> Void
    let onComplete: () -> Void

    @Published var remotes: [String] = []
    @Published var selectedRemote = ""
    @Published var branchName: String
    @Published var hasUpstream = false
    @Published var setUpstream = false
    @Published var isLoading = false
    @Published var isRunning = false
    @Published var errorMessage: String?
    @Published var outputMessage: String?

    private var task: Task<Void, Never>?

    init(
        repositoryURL: URL,
        currentBranch: String,
        onClose: @escaping () -> Void,
        onComplete: @escaping () -> Void
    ) {
        self.repositoryURL = repositoryURL
        self.currentBranch = currentBranch
        self.branchName = currentBranch == "detached" ? "" : currentBranch
        self.onClose = onClose
        self.onComplete = onComplete
        loadRemotes()
    }

    var canPush: Bool {
        !selectedRemote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !branchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isRunning
    }

    func close() {
        cancel()
        onClose()
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    func loadRemotes() {
        task?.cancel()
        isLoading = true
        errorMessage = nil
        let repositoryURL = repositoryURL
        let currentBranch = currentBranch
        task = Task { [weak self] in
            let result = await Task.detached(priority: .utility) { () -> Result<([VikerGitRemote], VikerGitRemote?, VikerGitRemoteUpstream?), Error> in
                Result {
                    let remotes = try vikerGitRemotes(path: repositoryURL.path)
                    for remote in remotes {
                        if let upstream = remote.upstreams.first(where: { $0.localBranch == currentBranch }) {
                            return (remotes, remote, upstream)
                        }
                    }
                    return (remotes, nil, nil)
                }
            }.value
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.isLoading = false
            switch result {
            case .success(let loaded):
                let names = loaded.0.map(\.name).sorted()
                self.remotes = names
                self.selectedRemote = names.first(where: { $0 == "origin" }) ?? names.first ?? ""
                guard let upstreamRemote = loaded.1,
                      let upstream = loaded.2 else {
                    self.hasUpstream = false
                    self.setUpstream = true
                    return
                }
                self.hasUpstream = true
                self.setUpstream = false
                self.selectedRemote = upstreamRemote.name
                if let remoteBranch = upstream.remoteBranch?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !remoteBranch.isEmpty {
                    self.branchName = remoteBranch
                } else if let upstreamRef = upstream.upstreamRef?.trimmingCharacters(in: .whitespacesAndNewlines),
                          let branch = upstreamRef.split(separator: "/").last.map(String.init),
                          !branch.isEmpty {
                    self.branchName = branch
                }
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func push() {
        let remote = selectedRemote.trimmingCharacters(in: .whitespacesAndNewlines)
        let branch = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remote.isEmpty, !branch.isEmpty else { return }
        isRunning = true
        errorMessage = nil
        outputMessage = nil
        let repositoryURL = repositoryURL
        let shouldSetUpstream = setUpstream || !hasUpstream
        task = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<VikerGitOperationReport, Error> in
                Result {
                    try vikerGitPush(
                        path: repositoryURL.path,
                        remote: shouldSetUpstream ? remote : nil,
                        branch: shouldSetUpstream ? branch : nil,
                        setUpstream: shouldSetUpstream
                    )
                }
            }.value
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.isRunning = false
            switch result {
            case .success(let report):
                let output = report.message.trimmingCharacters(in: .whitespacesAndNewlines)
                self.outputMessage = output.isEmpty ? "Pushed successfully." : output
                self.onComplete()
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        }
    }
}

@MainActor
private final class WorkspaceGitCommitModel: ObservableObject {
    let repositoryURL: URL
    let currentBranch: String
    let onClose: () -> Void
    let onComplete: () -> Void

    @Published var summary: WorkspaceStatusBarGitChangeSummary = .empty
    @Published var includeUnstaged = true {
        didSet { loadSummary() }
    }
    @Published var commitMessage = ""
    @Published var customInstructions = ""
    @Published var aiOptions: [WorkspaceGitCommitAIOption]
    @Published var selectedAIOptionID: String
    @Published var isGenerating = false
    @Published var isCommitting = false
    @Published var errorMessage: String?

    private var summaryTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?

    init(
        repositoryURL: URL,
        currentBranch: String,
        composerConfiguration: AIModelConfiguration?,
        acpClients: [ACPClientConfiguration],
        onClose: @escaping () -> Void,
        onComplete: @escaping () -> Void
    ) {
        self.repositoryURL = repositoryURL
        self.currentBranch = currentBranch
        self.onClose = onClose
        self.onComplete = onComplete

        var options: [WorkspaceGitCommitAIOption] = []
        if let composerConfiguration {
            options.append(
                WorkspaceGitCommitAIOption(
                    id: "composer",
                    title: "Composer AI",
                    subtitle: Self.composerSubtitle(for: composerConfiguration),
                    provider: .composer(composerConfiguration)
                )
            )
        }
        options.append(contentsOf: acpClients.map { client in
            WorkspaceGitCommitAIOption(
                id: "acp-\(client.id.uuidString)",
                title: client.name,
                subtitle: "ACP AI",
                provider: .acp(client)
            )
        })
        self.aiOptions = options
        self.selectedAIOptionID = options.first?.id ?? ""
        loadSummary()
    }

    var selectedAIOption: WorkspaceGitCommitAIOption? {
        aiOptions.first { $0.id == selectedAIOptionID }
    }

    var canGenerate: Bool {
        selectedAIOption != nil && !isGenerating && !isCommitting && summary.hasAnyChanges
    }

    var canCommit: Bool {
        !isGenerating && !isCommitting && summary.hasAnyChanges
    }

    func close() {
        cancel()
        onClose()
    }

    func cancel() {
        summaryTask?.cancel()
        summaryTask = nil
        actionTask?.cancel()
        actionTask = nil
    }

    func loadSummary() {
        let repositoryURL = repositoryURL
        let includeUnstaged = includeUnstaged
        summaryTask?.cancel()
        summaryTask = Task { [weak self] in
            let summary = await Task.detached(priority: .utility) {
                WorkspaceStatusBarGitChangeSummary.load(
                    repositoryURL: repositoryURL,
                    includeUnstaged: includeUnstaged
                )
            }.value
            guard !Task.isCancelled else { return }
            self?.summary = summary
        }
    }

    func generateMessage() {
        guard canGenerate else { return }
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            self.isGenerating = true
            self.errorMessage = nil
            defer { self.isGenerating = false }
            do {
                self.commitMessage = try await self.generateMessageText()
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func commit() {
        guard canCommit else { return }
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            self.errorMessage = nil
            self.isCommitting = true
            defer { self.isCommitting = false }
            do {
                var message = self.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                if message.isEmpty {
                    self.isGenerating = true
                    message = try await self.generateMessageText()
                    self.commitMessage = message
                    self.isGenerating = false
                }
                try await Self.runCommit(
                    repositoryURL: self.repositoryURL,
                    message: message,
                    includeUnstaged: self.includeUnstaged
                )
                self.onComplete()
                self.onClose()
            } catch {
                self.isGenerating = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func generateMessageText() async throws -> String {
        guard let selectedAIOption else {
            throw WorkspaceGitActionError.noAIProvider
        }
        let repositoryURL = repositoryURL
        let currentBranch = currentBranch
        let includeUnstaged = includeUnstaged
        let instructions = customInstructions
        let context = try await Task.detached(priority: .userInitiated) {
            try WorkspaceStatusBarGitCommitContext.load(
                repositoryURL: repositoryURL,
                includeUnstaged: includeUnstaged
            )
        }.value
        let prompt = Self.commitPrompt(
            repositoryURL: repositoryURL,
            branch: currentBranch,
            includeUnstaged: includeUnstaged,
            instructions: instructions,
            context: context
        )
        let rawMessage: String
        switch selectedAIOption.provider {
        case .composer(let configuration):
            rawMessage = try await TerminalCommandSuggester.shared.generateText(
                prompt: prompt,
                systemPrompt: Self.commitSystemPrompt,
                workingDirectory: repositoryURL,
                configuration: configuration,
                maxTokens: 220,
                temperature: 0.2
            )
        case .acp(let client):
            rawMessage = try await Self.generateCommitMessageWithACP(
                client: client,
                repositoryURL: repositoryURL,
                prompt: "\(Self.commitSystemPrompt)\n\n\(prompt)"
            )
        }
        return Self.cleanCommitMessage(rawMessage)
    }

    private static func runCommit(repositoryURL: URL, message: String, includeUnstaged: Bool) async throws {
        try await Task.detached(priority: .userInitiated) {
            let summary = WorkspaceStatusBarGitChangeSummary.load(
                repositoryURL: repositoryURL,
                includeUnstaged: true
            )
            guard summary.hasAnyChanges else {
                throw WorkspaceGitActionError.noChanges
            }
            if includeUnstaged {
                let status = try vikerGitStatus(path: repositoryURL.path)
                let paths = status.files.map(\.path)
                if !paths.isEmpty {
                    _ = try vikerGitStageFiles(path: repositoryURL.path, paths: paths)
                }
            } else if !summary.hasStagedChanges {
                throw WorkspaceGitActionError.noStagedChanges
            }

            _ = try vikerGitCommit(path: repositoryURL.path, message: message, authorName: nil, authorEmail: nil)
        }.value
    }

    private static func generateCommitMessageWithACP(
        client: ACPClientConfiguration,
        repositoryURL: URL,
        prompt: String
    ) async throws -> String {
        let collector = WorkspaceACPCommitMessageCollector(clientName: client.name)
        let session = ACPAgentSessionController(
            configuration: ACPAgentEntryConfiguration(client: client),
            workingDirectory: repositoryURL.path,
            eventSink: { event in
                Task {
                    await collector.record(event)
                }
            }
        )

        do {
            await session.start()
            let sendTask = Task {
                await session.send(prompt)
            }
            let deadline = Date().addingTimeInterval(120)
            var lastText = ""
            var stableSince = Date()

            while Date() < deadline {
                try Task.checkCancellation()
                if let error = await collector.error {
                    throw error
                }
                let text = await collector.text
                let sawBusy = await collector.sawBusy
                let isBusy = await collector.isBusy
                let canFinish = sawBusy && !isBusy
                if canFinish && !text.isEmpty {
                    if text == lastText {
                        if Date().timeIntervalSince(stableSince) > 0.8 {
                            await sendTask.value
                            await session.close()
                            return text
                        }
                    } else {
                        lastText = text
                        stableSince = Date()
                    }
                }
                try await Task.sleep(nanoseconds: 200_000_000)
            }

            await session.close()
            throw WorkspaceGitActionError.acpTimeout(client.name)
        } catch {
            await session.close()
            throw error
        }
    }

    private static let commitSystemPrompt = """
    You write high-quality git commit messages. Return only the commit message. Use an imperative subject line of at most 72 characters. Add a short body only when it adds useful context. Do not include Markdown, quotes, or labels.
    """

    private static func commitPrompt(
        repositoryURL: URL,
        branch: String,
        includeUnstaged: Bool,
        instructions: String,
        context: WorkspaceStatusBarGitCommitContext
    ) -> String {
        let trimmedInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        Repository: \(repositoryURL.path)
        Branch: \(branch)
        Include unstaged changes: \(includeUnstaged ? "yes" : "no")

        Git status:
        \(context.status)

        Untracked files:
        \(context.untrackedFiles.isEmpty ? "None" : context.untrackedFiles)

        Custom instructions:
        \(trimmedInstructions.isEmpty ? "None" : trimmedInstructions)

        Diff:
        \(context.diff.isEmpty ? "No textual diff available." : context.diff)
        """
    }

    private static func cleanCommitMessage(_ message: String) -> String {
        var lines = message
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
        while let first = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              first.hasPrefix("```") || first.lowercased().hasPrefix("commit message:") {
            lines.removeFirst()
        }
        while let last = lines.last?.trimmingCharacters(in: .whitespacesAndNewlines),
              last.hasPrefix("```") {
            lines.removeLast()
        }
        return lines
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func composerSubtitle(for configuration: AIModelConfiguration) -> String {
        switch configuration {
        case .local:
            return "Local model"
        case .appleFoundation:
            return "Apple Foundation Models"
        case .openAICompatible:
            return "OpenAI-compatible"
        case .agent(let agent):
            return agent.client.displayName
        }
    }
}

private actor WorkspaceACPCommitMessageCollector {
    let clientName: String
    private(set) var text = ""
    private(set) var error: WorkspaceGitActionError?
    private(set) var isBusy = false
    private(set) var sawBusy = false

    init(clientName: String) {
        self.clientName = clientName
    }

    func record(_ event: ACPAgentEvent) {
        switch event {
        case .agentText(let chunk):
            text += chunk
        case .busy(let busy):
            isBusy = busy
            if busy {
                sawBusy = true
            }
        case .permissionRequest:
            error = WorkspaceGitActionError.acpPermission(clientName)
        case .error(let message):
            if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                error = WorkspaceGitActionError.git(message)
            }
        default:
            break
        }
    }
}

private struct WorkspaceGitSwitchBranchDialog: View {
    @StateObject var model: WorkspaceGitSwitchBranchModel

    init(model: WorkspaceGitSwitchBranchModel) {
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        WorkspaceGitActionCard(title: "Switch branch", symbolName: "arrow.left.arrow.right", onClose: model.close) {
            VStack(alignment: .leading, spacing: CormacDesign.Spacing.xlarge) {
                WorkspaceGitKeyValueRow(title: "Current") {
                    Text(model.currentBranch)
                        .font(.cormac(.captionMedium))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                }

                VStack(alignment: .leading, spacing: CormacDesign.Spacing.small) {
                    Text("Branch")
                        .font(.cormac(.captionMedium))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                    HStack(spacing: CormacDesign.Spacing.medium) {
                        Picker("", selection: $model.branchName) {
                            ForEach(model.branches, id: \.self) { branch in
                                Text(branch).tag(branch)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 190)
                        .disabled(model.branches.isEmpty || model.createBranch)

                        TextField("Branch name", text: $model.branchName)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                    }
                }

                Toggle("Create new branch", isOn: $model.createBranch)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.cormac(.caption))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))

                WorkspaceGitStatusLine(error: model.errorMessage, output: nil)

                Spacer()

                HStack {
                    Spacer()
                    Button("Cancel", action: model.close)
                        .buttonStyle(WorkspaceGitButtonStyle(primary: false))
                    Button {
                        model.switchBranch()
                    } label: {
                        WorkspaceGitProgressButtonLabel(title: "Switch", isRunning: model.isRunning)
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(WorkspaceGitButtonStyle(primary: true))
                    .disabled(!model.canSwitch)
                }
            }
        }
    }
}

private struct WorkspaceGitPushDialog: View {
    @StateObject var model: WorkspaceGitPushModel

    init(model: WorkspaceGitPushModel) {
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        WorkspaceGitActionCard(title: "Push branch", symbolName: "arrow.up.circle", onClose: model.close) {
            VStack(alignment: .leading, spacing: CormacDesign.Spacing.xlarge) {
                WorkspaceGitKeyValueRow(title: "Branch") {
                    TextField("Branch", text: $model.branchName)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 230)
                }

                WorkspaceGitKeyValueRow(title: "Remote") {
                    if model.remotes.isEmpty {
                        TextField("Remote", text: $model.selectedRemote)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 230)
                    } else {
                        Picker("", selection: $model.selectedRemote) {
                            ForEach(model.remotes, id: \.self) { remote in
                                Text(remote).tag(remote)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 230)
                    }
                }

                Toggle("Set upstream", isOn: $model.setUpstream)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.cormac(.caption))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))

                WorkspaceGitStatusLine(error: model.errorMessage, output: model.outputMessage)

                Spacer()

                HStack {
                    Spacer()
                    Button("Close", action: model.close)
                        .buttonStyle(WorkspaceGitButtonStyle(primary: false))
                    Button {
                        model.push()
                    } label: {
                        WorkspaceGitProgressButtonLabel(title: "Push", isRunning: model.isRunning)
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(WorkspaceGitButtonStyle(primary: true))
                    .disabled(!model.canPush)
                }
            }
        }
    }
}

private struct WorkspaceGitCommitDialog: View {
    @StateObject var model: WorkspaceGitCommitModel

    init(model: WorkspaceGitCommitModel) {
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        WorkspaceGitActionCard(title: "Commit your changes", symbolName: "checkmark.circle", onClose: model.close) {
            VStack(alignment: .leading, spacing: CormacDesign.Spacing.xlarge) {
                WorkspaceGitKeyValueRow(title: "Branch") {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.branch")
                        Text(model.currentBranch)
                    }
                    .font(.cormac(.captionMedium))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                }

                WorkspaceGitKeyValueRow(title: "Changes") {
                    HStack(spacing: CormacDesign.Spacing.medium) {
                        Text("\(model.summary.fileCount) \(model.summary.fileCount == 1 ? "file" : "files")")
                            .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                        Text("+\(model.summary.insertions)")
                            .foregroundStyle(.green)
                        Text("-\(model.summary.deletions)")
                            .foregroundStyle(.red)
                    }
                    .font(.cormac(.monospaceCaptionSemibold))
                }

                Toggle("Include unstaged", isOn: $model.includeUnstaged)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.cormac(.caption))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))

                WorkspaceGitKeyValueRow(title: "AI") {
                    if model.aiOptions.isEmpty {
                        Text("No AI configured")
                            .font(.cormac(.caption))
                            .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                    } else {
                        Picker("", selection: $model.selectedAIOptionID) {
                            ForEach(model.aiOptions) { option in
                                Text(option.title).tag(option.id)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 230)
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("Commit message")
                        .font(.cormac(.captionMedium))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                    Spacer()
                    TextField("Custom instructions", text: $model.customInstructions)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 230)
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $model.commitMessage)
                        .font(.cormac(.body))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                        .frame(height: 80)
                        .padding(CormacDesign.Padding.small)
                    if model.commitMessage.isEmpty {
                        Text("Leave blank to autogenerate a commit message")
                            .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                            .font(.cormac(.body))
                            .padding(.horizontal, CormacDesign.Padding.xlarge)
                            .padding(.vertical, CormacDesign.Padding.xlarge)
                            .allowsHitTesting(false)
                    }
                }
                .background(Color(nsColor: CormacDesign.Color.composerResponseBackground))
                .clipShape(RoundedRectangle(cornerRadius: CormacDesign.CornerRadius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: CormacDesign.CornerRadius.control, style: .continuous)
                        .stroke(Color(nsColor: CormacDesign.Color.composerButtonBorder), lineWidth: 1)
                )

                WorkspaceGitStatusLine(error: model.errorMessage, output: nil)

                Spacer()

                HStack(spacing: 12) {
                    Spacer()
                    Button {
                        model.generateMessage()
                    } label: {
                        WorkspaceGitProgressButtonLabel(title: "Generate", isRunning: model.isGenerating)
                    }
                    .buttonStyle(WorkspaceGitButtonStyle(primary: false))
                    .disabled(!model.canGenerate)

                    Button {
                        model.commit()
                    } label: {
                        WorkspaceGitProgressButtonLabel(title: "Commit", isRunning: model.isCommitting)
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(WorkspaceGitButtonStyle(primary: true))
                    .disabled(!model.canCommit)
                }
            }
        }
    }
}

private struct WorkspaceGitActionCard<Content: View>: View {
    let title: String
    let symbolName: String
    let onClose: () -> Void
    let content: Content

    init(title: String, symbolName: String, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbolName = symbolName
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: CormacDesign.Spacing.medium) {
                Image(systemName: symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                    .frame(width: 28, height: 28)
                    .background(Color(nsColor: CormacDesign.Color.composerButtonBackground))
                    .clipShape(RoundedRectangle(cornerRadius: CormacDesign.CornerRadius.control, style: .continuous))

                Text(title)
                    .font(.cormac(.titleSmall))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
                    .lineLimit(1)

                Spacer(minLength: 0)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close")
            }
            .padding(.leading, CormacDesign.Padding.panel)
            .padding(.trailing, CormacDesign.Padding.medium)
            .frame(height: 44)

            Rectangle()
                .fill(Color(nsColor: CormacDesign.Color.composerBorder).opacity(0.55))
                .frame(height: 1)

            content
                .padding(CormacDesign.Padding.panel)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: CormacDesign.Color.composerBackground))
        .overlay(
            RoundedRectangle(cornerRadius: shellCornerRadius, style: .continuous)
                .stroke(Color(nsColor: CormacDesign.Color.composerBorder), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: shellCornerRadius, style: .continuous))
        .shadow(color: Color(nsColor: CormacDesign.Color.composerShadow), radius: 18, y: -4)
    }

    private var shellCornerRadius: CGFloat {
        min(CormacDesign.CornerRadius.overlay, 8)
    }
}

private struct WorkspaceGitKeyValueRow<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.cormac(.captionMedium))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.composerPrimaryText))
            Spacer()
            trailing
        }
    }
}

private struct WorkspaceGitStatusLine: View {
    let error: String?
    let output: String?

    var body: some View {
        Group {
            if let error, !error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(error)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            } else if let output, !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(output)
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.composerSecondaryText))
                    .lineLimit(3)
            } else {
                Text(" ")
                    .foregroundStyle(.clear)
            }
        }
        .font(.cormac(.caption))
        .frame(minHeight: 30, alignment: .topLeading)
    }
}

private struct WorkspaceGitProgressButtonLabel: View {
    let title: String
    let isRunning: Bool

    var body: some View {
        HStack(spacing: CormacDesign.Spacing.small) {
            if isRunning {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
            }
            Text(title)
                .frame(minWidth: 58)
        }
    }
}

private struct WorkspaceGitButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.cormac(.captionMedium))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, CormacDesign.Padding.xlarge)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1.0) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var backgroundColor: Color {
        Color(nsColor: primary
              ? CormacDesign.Color.composerPrimaryButtonBackground
              : CormacDesign.Color.composerButtonBackground)
    }

    private var foregroundColor: Color {
        Color(nsColor: primary
              ? CormacDesign.Color.composerPrimaryButtonForeground
              : CormacDesign.Color.composerButtonForeground)
    }

    private var borderColor: Color {
        Color(nsColor: primary
              ? CormacDesign.Color.composerPrimaryButtonBorder
              : CormacDesign.Color.composerButtonBorder)
    }
}

private extension Font {
    static func cormac(_ style: CormacLabelStyle) -> Font {
        Font(style.font)
    }
}

/// Small pill that overlays the bottom-right corner of the workspace window
/// while the startup indexer is running. A spinning progress indicator plus
/// a one-line label ("Indexing Claude Code sessions…"). The view removes
/// itself from the layout (isHidden = true) when the scan finishes.
@MainActor
final class IndexingIndicatorView: NSView {
    private let spinner = NSProgressIndicator()
    private let label = NSTextField(labelWithString: "")
    private let background = NSVisualEffectView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .withinWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = CormacDesign.CornerRadius.statusPill
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        label.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),

            spinner.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.StatusPill.leading),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            spinner.widthAnchor.constraint(equalToConstant: CormacDesign.Size.inlineSpinner),
            spinner.heightAnchor.constraint(equalToConstant: CormacDesign.Size.inlineSpinner),

            label.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: CormacDesign.Padding.StatusPill.itemGap),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.StatusPill.trailing),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.statusPillHeight),
            widthAnchor.constraint(greaterThanOrEqualToConstant: CormacDesign.Size.statusPillMinWidth),
        ])
    }

    func configure(active: Bool, message: String) {
        if active {
            isHidden = false
            spinner.startAnimation(nil)
            label.stringValue = message
        } else {
            spinner.stopAnimation(nil)
            isHidden = true
        }
    }

    func applyTheme() {
        background.layer?.cornerRadius = CormacDesign.CornerRadius.statusPill
    }
}

@MainActor
private final class ACPPastConversationPickerView {
    let view: NSView
    private let model: ACPPastConversationPickerModel

    init(conversations: [ACPAgentPastConversation], currentSessionID: String?) {
        let model = ACPPastConversationPickerModel(
            conversations: conversations,
            currentSessionID: currentSessionID
        )
        self.model = model

        let hostingView = NSHostingView(
            rootView: ACPPastConversationListView(model: model)
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 620, height: 360)
        self.view = hostingView
    }

    var selectedConversation: ACPAgentPastConversation? {
        model.selectedConversation
    }
}

@MainActor
private final class ACPPastConversationPickerModel: ObservableObject {
    let conversations: [ACPAgentPastConversation]
    let currentSessionID: String?
    @Published var selectedSessionID: String

    init(conversations: [ACPAgentPastConversation], currentSessionID: String?) {
        self.conversations = conversations
        self.currentSessionID = currentSessionID
        if let currentSessionID,
           conversations.contains(where: { $0.sessionID == currentSessionID }) {
            self.selectedSessionID = currentSessionID
        } else {
            self.selectedSessionID = conversations.first?.sessionID ?? ""
        }
    }

    var selectedConversation: ACPAgentPastConversation? {
        conversations.first { $0.sessionID == selectedSessionID }
    }
}

private struct ACPPastConversationListView: View {
    @ObservedObject var model: ACPPastConversationPickerModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(model.conversations) { conversation in
                    Button {
                        model.selectedSessionID = conversation.sessionID
                    } label: {
                        ACPPastConversationRow(
                            conversation: conversation,
                            isSelected: conversation.sessionID == model.selectedSessionID,
                            isCurrent: conversation.sessionID == model.currentSessionID
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .frame(width: 620, height: 360)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }
}

private struct BrowserControlTarget {
    var workspaceID: Workspace.ID
    var entryID: WorkspaceEntry.ID
    var paneID: PaneID
    var entryIndex: Int
    var browserIndex: Int
    var web: WebViewContent
    var entryTitle: String
}

private extension WorkspaceWindowController {
    func openBrowserCard(for request: CormacControlRequest) async throws -> CormacControlResponse {
        if let workspaceID = workspaceID(for: request) {
            activateWorkspace(workspaceID)
        }
        let url = request.arguments["url"].flatMap(WebViewContent.resolveURL(from:))
        guard let newEntryID = insertNewWebViewEntry(url: url, position: .afterActive),
              let target = browserTarget(entryID: newEntryID, workspaceID: store.activeWorkspaceID)
        else {
            return .failure("Could not open a browser card.")
        }
        let result = enrich(
            CormacBrowserToolResult(
                message: "Opened browser card",
                url: url?.absoluteString,
                title: target.entryTitle
            ),
            with: target
        )
        return .success(result)
    }

    func closeBrowserCard(for request: CormacControlRequest) async throws -> CormacControlResponse {
        guard let target = browserTarget(for: request) else {
            return .failure("No browser card is available to close.")
        }
        closeEntry(target.entryID, in: target.workspaceID)
        return .success(
            CormacBrowserToolResult(
                message: "Closed browser card",
                workspaceID: target.workspaceID.uuidString,
                entryID: target.entryID.uuidString,
                paneID: target.paneID.uuidString,
                title: target.entryTitle
            )
        )
    }

    func switchBrowserCard(for request: CormacControlRequest) async throws -> CormacControlResponse {
        guard let target = browserTargetForSwitch(request) else {
            return .failure("No matching browser card is available.")
        }
        focusPane(entryID: target.entryID, paneID: target.paneID, in: target.workspaceID)
        return .success(enrich(await target.web.browserState(), with: target))
    }

    func browserListResult(for request: CormacControlRequest) -> CormacControlResponse {
        let workspaceID = workspaceID(for: request)
        let summaries = browserTargets(workspaceID: workspaceID).map { target in
            CormacBrowserCardSummary(
                index: target.browserIndex,
                workspaceID: target.workspaceID.uuidString,
                entryID: target.entryID.uuidString,
                paneID: target.paneID.uuidString,
                title: target.entryTitle,
                url: target.web.currentPageURL?.absoluteString,
                isActive: store.workspace(with: target.workspaceID)?.activeEntryID == target.entryID
            )
        }
        return .success(CormacBrowserToolResult(message: "Browser cards", browsers: summaries))
    }

    func performBrowserCommand(
        _ command: String,
        request: CormacControlRequest,
        target: BrowserControlTarget
    ) async throws -> CormacBrowserToolResult {
        let arguments = request.arguments
        switch command {
        case "state", "status":
            return await target.web.browserState(
                maxElements: intArgument("max_elements", "max-elements", in: arguments) ?? 120,
                maxTextLength: intArgument("max_text", "max-text", in: arguments) ?? 8_000
            )
        case "navigate", "open_url":
            guard let rawURL = arguments["url"],
                  let url = WebViewContent.resolveURL(from: rawURL) else {
                throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "navigate requires a URL."])
            }
            return await target.web.browserNavigate(to: url)
        case "search":
            guard let query = arguments["query"], !query.isEmpty else {
                throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "search requires a query."])
            }
            return await target.web.browserSearch(query: query, engine: arguments["engine"])
        case "go_back", "back":
            return await target.web.browserGoBack()
        case "wait":
            return await target.web.browserWait(seconds: doubleArgument("seconds", in: arguments) ?? 1)
        case "click":
            return try await target.web.browserClick(index: requiredIntArgument("index", in: arguments))
        case "input", "type":
            return try await target.web.browserInput(
                index: requiredIntArgument("index", in: arguments),
                text: arguments["text"] ?? ""
            )
        case "upload_file":
            return await target.web.browserUploadFile(
                index: try requiredIntArgument("index", in: arguments),
                path: arguments["path"] ?? ""
            )
        case "scroll":
            return await target.web.browserScroll(
                direction: arguments["direction"] ?? "down",
                amount: intArgument("amount", in: arguments)
            )
        case "find_text":
            guard let text = arguments["text"], !text.isEmpty else {
                throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "find_text requires text."])
            }
            return await target.web.browserFindText(text)
        case "send_keys":
            guard let keys = arguments["keys"], !keys.isEmpty else {
                throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "send_keys requires keys."])
            }
            return try await target.web.browserSendKeys(keys)
        case "evaluate":
            guard let script = arguments["script"], !script.isEmpty else {
                throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "evaluate requires JavaScript."])
            }
            return try await target.web.browserEvaluate(script)
        case "extract":
            return await target.web.browserExtract(
                selector: arguments["selector"],
                includeHTML: boolArgument("html", in: arguments),
                maxTextLength: intArgument("max_text", "max-text", in: arguments) ?? 12_000
            )
        case "screenshot":
            return try await target.web.browserScreenshot(to: arguments["path"] ?? defaultBrowserScreenshotPath())
        case "dropdown_options":
            return try await target.web.browserDropdownOptions(index: requiredIntArgument("index", in: arguments))
        case "select_dropdown":
            return try await target.web.browserSelectDropdown(
                index: requiredIntArgument("index", in: arguments),
                value: arguments["value"] ?? arguments["option"] ?? ""
            )
        default:
            throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unsupported browser command: \(command)."])
        }
    }

    func browserTarget(for request: CormacControlRequest) -> BrowserControlTarget? {
        let workspaceID = workspaceID(for: request)
        if let explicitEntryID = entryIDArgument(in: request.arguments),
           let target = browserTarget(entryID: explicitEntryID, workspaceID: workspaceID) {
            return target
        }
        if let requestEntryID = request.entryID.flatMap(UUID.init(uuidString:)),
           let target = browserTarget(entryID: requestEntryID, workspaceID: workspaceID) {
            return target
        }
        if let requestEntryID = request.entryID.flatMap(UUID.init(uuidString:)),
           let target = nearestBrowserTarget(to: requestEntryID, workspaceID: workspaceID) {
            return target
        }
        if let activeEntryID = store.workspace(with: workspaceID ?? store.activeWorkspaceID ?? UUID())?.activeEntryID,
           let target = browserTarget(entryID: activeEntryID, workspaceID: workspaceID) {
            return target
        }
        if let activeEntryID = store.workspace(with: workspaceID ?? store.activeWorkspaceID ?? UUID())?.activeEntryID,
           let target = nearestBrowserTarget(to: activeEntryID, workspaceID: workspaceID) {
            return target
        }
        return browserTargets(workspaceID: workspaceID).first
    }

    func browserTargetForSwitch(_ request: CormacControlRequest) -> BrowserControlTarget? {
        let workspaceID = workspaceID(for: request)
        if let explicitEntryID = entryIDArgument(in: request.arguments) {
            return browserTarget(entryID: explicitEntryID, workspaceID: workspaceID)
        }
        if let rawIndex = request.arguments["index"], let index = Int(rawIndex) {
            return browserTargets(workspaceID: workspaceID).first { $0.browserIndex == index }
        }
        if let target = request.arguments["target"] {
            if let entryID = UUID(uuidString: target) {
                return browserTarget(entryID: entryID, workspaceID: workspaceID)
            }
            if let index = Int(target) {
                return browserTargets(workspaceID: workspaceID).first { $0.browserIndex == index }
            }
        }
        return browserTarget(for: request)
    }

    func browserTarget(entryID: WorkspaceEntry.ID, workspaceID: Workspace.ID?) -> BrowserControlTarget? {
        browserTargets(workspaceID: workspaceID).first { $0.entryID == entryID }
    }

    func nearestBrowserTarget(to entryID: WorkspaceEntry.ID, workspaceID: Workspace.ID?) -> BrowserControlTarget? {
        guard let workspace = workspace(for: workspaceID),
              let anchorIndex = workspace.entries.firstIndex(where: { $0.id == entryID }) else {
            return nil
        }
        let targets = browserTargets(workspaceID: workspace.id)
        guard !targets.isEmpty else { return nil }
        return targets.min { lhs, rhs in
            abs(lhs.entryIndex - anchorIndex) < abs(rhs.entryIndex - anchorIndex)
        }
    }

    func browserTargets(workspaceID: Workspace.ID?) -> [BrowserControlTarget] {
        let workspaces: [Workspace]
        if let workspace = workspace(for: workspaceID) {
            workspaces = [workspace]
        } else {
            workspaces = store.workspaces
        }

        var targets: [BrowserControlTarget] = []
        for workspace in workspaces {
            let panes = paneContentsByWorkspace[workspace.id] ?? [:]
            for (entryIndex, entry) in workspace.entries.enumerated() {
                guard case .webView = entry.kind else { continue }
                guard let paneID = entry.splitTree.allPaneIDs().first(where: { panes[$0] is WebViewContent }),
                      let web = panes[paneID] as? WebViewContent else { continue }
                targets.append(
                    BrowserControlTarget(
                        workspaceID: workspace.id,
                        entryID: entry.id,
                        paneID: paneID,
                        entryIndex: entryIndex,
                        browserIndex: targets.count,
                        web: web,
                        entryTitle: entry.title
                    )
                )
            }
        }
        return targets
    }

    func workspaceID(for request: CormacControlRequest) -> Workspace.ID? {
        if let raw = request.arguments["workspace-id"] ?? request.arguments["workspace_id"],
           let id = UUID(uuidString: raw),
           store.workspace(with: id) != nil {
            return id
        }
        if let raw = request.workspaceID,
           let id = UUID(uuidString: raw),
           store.workspace(with: id) != nil {
            return id
        }
        return store.activeWorkspaceID
    }

    func workspace(for workspaceID: Workspace.ID?) -> Workspace? {
        if let workspaceID {
            return store.workspace(with: workspaceID)
        }
        return store.activeWorkspace
    }

    func enrich(_ result: CormacBrowserToolResult, with target: BrowserControlTarget) -> CormacBrowserToolResult {
        var result = result
        result.workspaceID = target.workspaceID.uuidString
        result.entryID = target.entryID.uuidString
        result.paneID = target.paneID.uuidString
        if result.url == nil { result.url = target.web.currentPageURL?.absoluteString }
        if result.title == nil { result.title = target.entryTitle }
        return result
    }

    func entryIDArgument(in arguments: [String: String]) -> WorkspaceEntry.ID? {
        (arguments["entry-id"] ?? arguments["entry_id"] ?? arguments["tab"] ?? arguments["browser"])
            .flatMap(UUID.init(uuidString:))
    }

    func intArgument(_ keys: String..., in arguments: [String: String]) -> Int? {
        for key in keys {
            if let raw = arguments[key], let value = Int(raw) {
                return value
            }
        }
        return nil
    }

    func requiredIntArgument(_ key: String, in arguments: [String: String]) throws -> Int {
        if let raw = arguments[key], let value = Int(raw) {
            return value
        }
        throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(key) must be an integer."])
    }

    func doubleArgument(_ key: String, in arguments: [String: String]) -> Double? {
        arguments[key].flatMap(Double.init)
    }

    func boolArgument(_ key: String, in arguments: [String: String]) -> Bool {
        guard let raw = arguments[key]?.lowercased() else { return false }
        return ["1", "true", "yes", "on"].contains(raw)
    }

    func defaultBrowserScreenshotPath() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("cormac-browser-\(UUID().uuidString).png")
            .path
    }
}

private struct ACPPastConversationRow: View {
    let conversation: ACPAgentPastConversation
    let isSelected: Bool
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("Updated \(Self.formattedDate(conversation.updatedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                    }
                }

                Text(conversation.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlColor).opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(isSelected ? Color.accentColor.opacity(0.55) : Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
        )
    }

    private static func formattedDate(_ rawValue: String?) -> String {
        guard let rawValue,
              !rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return "Unknown"
        }

        if let date = parseDate(rawValue) {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        return rawValue
    }

    private static func parseDate(_ rawValue: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: rawValue) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: rawValue)
    }
}

@MainActor
private final class PlaceholderContent: WorkspaceEntryContent {
    let label: NSTextField
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    init(title: String, message: String) {
        label = NSTextField(labelWithString: message)
        label.alignment = .center
        label.textColor = .secondaryLabelColor
        label.frame = NSRect(x: 0, y: 0, width: 100, height: 40)
        self.title = title
    }

    private(set) var title: String

    var view: NSView { label }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        label.window?.makeFirstResponder(label)
    }

    func willClose() {}
}

private enum NewCardKind: CaseIterable {
    case terminal
    case editor
    case webView
    case image
    case fileList
    case gitDiff
    case codingAgent

    var title: String {
        switch self {
        case .terminal: return "Terminal"
        case .editor: return "Editor"
        case .webView: return "Web"
        case .image: return "Image / PDF"
        case .fileList: return "File List"
        case .gitDiff: return "Git Diff"
        case .codingAgent: return "Coding Agent"
        }
    }

    var symbolName: String {
        switch self {
        case .terminal: return "terminal"
        case .editor: return "doc.text"
        case .webView: return "globe"
        case .image: return "photo"
        case .fileList: return "folder"
        case .gitDiff: return "arrow.triangle.branch"
        case .codingAgent: return "sparkles"
        }
    }
}

private extension EntryKind {
    var shortcutOverviewTitle: String {
        switch self {
        case .terminal: return "Terminal Card"
        case .webView: return "Browser Card"
        case .image: return "Image / PDF Card"
        case .fileList: return "File List Card"
        case .editor: return "Editor Card"
        case .gitDiff: return "Git Diff Card"
        case .codingAgent: return "Coding Agent Card"
        }
    }
}

private extension ShortcutMenuSection {
    var shortcutOverviewTitle: String {
        switch self {
        case .app: return "App"
        case .file: return "File"
        case .edit: return "Edit"
        case .navigate: return "Navigation"
        case .split: return "Splits"
        case .view: return "View"
        case .window: return "Window"
        case .help: return "Help"
        case .card: return "Card"
        }
    }
}

@MainActor
private final class NewCardPickerView: CormacOverlayPanelView {
    static let contentWidth: CGFloat = 250
    static var contentHeight: CGFloat {
        58 + CGFloat(NewCardKind.allCases.count) * 44 + 12
    }

    var onSelect: ((NewCardKind) -> Void)?
    var onDismiss: (() -> Void)?

    private let titleLabel = NSTextField.cormacLabel("New Card", style: .titleSmall)
    private let positionLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)
    private let rowsStack = NSStackView()
    private var rowViews: [NewCardPickerRowView] = []
    private var selectedIndex = 0 {
        didSet { updateSelection() }
    }

    init(position: WorkspaceWindowController.InsertPosition) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight))
        setup(position: position)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        true
    }

    override func cancelOperation(_ sender: Any?) {
        onDismiss?()
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])

        if modifiers.isEmpty,
           let characters = event.charactersIgnoringModifiers,
           characters.count == 1,
           let character = characters.first,
           let digit = character.wholeNumberValue {
            let index = digit == 0 ? 9 : digit - 1
            if NewCardKind.allCases.indices.contains(index) {
                choose(index)
                return
            }
        }

        if modifiers == .control {
            switch event.keyCode {
            case 45: // N
                moveSelection(by: 1)
                return
            case 35: // P
                moveSelection(by: -1)
                return
            default:
                break
            }
        }

        switch event.keyCode {
        case 36, 76:
            choose(selectedIndex)
        case 125:
            moveSelection(by: 1)
        case 126:
            moveSelection(by: -1)
        case 53:
            onDismiss?()
        default:
            super.keyDown(with: event)
        }
    }

    private func setup(position: WorkspaceWindowController.InsertPosition) {
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        positionLabel.stringValue = position == .afterActive ? "After current card" : "At end"
        positionLabel.alignment = .right
        positionLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(positionLabel)

        rowsStack.orientation = .vertical
        rowsStack.spacing = 2
        rowsStack.alignment = .width
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)

        for (index, kind) in NewCardKind.allCases.enumerated() {
            let row = NewCardPickerRowView(number: index + 1, kind: kind)
            row.onClick = { [weak self] in
                self?.choose(index)
            }
            row.translatesAutoresizingMaskIntoConstraints = false
            rowsStack.addArrangedSubview(row)
            row.heightAnchor.constraint(equalToConstant: 42).isActive = true
            row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
            rowViews.append(row)
        }

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 14),

            positionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 12),
            positionLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            positionLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

            rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            rowsStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
        ])

        updateSelection()
    }

    private func moveSelection(by delta: Int) {
        selectedIndex = min(max(0, selectedIndex + delta), NewCardKind.allCases.count - 1)
    }

    private func choose(_ index: Int) {
        guard NewCardKind.allCases.indices.contains(index) else { return }
        selectedIndex = index
        onSelect?(NewCardKind.allCases[index])
    }

    private func updateSelection() {
        for (index, row) in rowViews.enumerated() {
            row.setSelected(index == selectedIndex)
        }
    }
}

@MainActor
private final class WorkspaceRootContentView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
private final class NewCardPickerRowView: NSView {
    var onClick: (() -> Void)?

    private let selectionView = NSView()
    private let numberLabel = NSTextField.cormacLabel("", style: .monospaceCaptionSemibold)
    private let iconView = NSImageView()
    private let titleLabel = NSTextField.cormacLabel("", style: .captionMedium)

    init(number: Int, kind: NewCardKind) {
        numberLabel.stringValue = "\(number)"
        titleLabel.stringValue = kind.title
        iconView.image = NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: kind.title)
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    func setSelected(_ selected: Bool) {
        selectionView.layer?.backgroundColor = selected
            ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.82).cgColor
            : NSColor.clear.cgColor
        numberLabel.textColor = selected ? .white : .secondaryLabelColor
        iconView.contentTintColor = selected ? .white : .secondaryLabelColor
        titleLabel.textColor = selected ? .white : .labelColor
    }

    private func setup() {
        wantsLayer = true

        selectionView.translatesAutoresizingMaskIntoConstraints = false
        selectionView.applyCormacLayer(cornerRadius: 6)
        addSubview(selectionView)

        numberLabel.alignment = .right
        numberLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(numberLabel)

        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            selectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            selectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            selectionView.topAnchor.constraint(equalTo: topAnchor),
            selectionView.bottomAnchor.constraint(equalTo: bottomAnchor),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: numberLabel.leadingAnchor, constant: -12),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            numberLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            numberLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            numberLabel.widthAnchor.constraint(equalToConstant: 22),
        ])
    }
}
