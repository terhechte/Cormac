import AppKit

/// Floating panel that shows the captured scrollback text from the
/// previous session for one pane. Read-only; standard ⌘C/⌘A work.
@MainActor
final class PaneHistoryWindowController: NSWindowController, NSWindowDelegate {
    private let textView: NSTextView

    init(title: String, text: String) {
        let contentRect = NSRect(x: 0, y: 0, width: 720, height: 480)
        let panel = NSPanel(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .hudWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Last Session — \(title)"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let scroll = NSScrollView(frame: contentRect)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = false
        scroll.borderType = .noBorder
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false

        let tv = NSTextView(frame: contentRect)
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: contentRect.width, height: CGFloat.greatestFiniteMagnitude)
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.drawsBackground = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textColor = .labelColor
        tv.string = text

        scroll.documentView = tv
        panel.contentView = scroll

        self.textView = tv
        super.init(window: panel)
        panel.delegate = self

        // Scroll to bottom (most recent output) after layout.
        DispatchQueue.main.async { [weak tv] in
            guard let tv else { return }
            tv.scrollToEndOfDocument(nil)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(near referenceWindow: NSWindow?) {
        if let referenceWindow, let window {
            var frame = window.frame
            let refFrame = referenceWindow.frame
            frame.origin.x = refFrame.midX - frame.width / 2
            frame.origin.y = refFrame.midY - frame.height / 2
            window.setFrame(frame, display: false)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
