import AppKit
import Foundation
import GridLinked

@main
enum CormacApp {
    static func main() {
        let options = CormacLaunchOptions.parse(CommandLine.arguments)
        let application = NSApplication.shared
        let delegate = AppDelegate(options: options)
        application.setActivationPolicy(.regular)
        application.delegate = delegate
        application.run()
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let runtime = GhosttyRuntime.shared
    private let shortcutManager = ShortcutManager()
    private let commandPalette = CommandPaletteController()
    private let workspaceSearch = WorkspaceSearchController()
    private let agentControlCenter = AgentControlCenterController()
    private let clipboardRing = ClipboardRingController()
    private let statePersistence: WorkspaceStatePersistence
    private let options: CormacLaunchOptions
    /// False when `--state` was supplied: we treat that file as a read-only
    /// fixture and never debounce-save back into it.
    private let shouldPersistState: Bool
    private var controllers: [ObjectIdentifier: WorkspaceWindowController] = [:]
    private var observers: [NSObjectProtocol] = []
    private var storeChangeTokens: [(WorkspaceStore, WorkspaceStore.ChangeToken)] = []
    private var eventMonitor: Any?
    /// Each `Go to Workspace N` menu item, indexed by N-1. Kept so the
    /// Navigate menu can hide the ones that point past the current
    /// workspace count when it's about to open.
    private var workspaceMenuItems: [NSMenuItem] = []

    init(options: CormacLaunchOptions) {
        self.options = options
        if let path = options.statePath {
            self.statePersistence = WorkspaceStatePersistence(fileURL: path)
            self.shouldPersistState = false
        } else {
            self.statePersistence = WorkspaceStatePersistence()
            self.shouldPersistState = true
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        SharedShortcutManagerAccessor.register(shortcutManager)
        shortcutManager.onChange = { [weak self] in
            self?.configureMenus()
        }
        configureMenus()
        installShortcutMonitor()
        installGhosttyActionObservers()
        installPreferencesObserver()
        installAgentAttentionHandling()
        openInitialWindow()
        NSApp.activate(ignoringOtherApps: true)
        startEagerSessionIndexing()
        if let outputPath = options.outputPath {
            if let overlay = options.screenshotOverlay {
                presentScreenshotOverlay(overlay)
            }
            scheduleScreenshotCapture(to: outputPath)
        }
    }

    private func installAgentAttentionHandling() {
        AgentAttentionCenter.shared.onActivate = { [weak self] event in
            self?.focusAgentAttentionEvent(event)
        }
        AgentAttentionCenter.shared.start()
    }

    private func focusAgentAttentionEvent(_ event: AgentAttentionEvent) {
        NSApp.activate(ignoringOtherApps: true)

        guard let workspaceRaw = event.workspaceID,
              let workspaceID = UUID(uuidString: workspaceRaw),
              let controller = controllers.values.first(where: { $0.containsWorkspace(workspaceID) }) else {
            activeController()?.window?.makeKeyAndOrderFront(nil)
            return
        }

        controller.window?.makeKeyAndOrderFront(nil)
        if let entryRaw = event.entryID,
           let entryID = UUID(uuidString: entryRaw) {
            if let paneRaw = event.paneID,
               let paneID = UUID(uuidString: paneRaw) {
                controller.focusPane(entryID: entryID, paneID: paneID, in: workspaceID)
            } else {
                controller.focusEntry(entryID, in: workspaceID)
            }
        }
    }

    private func presentScreenshotOverlay(_ overlay: CormacLaunchOptions.ScreenshotOverlay) {
        switch overlay {
        case .palette:
            showCommandPalette()
        case .search:
            showWorkspaceSearch()
        case .composer:
            activeController()?.showTerminalCommandComposerForScreenshot()
        case .minimap:
            activeController()?.toggleMinimap()
        case .workspaceMinimap:
            activeController()?.toggleWorkspaceMinimap()
        }
    }

    /// Give the window server and the Ghostty surfaces a beat to render
    /// before snapping. 1.5s is enough for steady-state text rendering on
    /// the terminals we spawn from a cold launch; bump if captures are
    /// blank. Terminates the app regardless of capture success so `--output`
    /// always behaves as a one-shot.
    private func scheduleScreenshotCapture(to url: URL) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                self?.captureAndExit(to: url)
            }
        }
    }

    private func captureAndExit(to url: URL) {
        if let window = NSApp.keyWindow ?? controllers.values.first?.window {
            do {
                try WindowScreenshot.capture(window, to: url)
            } catch {
                FileHandle.standardError.write(
                    Data("Cormac: screenshot failed: \(error)\n".utf8)
                )
            }
        } else {
            FileHandle.standardError.write(
                Data("Cormac: no window available to screenshot\n".utf8)
            )
        }
        NSApp.terminate(nil)
    }

    private func installPreferencesObserver() {
        observers.append(
            NotificationCenter.default.addObserver(
                forName: AppPreferences.didChange,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let key = notification.userInfo?[AppPreferences.changedKeyInfoKey] as? String else { return }
                MainActor.assumeIsolated {
                    self?.handlePreferenceChange(key: key)
                }
            }
        )
    }

    private func handlePreferenceChange(key: String) {
        switch key {
        case AppPreferences.Key.terminalFontSize.rawValue:
            let size = AppPreferences.shared.terminalFontSize
            for controller in controllers.values {
                controller.applyTerminalFontSize(size)
            }
        case AppPreferences.Key.cliAgentNotificationHooksEnabled.rawValue:
            AgentHookBridge.shared.handleEnabledPreferenceChange()
        case AppPreferences.Key.cliAgentNotificationHooksAutoInstall.rawValue:
            AgentHookBridge.shared.handleAutoInstallPreferenceChange()
        default:
            break
        }
    }

    /// Kick off a global GridLinked scan at launch so the first ⌘F is near
    /// instant. The scan walks every provider in order and publishes
    /// progress to `IndexingStatus`, which the workspace window renders as
    /// a spinning indicator in the bottom-right. The parsed results seed
    /// `WorkspaceSessionCache.shared` and the disk cache is attached so
    /// any subsequent per-workspace ⌘F also reuses the warm entries.
    private func startEagerSessionIndexing() {
        let diskCache = SessionDiskCache(fileURL: SessionDiskCache.defaultFileURL())
        WorkspaceSessionCache.shared.attach(diskCache: diskCache)
        IndexingStatus.shared.begin("Indexing sessions…")

        Task.detached(priority: .utility) {
            await diskCache.load()
            var all: [Conversation] = []
            for provider in Provider.allCases {
                let label = Self.providerLabel(provider)
                await MainActor.run {
                    IndexingStatus.shared.update("Indexing \(label) sessions…")
                }
                let found = GridLinked.sessions(
                    forWorkspace: nil,
                    providers: [provider],
                    cache: diskCache
                )
                all.append(contentsOf: found)
            }
            // Prune any cache entries whose source file disappeared since
            // the last run. Every returned `Conversation` carries the
            // canonicalized `sourcePath` we keyed the cache by, so we can
            // rebuild the valid-path set directly from the scan results.
            let valid: Set<String> = Set(all.map { SessionDiskCache.key(for: $0.sourcePath) })
            await diskCache.prune(validPaths: valid)
            await diskCache.persist()
            await MainActor.run {
                WorkspaceSessionCache.shared.seedGlobalResult(all)
                IndexingStatus.shared.finish()
            }
        }
    }

    nonisolated private static func providerLabel(_ provider: Provider) -> String {
        switch provider {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .piAgent: return "Pi"
        case .openCode: return "OpenCode"
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Harvest scrollback from every live terminal pane before we snapshot
        // the store. Only done on terminate so that mid-session saves never
        // overwrite meaningful history with a freshly-restored empty buffer.
        for controller in controllers.values {
            controller.captureAllPaneHistories()
        }
        // Flush any outstanding debounced save so the final mutation lands
        // on disk before we exit.
        if let store = storeChangeTokens.first?.0 {
            statePersistence.flush(store.snapshot())
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    private func openInitialWindow(configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()) {
        let store: WorkspaceStore
        if let snapshot = statePersistence.load(), !snapshot.workspaces.isEmpty {
            store = WorkspaceStore(
                workspaces: snapshot.workspaces,
                activeWorkspaceID: snapshot.activeWorkspaceID
            )
        } else {
            var workspace = Workspace.withOneTerminal(
                rootFolder: configuration.workingDirectory.map { URL(fileURLWithPath: $0) },
                accentColor: .preset(0)
            )
            workspace.quickTerminal.height = AppPreferences.shared.quickTerminalDefaultHeight
            store = WorkspaceStore(workspaces: [workspace], activeWorkspaceID: workspace.id)
        }
        if shouldPersistState {
            attachPersistence(to: store)
        }
        presentController(for: store)
    }

    /// Subscribe to store mutations so each change triggers a debounced
    /// write. Tokens are retained for the life of the store (currently the
    /// process, since there's only one store per app run).
    private func attachPersistence(to store: WorkspaceStore) {
        let token = store.addObserver { [weak self] store in
            self?.statePersistence.scheduleSave(store.snapshot())
        }
        storeChangeTokens.append((store, token))
    }

    private func presentController(for store: WorkspaceStore) {
        let controller = WorkspaceWindowController(
            runtime: runtime,
            store: store
        )

        if let window = controller.window {
            let key = ObjectIdentifier(window)
            controllers[key] = controller
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        _ = self?.controllers.removeValue(forKey: key)
                    }
                }
            )
        }

        controller.showWindow()
    }

    private func activeController() -> WorkspaceWindowController? {
        if let keyWindow = NSApp.keyWindow,
           let controller = controllers[ObjectIdentifier(keyWindow)] {
            return controller
        }
        return controllers.values.first
    }

    // MARK: - Menus

    private func configureMenus() {
        let mainMenu = NSMenu()
        NSApp.mainMenu = mainMenu

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(shortcutManager.menuItem(
            for: .openSettings,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Cormac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

        fileMenu.addItem(shortcutManager.menuItem(
            for: .newWorkspace,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(.separator())

        fileMenu.addItem(shortcutManager.menuItem(
            for: .newEntryAfterActive,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .newEntryAtEnd,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .openWebViewEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .openImageEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .openFileListEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .openGitDiffEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .openCodingAgentEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(.separator())

        fileMenu.addItem(shortcutManager.menuItem(
            for: .closeActiveEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .closeActiveWorkspace,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(.separator())

        fileMenu.addItem(shortcutManager.menuItem(
            for: .openRecentFolders,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        fileMenu.addItem(shortcutManager.menuItem(
            for: .resetState,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Copy", action: #selector(GhosttySurfaceView.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(GhosttySurfaceView.paste(_:)), keyEquivalent: "v")

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu
        viewMenu.addItem(shortcutManager.menuItem(
            for: .toggleQuickTerminal,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .toggleCommandPalette,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .toggleWorkspaceSearch,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .composeTerminalCommand,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .toggleMinimap,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .toggleWorkspaceMinimap,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .toggleMaximizeActiveEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(.separator())

        viewMenu.addItem(shortcutManager.menuItem(
            for: .openAgentControlCenter,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .openClipboardRing,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .markScrollbackPosition,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .nextScrollbackBookmark,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        viewMenu.addItem(shortcutManager.menuItem(
            for: .previousScrollbackBookmark,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        let navigateMenuItem = NSMenuItem()
        mainMenu.addItem(navigateMenuItem)
        let navigateMenu = NSMenu(title: "Navigate")
        navigateMenuItem.submenu = navigateMenu

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .focusNextEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .focusPreviousEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(.separator())

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .moveActiveEntryRight,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .moveActiveEntryLeft,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(.separator())

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .focusNextPane,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .focusPreviousPane,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(.separator())

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .splitPaneVertical,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .splitPaneHorizontal,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .closeActivePane,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(.separator())

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .activateNextWorkspace,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(shortcutManager.menuItem(
            for: .activatePreviousWorkspace,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        navigateMenu.addItem(.separator())

        workspaceMenuItems.removeAll()
        for command in [
            ShortcutCommand.activateWorkspace1,
            .activateWorkspace2,
            .activateWorkspace3,
            .activateWorkspace4,
            .activateWorkspace5,
            .activateWorkspace6,
            .activateWorkspace7,
            .activateWorkspace8,
            .activateWorkspace9,
        ] {
            let item = shortcutManager.menuItem(
                for: command,
                target: self,
                action: #selector(handleShortcutMenuItem(_:))
            )
            workspaceMenuItems.append(item)
            navigateMenu.addItem(item)
        }
        navigateMenu.delegate = self
    }

    // MARK: - NSMenuDelegate

    /// Hide `Go to Workspace N` items that point past the current workspace
    /// count right before the Navigate menu opens. We still keep all nine
    /// `NSMenuItem`s registered so their `⌘1..⌘9` key equivalents stay
    /// bound (validation in `validateMenuItem` below grey-disables them).
    func menuNeedsUpdate(_ menu: NSMenu) {
        let count = activeController()?.workspaceCount ?? 0
        for (index, item) in workspaceMenuItems.enumerated() {
            item.isHidden = index >= count
        }
    }

    private func installShortcutMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let command = self.shortcutManager.command(for: event) else {
                return event
            }

            MainActor.assumeIsolated {
                self.performShortcut(command)
            }
            return nil
        }
    }

    @objc private func handleShortcutMenuItem(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let command = ShortcutCommand(rawValue: rawValue) else {
            return
        }
        performShortcut(command)
    }

    /// `Go to Workspace N` items are always present in the main menu (they
    /// bind a fixed ⌘1..⌘9 shortcut each), but N may exceed the current
    /// workspace count. Grey them out so users don't think ⌘5 is hot.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let rawValue = menuItem.representedObject as? String,
              let command = ShortcutCommand(rawValue: rawValue) else {
            return true
        }
        if let index = workspaceShortcutIndex(command) {
            let count = activeController()?.workspaceCount ?? 0
            return index < count
        }
        return true
    }

    private func workspaceShortcutIndex(_ command: ShortcutCommand) -> Int? {
        switch command {
        case .activateWorkspace1: return 0
        case .activateWorkspace2: return 1
        case .activateWorkspace3: return 2
        case .activateWorkspace4: return 3
        case .activateWorkspace5: return 4
        case .activateWorkspace6: return 5
        case .activateWorkspace7: return 6
        case .activateWorkspace8: return 7
        case .activateWorkspace9: return 8
        default: return nil
        }
    }

    private func showCommandPalette() {
        let router = CommandRouter(
            shortcutManager: shortcutManager,
            controller: activeController(),
            dispatch: { [weak self] command in
                MainActor.assumeIsolated {
                    self?.performShortcut(command)
                }
            }
        )
        commandPalette.show(router: router, in: activeController()?.overlayHost)
    }

    /// ⌘R: reuses the command palette, pre-filtered to the recent-folders
    /// section so typing narrows among directories only. Picking a row sets
    /// it as the active workspace's root folder.
    private func showRecentFolderPicker() {
        let router = CommandRouter(
            shortcutManager: shortcutManager,
            controller: activeController(),
            dispatch: { [weak self] command in
                MainActor.assumeIsolated {
                    self?.performShortcut(command)
                }
            }
        )
        commandPalette.show(
            router: router,
            in: activeController()?.overlayHost,
            restrictTo: .recent,
            placeholder: "Open recent folder…"
        )
    }

    private func showAgentControlCenter() {
        guard let controller = activeController() else { return }
        agentControlCenter.show(in: controller.overlayHost) { [weak self] event in
            self?.focusAgentAttentionEvent(event)
        }
    }

    private func showClipboardRing() {
        guard let controller = activeController() else { return }
        clipboardRing.show(in: controller.overlayHost) { [weak controller] entry in
            // Push the chosen text to the system pasteboard so the
            // surface's existing paste path can pick it up cleanly.
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(entry.text, forType: .string)
            controller?.pasteIntoActivePane(entry.text)
        }
    }

    private func showWorkspaceSearch() {
        let controller = activeController()
        workspaceSearch.show(
            workspace: controller?.workspace,
            in: controller?.overlayHost,
            terminalSnapshotProvider: { [weak controller] scope in
                guard let controller else { return [] }
                switch scope {
                case .thisCard:
                    return controller.snapshotActiveCard().map { [$0] } ?? []
                case .thisWorkspace:
                    return controller.snapshotActiveWorkspaceTerminals()
                case .allWorkspaces:
                    return controller.snapshotAllWorkspaceTerminals()
                }
            },
            webViewSnapshotProvider: { [weak controller] scope in
                guard let controller else { return [] }
                switch scope {
                case .thisCard:
                    return await controller.snapshotActiveCardWebView().map { [$0] } ?? []
                case .thisWorkspace:
                    return await controller.snapshotActiveWorkspaceWebViews()
                case .allWorkspaces:
                    return await controller.snapshotAllWorkspaceWebViews()
                }
            },
            onActivateTerminal: { [weak controller] workspaceID, entryID, paneID in
                controller?.focusPane(entryID: entryID, paneID: paneID, in: workspaceID)
            },
            onActivateWebView: { [weak controller] workspaceID, entryID, paneID, query in
                controller?.focusWebView(entryID: entryID, paneID: paneID, in: workspaceID, query: query)
            },
            workspaceTitleLookup: { [weak controller] workspaceID in
                controller?.workspaceTitle(for: workspaceID)
            },
            onResumeSession: { [weak controller] conversation in
                controller?.resumeAgentSession(conversation)
            }
        )
    }

    private func performShortcut(_ command: ShortcutCommand) {
        switch command {
        case .newWorkspace:
            activeController()?.newWorkspace(nil)
        case .newEntryAfterActive:
            activeController()?.newEntryAfterActive(nil)
        case .newEntryAtEnd:
            activeController()?.newEntryAtEnd(nil)
        case .closeActiveWorkspace:
            activeController()?.closeActiveWorkspace(nil)
        case .closeActiveEntry:
            activeController()?.closeActiveEntry(nil)
        case .activateNextWorkspace:
            activeController()?.nextWorkspace(nil)
        case .activatePreviousWorkspace:
            activeController()?.previousWorkspace(nil)
        case .activateWorkspace1:
            activeController()?.activateWorkspace(at: 0)
        case .activateWorkspace2:
            activeController()?.activateWorkspace(at: 1)
        case .activateWorkspace3:
            activeController()?.activateWorkspace(at: 2)
        case .activateWorkspace4:
            activeController()?.activateWorkspace(at: 3)
        case .activateWorkspace5:
            activeController()?.activateWorkspace(at: 4)
        case .activateWorkspace6:
            activeController()?.activateWorkspace(at: 5)
        case .activateWorkspace7:
            activeController()?.activateWorkspace(at: 6)
        case .activateWorkspace8:
            activeController()?.activateWorkspace(at: 7)
        case .activateWorkspace9:
            activeController()?.activateWorkspace(at: 8)
        case .focusNextEntry:
            activeController()?.focusNextEntry(nil)
        case .focusPreviousEntry:
            activeController()?.focusPreviousEntry(nil)
        case .moveActiveEntryRight:
            activeController()?.moveActiveEntryRight(nil)
        case .moveActiveEntryLeft:
            activeController()?.moveActiveEntryLeft(nil)
        case .splitPaneVertical:
            activeController()?.splitActivePaneVertical(nil)
        case .splitPaneHorizontal:
            activeController()?.splitActivePaneHorizontal(nil)
        case .closeActivePane:
            activeController()?.closeActivePane(nil)
        case .focusNextPane:
            activeController()?.focusNextPane(nil)
        case .focusPreviousPane:
            activeController()?.focusPreviousPane(nil)
        case .openWebViewEntry:
            activeController()?.openWebViewEntry(nil)
        case .openImageEntry:
            activeController()?.openImageEntry(nil)
        case .openFileListEntry:
            activeController()?.openFileListEntry(nil)
        case .openGitDiffEntry:
            activeController()?.openGitDiffEntry(nil)
        case .openCodingAgentEntry:
            activeController()?.openCodingAgentEntry(nil)
        case .toggleQuickTerminal:
            activeController()?.toggleQuickTerminal(nil)
        case .toggleCommandPalette:
            showCommandPalette()
        case .toggleWorkspaceSearch:
            showWorkspaceSearch()
        case .composeTerminalCommand:
            activeController()?.showTerminalCommandComposer()
        case .toggleMinimap:
            activeController()?.toggleMinimap()
        case .toggleWorkspaceMinimap:
            activeController()?.toggleWorkspaceMinimap()
        case .toggleMaximizeActiveEntry:
            activeController()?.toggleMaximizeActiveEntry()
        case .openAgentControlCenter:
            showAgentControlCenter()
        case .openClipboardRing:
            showClipboardRing()
        case .markScrollbackPosition:
            activeController()?.markScrollbackPosition()
        case .nextScrollbackBookmark:
            activeController()?.stepScrollbackBookmark(by: 1)
        case .previousScrollbackBookmark:
            activeController()?.stepScrollbackBookmark(by: -1)
        case .resetState:
            activeController()?.resetState(nil)
        case .openRecentFolders:
            showRecentFolderPicker()
        case .openSettings:
            SettingsWindowController.shared.toggle()
        }
    }

    // MARK: - Ghostty notifications

    private func installGhosttyActionObservers() {
        let center = NotificationCenter.default

        observers.append(
            center.addObserver(
                forName: .ghosttyNewWindow,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let configuration = notification.userInfo?[GhosttyNotificationUserInfoKey.surfaceConfiguration] as? GhosttySurfaceConfiguration
                MainActor.assumeIsolated {
                    self?.openInitialWindow(configuration: configuration ?? GhosttySurfaceConfiguration())
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: .ghosttyNewTab,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let configuration = notification.userInfo?[GhosttyNotificationUserInfoKey.surfaceConfiguration] as? GhosttySurfaceConfiguration
                MainActor.assumeIsolated {
                    self?.activeController()?.insertNewTerminalEntry(
                        position: .afterActive,
                        inheritedConfiguration: configuration
                    )
                }
            }
        )

        let closeSurfaceHandler: @Sendable (Notification) -> Void = { notification in
            let surfaceView = notification.object as? GhosttySurfaceView
            MainActor.assumeIsolated {
                guard let surfaceView else {
                    NSApp.keyWindow?.performClose(nil)
                    return
                }
                // Map surface back to owning entry: walk up the view hierarchy
                // until we hit an EntryContainerView or QuickTerminalPanel.
                var view: NSView? = surfaceView
                while let current = view {
                    if let container = current as? EntryContainerView {
                        let controller = surfaceView.window?.windowController as? WorkspaceWindowController
                        if let workspaceID = controller?.workspace?.id {
                            controller?.closeEntry(container.entryIdentifier, in: workspaceID)
                        }
                        return
                    }
                    if current is QuickTerminalPanel {
                        let controller = surfaceView.window?.windowController as? WorkspaceWindowController
                        controller?.closeQuickTerminal()
                        return
                    }
                    view = current.superview
                }
                surfaceView.window?.performClose(nil)
            }
        }

        let closeWindowHandler: @Sendable (Notification) -> Void = { notification in
            let surfaceView = notification.object as? GhosttySurfaceView
            MainActor.assumeIsolated {
                surfaceView?.window?.performClose(nil)
                    ?? NSApp.keyWindow?.performClose(nil)
            }
        }

        observers.append(
            center.addObserver(
                forName: .ghosttyCloseWindow,
                object: nil,
                queue: .main,
                using: closeWindowHandler
            )
        )

        observers.append(
            center.addObserver(
                forName: .ghosttyCloseTab,
                object: nil,
                queue: .main,
                using: closeSurfaceHandler
            )
        )

        observers.append(
            center.addObserver(
                forName: .ghosttyCloseSurface,
                object: nil,
                queue: .main,
                using: closeSurfaceHandler
            )
        )

        observers.append(
            center.addObserver(
                forName: .ghosttyNewSplit,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.activeController()?.splitActivePaneVertical(nil)
                }
            }
        )
    }
}
