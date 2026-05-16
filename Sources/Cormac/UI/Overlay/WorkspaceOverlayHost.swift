import AppKit
import CormacDesignSystem

/// In-window overlay container for the Command Palette (⌘K) and Workspace
/// Search (⌘F). Lives inside the workspace window's content view. When
/// nothing is presented, it is hidden and does not receive events. When a
/// caller presents a content view, the host shows a semi-transparent scrim
/// over the whole window and places the content card horizontally centered
/// near the top third of the viewport. Clicking the scrim or pressing Esc
/// dismisses.
@MainActor
final class WorkspaceOverlayHost: NSView {
    private let scrim = OverlayScrimView()
    private let contentContainer = NSView()

    private weak var presentedView: NSView?
    private var contentWidthConstraint: NSLayoutConstraint?
    private var contentHeightConstraint: NSLayoutConstraint?
    private var contentTopConstraint: NSLayoutConstraint?
    private var windowFillingConstraints: [NSLayoutConstraint] = []

    /// Called when the user dismisses (scrim click, Esc, ⌘W). Receiver
    /// should clear any owning state — the host will already have removed
    /// the presented subview by the time this fires.
    var onDismiss: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true

        scrim.translatesAutoresizingMaskIntoConstraints = false
        scrim.onClick = { [weak self] in self?.dismiss() }
        addSubview(scrim)

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.applyCormacLayer(
            cornerRadius: CormacDesign.Radius.overlay,
            masksToBounds: true
        )
        addSubview(contentContainer)

        let topConstraint = contentContainer.topAnchor.constraint(equalTo: topAnchor, constant: 80)
        contentTopConstraint = topConstraint

        NSLayoutConstraint.activate([
            scrim.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrim.topAnchor.constraint(equalTo: topAnchor),
            scrim.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            topConstraint,
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // When hidden, don't steal events from the workspace below.
        if isHidden { return nil }
        return super.hitTest(point)
    }

    var isPresenting: Bool { presentedView != nil }

    func isPresenting(_ view: NSView) -> Bool {
        presentedView === view
    }

    /// Embed `view` as the visible content card. `width`/`height` sized
    /// exactly — the caller knows the intrinsic dimensions of its layout.
    func present(_ view: NSView, width: CGFloat, height: CGFloat) {
        configureFloatingLayout(width: width, height: height)
        presentContentView(view)
    }

    /// Embed `view` as an inset panel that fills the available window
    /// area. Used by modal surfaces whose value is in comparing many
    /// items at once instead of focused text entry.
    func presentWindowFilling(_ view: NSView, inset: CGFloat = 22) {
        configureWindowFillingLayout(inset: inset)
        presentContentView(view)
    }

    private func presentContentView(_ view: NSView) {
        if let current = presentedView, current !== view {
            current.removeFromSuperview()
        }

        isHidden = false
        view.translatesAutoresizingMaskIntoConstraints = false
        if view.superview !== contentContainer {
            contentContainer.addSubview(view)
        }

        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])

        presentedView = view
        window?.makeFirstResponder(view)
    }

    private func configureFloatingLayout(width: CGFloat, height: CGFloat) {
        NSLayoutConstraint.deactivate(windowFillingConstraints)
        windowFillingConstraints.removeAll(keepingCapacity: true)
        contentTopConstraint?.constant = 80

        if let widthConstraint = contentWidthConstraint {
            widthConstraint.constant = width
            widthConstraint.isActive = true
        } else {
            contentWidthConstraint = contentContainer.widthAnchor.constraint(equalToConstant: width)
            contentWidthConstraint?.isActive = true
        }
        if let heightConstraint = contentHeightConstraint {
            heightConstraint.constant = height
            heightConstraint.isActive = true
        } else {
            contentHeightConstraint = contentContainer.heightAnchor.constraint(equalToConstant: height)
            contentHeightConstraint?.isActive = true
        }
    }

    private func configureWindowFillingLayout(inset: CGFloat) {
        contentWidthConstraint?.isActive = false
        contentHeightConstraint?.isActive = false
        contentTopConstraint?.constant = inset

        NSLayoutConstraint.deactivate(windowFillingConstraints)
        windowFillingConstraints = [
            contentContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            contentContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            contentContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
        ]
        NSLayoutConstraint.activate(windowFillingConstraints)
    }

    func dismiss() {
        presentedView?.removeFromSuperview()
        presentedView = nil
        isHidden = true
        onDismiss?()
    }

    // Escape and ⌘W are caught by the hosting `WorkspaceWindow.sendEvent`
    // (see `WorkspaceWindowController.interceptOverlayKey`). They need
    // that higher-level interception because NSSearchField consumes Esc
    // as "clear text," and ⌘W is matched as a main-menu key equivalent
    // before the responder chain sees it.
}

/// Transparent dimming layer that captures clicks and reports them via
/// `onClick`. Uses `NSView.mouseDown` (rather than a gesture recognizer)
/// because we only care about a single press — gestures add tracking
/// complexity we don't need.
@MainActor
private final class OverlayScrimView: NSView {
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyCormacLayer(backgroundColor: CormacDesign.Color.overlayScrim)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Always catch events when visible; host hides us otherwise.
        bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
