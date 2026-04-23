import AppKit

/// Large-tile empty-workspace landing page. The action tiles stand in for
/// the wireframed grid; recent folders hang below as designed rows.
@MainActor
final class WorkspaceEmptyStateView: NSView {
    var onNewTerminal: (() -> Void)?
    var onOpenFolder: (() -> Void)?
    var onOpenRecentFolder: ((URL) -> Void)?
    var onResumeSession: (() -> Void)?
    var onCloneRepo: (() -> Void)?

    private let wordmarkLabel = NSTextField(labelWithString: "CORMAC")
    private let taglineLabel = NSTextField(labelWithString: "multiplexed terminals · agent sessions · designed")
    private let tileGrid = NSGridView()
    private let recentTitleRow = NSStackView()
    private let recentTitle = NSTextField(labelWithString: "Recent folders")
    private let recentCount = NSTextField(labelWithString: "")
    private let recentStack = NSStackView()
    private let rootStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.canvas.cgColor
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        // --- Wordmark + tagline ---
        wordmarkLabel.font = Typography.mono(28, weight: .bold)
        wordmarkLabel.textColor = Theme.textPrimary
        wordmarkLabel.alignment = .center
        wordmarkLabel.translatesAutoresizingMaskIntoConstraints = false

        taglineLabel.font = Typography.mono(Typography.secondarySize, weight: .regular)
        taglineLabel.textColor = Theme.textTertiary
        taglineLabel.alignment = .center
        taglineLabel.translatesAutoresizingMaskIntoConstraints = false

        // --- Action tiles ---
        let terminalTile = ActionTileView(
            icon: "terminal",
            title: "New Terminal",
            subtitle: "Ghostty-backed shell",
            accentRole: .terminal
        )
        terminalTile.action = { [weak self] in self?.onNewTerminal?() }

        let folderTile = ActionTileView(
            icon: "folder",
            title: "Open Folder",
            subtitle: "Root this workspace",
            accentRole: .fileList
        )
        folderTile.action = { [weak self] in self?.onOpenFolder?() }

        let cloneTile = ActionTileView(
            icon: "arrow.down.circle",
            title: "Clone Repo",
            subtitle: "Start from a remote",
            accentRole: .web
        )
        cloneTile.action = { [weak self] in self?.onCloneRepo?() }

        let resumeTile = ActionTileView(
            icon: "clock.arrow.circlepath",
            title: "Resume Session",
            subtitle: "Past agent conversations",
            accentRole: .agent
        )
        resumeTile.action = { [weak self] in self?.onResumeSession?() }

        tileGrid.addRow(with: [terminalTile, folderTile])
        tileGrid.addRow(with: [cloneTile, resumeTile])
        tileGrid.rowSpacing = 14
        tileGrid.columnSpacing = 14
        tileGrid.translatesAutoresizingMaskIntoConstraints = false
        for i in 0..<tileGrid.numberOfColumns {
            tileGrid.column(at: i).xPlacement = .fill
        }

        // --- Recent folders ---
        recentTitle.font = Typography.mono(Typography.technicalSize, weight: .semibold)
        recentTitle.textColor = Theme.textMuted
        recentCount.font = Typography.mono(Typography.technicalSize, weight: .regular)
        recentCount.textColor = Theme.textTertiary
        recentTitleRow.orientation = .horizontal
        recentTitleRow.alignment = .centerY
        recentTitleRow.spacing = 8
        recentTitleRow.addArrangedSubview(recentTitle)
        recentTitleRow.addArrangedSubview(recentCount)
        recentTitleRow.translatesAutoresizingMaskIntoConstraints = false

        recentStack.orientation = .vertical
        recentStack.alignment = .leading
        recentStack.spacing = 4
        recentStack.distribution = .fill
        recentStack.translatesAutoresizingMaskIntoConstraints = false

