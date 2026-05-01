import AppKit
import CormacDesignSystem

/// Transient floating HUD that appears in the workspace viewport when the
/// user marks a scrollback position or steps through prior bookmarks.
/// Auto-dismisses after a short delay; clicking anywhere on the HUD also
/// dismisses. Owned by `WorkspaceWindowController` and reused across
/// invocations.
@MainActor
final class BookmarkHUDView: NSView {
    private static let autoDismissDelay: TimeInterval = 4.0
    private static let preferredWidth: CGFloat = 460
    private static let maxHeight: CGFloat = 240

    private let titleLabel = NSTextField.cormacLabel("", style: .titleSmall)
    private let counterLabel = NSTextField.cormacLabel("", style: .caption, color: .tertiaryLabelColor)
    private let metaLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)
    private let textView = NSTextView()
    private let scroll = NSScrollView()
    private var dismissWorkItem: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        applyCormacLayer(
            backgroundColor: NSColor.windowBackgroundColor.withAlphaComponent(0.96),
            cornerRadius: CormacDesign.Radius.overlay,
            masksToBounds: true
        )
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        installSubviews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(
        title: String,
        counter: String?,
        meta: String,
        text: String
    ) {
        titleLabel.stringValue = String.sanitizedForAppKit(title, maxScalars: 200)
        counterLabel.stringValue = counter ?? ""
        counterLabel.isHidden = (counter ?? "").isEmpty
        metaLabel.stringValue = String.sanitizedForAppKit(meta, maxScalars: 200)
        textView.string = String.sanitizedForAppKit(text, maxScalars: 8_000)
        textView.scrollToEndOfDocument(nil)
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))

        isHidden = false
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            self.animator().alphaValue = 1
        }

        scheduleDismiss()
    }

    func dismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        guard !isHidden else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            self.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.isHidden = true
            }
        })
    }

    override func mouseDown(with event: NSEvent) {
        dismiss()
    }

    private func scheduleDismiss() {
        dismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.dismiss()
            }
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoDismissDelay, execute: work)
    }

    private func installSubviews() {
        let titleRow = NSStackView()
        titleRow.orientation = .horizontal
        titleRow.alignment = .firstBaseline
        titleRow.spacing = 8
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "bookmark.fill", accessibilityDescription: nil)
        icon.contentTintColor = .systemTeal
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 14).isActive = true

        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        counterLabel.alignment = .right

        titleRow.addArrangedSubview(icon)
        titleRow.addArrangedSubview(titleLabel)
        titleRow.addArrangedSubview(counterLabel)
        titleRow.setHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textColor = .labelColor
        scroll.documentView = textView

        addSubview(titleRow)
        addSubview(metaLabel)
        addSubview(scroll)
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.maximumNumberOfLines = 1

        NSLayoutConstraint.activate([
            titleRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            titleRow.topAnchor.constraint(equalTo: topAnchor, constant: 12),

            metaLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            metaLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            metaLabel.topAnchor.constraint(equalTo: titleRow.bottomAnchor, constant: 4),

            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: metaLabel.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),

            widthAnchor.constraint(equalToConstant: Self.preferredWidth),
            heightAnchor.constraint(lessThanOrEqualToConstant: Self.maxHeight),
        ])
    }
}
