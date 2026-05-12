import AppKit

/// Composer overlay chrome: rounded card with composer-specific border/
/// shadow + helpers for the prompt and response bubbles inside it.
@MainActor
public final class CormacComposerSurface: NSView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = CormacDesign.CornerRadius.composer
        layer?.borderWidth = 1
        layer?.borderColor = CormacDesign.Color.composerBorder.cgColor
        layer?.backgroundColor = CormacDesign.Color.composerBackground.cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.25
        layer?.shadowRadius = 18
        layer?.shadowOffset = NSSize(width: 0, height: -4)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func applyTheme() {
        layer?.cornerRadius = CormacDesign.CornerRadius.composer
        layer?.borderColor = CormacDesign.Color.composerBorder.cgColor
        layer?.backgroundColor = CormacDesign.Color.composerBackground.cgColor
    }
}

@MainActor
public enum CormacComposerStyling {
    public static func applyPromptScrollStyle(_ scrollView: NSScrollView) {
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = CormacDesign.CornerRadius.overlay
        scrollView.layer?.backgroundColor = CormacDesign.Color.composerPromptBackground.cgColor
        scrollView.layer?.borderWidth = 1
        scrollView.layer?.borderColor = CormacDesign.Color.composerPromptBorder.cgColor
    }

    public static func applyResponseBoxStyle(_ view: NSView) {
        view.applyCormacLayer(
            backgroundColor: CormacDesign.Color.composerResponseBackground,
            cornerRadius: CormacDesign.CornerRadius.overlay
        )
    }
}

/// Translucent contextual help bubble: dark background, hairline border,
/// optional title + body label. The vim-mode help overlay is the
/// canonical caller.
@MainActor
public final class CormacHelpOverlay: NSView {
    public let titleLabel = NSTextField(labelWithString: "")
    public let bodyLabel = NSTextField(labelWithString: "")
    public let inset: CGFloat = CormacDesign.Padding.Overlay.helpContent

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyCormacLayer(
            backgroundColor: CormacDesign.Color.helpBackground,
            cornerRadius: CormacDesign.CornerRadius.overlay,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )

        titleLabel.applyCormacLabelStyle(.captionSemibold, color: .labelColor)
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        addSubview(titleLabel)

        bodyLabel.applyCormacLabelStyle(.monospaceSmall, color: .secondaryLabelColor)
        bodyLabel.isBordered = false
        bodyLabel.drawsBackground = false
        bodyLabel.maximumNumberOfLines = 0
        bodyLabel.lineBreakMode = .byWordWrapping
        addSubview(bodyLabel)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func applyTheme() {
        layer?.backgroundColor = CormacDesign.Color.helpBackground.cgColor
        layer?.cornerRadius = CormacDesign.CornerRadius.overlay
        layer?.borderColor = CormacDesign.Color.elevatedBorder.cgColor
        needsLayout = true
    }

    public override func layout() {
        super.layout()
        let titleHeight = titleLabel.intrinsicContentSize.height
        titleLabel.frame = NSRect(
            x: inset,
            y: bounds.height - inset - titleHeight,
            width: max(0, bounds.width - inset * 2),
            height: titleHeight
        )

        let textTop = titleLabel.frame.minY - 8
        bodyLabel.preferredMaxLayoutWidth = max(0, bounds.width - inset * 2)
        bodyLabel.frame = NSRect(
            x: inset,
            y: inset,
            width: max(0, bounds.width - inset * 2),
            height: max(0, textTop - inset)
        )
    }
}

/// Quick-terminal slide-up panel chrome: bordered card with a top
/// resize-handle row that hosts a close button.
@MainActor
public enum CormacQuickTerminalStyling {
    public static let handleHeight: CGFloat = 6

    public static func applyPanelStyle(_ view: NSView) {
        view.applyCormacLayer(
            backgroundColor: CormacDesign.Color.cardBackground,
            borderColor: CormacDesign.Color.quickTerminalBorder,
            borderWidth: 1
        )
    }
}

/// Idle/recording field for capturing a single keyboard chord. The
/// embedding view drives `setRecording(_:)` and renders the actual label
/// itself — this just owns the colored box.
@MainActor
public final class CormacKeyRecorderField: NSView {
    public let label = NSTextField(labelWithString: "")

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = CormacDesign.CornerRadius.control
        layer?.borderWidth = 1
        setRecording(false)

        label.translatesAutoresizingMaskIntoConstraints = false
        label.alignment = .center
        label.applyCormacLabelStyle(.caption, color: .labelColor)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: CormacDesign.Padding.Overlay.keyRecorderHorizontal),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -CormacDesign.Padding.Overlay.keyRecorderHorizontal),
        ])
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func applyTheme(recording: Bool) {
        layer?.cornerRadius = CormacDesign.CornerRadius.control
        setRecording(recording)
    }

    public func setRecording(_ recording: Bool) {
        if recording {
            layer?.backgroundColor = CormacDesign.Color.keyRecorderRecordingBackground.cgColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        } else {
            layer?.backgroundColor = CormacDesign.Color.keyRecorderIdleBackground.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
