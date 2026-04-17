@preconcurrency import AppKit
import Foundation
import GhosttyKit

private func ghosttyWakeupCallback(_ userdata: UnsafeMutableRawPointer?) {
    GhosttyRuntime.wakeup(userdata)
}

private func ghosttyActionCallback(
    _ app: ghostty_app_t?,
    _ target: ghostty_target_s,
    _ action: ghostty_action_s
) -> Bool {
    GhosttyRuntime.performAction(app, target: target, action: action)
}

private func ghosttyReadClipboardCallback(
    _ userdata: UnsafeMutableRawPointer?,
    _ location: ghostty_clipboard_e,
    _ state: UnsafeMutableRawPointer?
) -> Bool {
    GhosttyRuntime.readClipboard(userdata, location: location, state: state)
}

private func ghosttyConfirmReadClipboardCallback(
    _ userdata: UnsafeMutableRawPointer?,
    _ string: UnsafePointer<CChar>?,
    _ state: UnsafeMutableRawPointer?,
    _ request: ghostty_clipboard_request_e
) {
    GhosttyRuntime.confirmReadClipboard(userdata, string: string, state: state, request: request)
}

private func ghosttyWriteClipboardCallback(
    _ userdata: UnsafeMutableRawPointer?,
    _ location: ghostty_clipboard_e,
    _ content: UnsafePointer<ghostty_clipboard_content_s>?,
    _ len: Int,
    _ confirm: Bool
) {
    GhosttyRuntime.writeClipboard(
        userdata,
        location: location,
        content: content,
        len: len,
        confirm: confirm
    )
}

private func ghosttyCloseSurfaceCallback(_ userdata: UnsafeMutableRawPointer?, _ processAlive: Bool) {
    GhosttyRuntime.closeSurface(userdata, processAlive: processAlive)
}

@MainActor
final class GhosttyRuntime {
    static let shared = GhosttyRuntime()

    private static var didCallGhosttyInit = false

    private(set) var app: ghostty_app_t?
    private(set) var config: ghostty_config_t?
    private(set) var lastError: String?
    private weak var primarySurfaceView: GhosttySurfaceView?
    private var observers: [NSObjectProtocol] = []

    var isReady: Bool {
        app != nil
    }

    private init() {
        Self.bootstrap()
        initializeRuntime()
        installApplicationFocusObservers()
    }

    deinit {
        MainActor.assumeIsolated {
            observers.forEach(NotificationCenter.default.removeObserver)

            if let app {
                ghostty_app_free(app)
            }

            if let config {
                ghostty_config_free(config)
            }
        }
    }

    func attach(surfaceView: GhosttySurfaceView) {
        primarySurfaceView = surfaceView
    }

    func tick() {
        guard let app else { return }
        ghostty_app_tick(app)
    }

