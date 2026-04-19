import AppKit

@MainActor
final class WorkspaceEmptyStateView: NSView {
    var onNewTerminal: (() -> Void)?
    var onOpenFolder: (() -> Void)?
    var onOpenRecentFolder: ((URL) -> Void)?

    private let titleLabel = NSTextField(labelWithString: "No entries in this workspace")
    private let subtitleLabel = NSTextField(labelWithString: "Create a terminal or root the workspace in a folder before you start.")
    private let newTerminalButton = NSButton(title: "New Terminal", target: nil, action: nil)
    private let openFolderButton = NSButton(title: "Open Folder…", target: nil, action: nil)
    private let recentHeader = NSTextField(labelWithString: "Recent folders")
    private let recentStack = NSStackView()
    private let rootStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1.0).cgColor
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        rootStack.orientation = .vertical
        rootStack.alignment = .centerX
        rootStack.spacing = 14
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.maximumNumberOfLines = 2

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 10
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        newTerminalButton.bezelStyle = .rounded
        newTerminalButton.target = self
        newTerminalButton.action = #selector(handleNewTerminal)

        openFolderButton.bezelStyle = .rounded
        openFolderButton.target = self
        openFolderButton.action = #selector(handleOpenFolder)

        buttonRow.addArrangedSubview(newTerminalButton)
        buttonRow.addArrangedSubview(openFolderButton)

        recentHeader.font = .systemFont(ofSize: 11, weight: .medium)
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
            button.font = .systemFont(ofSize: 12)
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

    @objc private func handleNewTerminal() {
        onNewTerminal?()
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
