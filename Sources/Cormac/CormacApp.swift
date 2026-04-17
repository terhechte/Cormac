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
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenus()
        createWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func createWindow() {
        let rect = NSRect(x: 0, y: 0, width: 1080, height: 720)
        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window = NSWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        window.title = "Cormac"
        window.isReleasedWhenClosed = false
        window.center()

        if runtime.isReady {
            let terminalView = GhosttySurfaceView(runtime: runtime)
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
        self.window = window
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
}
