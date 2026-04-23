import AppKit

/// A palette row is either a group header (non-selectable) or a real command.
private enum PaletteRow {
    case header(String, Int)
    case command(Command)

    var isHeader: Bool {
        if case .header = self { return true }
        return false
    }
}

@MainActor
final class CommandPaletteController: NSObject {
    private let panel: CommandPalettePanel
    private let overlay = CardView()
    private let searchIcon = NSImageView()
    private let searchField = NSTextField()
    private let paletteHint = KeybindBadge(keyEquivalent: "⌘K")
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let footerHints = FooterHintRow()
    private let divider = HairlineDivider(color: Theme.borderQuiet)
    private let footerDivider = HairlineDivider(color: Theme.borderQuiet)
    private var router: CommandRouter?
    private var rows: [PaletteRow] = []
    private weak var previousKeyWindow: NSWindow?
    private var restrictedSection: Command.Section?

    override init() {
        let contentRect = NSRect(x: 0, y: 0, width: 620, height: 460)
        panel = CommandPalettePanel(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.isMovableByWindowBackground = true

        setupViews()
    }

    func show(
        router: CommandRouter,
        over window: NSWindow?,
        restrictTo section: Command.Section? = nil,
        placeholder: String = "Type a command…"
    ) {
        self.router = router
        self.restrictedSection = section
        previousKeyWindow = window
        searchField.stringValue = ""
        searchField.placeholderString = placeholder
        refreshResults()

        if let window {
            let panelFrame = panel.frame
            let target = NSRect(
                x: window.frame.midX - panelFrame.width / 2,
                y: window.frame.midY - panelFrame.height / 2 + 80,
                width: panelFrame.width,
                height: panelFrame.height
            )
            panel.setFrame(target, display: false)
        } else {
            panel.center()
        }

        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
    }

    func dismiss() {
        panel.orderOut(nil)
        previousKeyWindow?.makeKey()
        router = nil
        restrictedSection = nil
    }

    private func setupViews() {
        guard let contentView = panel.contentView else { return }
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor

        overlay.fill = Theme.surfaceElevated
        overlay.cornerRadius = Theme.Radius.panel
        overlay.borderColor = Theme.accent(.palette).withAlphaComponent(0.8)
        overlay.borderWidth = Theme.Stroke.active
        overlay.cardShadow = Theme.Shadows.overlay
        overlay.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(overlay)

        let iconConfig = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        searchIcon.image = NSImage(systemSymbolName: "command", accessibilityDescription: nil)?
            .withSymbolConfiguration(iconConfig)
        searchIcon.contentTintColor = Theme.accent(.palette)
        searchIcon.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(searchIcon)

        searchField.placeholderString = "Type a command…"
        searchField.font = Typography.title(16, weight: .semibold)
        searchField.textColor = Theme.textPrimary
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.drawsBackground = false
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(searchField)

        paletteHint.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(paletteHint)

        divider.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(divider)

        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.rowHeight = 42
        tableView.allowsEmptySelection = false
        tableView.allowsMultipleSelection = false
        tableView.target = self
        tableView.doubleAction = #selector(runSelected)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.style = .plain

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(scrollView)

        footerDivider.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(footerDivider)

        footerHints.translatesAutoresizingMaskIntoConstraints = false
        footerHints.setHints([
            ("↵", "run"),
            ("↑↓", "navigate"),
            ("⎋", "close"),
        ])
        overlay.addSubview(footerHints)

        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: contentView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            searchIcon.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 18),
            searchIcon.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            searchIcon.widthAnchor.constraint(equalToConstant: 18),
            searchIcon.heightAnchor.constraint(equalToConstant: 18),

            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: paletteHint.leadingAnchor, constant: -10),
            searchField.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 18),
            searchField.heightAnchor.constraint(equalToConstant: 34),

            paletteHint.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -18),
            paletteHint.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),

            divider.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            divider.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 14),

            scrollView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerDivider.topAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: footerHints.topAnchor, constant: -10),

            footerHints.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -16),
            footerHints.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -14),
        ])
    }

    private func refreshResults() {
        guard let router else {
            rows = []
            tableView.reloadData()
            return
        }
        let commands = router.search(searchField.stringValue, restrictTo: restrictedSection)
        // Group by section in the order they appear in Command.Section. Only
        // emit non-empty groups.
        var grouped: [Command.Section: [Command]] = [:]
        for command in commands {
            grouped[command.section, default: []].append(command)
        }
        rows = []
        for section in Command.Section.allCases {
            let list = grouped[section] ?? []
            guard !list.isEmpty else { continue }
            rows.append(.header(section.title.uppercased(), list.count))
            for command in list { rows.append(.command(command)) }
        }
        tableView.reloadData()
        selectFirstSelectableRow()
    }

    private func selectFirstSelectableRow() {
        if let index = rows.firstIndex(where: { !$0.isHeader }) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            tableView.scrollRowToVisible(index)
        }
    }

    @objc private func runSelected() {
        let row = tableView.selectedRow
        guard rows.indices.contains(row) else { return }
        guard case .command(let command) = rows[row] else { return }
        dismiss()
        DispatchQueue.main.async {
            command.handler()
        }
    }

    private func moveSelection(by delta: Int) {
        guard !rows.isEmpty else { return }
        let current = tableView.selectedRow
        var next = current + delta
        while rows.indices.contains(next), rows[next].isHeader {
            next += delta
        }
        guard rows.indices.contains(next) else { return }
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }
}

