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
    private var windows: [NSWindow] = []
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenus()
        createWindow()
        installGhosttyActionObservers()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func createWindow(configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()) {
        let rect = NSRect(x: 0, y: 0, width: 1080, height: 720)
        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window = NSWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        window.title = "Cormac"
        window.isReleasedWhenClosed = false
        window.center()

        if runtime.isReady {
            let terminalView = GhosttySurfaceView(runtime: runtime, configuration: configuration)
            terminalView.autoresizingMask = [.width, .height]
            window.contentView = terminalView
            window.initialFirstResponder = terminalView
        } else {
            let label = NSTextField(labelWithString: runtime.lastError ?? "Ghostty failed to initialize.")
            label.alignment = .center
            label.textColor = .secondaryLabelColor
            label.frame = rect.insetBy(dx: 32, dy: 32)
            label.autoresizingMask = [.width, .height]
            window.contentView = label
        }

        window.makeKeyAndOrderFront(nil)
        windows.append(window)
    }

    private func configureMenus() {
        let mainMenu = NSMenu()
        NSApp.mainMenu = mainMenu

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(
            withTitle: "Quit Cormac",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)

        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Copy", action: #selector(GhosttySurfaceView.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(GhosttySurfaceView.paste(_:)), keyEquivalent: "v")
    }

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
                    self?.createWindow(configuration: configuration ?? GhosttySurfaceConfiguration())
                }
            }
        )

        let closeSurfaceHandler: @Sendable (Notification) -> Void = { notification in
            let surfaceView = notification.object as? GhosttySurfaceView
            MainActor.assumeIsolated {
                if let surfaceView {
                    surfaceView.window?.performClose(nil)
                } else {
                    NSApp.keyWindow?.performClose(nil)
                }
            }
        }

        observers.append(
            center.addObserver(
                forName: .ghosttyCloseWindow,
                object: nil,
                queue: .main,
                using: closeSurfaceHandler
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

        let unimplementedActionHandler: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated {
                NSSound.beep()
            }
        }

        observers.append(
            center.addObserver(
                forName: .ghosttyNewTab,
                object: nil,
                queue: .main,
                using: unimplementedActionHandler
            )
        )

        observers.append(
            center.addObserver(
                forName: .ghosttyNewSplit,
                object: nil,
                queue: .main,
                using: unimplementedActionHandler
            )
        )
    }
}
