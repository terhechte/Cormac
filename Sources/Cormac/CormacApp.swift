import AppKit
import CormacDesignSystem
import CormacWorkspaceUI
import Foundation
import GridLinked

@main
enum CormacApp {
    static func main() {
        let options = CormacLaunchOptions.parse(CommandLine.arguments)
        installBundledDefaultTheme()
        let application = NSApplication.shared
        let delegate = AppDelegate(options: options)
        application.setActivationPolicy(.regular)
        application.delegate = delegate
        application.run()
    }

    private static func installBundledDefaultTheme() {
        guard let url = bundledDefaultThemeURL(),
              let data = try? Data(contentsOf: url),
              let document = try? CormacThemeFile.decode(from: data, fallbackName: "Default") else {
            return
        }
        CormacThemeManager.shared.setDefaultTheme(document.theme)
    }

    private static func bundledDefaultThemeURL() -> URL? {
        for bundle in bundledThemeBundles() {
            if let url = bundle.url(forResource: "default", withExtension: "json", subdirectory: "Themes")
                ?? bundle.url(forResource: "default", withExtension: "json") {
                return url
            }
        }
        return nil
    }

    private static func bundledThemeBundles() -> [Bundle] {
        var bundles: [Bundle] = [Bundle.main]
#if SWIFT_PACKAGE
        bundles.append(Bundle.module)
#endif
        return bundles
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let runtime = GhosttyRuntime.shared
    private let shortcutManager = ShortcutManager()
    private let commandPalette = CommandPaletteController()
    private let workspaceSearch = WorkspaceSearchController()
    private let fileSearch = FileSearchController()
    private let agentControlCenter = AgentControlCenterController()
    private let clipboardRing = ClipboardRingController()
    private let onboardingWizard = OnboardingWizardController()
    private lazy var remoteActionController = RemoteActionController(
        appActions: RemoteActionController.AppActions(
            controller: { [weak self] request in
                self?.controller(for: request)
            },
            performShortcut: { [weak self] command in
                self?.performShortcut(command)
            },
            showCommandPalette: { [weak self] in
                self?.showCommandPalette()
            },
            showRecentFolderPicker: { [weak self] in
                self?.showRecentFolderPicker()
            },
            showWorkspaceSearch: { [weak self] in
                self?.showWorkspaceSearch()
            },
            showFileSearch: { [weak self] in
                self?.showFileSearch()
            },
            showAgentControlCenter: { [weak self] in
                self?.showAgentControlCenter()
            },
            showClipboardRing: { [weak self] in
                self?.showClipboardRing()
            },
            focusAgentAttentionEvent: { [weak self] event in
                self?.focusAgentAttentionEvent(event)
            },
            quit: {
                NSApp.terminate(nil)
            }
        )
    )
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
    private var cardMenu: NSMenu?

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
        AgentAttentionCenter.shared.onControlRequest = { [weak self] request in
            await self?.handleControlRequest(request) ?? .failure("No Cormac window is available.")
        }
        AgentAttentionCenter.shared.start()
    }

    private func handleControlRequest(_ request: CormacControlRequest) async -> CormacControlResponse {
        switch request.kind {
        case "action":
            return await remoteActionController.handle(request)
        case "browser":
            guard let controller = controller(for: request) else {
                return .failure("No Cormac window is available.")
            }
            return await controller.handleBrowserControlRequest(request)
        case "editor":
            guard let controller = controller(for: request) else {
                return .failure("No Cormac window is available.")
            }
            return await controller.handleEditorControlRequest(request)
        default:
            return .failure("Unsupported Cormac control kind: \(request.kind).")
        }
    }

    private func controller(for request: CormacControlRequest) -> WorkspaceWindowController? {
        if let workspaceRaw = request.workspaceID,
           let workspaceID = UUID(uuidString: workspaceRaw),
           let controller = controllers.values.first(where: { $0.containsWorkspace(workspaceID) }) {
            return controller
        }
        return activeController()
    }

    private func focusAgentAttentionEvent(_ event: AgentAttentionEvent) {
        guard let workspaceRaw = event.workspaceID,
              let workspaceID = UUID(uuidString: workspaceRaw),
              let controller = controllers.values.first(where: { $0.containsWorkspace(workspaceID) }) else {
            activateCormacWindow(activeController()?.window)
            return
        }

        activateCormacWindow(controller.window)
        if let entryRaw = event.entryID,
           let entryID = UUID(uuidString: entryRaw) {
            if let paneRaw = event.paneID,
               let paneID = UUID(uuidString: paneRaw) {
                controller.focusPane(entryID: entryID, paneID: paneID, in: workspaceID)
            } else {
                controller.focusEntry(entryID, in: workspaceID)
            }
        }
        activateCormacWindow(controller.window)
    }