        // --- Root assembly ---
        rootStack.orientation = .vertical
        rootStack.alignment = .centerX
        rootStack.spacing = 28
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(wordmarkLabel)
        rootStack.addArrangedSubview(taglineLabel)
        rootStack.addArrangedSubview(tileGrid)
        rootStack.setCustomSpacing(8, after: wordmarkLabel)
        rootStack.addArrangedSubview(recentTitleRow)
        rootStack.addArrangedSubview(recentStack)
        rootStack.setCustomSpacing(10, after: recentTitleRow)

        addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            rootStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            rootStack.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            recentStack.widthAnchor.constraint(equalToConstant: 520),
            recentTitleRow.leadingAnchor.constraint(equalTo: recentStack.leadingAnchor),
        ])

        updateRecents([])
    }

    func updateRecents(_ urls: [URL]) {
        for view in recentStack.arrangedSubviews {
            recentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let hasRecents = !urls.isEmpty
        recentTitleRow.isHidden = !hasRecents
        recentStack.isHidden = !hasRecents
        recentCount.stringValue = hasRecents ? "· \(urls.count)" : ""

        for url in urls {
            let row = RecentFolderRow(url: url)
            row.onClick = { [weak self] url in self?.onOpenRecentFolder?(url) }
            recentStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: recentStack.widthAnchor).isActive = true
        }
    }
}

// MARK: - ActionTileView

@MainActor
private final class ActionTileView: HoverableView {
    var action: (() -> Void)?
    private let iconWell = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let accentRole: Theme.AccentRole

    init(icon: String, title: String, subtitle: String, accentRole: Theme.AccentRole) {
        self.accentRole = accentRole
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.card
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false

        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = Theme.Radius.tile
        iconWell.layer?.cornerCurve = .continuous
        iconWell.layer?.borderWidth = 1
        iconWell.layer?.borderColor = Theme.accent(accentRole).withAlphaComponent(0.55).cgColor
        iconWell.layer?.backgroundColor = Theme.tint(accentRole, alpha: 0.18).cgColor
        iconWell.translatesAutoresizingMaskIntoConstraints = false

        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.contentTintColor = Theme.accent(accentRole)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = Typography.body(Typography.bodySize, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.stringValue = subtitle
        subtitleLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        subtitleLabel.textColor = Theme.textTertiary
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconWell)
        addSubview(titleLabel)
        addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 260),
            heightAnchor.constraint(equalToConstant: 96),

            iconWell.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            iconWell.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWell.widthAnchor.constraint(equalToConstant: 38),
            iconWell.heightAnchor.constraint(equalToConstant: 38),

            iconView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.leadingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: 14),
            titleLabel.topAnchor.constraint(equalTo: iconWell.topAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
        ])

        onHoverChange = { [weak self] hovering in self?.refresh(hovering: hovering) }
        refresh(hovering: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { action?() }

    private func refresh(hovering: Bool) {
        if hovering {
            layer?.backgroundColor = Theme.surfaceElevated.cgColor
            layer?.borderColor = Theme.accent(accentRole).withAlphaComponent(0.5).cgColor
        } else {
            layer?.backgroundColor = Theme.surfaceInset.cgColor
            layer?.borderColor = Theme.borderQuiet.cgColor
        }
    }
}

// MARK: - RecentFolderRow

@MainActor
private final class RecentFolderRow: HoverableView {
    var onClick: ((URL) -> Void)?
    private let url: URL
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")

    init(url: URL) {
        self.url = url
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.tile
        translatesAutoresizingMaskIntoConstraints = false

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        iconView.contentTintColor = Theme.accent(.fileList)

        nameLabel.stringValue = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        nameLabel.font = Typography.body(Typography.bodySize, weight: .medium)
        nameLabel.textColor = Theme.textPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        pathLabel.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        pathLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        pathLabel.textColor = Theme.textTertiary
        pathLabel.lineBreakMode = .byTruncatingTail
        pathLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(pathLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 36),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),
            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            pathLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 12),
            pathLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            pathLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        onHoverChange = { [weak self] hovering in
            self?.layer?.backgroundColor = (hovering ? Theme.surfaceHover : .clear).cgColor
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        onClick?(url)
    }
}
