@preconcurrency import AppKit
import Foundation
import GhosttyKit

extension Notification.Name {
    static let ghosttyNewWindow = Notification.Name("dev.terhechte.cormac.ghostty.newWindow")
    static let ghosttyNewTab = Notification.Name("dev.terhechte.cormac.ghostty.newTab")
    static let ghosttyNewSplit = Notification.Name("dev.terhechte.cormac.ghostty.newSplit")
    static let ghosttyCloseWindow = Notification.Name("dev.terhechte.cormac.ghostty.closeWindow")
    static let ghosttyCloseTab = Notification.Name("dev.terhechte.cormac.ghostty.closeTab")
    static let ghosttyCloseSurface = Notification.Name("dev.terhechte.cormac.ghostty.closeSurface")
}

enum GhosttyNotificationUserInfoKey {
    static let surfaceConfiguration = "dev.terhechte.cormac.ghostty.surfaceConfiguration"
    static let splitDirection = "dev.terhechte.cormac.ghostty.splitDirection"
    static let processAlive = "dev.terhechte.cormac.ghostty.processAlive"
}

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

struct GhosttySurfaceConfiguration {
    var fontSize: Float32?
    var workingDirectory: String? = FileManager.default.currentDirectoryPath
    var command: String?
    var environmentVariables: [String: String] = [:]
    var initialInput: String?
    var waitAfterCommand = false
    var context: ghostty_surface_context_e = GHOSTTY_SURFACE_CONTEXT_WINDOW

    init() {
        // Seed the env with Ghostty's shell-integration knobs so new panes
        // get `GHOSTTY_RESOURCES_DIR`, `GHOSTTY_SHELL_FEATURES=title,cursor`,
        // and the appropriate per-shell injection (zsh → `ZDOTDIR`, bash
        // → `ENV`/`GHOSTTY_BASH_INJECT`, fish → `XDG_DATA_DIRS`). The
        // shell then emits OSC-2 title updates for each running command,
        // and those flow into our entry/pane titles and the minimap.
        // See `CormacShellIntegration` for the per-shell details.
        environmentVariables = CormacShellIntegration.shared.environmentVariables
        environmentVariables.merge(AgentHookBridge.shared.environmentVariables) { _, new in new }
        // Bash needs to be launched with `--posix` for our `ENV`
        // injection to take effect — `CormacShellIntegration` returns
        // the full command (absolute path + flags) when that's the
        // case. Callers that set their own `command` later override
        // this unconditionally.
        if let override = CormacShellIntegration.shared.shellCommandOverride {
            command = override
        }
    }

    init(from config: ghostty_surface_config_s) {
        fontSize = config.font_size == 0 ? nil : config.font_size
        if let workingDirectory = config.working_directory {
            self.workingDirectory = String(cString: workingDirectory)
        } else {
            self.workingDirectory = nil
        }

        if let command = config.command {
            self.command = String(cString: command)
        }

        if let initialInput = config.initial_input {
            self.initialInput = String(cString: initialInput)
        }

        waitAfterCommand = config.wait_after_command
        context = config.context

        if config.env_var_count > 0, let envVars = config.env_vars {
            for index in 0..<config.env_var_count {
                let envVar = envVars[index]
                guard let key = envVar.key.map({ String(cString: $0) }),
                      let value = envVar.value.map({ String(cString: $0) }) else {
                    continue
                }

                environmentVariables[key] = value
            }
        }
    }

    @MainActor
    func withCValue<T>(for view: GhosttySurfaceView, _ body: (inout ghostty_surface_config_s) throws -> T) rethrows -> T {
        var config = ghostty_surface_config_new()
        config.userdata = Unmanaged.passUnretained(view).toOpaque()
        config.platform_tag = GHOSTTY_PLATFORM_MACOS
        config.platform = ghostty_platform_u(macos: ghostty_platform_macos_s(
            nsview: Unmanaged.passUnretained(view).toOpaque()
        ))
        config.scale_factor = Double(view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        config.font_size = fontSize ?? 0
        config.wait_after_command = waitAfterCommand
        config.context = context

        let workingDirectoryPointer = duplicateCString(workingDirectory)
        let commandPointer = duplicateCString(command)
        let initialInputPointer = duplicateCString(initialInput)
        var envVars = environmentVariables.map { key, value in
            ghostty_env_var_s(key: strdup(key), value: strdup(value))
        }

        defer {
            free(workingDirectoryPointer)
            free(commandPointer)
            free(initialInputPointer)

            for envVar in envVars {
                freeMutableCString(envVar.key)
                freeMutableCString(envVar.value)
            }
        }

        config.working_directory = workingDirectoryPointer.map { UnsafePointer($0) }
        config.command = commandPointer.map { UnsafePointer($0) }
        config.initial_input = initialInputPointer.map { UnsafePointer($0) }

        let envVarCount = envVars.count
        return try envVars.withUnsafeMutableBufferPointer { buffer in
            config.env_vars = buffer.baseAddress
            config.env_var_count = envVarCount
            return try body(&config)
        }
    }
}

@MainActor
final class GhosttyRuntime {
    static let shared = GhosttyRuntime()

