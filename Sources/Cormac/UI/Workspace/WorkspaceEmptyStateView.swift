import AppKit

@MainActor
final class WorkspaceEmptyStateView: NSView {
    var onNewTerminal: (() -> Void)?
    var onOpenFolder: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "No entries in this workspace")
    private let subtitleLabel = NSTextField(labelWithString: "Create a terminal or root the workspace in a folder before you start.")
    private let newTerminalButton = NSButton(title: "New Terminal", target: nil, action: nil)
    private let openFolderButton = NSButton(title: "Open Folder…", target: nil, action: nil)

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
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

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

        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(subtitleLabel)
        stack.addArrangedSubview(buttonRow)

        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            subtitleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])
    }

    @objc private func handleNewTerminal() {
        onNewTerminal?()
    }

    @objc private func handleOpenFolder() {
        onOpenFolder?()
    }
}
