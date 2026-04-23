import AppKit

@MainActor
final class CommandPaletteController: NSObject {
    static let contentWidth: CGFloat = 600
    static let contentHeight: CGFloat = 420

    private let contentView: CommandPaletteContentView
    private let searchField = NSSearchField()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var router: CommandRouter?
    private var results: [Command] = []
    private weak var activeHost: WorkspaceOverlayHost?
    private var restrictedSection: Command.Section?

    override init() {
        contentView = CommandPaletteContentView(
            frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight)
        )
        super.init()
        setupViews()

        contentView.onCancel = { [weak self] in self?.dismiss() }
    }

    func show(
        router: CommandRouter,
        in host: WorkspaceOverlayHost?,
        restrictTo section: Command.Section? = nil,
        placeholder: String = "Type a command…"
    ) {
        guard let host else { return }
        self.router = router
        self.restrictedSection = section
        searchField.stringValue = ""
        searchField.placeholderString = placeholder
        refreshResults()

        activeHost = host
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.present(contentView, width: Self.contentWidth, height: Self.contentHeight)
        host.window?.makeFirstResponder(searchField)
    }

    func dismiss() {
        activeHost?.dismiss()
    }

    private func handleHostDismiss() {
        router = nil
        restrictedSection = nil
        activeHost = nil
    }

    private func setupViews() {
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = 12
        contentView.layer?.masksToBounds = true

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(background)

        searchField.placeholderString = "Type a command…"
        searchField.font = NSFont.systemFont(ofSize: 15)
        searchField.bezelStyle = .roundedBezel
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.drawsBackground = false
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(searchField)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(divider)

        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.rowHeight = 38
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
        contentView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            background.topAnchor.constraint(equalTo: contentView.topAnchor),
            background.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            searchField.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            searchField.heightAnchor.constraint(equalToConstant: 32),

            divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            divider.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            divider.heightAnchor.constraint(equalToConstant: 1),

            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    private func refreshResults() {
        guard let router else {
            results = []
            tableView.reloadData()
            return
        }
        results = router.search(searchField.stringValue, restrictTo: restrictedSection)
        tableView.reloadData()
        if !results.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
    }

    @objc private func runSelected() {
        let row = tableView.selectedRow
        guard results.indices.contains(row) else { return }
        let command = results[row]
        dismiss()
        // Dispatch to the next runloop turn so the overlay fully tears
        // down before the action fires (some actions open their own
        // sheets/panels).
        DispatchQueue.main.async {
            command.handler()
        }
    }

    private func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let current = tableView.selectedRow
        let next = max(0, min(results.count - 1, current + delta))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }
}

extension CommandPaletteController: NSSearchFieldDelegate {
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
    func numberOfRows(in tableView: NSTableView) -> Int {
        results.count
    }
}

extension CommandPaletteController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let cell = CommandResultCellView()
        cell.configure(with: results[row])
        return cell
    }
}

/// Root content view for the Command Palette. Owns a single cancel hook so
/// the overlay host's `cancelOperation` can reach the controller.
@MainActor
private final class CommandPaletteContentView: NSView {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override var acceptsFirstResponder: Bool { true }
}

@MainActor
private final class CommandResultCellView: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let keybindLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        subtitleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitleLabel)

        keybindLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        keybindLabel.textColor = .secondaryLabelColor
        keybindLabel.alignment = .right
        keybindLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(keybindLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: keybindLabel.leadingAnchor, constant: -8),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: keybindLabel.leadingAnchor, constant: -8),

            keybindLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            keybindLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            keybindLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
        ])
    }

    func configure(with command: Command) {
        titleLabel.stringValue = command.title
        var subtitleParts: [String] = [command.section.title]
        if let subtitle = command.subtitle, !subtitle.isEmpty {
            subtitleParts.append(subtitle)
        }
        subtitleLabel.stringValue = subtitleParts.joined(separator: " · ")
        keybindLabel.stringValue = command.keybindHint ?? ""
    }
}