    private static var didCallGhosttyInit = false

    private(set) var app: ghostty_app_t?
    private(set) var config: ghostty_config_t?
    private(set) var lastError: String?
    private var surfaceViews: [ObjectIdentifier: WeakSurfaceView] = [:]
    private weak var activeSurfaceView: GhosttySurfaceView?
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

    func register(surfaceView: GhosttySurfaceView) {
        surfaceViews[ObjectIdentifier(surfaceView)] = WeakSurfaceView(surfaceView)
        pruneSurfaceViews()
    }

    func unregister(surfaceView: GhosttySurfaceView) {
        let identifier = ObjectIdentifier(surfaceView)
        surfaceViews.removeValue(forKey: identifier)

        if activeSurfaceView === surfaceView {
            activeSurfaceView = preferredFallbackSurfaceView(excluding: surfaceView)
        }

        updateSurfaceFocus()
    }

    func activate(surfaceView: GhosttySurfaceView) {
        register(surfaceView: surfaceView)
        activeSurfaceView = surfaceView
        updateSurfaceFocus()
    }

    func claimInitialFocusIfNeeded(for surfaceView: GhosttySurfaceView) {
        guard activeSurfaceView == nil, let window = surfaceView.window else { return }
        window.makeFirstResponder(surfaceView)
        if window.firstResponder === surfaceView {
            activate(surfaceView: surfaceView)
        }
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

        if AppPreferences.shared.useDefaultGhostyConfig {
            ghostty_config_load_default_files(config)
        }
        if let overridePath = AppPreferences.shared.ghostyConfigOverridePath {
            overridePath.path.withCString { cString in
                ghostty_config_load_file(config, cString)
            }
        }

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
                MainActor.assumeIsolated {
                    guard let app = self?.app else { return }
                    ghostty_app_set_focus(app, true)
                    self?.updateSurfaceFocus()
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let app = self?.app else { return }
                    ghostty_app_set_focus(app, false)
                    self?.updateSurfaceFocus()
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let window = notification.object as? NSWindow
                MainActor.assumeIsolated {
                    guard let self,
                          let window else {
                        return
                    }

                    if let surfaceView = window.firstResponder as? GhosttySurfaceView {
                        self.activeSurfaceView = surfaceView
                    }

                    self.updateSurfaceFocus()
                }
            }
        )