extension CommandPaletteController: NSSearchFieldDelegate, NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        refreshResults()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1); return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1); return true
        case #selector(NSResponder.insertNewline(_:)):
            runSelected(); return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss(); return true
        default:
            return false
        }
    }
}

extension CommandPaletteController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
}

extension CommandPaletteController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .header(let title, let count):
            let header = PaletteGroupHeaderView()
            header.configure(title: title, count: count)
            return header
        case .command(let command):
            let cell = CommandResultCellView()
            cell.configure(with: command)
            return cell
        }
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard rows.indices.contains(row) else { return 42 }
        return rows[row].isHeader ? 26 : 42
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        return !rows[row].isHeader
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        return rows[row].isHeader
    }
}

final class CommandPalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class PaletteGroupHeaderView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let divider = HairlineDivider(color: Theme.borderQuiet)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        label.font = Typography.mono(Typography.technicalSize, weight: .semibold)
        label.textColor = Theme.textMuted
        countLabel.font = Typography.mono(Typography.technicalSize, weight: .medium)
        countLabel.textColor = Theme.textTertiary
        label.translatesAutoresizingMaskIntoConstraints = false
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        addSubview(countLabel)
        addSubview(divider)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 4),
            countLabel.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
            countLabel.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, count: Int) {
        label.stringValue = title
        countLabel.stringValue = "· \(count)"
    }
}

@MainActor
private final class CommandResultCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let keybindPill = ChipView(style: .outline, mono: true)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        titleLabel.font = Typography.body(Typography.bodySize, weight: .medium)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        subtitleLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        subtitleLabel.textColor = Theme.textTertiary
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitleLabel)

        keybindPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(keybindPill)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: keybindPill.leadingAnchor, constant: -8),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: keybindPill.leadingAnchor, constant: -8),

            keybindPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            keybindPill.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func configure(with command: Command) {
        titleLabel.stringValue = command.title
        if let subtitle = command.subtitle, !subtitle.isEmpty {
            subtitleLabel.stringValue = subtitle
            subtitleLabel.isHidden = false
        } else {
            subtitleLabel.isHidden = true
        }

        let (symbol, role) = iconForCommand(command)
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.contentTintColor = Theme.accent(role)

        if let hint = command.keybindHint, !hint.isEmpty {
            keybindPill.text = hint
            keybindPill.isHidden = false
        } else {
            keybindPill.isHidden = true
        }
    }

    private func iconForCommand(_ command: Command) -> (String, Theme.AccentRole) {
        switch command.section {
        case .action: return ("bolt", .terminal)
        case .navigate: return ("arrow.right.circle", .web)
        case .open: return ("plus.square.on.square", .search)
        case .recent: return ("folder", .fileList)
        }
    }
}
