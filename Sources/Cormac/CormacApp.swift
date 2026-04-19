import AppKit
import Foundation

@main
enum CormacApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.regular)
        application.delegate = delegate
        application.run()
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let runtime = GhosttyRuntime.shared
    private let store = WorkspaceStore()
    private let shortcutManager = ShortcutManager()
    private var controllers: [Workspace.ID: WorkspaceWindowController] = [:]
    private var observers: [NSObjectProtocol] = []
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenus()
        installShortcutMonitor()
        installGhosttyActionObservers()
        openInitialWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        observers.forEach(NotificationCenter.default.removeObserver)
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    private func openInitialWindow(configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()) {
        let workspace = Workspace.withOneTerminal(
            rootFolder: configuration.workingDirectory.map { URL(fileURLWithPath: $0) }
        )
        store.addWorkspace(workspace)
        presentController(for: workspace)
    }

    private func presentController(for workspace: Workspace) {
        let controller = WorkspaceWindowController(
            runtime: runtime,
            store: store,
            workspaceID: workspace.id
        )
        controllers[workspace.id] = controller

        if let window = controller.window {
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.controllers.removeValue(forKey: workspace.id)
                        self?.store.removeWorkspace(workspace.id)
                    }
                }
            )
        }

        controller.showWindow()
    }

    private func activeController() -> WorkspaceWindowController? {
        if let key = NSApp.keyWindow, let controller = key.windowController as? WorkspaceWindowController {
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
        appMenu.addItem(withTitle: "Quit Cormac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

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

        fileMenu.addItem(.separator())

        fileMenu.addItem(shortcutManager.menuItem(
            for: .closeActiveEntry,
            target: self,
            action: #selector(handleShortcutMenuItem(_:))
        ))

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Copy", action: #selector(GhosttySurfaceView.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(GhosttySurfaceView.paste(_:)), keyEquivalent: "v")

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

    private func performShortcut(_ command: ShortcutCommand) {
        switch command {
        case .newEntryAfterActive:
            activeController()?.newEntryAfterActive(nil)
        case .newEntryAtEnd:
            activeController()?.newEntryAtEnd(nil)
        case .closeActiveEntry:
            activeController()?.closeActiveEntry(nil)
        case .focusNextEntry:
            activeController()?.focusNextEntry(nil)
        case .focusPreviousEntry:
            activeController()?.focusPreviousEntry(nil)
        case .moveActiveEntryRight:
            activeController()?.moveActiveEntryRight(nil)
        case .moveActiveEntryLeft:
            activeController()?.moveActiveEntryLeft(nil)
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

        let closeSurfaceHandler: @Sendable (Notification) -> Void = { [weak self] notification in
            let surfaceView = notification.object as? GhosttySurfaceView
            MainActor.assumeIsolated {
                guard let surfaceView else {
                    NSApp.keyWindow?.performClose(nil)
                    return
                }
                // Map surface back to owning entry: walk up the view hierarchy
                // until we hit an EntryContainerView.
                var view: NSView? = surfaceView
                while let current = view {
                    if let container = current as? EntryContainerView {
                        self?.activeController()?.closeEntry(container.entryIdentifier)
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
            ) { _ in
                MainActor.assumeIsolated {
                    NSSound.beep()
                }
            }
        )
    }
}
