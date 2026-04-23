import AppKit
import QuartzCore

/// Lightweight view that applies a horizontal gradient mask to its host view
/// so edges of a scroll area bleed into the surrounding canvas. Apply with
/// `FadeMaskView.install(on:leading:trailing:)`.
@MainActor
enum FadeMaskView {
    /// Installs a `CAGradientLayer` as the `layer.mask` of the supplied view.
    /// Resizes automatically by setting `layer.needsDisplayOnBoundsChange`.
    /// Overwrites any previous mask.
    static func install(on view: NSView, leading: CGFloat = 24, trailing: CGFloat = 24) {
        guard let layer = view.layer else {
            view.wantsLayer = true
            install(on: view, leading: leading, trailing: trailing)
            return
        }
        let mask = CAGradientLayer()
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = [
            NSColor.clear.cgColor,
            NSColor.black.cgColor,
            NSColor.black.cgColor,
            NSColor.clear.cgColor,
        ]
        mask.frame = view.bounds
        mask.needsDisplayOnBoundsChange = true
        updateLocations(for: mask, bounds: view.bounds, leading: leading, trailing: trailing)
        layer.mask = mask
        // Resize mask whenever host bounds change.
        let resizer = FadeMaskResizer(mask: mask, leading: leading, trailing: trailing)
        objc_setAssociatedObject(view, &fadeMaskResizerKey, resizer, .OBJC_ASSOCIATION_RETAIN)
        view.postsBoundsChangedNotifications = true
        view.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            resizer,
            selector: #selector(FadeMaskResizer.refresh(_:)),
            name: NSView.frameDidChangeNotification,
            object: view
        )
    }

    static func updateLocations(for mask: CAGradientLayer,
                                bounds: CGRect,
                                leading: CGFloat,
                                trailing: CGFloat) {
        let width = max(bounds.width, 1)
        let l = min(leading / width, 0.45)
        let r = 1 - min(trailing / width, 0.45)
        mask.locations = [0, NSNumber(value: Double(l)), NSNumber(value: Double(r)), 1]
        mask.frame = bounds
    }
}

nonisolated(unsafe) private var fadeMaskResizerKey: UInt8 = 0

private final class FadeMaskResizer: NSObject {
    let mask: CAGradientLayer
    let leading: CGFloat
    let trailing: CGFloat

    init(mask: CAGradientLayer, leading: CGFloat, trailing: CGFloat) {
        self.mask = mask
        self.leading = leading
        self.trailing = trailing
    }

    @MainActor @objc func refresh(_ notification: Notification) {
        guard let view = notification.object as? NSView else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        FadeMaskView.updateLocations(for: mask, bounds: view.bounds, leading: leading, trailing: trailing)
        CATransaction.commit()
    }
}
