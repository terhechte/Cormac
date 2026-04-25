import AppKit
import CormacDesignSystem

/// Full-viewport overlay that hosts a single entry's split tree for the
/// "maximize card" mode (⌃Space). It's a thin wrapper around a
/// `SplitTreeView` — no header chrome, no close button — so the user
/// sees only the pane contents and their dividers.
///
/// The overlay reparents the existing pane views (Ghostty surfaces,
/// web views, …) into its own `SplitTreeView`. When the overlay tears
/// down, the controller calls `setTree` on the originating entry's
/// container, which reparents the pane views back. Neither side
/// duplicates pane content — only one NSView hierarchy at a time owns
/// each pane view.
@MainActor
final class MaximizedEntryOverlay: NSView {
    let splitTreeView = SplitTreeView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Match the workspace viewport's dark background so there's no
        // visible edge if the overlay is briefly smaller than the viewport
        // during animation.
        applyCormacLayer(backgroundColor: CormacDesign.Color.appBackground)

        splitTreeView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(splitTreeView)
        NSLayoutConstraint.activate([
            splitTreeView.leadingAnchor.constraint(equalTo: leadingAnchor),
            splitTreeView.trailingAnchor.constraint(equalTo: trailingAnchor),
            splitTreeView.topAnchor.constraint(equalTo: topAnchor),
            splitTreeView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