        observers.append(
            center.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateSurfaceFocus()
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

    private func inheritedConfiguration(
        for surfaceView: GhosttySurfaceView?,
        context: ghostty_surface_context_e
    ) -> GhosttySurfaceConfiguration? {
        guard let surface = surfaceView?.surface else { return nil }
        return GhosttySurfaceConfiguration(from: ghostty_surface_inherited_config(surface, context))
    }

    private func resolvedSurfaceView(for target: ghostty_target_s) -> GhosttySurfaceView? {
        switch target.tag {
        case GHOSTTY_TARGET_SURFACE:
            return surfaceView(for: target.target.surface)
        case GHOSTTY_TARGET_APP:
            return activeSurfaceView ?? preferredFallbackSurfaceView()
        default:
            return activeSurfaceView ?? preferredFallbackSurfaceView()
        }
    }

    /// Decode a Ghostty-provided C title string into a string safe to hand
    /// to AppKit. Ghostty hands us UTF-8 but OSC-originated titles can
    /// include embedded control bytes or truncated multibyte sequences.
    /// `String(cString:)` already substitutes `U+FFFD` for invalid UTF-8;
    /// we then strip those along with control chars via the shared
    /// sanitizer, and reject titles that are mostly garbage so the user
    /// sees the previous title (or the kind-derived default) instead of
    /// mojibake. Returns `""` for mostly-garbage input — `GhosttySurfaceView`
    /// is responsible for keeping the prior title when the incoming one is
    /// empty.
    static func decodeGhosttyTitle(_ pointer: UnsafePointer<CChar>?) -> String {
        guard let pointer else { return "" }
        let raw = String(cString: pointer)
        if String.isMostlyGarbage(raw) { return "" }
        return String.sanitizedForAppKit(raw)
    }

    private func handle(action target: ghostty_target_s, action: ghostty_action_s) -> Bool {
        let resolvedSurfaceView = resolvedSurfaceView(for: target)

        switch action.tag {
        case GHOSTTY_ACTION_SET_TITLE:
            let title = Self.decodeGhosttyTitle(action.action.set_title.title)
            resolvedSurfaceView?.updateTitle(title)
            return true

        case GHOSTTY_ACTION_SET_TAB_TITLE:
            let title = Self.decodeGhosttyTitle(action.action.set_tab_title.title)
            resolvedSurfaceView?.updateTitle(title)
            return true

        case GHOSTTY_ACTION_OPEN_URL:
            return openURL(action.action.open_url)

        case GHOSTTY_ACTION_CLOSE_WINDOW, GHOSTTY_ACTION_CLOSE_TAB:
            let name: Notification.Name = action.tag == GHOSTTY_ACTION_CLOSE_WINDOW ? .ghosttyCloseWindow : .ghosttyCloseTab
            NotificationCenter.default.post(name: name, object: resolvedSurfaceView)
            return true

        case GHOSTTY_ACTION_NEW_WINDOW:
            NotificationCenter.default.post(
                name: .ghosttyNewWindow,
                object: resolvedSurfaceView,
                userInfo: inheritedConfiguration(for: resolvedSurfaceView, context: GHOSTTY_SURFACE_CONTEXT_WINDOW).map {
                    [GhosttyNotificationUserInfoKey.surfaceConfiguration: $0]
                } ?? [:]
            )
            return true

        case GHOSTTY_ACTION_NEW_TAB:
            NotificationCenter.default.post(
                name: .ghosttyNewTab,
                object: resolvedSurfaceView,
                userInfo: inheritedConfiguration(for: resolvedSurfaceView, context: GHOSTTY_SURFACE_CONTEXT_TAB).map {
                    [GhosttyNotificationUserInfoKey.surfaceConfiguration: $0]
                } ?? [:]
            )
            return true

        case GHOSTTY_ACTION_NEW_SPLIT:
            guard target.tag == GHOSTTY_TARGET_SURFACE else { return true }
            var userInfo: [String: Any] = [
                GhosttyNotificationUserInfoKey.splitDirection: action.action.new_split
            ]
            if let configuration = inheritedConfiguration(for: resolvedSurfaceView, context: GHOSTTY_SURFACE_CONTEXT_SPLIT) {
                userInfo[GhosttyNotificationUserInfoKey.surfaceConfiguration] = configuration
            }
            NotificationCenter.default.post(name: .ghosttyNewSplit, object: resolvedSurfaceView, userInfo: userInfo)
            return true

        default:
            return true
        }
    }

    private func preferredFallbackSurfaceView(excluding excludedSurfaceView: GhosttySurfaceView? = nil) -> GhosttySurfaceView? {
        pruneSurfaceViews()

        let surfaceViews = self.surfaceViews.values.compactMap(\.surfaceView)

        if let excludedSurfaceView {
            return surfaceViews.first { $0 !== excludedSurfaceView }
        }

        return surfaceViews.first
    }

    private func updateSurfaceFocus() {
        pruneSurfaceViews()

        let shouldFocusActiveSurface = NSApp.isActive && (activeSurfaceView?.window?.isKeyWindow ?? true)
        for surfaceView in surfaceViews.values.compactMap(\.surfaceView) {
            surfaceView.setSurfaceFocus(shouldFocusActiveSurface && surfaceView === activeSurfaceView)
        }
    }

    private func pruneSurfaceViews() {
        surfaceViews = surfaceViews.filter { $0.value.surfaceView != nil }
        if let activeSurfaceView, surfaceViews[ObjectIdentifier(activeSurfaceView)] == nil {
            self.activeSurfaceView = nil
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

        // Cormac-side clipboard ring: only record writes to the standard
        // pasteboard (selection clipboard would record every mouse drag).
        if location == GHOSTTY_CLIPBOARD_STANDARD {
            clipboardRingRecordFromAnyContext(stringValue)
        }
    }

    fileprivate nonisolated static func closeSurface(_ userdata: UnsafeMutableRawPointer?, processAlive: Bool) {
        guard let userdata else { return }
        let surfaceView = Unmanaged<GhosttySurfaceView>.fromOpaque(userdata).takeUnretainedValue()

        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .ghosttyCloseSurface,
                object: surfaceView,
                userInfo: [GhosttyNotificationUserInfoKey.processAlive: processAlive]
            )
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

private final class WeakSurfaceView {
    weak var surfaceView: GhosttySurfaceView?

    init(_ surfaceView: GhosttySurfaceView) {
        self.surfaceView = surfaceView
    }
}

private func duplicateCString(_ string: String?) -> UnsafeMutablePointer<CChar>? {
    guard let string else { return nil }
    return strdup(string)
}

private func freeMutableCString(_ pointer: UnsafePointer<CChar>?) {
    guard let pointer else { return }
    free(UnsafeMutableRawPointer(mutating: pointer))
}
