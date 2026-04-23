import AppKit
import GhosttyKit

/// Collapsible bottom-pinned terminal for a workspace. Lazily creates its
/// `GhosttySurfaceView` on first open and can recreate it if the underlying
/// process has exited. Height changes come through `onResizeCommit` (called
/// continuously during drag so the controller can relayout live).
@MainActor
final class QuickTerminalPanel: NSView {
    static let handleHeight: CGFloat = 6

    private let handleView = QuickTerminalResizeHandle(frame: .zero)
    private let closeButton = NSButton()
    private var runtime: GhosttyRuntime?
    private var configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()
    private(set) var surfaceView: GhosttySurfaceView?

    var onResizeLive: ((CGFloat) -> Void)?
    var onResizeCommit: ((CGFloat) -> Void)?
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onClose: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor

        handleView.translatesAutoresizingMaskIntoConstraints = false
        handleView.heightProvider = { [weak self] in self?.bounds.height ?? 0 }
        handleView.onNewHeight = { [weak self] newHeight in
            self?.onResizeLive?(newHeight)
        }
        handleView.onCommitHeight = { [weak self] newHeight in
            self?.onResizeCommit?(newHeight)
        }
        addSubview(handleView)

        closeButton.title = "✕"
        closeButton.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        closeButton.isBordered = false
        closeButton.bezelStyle = .regularSquare
        closeButton.focusRingType = .none
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeButtonPressed(_:))
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton, positioned: .above, relativeTo: handleView)

        NSLayoutConstraint.activate([
            handleView.leadingAnchor.constraint(equalTo: leadingAnchor),
            handleView.trailingAnchor.constraint(equalTo: trailingAnchor),
            handleView.topAnchor.constraint(equalTo: topAnchor),
            handleView.heightAnchor.constraint(equalToConstant: QuickTerminalPanel.handleHeight),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            closeButton.widthAnchor.constraint(equalToConstant: 20),
            closeButton.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    @objc private func closeButtonPressed(_ sender: NSButton) {
        onClose?()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(runtime: GhosttyRuntime, configuration: GhosttySurfaceConfiguration) {
        self.runtime = runtime
        self.configuration = configuration
    }

    /// Creates the surface if missing or if the previous process has exited.
    @discardableResult
    func ensureSurface() -> GhosttySurfaceView? {
        guard let runtime else { return nil }

        if let existing = surfaceView, existing.surface != nil {
            return existing
        }

        surfaceView?.removeFromSuperview()
        surfaceView = nil

        let view = GhosttySurfaceView(runtime: runtime, configuration: configuration)
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view, positioned: .below, relativeTo: handleView)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
            view.topAnchor.constraint(equalTo: handleView.bottomAnchor),
        ])
        view.onTitleChange = { [weak self] title in self?.onTitleChange?(title) }
        view.onBecomeActive = { [weak self] in self?.onBecomeActive?() }
        surfaceView = view
        return view
    }

    func focusSurface() {
        guard let surface = surfaceView else { return }
        window?.makeFirstResponder(surface)
    }

    /// Remove and release the underlying surface view so the next open
    /// spawns a fresh process. Call this when the shell exits.
    func tearDownSurface() {
        surfaceView?.removeFromSuperview()
        surfaceView = nil
    }

    var isProcessAlive: Bool {
        guard let surface = surfaceView?.surface else { return false }
        return ghostty_surface_needs_confirm_quit(surface)
    }
}

@MainActor
private final class QuickTerminalResizeHandle: NSView {
    var onNewHeight: ((CGFloat) -> Void)?
    var onCommitHeight: ((CGFloat) -> Void)?
    var heightProvider: () -> CGFloat = { 0 }

    private var dragStartY: CGFloat = 0
    private var dragStartHeight: CGFloat = 0
    private var lastHeight: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        dragStartY = event.locationInWindow.y
        dragStartHeight = heightProvider()
        lastHeight = dragStartHeight
    }

    override func mouseDragged(with event: NSEvent) {
        // Window coords: y increases upward. Handle is at the top of a
        // bottom-pinned panel, so dragging up (positive rawDelta) grows the
        // panel.
        let rawDelta = event.locationInWindow.y - dragStartY
        lastHeight = dragStartHeight + rawDelta
        onNewHeight?(lastHeight)
    }

    override func mouseUp(with event: NSEvent) {
        onCommitHeight?(lastHeight)
    }
}
