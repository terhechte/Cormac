import AppKit
import CormacDesignSystem

@MainActor
final class NoWorkspacesEmptyStateView: NSView {
    var onCreateWorkspace: (() -> Void)?
    var onOpenFolder: (() -> Void)?
    var onOpenRecentFolder: ((URL) -> Void)?

    private let titleLabel = NSTextField(labelWithString: "No workspaces open")
    private let subtitleLabel = NSTextField(labelWithString: "Create a workspace to start working, or pick one of your recent folders.")
    private let createButton = NSButton(title: "Create Workspace", target: nil, action: nil)
    private let openFolderButton = NSButton(title: "Open Folder…", target: nil, action: nil)
    private let recentHeader = NSTextField(labelWithString: "Recent folders")
    private let recentStack = NSStackView()
    private let rootStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyCormacLayer(backgroundColor: CormacDesign.Color.appBackground)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyTheme() {
        layer?.backgroundColor = CormacDesign.Color.appBackground.cgColor
        titleLabel.applyCormacLabelStyle(.largeTitle)
        subtitleLabel.applyCormacLabelStyle(.body, color: .secondaryLabelColor)
        recentHeader.applyCormacLabelStyle(.captionMedium, color: .tertiaryLabelColor)
    }

    private func setupViews() {
        rootStack.orientation = .vertical
        rootStack.alignment = .centerX
        rootStack.spacing = 14
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.applyCormacLabelStyle(.largeTitle)
        subtitleLabel.applyCormacLabelStyle(.body)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.maximumNumberOfLines = 2

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 10
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        createButton.bezelStyle = .rounded
        createButton.keyEquivalent = "\r"
        createButton.target = self
        createButton.action = #selector(handleCreateWorkspace)

        openFolderButton.bezelStyle = .rounded
        openFolderButton.target = self
        openFolderButton.action = #selector(handleOpenFolder)

        buttonRow.addArrangedSubview(createButton)
        buttonRow.addArrangedSubview(openFolderButton)

        recentHeader.applyCormacLabelStyle(.captionMedium)
        recentHeader.textColor = .tertiaryLabelColor

        recentStack.orientation = .vertical
        recentStack.alignment = .leading
        recentStack.spacing = 4
        recentStack.translatesAutoresizingMaskIntoConstraints = false

        rootStack.addArrangedSubview(titleLabel)
        rootStack.addArrangedSubview(subtitleLabel)
        rootStack.addArrangedSubview(buttonRow)
        rootStack.addArrangedSubview(recentHeader)
        rootStack.addArrangedSubview(recentStack)

        addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            rootStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            subtitleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            recentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])

        updateRecents([])
    }

    func updateRecents(_ urls: [URL]) {
        for view in recentStack.arrangedSubviews {
            recentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let hasRecents = !urls.isEmpty
        recentHeader.isHidden = !hasRecents
        recentStack.isHidden = !hasRecents

        for url in urls {
            let button = NSButton(title: "", target: self, action: #selector(handleRecent(_:)))
            button.bezelStyle = .inline
            button.isBordered = false
            button.contentTintColor = .secondaryLabelColor
            button.alignment = .left
            button.font = CormacLabelStyle.caption.font
            button.attributedTitle = Self.recentTitle(for: url)
            button.setButtonType(.momentaryChange)
            button.target = self
            button.action = #selector(handleRecent(_:))
            button.identifier = NSUserInterfaceItemIdentifier(url.path)
            recentStack.addArrangedSubview(button)
        }
    }

    private static func recentTitle(for url: URL) -> NSAttributedString {
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        let displayPath = (url.path as NSString).abbreviatingWithTildeInPath
        let attributed = NSMutableAttributedString(
            string: name,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ]
        )
        attributed.append(NSAttributedString(
            string: "   \(displayPath)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        ))
        return attributed
    }

    @objc private func handleCreateWorkspace() {
        onCreateWorkspace?()
    }

    @objc private func handleOpenFolder() {
        onOpenFolder?()
    }

    @objc private func handleRecent(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        onOpenRecentFolder?(url)
    }
}
