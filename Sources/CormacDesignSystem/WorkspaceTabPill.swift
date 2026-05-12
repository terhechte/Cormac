import AppKit

/// Accent-tinted workspace pill: dot, title, optional count, optional
/// running indicator, close button. The host wires up selection / close
/// callbacks. Layout is the same shape used today by `WorkspaceTabBarView`
/// — extracted so other tab-shaped surfaces can reuse it.
@MainActor
public final class CormacWorkspaceTabPill: NSView {
    public struct Configuration {
        public var title: String
        public var count: Int?
        public var accentColor: NSColor
        public var hasRunningProcess: Bool
        public var isActive: Bool

        public init(
            title: String,
            count: Int? = nil,
            accentColor: NSColor,
            hasRunningProcess: Bool = false,
            isActive: Bool = false
        ) {
            self.title = title
            self.count = count
            self.accentColor = accentColor
            self.hasRunningProcess = hasRunningProcess
            self.isActive = isActive
        }
    }

    public var onClose: (() -> Void)?

    private let accentDot = CormacAccentDot(color: .clear)
    private let runningDot = CormacAccentDot(color: .clear, diameter: CormacDesign.Size.statusDot)
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton(title: "×", target: nil, action: nil)
    private let contentStack = NSStackView()

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func configure(_ configuration: Configuration) {
        titleLabel.stringValue = configuration.title
        titleLabel.textColor = configuration.isActive ? .labelColor : .secondaryLabelColor

        if let count = configuration.count, count > 0 {
            countLabel.stringValue = "\(count)"
            countLabel.isHidden = false
        } else {
            countLabel.isHidden = true
        }

        accentDot.color = configuration.accentColor
        runningDot.color = configuration.accentColor
        runningDot.isHidden = !configuration.hasRunningProcess

        let backgroundAlpha: CGFloat = configuration.isActive ? 0.38 : 0.14
        layer?.backgroundColor = configuration.accentColor.withAlphaComponent(backgroundAlpha).cgColor
    }

    private func commonInit() {
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(cornerRadius: CormacDesign.CornerRadius.workspaceTab)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        titleLabel.applyCormacLabelStyle(.captionMedium)
        titleLabel.isSelectable = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        countLabel.applyCormacLabelStyle(.caption, color: .tertiaryLabelColor)
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        closeButton.applyCormacButtonStyle(.chrome)
        closeButton.font = .systemFont(ofSize: 11, weight: .semibold)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(handleClose)
        closeButton.setButtonType(.momentaryChange)

        contentStack.orientation = .horizontal
        contentStack.alignment = .centerY
        contentStack.distribution = .fill
        contentStack.spacing = CormacDesign.Padding.WorkspaceTab.itemSpacing
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.edgeInsets = CormacDesign.Padding.WorkspaceTab.content.nsEdgeInsets
        contentStack.setHuggingPriority(.required, for: .horizontal)

        contentStack.addArrangedSubview(accentDot)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(countLabel)
        contentStack.addArrangedSubview(runningDot)
        contentStack.addArrangedSubview(closeButton)

        addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
            heightAnchor.constraint(equalToConstant: CormacDesign.Size.workspaceTabHeight),
            widthAnchor.constraint(lessThanOrEqualToConstant: 200),
        ])
    }

    @objc private func handleClose() {
        onClose?()
    }
}
