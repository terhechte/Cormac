import AppKit

@MainActor
final class FileListContent: NSObject, WorkspaceEntryContent {
    struct FileRow {
        let url: URL
        let name: String
        let isDirectory: Bool
        let size: Int64?
        let modificationDate: Date?
    }

    let rootURL: URL
    private let containerView = NSView()
    private let toolbar = NSView()
    private let pathBar = NSView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let upButton = IconButton(iconName: "arrow.up", size: 26)
    private let openHereButton = IconButton(iconName: "terminal", size: 26)
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()

    private var currentURL: URL
    private var rows: [FileRow] = []

    private(set) var title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onOpenTerminalHere: ((URL) -> Void)?

    init(url: URL) {
        self.rootURL = url
        self.currentURL = url
        self.title = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        super.init()
        setupViews()
        reload()
    }

    private func setupViews() {
        containerView.wantsLayer = true
        containerView.autoresizingMask = [.width, .height]
        containerView.layer?.backgroundColor = Theme.canvas.cgColor

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = Theme.tint(.fileList, alpha: 0.12).cgColor

        let toolbarDivider = HairlineDivider(color: Theme.borderQuiet)
        toolbarDivider.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarDivider)

        upButton.tooltip = "Go up"
        upButton.action = { [weak self] in self?.goUp() }
        openHereButton.tooltip = "Open terminal here"
        openHereButton.action = { [weak self] in self?.openTerminalHere() }

        pathBar.wantsLayer = true
        pathBar.layer?.cornerRadius = Theme.Radius.tile
        pathBar.layer?.cornerCurve = .continuous
        pathBar.layer?.borderWidth = 1
        pathBar.layer?.borderColor = Theme.borderQuiet.cgColor
        pathBar.layer?.backgroundColor = Theme.surfaceInset.cgColor
        pathBar.translatesAutoresizingMaskIntoConstraints = false

        pathLabel.font = Typography.mono(Typography.monoSize, weight: .regular)
        pathLabel.textColor = Theme.textPrimary
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.stringValue = (currentURL.path as NSString).abbreviatingWithTildeInPath
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        pathBar.addSubview(pathLabel)

        upButton.translatesAutoresizingMaskIntoConstraints = false
        openHereButton.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(upButton)
        toolbar.addSubview(pathBar)
        toolbar.addSubview(openHereButton)

        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 20
        tableView.allowsColumnResizing = true
        tableView.style = .inset
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        tableView.dataSource = self
        tableView.delegate = self

        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.title = "Name"
        nameColumn.width = 260
        nameColumn.minWidth = 120
        nameColumn.sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)
        tableView.addTableColumn(nameColumn)

        let sizeColumn = NSTableColumn(identifier: .init("size"))
        sizeColumn.title = "Size"
        sizeColumn.width = 80
        sizeColumn.minWidth = 60
        sizeColumn.sortDescriptorPrototype = NSSortDescriptor(key: "size", ascending: false)
        tableView.addTableColumn(sizeColumn)

        let dateColumn = NSTableColumn(identifier: .init("date"))
        dateColumn.title = "Modified"
        dateColumn.width = 150
        dateColumn.minWidth = 100
        dateColumn.sortDescriptorPrototype = NSSortDescriptor(key: "date", ascending: false)
        tableView.addTableColumn(dateColumn)

        tableView.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(toolbar)
        containerView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 40),

            upButton.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            upButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            pathBar.leadingAnchor.constraint(equalTo: upButton.trailingAnchor, constant: 8),
            pathBar.trailingAnchor.constraint(equalTo: openHereButton.leadingAnchor, constant: -8),
            pathBar.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            pathBar.heightAnchor.constraint(equalToConstant: 26),

            pathLabel.leadingAnchor.constraint(equalTo: pathBar.leadingAnchor, constant: 10),
            pathLabel.trailingAnchor.constraint(equalTo: pathBar.trailingAnchor, constant: -10),
            pathLabel.centerYAnchor.constraint(equalTo: pathBar.centerYAnchor),

            openHereButton.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            openHereButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            toolbarDivider.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            toolbarDivider.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            toolbarDivider.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),

            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])
    }

    private func reload() {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: currentURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )) ?? []

        rows = contents.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return FileRow(
                url: url,
                name: url.lastPathComponent,
                isDirectory: values?.isDirectory ?? false,
                size: values?.fileSize.map(Int64.init),
                modificationDate: values?.contentModificationDate
            )
        }
        applySort()
        tableView.reloadData()
        pathLabel.stringValue = (currentURL.path as NSString).abbreviatingWithTildeInPath

        let newTitle = currentURL.lastPathComponent.isEmpty ? currentURL.path : currentURL.lastPathComponent
        if newTitle != title {
            title = newTitle
            onTitleChange?(newTitle)
        }
    }

    private func applySort() {
        guard let descriptor = tableView.sortDescriptors.first else { return }
        let ascending = descriptor.ascending
        switch descriptor.key {
        case "name":
            rows.sort { a, b in
                let order = a.name.localizedCaseInsensitiveCompare(b.name)
                return ascending ? order == .orderedAscending : order == .orderedDescending
            }
        case "size":
            rows.sort { a, b in
                let lhs = a.size ?? 0
                let rhs = b.size ?? 0
                return ascending ? lhs < rhs : lhs > rhs
            }
        case "date":
            rows.sort { a, b in
                let lhs = a.modificationDate ?? .distantPast
                let rhs = b.modificationDate ?? .distantPast
                return ascending ? lhs < rhs : lhs > rhs
            }
        default:
            break
        }
        // Always keep directories above files for name sort
        if descriptor.key == "name" {
            rows.sort { a, b in
                if a.isDirectory != b.isDirectory {
                    return a.isDirectory
                }
                return false
            }
        }
    }

    @objc private func goUp() {
        let parent = currentURL.deletingLastPathComponent()
        guard parent.path != currentURL.path else { return }
        currentURL = parent
        reload()
    }

    @objc private func openTerminalHere() {
        onOpenTerminalHere?(currentURL)
    }

    @objc private func rowDoubleClicked() {
        let row = tableView.clickedRow
        guard rows.indices.contains(row) else { return }
        let entry = rows[row]
        if entry.isDirectory {
            currentURL = entry.url
            reload()
        } else {
            NSWorkspace.shared.open(entry.url)
        }
    }

    private func cell(for identifier: String) -> NSTableCellView {
        if let reused = tableView.makeView(withIdentifier: .init(identifier), owner: nil) as? NSTableCellView {
            return reused
        }
        let cell = NSTableCellView()
        cell.identifier = NSUserInterfaceItemIdentifier(identifier)
        let text = NSTextField(labelWithString: "")
        text.translatesAutoresizingMaskIntoConstraints = false
        text.font = .systemFont(ofSize: 12)
        text.lineBreakMode = .byTruncatingTail
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    // MARK: - WorkspaceEntryContent

    var view: NSView { containerView }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        tableView.window?.makeFirstResponder(tableView)
    }

    func willClose() {}
}

