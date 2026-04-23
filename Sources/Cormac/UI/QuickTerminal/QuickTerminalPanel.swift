import AppKit
import GhosttyKit

/// Collapsible bottom-pinned terminal for a workspace. Lazily creates its
/// `GhosttySurfaceView` on first open and can recreate it if the underlying
/// process has exited. Height changes come through `onResizeCommit` (called
/// continuously during drag so the controller can relayout live).
@MainActor
final class QuickTerminalPanel: NSView {
    static let handleHeight: CGFloat = 10
    static let headerHeight: CGFloat = 28

    private let handleView = QuickTerminalResizeHandle(frame: .zero)
    private let header = DrawerHeaderView()
    private var runtime: GhosttyRuntime?
    private var configuration: GhosttySurfaceConfiguration = GhosttySurfaceConfiguration()
    private(set) var surfaceView: GhosttySurfaceView?

    var onResizeLive: ((CGFloat) -> Void)?
    var onResizeCommit: ((CGFloat) -> Void)?
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onClose: (() -> Void)? {
        didSet { header.onClose = onClose }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.surface.cgColor
        layer?.cornerRadius = Theme.Radius.panel
        layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.borderColor = Theme.borderQuiet.cgColor
        Theme.Shadows.drawer.apply(to: layer!)

        handleView.translatesAutoresizingMaskIntoConstraints = false
        handleView.heightProvider = { [weak self] in self?.bounds.height ?? 0 }
        handleView.onNewHeight = { [weak self] newHeight in
            self?.onResizeLive?(newHeight)
        }
        handleView.onCommitHeight = { [weak self] newHeight in
            self?.onResizeCommit?(newHeight)
        }
        addSubview(handleView)

        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)

        NSLayoutConstraint.activate([
            handleView.leadingAnchor.constraint(equalTo: leadingAnchor),
            handleView.trailingAnchor.constraint(equalTo: trailingAnchor),
            handleView.topAnchor.constraint(equalTo: topAnchor),
            handleView.heightAnchor.constraint(equalToConstant: QuickTerminalPanel.handleHeight),

            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.topAnchor.constraint(equalTo: handleView.bottomAnchor),
            header.heightAnchor.constraint(equalToConstant: QuickTerminalPanel.headerHeight),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(runtime: GhosttyRuntime, configuration: GhosttySurfaceConfiguration) {
        self.runtime = runtime
        self.configuration = configuration
        let path = (configuration.workingDirectory as NSString?)?.abbreviatingWithTildeInPath
        header.update(pathLabel: path)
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
            view.topAnchor.constraint(equalTo: header.bottomAnchor),
        ])
        view.onTitleChange = { [weak self] title in
            self?.header.update(pathLabel: title)
            self?.onTitleChange?(title)
        }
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

// MARK: - DrawerHeaderView

@MainActor
private final class DrawerHeaderView: NSView {
    var onClose: (() -> Void)?

    private let label = NSTextField(labelWithString: "QUICK TERMINAL")
    private let pathLabel = NSTextField(labelWithString: "")
    private let hintBadge = KeybindBadge(keyEquivalent: "⌘`")
    private let closeButton = IconButton(iconName: "xmark", size: 20)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.surfaceElevated.cgColor

        label.font = Typography.mono(Typography.technicalSize, weight: .semibold)
        label.textColor = Theme.accent(.terminal)
        label.translatesAutoresizingMaskIntoConstraints = false

        pathLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        pathLabel.textColor = Theme.textTertiary
        pathLabel.alignment = .center
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.translatesAutoresizingMaskIntoConstraints = false

        hintBadge.translatesAutoresizingMaskIntoConstraints = false
        closeButton.tooltip = "Close quick terminal"
        closeButton.action = { [weak self] in self?.onClose?() }

        addSubview(label)
        addSubview(pathLabel)
        addSubview(hintBadge)
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            pathLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            pathLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            pathLabel.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 12),
            pathLabel.trailingAnchor.constraint(lessThanOrEqualTo: hintBadge.leadingAnchor, constant: -12),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            hintBadge.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),
            hintBadge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(pathLabel text: String?) {
        pathLabel.stringValue = text ?? ""
    }
}

// MARK: - Resize handle

@MainActor
private final class QuickTerminalResizeHandle: NSView {
    var onNewHeight: ((CGFloat) -> Void)?
    var onCommitHeight: ((CGFloat) -> Void)?
    var heightProvider: () -> CGFloat = { 0 }

    private let grip = NSView()
    private var dragStartY: CGFloat = 0
    private var dragStartHeight: CGFloat = 0
    private var lastHeight: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.surface.cgColor
        grip.wantsLayer = true
        grip.layer?.cornerRadius = 1.5
        grip.layer?.backgroundColor = Theme.borderStrong.cgColor
        addSubview(grip)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let gripWidth: CGFloat = 36
        let gripHeight: CGFloat = 3
        grip.frame = NSRect(
            x: (bounds.width - gripWidth) / 2,
            y: (bounds.height - gripHeight) / 2,
            width: gripWidth,
            height: gripHeight
        )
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
        let rawDelta = event.locationInWindow.y - dragStartY
        lastHeight = dragStartHeight + rawDelta
        onNewHeight?(lastHeight)
    }

    override func mouseUp(with event: NSEvent) {
        onCommitHeight?(lastHeight)
    }
}