    private static func bootstrap() {
        guard !didCallGhosttyInit else { return }
        _ = ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv)
        didCallGhosttyInit = true
    }

    private func initializeRuntime() {
        guard let config = ghostty_config_new() else {
            lastError = "ghostty_config_new returned nil."
            return
        }

        self.config = config
        ghostty_config_finalize(config)

        var runtimeConfig = ghostty_runtime_config_s(
            userdata: Unmanaged.passUnretained(self).toOpaque(),
            supports_selection_clipboard: true,
            wakeup_cb: ghosttyWakeupCallback,
            action_cb: ghosttyActionCallback,
            read_clipboard_cb: ghosttyReadClipboardCallback,
            confirm_read_clipboard_cb: ghosttyConfirmReadClipboardCallback,
            write_clipboard_cb: ghosttyWriteClipboardCallback,
            close_surface_cb: ghosttyCloseSurfaceCallback
        )

        guard let app = ghostty_app_new(&runtimeConfig, config) else {
            lastError = "ghostty_app_new returned nil."
            return
        }

        self.app = app
        ghostty_app_set_focus(app, NSApp.isActive)
    }

    private func installApplicationFocusObservers() {
        let center = NotificationCenter.default

        observers.append(
            center.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let app = self?.app else { return }
                    ghostty_app_set_focus(app, true)
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let app = self?.app else { return }
                    ghostty_app_set_focus(app, false)
                }
            }
        )
    }

    private func surfaceView(for surface: ghostty_surface_t?) -> GhosttySurfaceView? {
        guard let surface,
              let userdata = ghostty_surface_userdata(surface) else {
            return nil
        }

        return Unmanaged<GhosttySurfaceView>.fromOpaque(userdata).takeUnretainedValue()
    }

    private func handle(action target: ghostty_target_s, action: ghostty_action_s) -> Bool {
        let resolvedSurfaceView: GhosttySurfaceView? = {
            switch target.tag {
            case GHOSTTY_TARGET_SURFACE:
                return self.surfaceView(for: target.target.surface)
            case GHOSTTY_TARGET_APP:
                return primarySurfaceView
            default:
                return primarySurfaceView
            }
        }()

        switch action.tag {
        case GHOSTTY_ACTION_SET_TITLE:
            let title = action.action.set_title.title.map { String(cString: $0) } ?? "Cormac"
            resolvedSurfaceView?.updateTitle(title)
            return true

        case GHOSTTY_ACTION_SET_TAB_TITLE:
            let title = action.action.set_tab_title.title.map { String(cString: $0) } ?? "Cormac"
            resolvedSurfaceView?.updateTitle(title)
            return true

        case GHOSTTY_ACTION_OPEN_URL:
            return openURL(action.action.open_url)

        case GHOSTTY_ACTION_CLOSE_WINDOW, GHOSTTY_ACTION_CLOSE_TAB:
            resolvedSurfaceView?.window?.performClose(nil)
            return true

        case GHOSTTY_ACTION_NEW_WINDOW, GHOSTTY_ACTION_NEW_TAB, GHOSTTY_ACTION_NEW_SPLIT:
            NSSound.beep()
            return true

        default:
            return true
        }
    }

    private func openURL(_ action: ghostty_action_open_url_s) -> Bool {
        guard let cString = action.url else { return false }
        let raw = String(cString: cString)

        if let url = URL(string: raw), url.scheme != nil {
            NSWorkspace.shared.open(url)
            return true
        }

        NSWorkspace.shared.open(URL(fileURLWithPath: NSString(string: raw).standardizingPath))
        return true
    }

    fileprivate nonisolated static func wakeup(_ userdata: UnsafeMutableRawPointer?) {
        guard let userdata else { return }
        let runtime = Unmanaged<GhosttyRuntime>.fromOpaque(userdata).takeUnretainedValue()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                runtime.tick()
            }
        }
    }

    fileprivate nonisolated static func performAction(
        _ app: ghostty_app_t?,
        target: ghostty_target_s,
        action: ghostty_action_s
    ) -> Bool {
        let runtime = app.flatMap(ghostty_app_userdata).map {
            Unmanaged<GhosttyRuntime>.fromOpaque($0).takeUnretainedValue()
        }

        guard let runtime else { return false }

        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                _ = runtime.handle(action: target, action: action)
            }
        }

        return true
    }

    fileprivate nonisolated static func readClipboard(
        _ userdata: UnsafeMutableRawPointer?,
        location: ghostty_clipboard_e,
        state: UnsafeMutableRawPointer?
    ) -> Bool {
        guard let userdata else { return false }
        let surfaceView = Unmanaged<GhosttySurfaceView>.fromOpaque(userdata).takeUnretainedValue()
        guard let surface = surfaceView.surface,
              let pasteboard = pasteboard(for: location),
              let content = pasteboard.string(forType: .string) else {
            return false
        }

        content.withCString { pointer in
            ghostty_surface_complete_clipboard_request(surface, pointer, state, false)
        }

        return true
    }

    fileprivate nonisolated static func confirmReadClipboard(
        _ userdata: UnsafeMutableRawPointer?,
        string _: UnsafePointer<CChar>?,
        state: UnsafeMutableRawPointer?,
        request _: ghostty_clipboard_request_e
    ) {
        _ = readClipboard(userdata, location: GHOSTTY_CLIPBOARD_STANDARD, state: state)
    }

    fileprivate nonisolated static func writeClipboard(
        _ userdata: UnsafeMutableRawPointer?,
        location: ghostty_clipboard_e,
        content: UnsafePointer<ghostty_clipboard_content_s>?,
        len: Int,
        confirm _: Bool
    ) {
        guard userdata != nil,
              let pasteboard = pasteboard(for: location),
              let content,
              len > 0 else {
            return
        }

        let items = UnsafeBufferPointer(start: content, count: len)
        let stringValue = items.first(where: {
            guard let mime = $0.mime else { return false }
            return String(cString: mime) == "text/plain"
        }).flatMap { item -> String? in
            guard let data = item.data else { return nil }
            return String(cString: data)
        }

        guard let stringValue else { return }

        pasteboard.clearContents()
        pasteboard.setString(stringValue, forType: .string)
    }

    fileprivate nonisolated static func closeSurface(_ userdata: UnsafeMutableRawPointer?, processAlive _: Bool) {
        guard let userdata else { return }
        let surfaceView = Unmanaged<GhosttySurfaceView>.fromOpaque(userdata).takeUnretainedValue()

        DispatchQueue.main.async {
            surfaceView.window?.performClose(nil)
        }
    }

    private nonisolated static var selectionPasteboard: NSPasteboard {
        NSPasteboard(name: .init("dev.terhechte.cormac.selection"))
    }

    private nonisolated static func pasteboard(for location: ghostty_clipboard_e) -> NSPasteboard? {
        switch location {
        case GHOSTTY_CLIPBOARD_STANDARD:
            return .general
        case GHOSTTY_CLIPBOARD_SELECTION:
            return selectionPasteboard
        default:
            return nil
        }
    }
}