extension FileListContent: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        applySort()
        tableView.reloadData()
    }
}

extension FileListContent: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row), let id = tableColumn?.identifier.rawValue else {
            return nil
        }
        let entry = rows[row]
        let cellView = cell(for: id + "Cell")

        switch id {
        case "name":
            let prefix = entry.isDirectory ? "\u{f07b}" : "\u{f016}"
            _ = prefix
            // Use a leading SF Symbol rendered as an attributed string for a
            // cleaner look than the emoji fallback.
            let symbol = entry.isDirectory ? "folder.fill" : "doc"
            let tint = entry.isDirectory ? Theme.accent(.fileList) : Theme.textTertiary
            cellView.textField?.attributedStringValue = Self.nameAttributed(
                symbol: symbol,
                tint: tint,
                text: entry.name
            )
            cellView.textField?.alignment = .left
        case "size":
            cellView.textField?.font = Typography.mono(Typography.monoSize, weight: .regular)
            cellView.textField?.textColor = Theme.textTertiary
            cellView.textField?.stringValue = entry.isDirectory ? "—" : Self.byteFormatter.string(fromByteCount: entry.size ?? 0)
            cellView.textField?.alignment = .right
        case "date":
            cellView.textField?.font = Typography.mono(Typography.monoSize, weight: .regular)
            cellView.textField?.textColor = Theme.textTertiary
            if let date = entry.modificationDate {
                cellView.textField?.stringValue = Self.dateFormatter.string(from: date)
            } else {
                cellView.textField?.stringValue = "—"
            }
            cellView.textField?.alignment = .left
        default:
            cellView.textField?.stringValue = ""
        }
        return cellView
    }

    /// Build "[icon] name" as an attributed string with a tinted SF Symbol.
    private static func nameAttributed(symbol: String, tint: NSColor, text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .medium))
        {
            let attachment = NSTextAttachment()
            attachment.image = image.tinted(tint)
            let imgString = NSAttributedString(attachment: attachment)
            result.append(imgString)
            result.append(NSAttributedString(string: "  "))
        }
        result.append(NSAttributedString(string: text, attributes: [
            .font: Typography.body(12, weight: .regular),
            .foregroundColor: Theme.textPrimary,
        ]))
        return result
    }
}