    private func activateCormacWindow(_ window: NSWindow?) {
        activateRunningApplication()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            self.activateRunningApplication()
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        }
    }

    private func activateRunningApplication() {
        if #available(macOS 14.0, *) {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
        } else {
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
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
        case .gitReview:
            activeController()?.toggleGitReviewScreen(nil)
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
        case AppPreferences.Key.agentBrowserSkillAutoInstall.rawValue:
            CormacControlBridge.shared.handleToolSkillPreferenceChange()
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
                let found = await GridLinked.sessionsAsync(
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

    /// Give process-owning content (ACP agents) a chance to shut down cleanly
    /// before we exit. `applicationWillTerminate` runs too late and can't await
    /// async work, so we defer termination with `.terminateLater`, run the
    /// shutdown on the main run loop (which keeps spinning), and reply once it
    /// finishes or a short timeout elapses. An abrupt kill can interrupt an
    /// agent mid-write to its shared credential store, logging the user out.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let contents = controllers.values.flatMap { $0.allPaneContents() }
        guard !contents.isEmpty else { return .terminateNow }

        Task { @MainActor in
            var replied = false
            func replyOnce() {
                guard !replied else { return }
                replied = true
                sender.reply(toApplicationShouldTerminate: true)
            }
            // Watchdog: never let a stuck agent block quitting. Each
            // gracefulShutdown() is itself bounded (SIGTERM then SIGKILL), but
            // this is a defensive ceiling on the whole sweep.
            let watchdog = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                replyOnce()
            }
            for content in contents {
                await content.gracefulShutdown()
            }
            watchdog.cancel()
            replyOnce()
        }
        return .terminateLater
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
        presentOnboardingIfNeeded(attachedTo: controller)
    }

    private func presentOnboardingIfNeeded(attachedTo controller: WorkspaceWindowController) {
        guard options.outputPath == nil,
              options.screenshotOverlay == nil,
              !AppPreferences.shared.onboardingCompleted else {
            return
        }

        DispatchQueue.main.async { [weak self, weak controller] in
            MainActor.assumeIsolated {
                self?.onboardingWizard.present(attachedTo: controller?.window)
            }
        }
    }

    private func activeController() -> WorkspaceWindowController? {
        if let keyWindow = NSApp.keyWindow,
           let controller = controllers[ObjectIdentifier(keyWindow)] {
            return controller
        }
        return controllers.values.first
    }

    // MARK: - Menus

    /// Build the main menu by walking `ShortcutCommand.allCases` grouped
    /// by `menuPlacement`. Adding a new command places it in the right
    /// menu automatically — no second edit to `configureMenus` needed.
    /// Edit / Window / Help include a small amount of AppKit-standard
    /// scaffolding, but app-specific actions still come from
    /// `ShortcutCommand.menuPlacement`.
    private func configureMenus() {
        let mainMenu = NSMenu()
        NSApp.mainMenu = mainMenu

        // Group every command by its placement.menu, sorted by order.
        var grouped: [ShortcutMenuPlacement.Menu: [(ShortcutCommand, ShortcutMenuPlacement)]] = [:]
        for command in ShortcutCommand.allCases {
            guard let placement = command.menuPlacement else { continue }
            grouped[placement.menu, default: []].append((command, placement))
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.1.order < $1.1.order }
        }

        // Top-level menu items, in display order. Edit, Card, Window, and
        // Help are inserted below because they need standard/manual items
        // in addition to generated shortcut commands.
        let menuOrder: [(ShortcutMenuPlacement.Menu, String, NSMenu)] = [
            (.app, "", NSMenu()),
            (.file, "File", NSMenu(title: "File")),
            (.view, "View", NSMenu(title: "View")),
            (.navigate, "Navigate", NSMenu(title: "Navigate")),
        ]

        var navigateMenuRef: NSMenu?
        workspaceMenuItems.removeAll()

        for (menuKind, _, menu) in menuOrder {
            let menuItem = NSMenuItem()
            menuItem.submenu = menu
            mainMenu.addItem(menuItem)

            let entries = grouped[menuKind] ?? []
            populate(menu: menu, with: entries)

            if menuKind == .navigate {
                navigateMenuRef = menu
            }
        }

        // App menu finishing touches: Quit lives below the placed items.
        if let appMenu = mainMenu.items.first?.submenu {
            appMenu.addItem(.separator())
            appMenu.addItem(withTitle: "Quit Cormac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }

        // Edit menu: Copy/Paste forward to Ghostty surfaces, while
        // search/history actions come from ShortcutCommand.
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Copy", action: #selector(GhosttySurfaceView.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(GhosttySurfaceView.paste(_:)), keyEquivalent: "v")
        let editEntries = grouped[.edit] ?? []
        if !editEntries.isEmpty {
            editMenu.addItem(.separator())
            populate(menu: editMenu, with: editEntries)
        }
        // mainMenu order so far: [App, File, View, Navigate].
        // Insert Edit at index 2 (between File and View); Card is inserted
        // below before Navigate, followed by the standard Window/Help menus.
        mainMenu.insertItem(editMenuItem, at: 2)

        let cardMenuItem = NSMenuItem()
        let cardMenu = NSMenu(title: "Card")
        cardMenuItem.submenu = cardMenu
        // After inserting Edit, index 4 places Card between View and Navigate.
        mainMenu.insertItem(cardMenuItem, at: 4)
        cardMenu.delegate = self
        self.cardMenu = cardMenu

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu
        let windowEntries = grouped[.window] ?? []
        populate(menu: windowMenu, with: windowEntries)
        if !windowEntries.isEmpty {
            windowMenu.addItem(.separator())
        }
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        helpMenuItem.submenu = helpMenu
        populate(menu: helpMenu, with: grouped[.help] ?? [])
        mainMenu.addItem(helpMenuItem)
        NSApp.helpMenu = helpMenu

        navigateMenuRef?.delegate = self
    }

    /// Insert one `NSMenuItem` per command in `entries`, with separators
    /// between adjacent entries whose `group` differs. `entries` must be
    /// pre-sorted by `order`.
    private func populate(menu: NSMenu, with entries: [(ShortcutCommand, ShortcutMenuPlacement)]) {
        var lastGroup: Int?
        for (command, placement) in entries {
            if let last = lastGroup, last != placement.group {
                menu.addItem(.separator())
            }
            let item = shortcutManager.menuItem(
                for: command,
                target: self,
                action: #selector(handleShortcutMenuItem(_:))
            )
            menu.addItem(item)
            // Track `Go to Workspace N` so menuNeedsUpdate can hide the
            // ones past the current workspace count.
            if command.workspaceShortcutIndex != nil {
                workspaceMenuItems.append(item)
            }
            lastGroup = placement.group
        }
    }

    // MARK: - NSMenuDelegate

    /// Hide `Go to Workspace N` items that point past the current workspace
    /// count right before the Navigate menu opens. We still keep all nine
    /// `NSMenuItem`s registered so their `⌘1..⌘9` key equivalents stay
    /// bound (validation in `validateMenuItem` below grey-disables them).
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === cardMenu {
            populateCardMenu(menu)
            return
        }

        let count = activeController()?.workspaceCount ?? 0
        for (index, item) in workspaceMenuItems.enumerated() {
            item.isHidden = index >= count
        }
    }

    private func populateCardMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let actions = activeController()?.cardMenuItems() ?? CardMenuActionItem.terminalActions(enabled: false)
        var lastGroup: Int?

        for action in actions {
            if let lastGroup, lastGroup != action.group {
                menu.addItem(.separator())
            }

            let item: NSMenuItem
            if action.action == .terminalCommandComposer {
                item = shortcutManager.menuItem(
                    for: .composeTerminalCommand,
                    target: self,
                    action: #selector(handleShortcutMenuItem(_:))
                )
            } else {
                let binding = cardMenuShortcutBinding(for: action.action)
                item = NSMenuItem(
                    title: action.action.title,
                    action: #selector(handleCardMenuItem(_:)),
                    keyEquivalent: binding?.keyEquivalent ?? ""
                )
                item.target = self
                item.keyEquivalentModifierMask = binding?.modifiers ?? []
                item.representedObject = action
            }
            item.isEnabled = action.isEnabled
            menu.addItem(item)
            lastGroup = action.group
        }

        if menu.items.isEmpty {
            let item = NSMenuItem(title: "No Card Actions", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === cardMenu else { return }
        // The Card menu is active-card specific and can display content-scoped
        // chords, so clear items after tracking to avoid stale key equivalents
        // intercepting events after the active card changes.
        menu.removeAllItems()
    }

    private func cardMenuShortcutBinding(for action: CardMenuAction) -> ShortcutBinding? {
        let binding: ShortcutBinding?
        switch action {
        case .copy:
            binding = ShortcutBinding(keyEquivalent: "c", modifiers: [.command])
        case .paste:
            binding = ShortcutBinding(keyEquivalent: "v", modifiers: [.command])
        case .editorSave:
            binding = ShortcutBinding(keyEquivalent: "s", modifiers: [.command])
        case .terminalCommandComposer:
            binding = shortcutManager.binding(for: .composeTerminalCommand)
        case .markScrollbackPosition:
            binding = shortcutManager.binding(for: .markScrollbackPosition)
        case .previousScrollbackBookmark:
            binding = shortcutManager.binding(for: .previousScrollbackBookmark)
        case .nextScrollbackBookmark:
            binding = shortcutManager.binding(for: .nextScrollbackBookmark)
        case .imageZoomIn:
            binding = shortcutManager.binding(for: .zoomImageIn)
        case .imageZoomOut:
            binding = shortcutManager.binding(for: .zoomImageOut)
        case .imageActualSize:
            binding = shortcutManager.binding(for: .zoomImageReset)
        case .webBack,
             .webForward,
             .webReload,
             .webFocusAddressBar,
             .fileListGoUp,
             .fileListOpenSelected,
             .fileListCopySelectedPaths,
             .fileListOpenTerminalHere,
             .fileListReload,
             .gitDiffRefresh,
             .gitDiffCopyPromptSummary,
             .gitDiffStageSelection,
             .gitDiffStashSelection,
             .gitDiffDiscardSelection,
             .gitDiffCommentSelection,
             .codingAgentFocusComposer:
            binding = nil
        }

        guard let binding, !binding.isUnbound else { return nil }
        return binding.menuBinding
    }

    private func installShortcutMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // `assumeIsolated` requires its return type be Sendable; NSEvent
            // isn't, so we use a Bool flag and decide what to return outside
            // the bridge.
            var consumed = false
            MainActor.assumeIsolated {
                if event.modifierFlags.intersection([.command]).contains(.command) {
                    self.activeController()?.cancelShortcutOverviewHold(suppressUntilRelease: true)
                }
                guard let command = self.shortcutManager.command(for: event) else { return }
                // Some commands are scoped to a specific content type —
                // e.g. image-zoom only applies when the active pane is an
                // ImageContent. Without this filter, ⌘= would steal
                // Ghostty's font-size shortcut on terminals.
                guard self.shouldDispatch(command) else { return }
                self.performShortcut(command)
                consumed = true
            }
            return consumed ? nil : event
        }
    }

    /// Whether the shortcut monitor should consume `command` right now.
    /// Returning false lets the originating event pass through to the
    /// normal responder chain.
    private func shouldDispatch(_ command: ShortcutCommand) -> Bool {
        guard command.isContentScoped else { return true }
        switch command {
        case .zoomImageIn, .zoomImageOut, .zoomImageReset:
            return activeController()?.activePaneContent() is ImageContent
        default:
            // Content-scoped command without a routing rule yet — fall
            // through. Add the case above when introducing the command.
            return true
        }
    }

    @objc private func handleShortcutMenuItem(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let command = ShortcutCommand(rawValue: rawValue) else {
            return
        }
        performShortcut(command)
    }

    @objc private func handleCardMenuItem(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? CardMenuActionItem else {
            return
        }
        activeController()?.performCardMenuAction(action.action)
    }

    /// Validates menu items registered against `ShortcutCommand`s.
    /// Two reasons we say "false" here:
    ///   1. `Go to Workspace N` items are always present so their `⌘N`
    ///      key equivalents stay bound, but N may exceed the current
    ///      workspace count.
    ///   2. Content-scoped commands (e.g. image zoom) should be greyed
    ///      out — and the matching key equivalent should fall through —
    ///      when the active pane isn't of the right kind.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if let action = menuItem.representedObject as? CardMenuActionItem {
            return action.isEnabled && activeController()?.canPerformCardMenuAction(action.action) == true
        }

        guard let rawValue = menuItem.representedObject as? String,
              let command = ShortcutCommand(rawValue: rawValue) else {
            return true
        }
        if let index = command.workspaceShortcutIndex {
            let count = activeController()?.workspaceCount ?? 0
            return index < count
        }
        switch command {
        case .composeTerminalCommand:
            return activeController()?.canPerformCardMenuAction(.terminalCommandComposer) == true
        case .zoomImageIn, .zoomImageOut, .zoomImageReset:
            return activeController()?.activePaneContent() is ImageContent
        default:
            return true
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

    private func showFileSearch() {
        guard let controller = activeController() else { return }
        fileSearch.show(
            rootURL: controller.fileSearchRootURL(),
            in: controller.overlayHost,
            onOpen: { [weak controller] request in
                controller?.openFileSearchResult(request)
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
        case .showShortcutOverview:
            activeController()?.showShortcutOverview()
        case .toggleWorkspaceSearch:
            showWorkspaceSearch()
        case .showFileSearch:
            showFileSearch()
        case .toggleFileNavigatorSidebar:
            activeController()?.toggleFileNavigatorSidebar(nil)
        case .showFileNavigatorFiles:
            activeController()?.showFileNavigatorFiles(nil)
        case .showFileNavigatorInteractions:
            activeController()?.showFileNavigatorInteractions(nil)
        case .toggleWorkNotesSidebar:
            activeController()?.toggleWorkNotesSidebar(nil)
        case .toggleGitReviewScreen:
            activeController()?.toggleGitReviewScreen(nil)
        case .toggleGitBranchReviewScreen:
            activeController()?.toggleGitBranchReviewScreen(nil)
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
        case .zoomImageIn:
            activeController()?.zoomActiveImage(.zoomIn)
        case .zoomImageOut:
            activeController()?.zoomActiveImage(.zoomOut)
        case .zoomImageReset:
            activeController()?.zoomActiveImage(.reset)
        case .resetState:
            activeController()?.resetState(nil)
        case .openRecentFolders:
            showRecentFolderPicker()
        case .openSettings:
            SettingsWindowController.shared.toggle()
#if DEBUG
        case .testNotification:
            scheduleTestNotification()
#endif
        }
    }

#if DEBUG
    private func scheduleTestNotification() {
        let controller = activeController()
        let workspace = controller?.workspace
        let entryID = controller?.activeEntryID()
        let paneID = workspace?.activePaneID
        let cwd = controller?.fileSearchRootURL()?.path
            ?? FileManager.default.currentDirectoryPath

        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
            AgentAttentionCenter.shared.submit(
                AgentAttentionEvent(
                    source: .terminal,
                    agent: "Cormac Debug",
                    eventName: "debug/test_notification",
                    kind: .question,
                    title: "Test Notification: Command Palette",
                    message: """
                    User: Add a debug-only command palette action named "Test Notification".

                    Codex: I wired it through the command router and scheduled it with a 3-second delay so you have time to switch apps.

                    User: The test notification is very empty. Can you give it more content? Something with messages and code and so on.

                    This notification was triggered at \(time).
                    """,
                    detail: """
                    This is a synthetic AgentAttentionEvent using Cormac's notification pipeline. It includes a conversation excerpt, a detail section, workspace context, a code-like command block, action buttons, and an optional reply field so the debug notification exercises the richer floating-window layout.
                    """,
                    workspaceID: workspace?.id.uuidString,
                    entryID: entryID?.uuidString,
                    paneID: paneID?.uuidString,
                    cwd: cwd,
                    toolName: "CommandPalette",
                    command: """
                    ```swift
                    AgentAttentionCenter.shared.submit(
                        AgentAttentionEvent(
                            source: .terminal,
                            agent: "Cormac Debug",
                            kind: .question,
                            title: "Test Notification: Command Palette",
                            message: conversationExcerpt,
                            detail: richDebugDetails,
                            command: swiftSnippet
                        ),
                        forceFloatingWindow: true
                    )
                    ```
                    """,
                    actions: [
                        AgentAttentionAction(id: "looks_good", label: "Looks Good", style: .primary),
                        AgentAttentionAction(id: "needs_more", label: "Needs More", style: .secondary),
                        AgentAttentionAction(id: "dismiss", label: "Dismiss", style: .destructive),
                    ],
                    allowsTextResponse: true,
                    textResponsePlaceholder: "Optional debug reply:"
                ),
                forceFloatingWindow: true
            )
        }
    }
#endif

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
            let processAlive = notification.userInfo?[GhosttyNotificationUserInfoKey.processAlive] as? Bool
            MainActor.assumeIsolated {
                guard let surfaceView else {
                    NSApp.keyWindow?.performClose(nil)
                    return
                }
                if let controller = surfaceView.window?.windowController as? WorkspaceWindowController,
                   controller.closeTerminalSurface(surfaceView, processAlive: processAlive) {
                    return
                }
                // Map surface back to owning entry: walk up the view hierarchy
                // until we hit an EntryContainerView or QuickTerminalPanel.
                // This is retained as a fallback for surfaces whose controller
                // cannot be resolved.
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
