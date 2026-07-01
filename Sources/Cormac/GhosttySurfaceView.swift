@preconcurrency import AppKit
import CormacDesignSystem
import Foundation
import GhosttyKit

final class GhosttySurfaceView: NSView {
    private static let dropPasteboardTypes: [NSPasteboard.PasteboardType] = [
        .string,
        .fileURL,
        .URL,
    ]

    private let runtime: GhosttyRuntime
    private let configuration: GhosttySurfaceConfiguration
    private var screenObserver: NSObjectProtocol?
    private var isSurfaceFocused = false
    nonisolated(unsafe) private(set) var surface: ghostty_surface_t?

    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    private(set) var currentTitle: String = "Terminal"
    var configuredWorkingDirectoryURL: URL? {
        configuration.workingDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    init(runtime: GhosttyRuntime, configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()) {
        self.runtime = runtime
        self.configuration = configuration
        super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 640))

        wantsLayer = true
        applyTheme()
        registerForDraggedTypes(Self.dropPasteboardTypes)

        runtime.register(surfaceView: self)
        createSurface()
        updateTrackingAreas()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        MainActor.assumeIsolated {
            if let screenObserver {
                NotificationCenter.default.removeObserver(screenObserver)
            }

            runtime.unregister(surfaceView: self)

            if let surface {
                ghostty_surface_free(surface)
            }
        }
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    func applyTheme() {
        layer?.backgroundColor = CormacDesign.Color.terminalBackground.cgColor
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            runtime.activate(surfaceView: self)
            onBecomeActive?()
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            setSurfaceFocus(false)
        }
        return accepted
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installScreenObserver()
        syncDisplay()
        updateSurfaceMetrics()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.runtime.claimInitialFocusIfNeeded(for: self)
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateSurfaceMetrics()
    }

    override func layout() {
        super.layout()
        updateSurfaceMetrics()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let sizeChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if sizeChanged {
            updateSurfaceMetrics()
        }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)

        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )

        addTrackingArea(trackingArea)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let surface else { return }
        ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_LEFT, ghosttyMods(from: event.modifierFlags))
    }

    override func mouseUp(with event: NSEvent) {
        guard let surface else { return }
        ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_LEFT, ghosttyMods(from: event.modifierFlags))
        ghostty_surface_mouse_pressure(surface, 0, 0)
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let surface else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_RIGHT, ghosttyMods(from: event.modifierFlags))
    }

    override func rightMouseUp(with event: NSEvent) {
        guard let surface else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_RIGHT, ghosttyMods(from: event.modifierFlags))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        sendMousePosition(event)
    }

    override func mouseMoved(with event: NSEvent) {
        sendMousePosition(event)
    }

    override func mouseDragged(with event: NSEvent) {
        sendMousePosition(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        sendMousePosition(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard let surface else { return }
        ghostty_surface_mouse_pos(surface, -1, -1, ghosttyMods(from: event.modifierFlags))
    }

    override func scrollWheel(with event: NSEvent) {
        let routeHorizontalToTerminal = event.modifierFlags.contains(.option)
        let stripDeltaX = routeHorizontalToTerminal ? 0 : event.scrollingDeltaX
        let terminalDeltaX = routeHorizontalToTerminal ? event.scrollingDeltaX : 0
        let terminalDeltaY = event.scrollingDeltaY
        let scrollMods: ghostty_input_scroll_mods_t = event.hasPreciseScrollingDeltas ? 1 : 0

        if abs(stripDeltaX) > 0.01 {
            scrollEntryStripHorizontally(by: stripDeltaX)
        }

        guard let surface else { return }
        guard abs(terminalDeltaX) > 0.01 || abs(terminalDeltaY) > 0.01 else { return }

        ghostty_surface_mouse_scroll(surface, terminalDeltaX, terminalDeltaY, scrollMods)
    }

    override func keyDown(with event: NSEvent) {
        sendKeyEvent(action: event.isARepeat ? GHOSTTY_ACTION_REPEAT : GHOSTTY_ACTION_PRESS, event: event)
    }

    override func keyUp(with event: NSEvent) {
        sendKeyEvent(action: GHOSTTY_ACTION_RELEASE, event: event)
    }

    override func flagsChanged(with event: NSEvent) {
        let modifierMask: UInt32
        switch event.keyCode {
        case 0x39:
            modifierMask = GHOSTTY_MODS_CAPS.rawValue
        case 0x38, 0x3C:
            modifierMask = GHOSTTY_MODS_SHIFT.rawValue
        case 0x3B, 0x3E:
            modifierMask = GHOSTTY_MODS_CTRL.rawValue
        case 0x3A, 0x3D:
            modifierMask = GHOSTTY_MODS_ALT.rawValue
        case 0x37, 0x36:
            modifierMask = GHOSTTY_MODS_SUPER.rawValue
        default:
            return
        }

        let mods = ghosttyMods(from: event.modifierFlags)
        let action: ghostty_input_action_e = mods.rawValue & modifierMask == 0 ? GHOSTTY_ACTION_RELEASE : GHOSTTY_ACTION_PRESS
        sendKeyEvent(action: action, event: event)
    }

    @objc func paste(_ sender: Any?) {
        guard let surface,
              let string = NSPasteboard.general.string(forType: .string) else {
            return
        }

        string.withCString { pointer in
            ghostty_surface_text(surface, pointer, UInt(string.utf8.count))
        }
    }

    func insertText(_ string: String) {
        guard let surface, !string.isEmpty else { return }
        string.withCString { pointer in
            ghostty_surface_text(surface, pointer, UInt(string.utf8.count))
        }
    }

    func focusThenInsertText(_ string: String) {
        guard !string.isEmpty else { return }
        window?.makeFirstResponder(self)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)

            DispatchQueue.main.async { [weak self] in
                self?.insertText(string)
            }
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let content = Self.terminalInsertableContent(from: sender.draggingPasteboard) else {
            return false
        }

        window?.makeFirstResponder(self)
        DispatchQueue.main.async { [weak self] in
            self?.insertText(content)
        }
        return true
    }

    private func dragOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        guard let types = sender.draggingPasteboard.types else { return [] }
        return types.contains(where: Self.dropPasteboardTypes.contains) ? .copy : []
    }

    @objc func copy(_ sender: Any?) {
        guard let surface else { return }

        var text = ghostty_text_s()
        guard ghostty_surface_read_selection(surface, &text) else { return }
        defer { ghostty_surface_free_text(surface, &text) }

        guard let cString = text.text else { return }

        let value = String(cString: cString)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        ClipboardRing.shared.record(value)
    }

    /// Snapshot the full on-screen buffer (viewport + scrollback) as ANSI-stripped
    /// plain text. Returns `nil` if the surface is gone or the read fails.
    /// Uses `GHOSTTY_POINT_SCREEN` which covers the visible area *and* scrollback;
    /// when a TUI (vim, less) is active, only its alternate screen is returned
    /// until the TUI exits.
    func readFullScreenText() -> String? {
        guard let surface else { return nil }
        var selection = ghostty_selection_s()
        selection.top_left.tag = GHOSTTY_POINT_SCREEN
        selection.top_left.coord = GHOSTTY_POINT_COORD_TOP_LEFT
        selection.bottom_right.tag = GHOSTTY_POINT_SCREEN
        selection.bottom_right.coord = GHOSTTY_POINT_COORD_BOTTOM_RIGHT
        selection.rectangle = false

        var out = ghostty_text_s()
        guard ghostty_surface_read_text(surface, selection, &out) else { return nil }
        defer { ghostty_surface_free_text(surface, &out) }
        guard let cString = out.text else { return nil }
        return String(cString: cString)
    }

    func updateTitle(_ title: String) {
        let resolved = String.sanitizedForAppKit(title)
        // Empty means the runtime rejected the incoming title as garbage; keep
        // whatever we had so the header doesn't flicker to "Terminal".
        if resolved.isEmpty {
            if currentTitle.isEmpty {
                currentTitle = "Terminal"
                onTitleChange?(currentTitle)
            }
            return
        }
        currentTitle = resolved
        onTitleChange?(resolved)
    }

    func setSurfaceFocus(_ isFocused: Bool) {
        guard isSurfaceFocused != isFocused, let surface else { return }
        isSurfaceFocused = isFocused
        ghostty_surface_set_focus(surface, isFocused)
    }

    func updateSurfaceMetrics() {
        guard let surface, bounds.width > 0, bounds.height > 0 else { return }

        if let window {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contentsScale = window.backingScaleFactor
            CATransaction.commit()
        }

        let backingBounds = convertToBacking(bounds)
        let xScale = bounds.width > 0 ? backingBounds.width / bounds.width : 1
        let yScale = bounds.height > 0 ? backingBounds.height / bounds.height : 1

        ghostty_surface_set_content_scale(surface, xScale, yScale)
        ghostty_surface_set_size(
            surface,
            UInt32(max(backingBounds.width.rounded(.down), 1)),
            UInt32(max(backingBounds.height.rounded(.down), 1))
        )
        ghostty_surface_refresh(surface)
        syncDisplay()
    }

    func refreshAfterViewportChange() {
        guard let surface else { return }
        ghostty_surface_refresh(surface)
        needsDisplay = true
        layer?.setNeedsDisplay()
    }

    private func installScreenObserver() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncDisplay()
                self?.updateSurfaceMetrics()
            }
        }
    }

    private func createSurface() {
        guard let app = runtime.app else { return }

        configuration.withCValue(for: self) { config in
            surface = ghostty_surface_new(app, &config)
        }

        guard let surface else { return }

        updateSurfaceMetrics()
        ghostty_surface_set_focus(surface, false)
    }

    private func syncDisplay() {
        guard let surface, let displayID = window?.screen?.displayID else { return }
        ghostty_surface_set_display_id(surface, displayID)
    }

    private func sendMousePosition(_ event: NSEvent) {
        guard let surface else { return }
        let point = convert(event.locationInWindow, from: nil)
        ghostty_surface_mouse_pos(
            surface,
            point.x,
            bounds.height - point.y,
            ghosttyMods(from: event.modifierFlags)
        )
    }

    private func sendKeyEvent(action: ghostty_input_action_e, event: NSEvent) {
        guard let surface else { return }

        var keyEvent = event.ghosttyKeyEvent(action)
        if let text = event.ghosttyCharacters, !text.isEmpty,
           let firstByte = text.utf8.first, firstByte >= 0x20 {
            text.withCString { pointer in
                keyEvent.text = pointer
                _ = ghostty_surface_key(surface, keyEvent)
            }
        } else {
            _ = ghostty_surface_key(surface, keyEvent)
        }
    }

    private func scrollEntryStripHorizontally(by deltaX: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        let clipView = scrollView.contentView
        let visible = clipView.documentVisibleRect
        let documentWidth = scrollView.documentView?.frame.width ?? visible.width
        let maxOriginX = max(0, documentWidth - visible.width)
        let targetX = max(0, min(maxOriginX, visible.origin.x - deltaX))

        guard abs(targetX - visible.origin.x) > 0.5 else { return }

        clipView.scroll(to: NSPoint(x: targetX, y: visible.origin.y))
        scrollView.reflectScrolledClipView(clipView)
    }

    private static func terminalInsertableContent(from pasteboard: NSPasteboard) -> String? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL],
           !urls.isEmpty {
            let escapedURLs = urls.map { url in
                terminalDropEscape(url.isFileURL ? url.path : url.absoluteString)
            }
            return escapedURLs.joined(separator: " ")
        }

        if let urlString = pasteboard.string(forType: .URL), !urlString.isEmpty {
            return terminalDropEscape(urlString)
        }

        return pasteboard.string(forType: .string)
    }

    private static func terminalDropEscape(_ string: String) -> String {
        var result = string
        for character in "\\ ()[]{}<>\"'`!#$&;|*?\t" {
            result = result.replacingOccurrences(
                of: String(character),
                with: "\\\(character)"
            )
        }
        return result
    }
}
