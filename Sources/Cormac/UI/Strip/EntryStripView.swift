import AppKit
import CormacDesignSystem

@MainActor
final class EntryStripView: NSView {
    let scrollView = NSScrollView()
    let stripContent = EntryStripContentView(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        setupScrollView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyTheme() {
        layer?.backgroundColor = CormacDesign.Color.stripBackground.cgColor
        stripContent.needsDisplay = true
    }

    private func setupScrollView() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.contentView.postsBoundsChangedNotifications = true

        scrollView.documentView = stripContent
        stripContent.autoresizingMask = [.height]
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleClipViewBoundsChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @objc private func handleClipViewBoundsChange(_ notification: Notification) {
        stripContent.viewportDidChange(scrollView.contentView.documentVisibleRect)
    }

    func scrollEntryIntoView(_ entryID: WorkspaceEntry.ID, animated: Bool = true) {
        guard let rect = stripContent.frame(forEntry: entryID) else { return }
        let clipView = scrollView.contentView
        let visible = clipView.documentVisibleRect
        let padding: CGFloat = 24
        let maxOriginX = max(0, stripContent.bounds.width - visible.width)

        if rect.minX < visible.minX + padding || rect.maxX > visible.maxX - padding {
            let unclampedTargetX: CGFloat
            if rect.minX < visible.minX + padding {
                unclampedTargetX = rect.minX - padding
            } else {
                unclampedTargetX = rect.maxX - visible.width + padding
            }

            let targetX = max(0, min(maxOriginX, unclampedTargetX))
            let target = NSPoint(x: targetX, y: visible.origin.y)

            if animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.18
                    context.allowsImplicitAnimation = true
                    clipView.animator().setBoundsOrigin(target)
                    scrollView.reflectScrolledClipView(clipView)
                }
            } else {
                clipView.setBoundsOrigin(target)
                scrollView.reflectScrolledClipView(clipView)
            }
        }
    }

    override func layout() {
        super.layout()
        stripContent.relayout()
    }
}
