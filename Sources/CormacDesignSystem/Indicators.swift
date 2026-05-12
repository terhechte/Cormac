import AppKit

/// Solid colored dot used for kind indicators and accent badges. Sized via
/// `CormacDesign.Size.kindDot` (default), `Size.statusDot`, or any
/// caller-provided diameter.
@MainActor
public final class CormacAccentDot: NSView {
    public var color: NSColor {
        didSet { layer?.backgroundColor = color.cgColor }
    }

    public init(color: NSColor, diameter: CGFloat = CormacDesign.Size.kindDot) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(backgroundColor: color, cornerRadius: diameter / 2)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter),
        ])
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// `.systemGreen` running-process dot. Used in card headers, workspace
/// pills, and the minimap.
@MainActor
public final class CormacRunningIndicator: NSView {
    public init(diameter: CGFloat = CormacDesign.Size.statusDot) {
        super.init(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(
            backgroundColor: CormacDesign.Color.runningIndicator,
            cornerRadius: diameter / 2
        )
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter),
        ])
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Bordered oval used by the minimap to show single-letter jump targets,
/// reusable for any "press X to jump" affordance. Tracks an active
/// state so the consumer can recolor the border/letter without rebuilding.
@MainActor
public final class CormacLetterPill: NSView {
    public enum State {
        case idle
        case active
        case pending
    }

    private let label = NSTextField(labelWithString: "")

    public var letter: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    public var state: State = .idle {
        didSet { updateAppearance() }
    }

    public init(letter: String = "", state: State = .idle) {
        self.state = state
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        label.stringValue = letter
        label.applyCormacLabelStyle(.monospaceBodyBold, color: .secondaryLabelColor)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        applyCormacLayer(
            backgroundColor: CormacDesign.Color.minimapLetterPillBackground,
            cornerRadius: CormacDesign.CornerRadius.pill,
            borderColor: CormacDesign.Color.minimapTileBorder,
            borderWidth: 1
        )

        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: CormacDesign.Size.letterPillMinWidth),
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.letterPillHeight),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CormacDesign.Padding.small),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -CormacDesign.Padding.small),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        updateAppearance()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateAppearance() {
        switch state {
        case .pending:
            label.textColor = CormacDesign.Color.pendingBorder
            layer?.borderColor = CormacDesign.Color.pendingBorder.withAlphaComponent(0.5).cgColor
        case .active:
            label.textColor = CormacDesign.Color.vimModeAccent
            layer?.borderColor = CormacDesign.Color.runningIndicator.withAlphaComponent(0.5).cgColor
        case .idle:
            label.textColor = .secondaryLabelColor
            layer?.borderColor = CormacDesign.Color.minimapTileBorder.cgColor
        }
    }
}
