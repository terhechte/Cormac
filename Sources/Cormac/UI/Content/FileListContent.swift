import AppKit
import CormacDesignSystem
import CormacVimBindings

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
    var currentDirectoryURL: URL { currentURL }
    private let containerView = NSView()
    private let toolbar = CormacToolbarView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let upButton = NSButton(title: "↑", target: nil, action: nil)
    private let openHereButton = NSButton(title: "Terminal Here", target: nil, action: nil)
    private let scrollView = NSScrollView()
    private let tableView = FileListTableView()

    private var currentURL: URL
    private var rows: [FileRow] = []
    private var visualAnchorRow: Int?
    // nonisolated(unsafe) so the deinit backstop can remove the observer;
    // removeObserver is thread-safe and the token is only mutated on main.
    private nonisolated(unsafe) var themeObserverToken: NSObjectProtocol?

    private(set) var title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onOpenTerminalHere: ((URL) -> Void)?
    var onOpenFile: ((URL) -> Void)?
    var onFileContextMenu: ((URL, URL, NSView, NSPoint) -> Void)?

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

        upButton.applyCormacButtonStyle(.toolbar)
        upButton.target = self
        upButton.action = #selector(goUp)

        openHereButton.applyCormacButtonStyle(.toolbarCompact)
        openHereButton.target = self
        openHereButton.action = #selector(openTerminalHere)

        pathLabel.applyCormacLabelStyle(.captionMedium)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.stringValue = currentURL.path

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toolStack = NSStackView(views: [upButton, pathLabel, spacer, openHereButton])
        toolStack.orientation = .horizontal
        toolStack.spacing = 8
        toolStack.alignment = .centerY
        toolStack.distribution = .fill
        toolStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolStack)

        tableView.usesAlternatingRowBackgroundColors = false
        tableView.rowHeight = 20
        tableView.allowsColumnResizing = true
        tableView.allowsMultipleSelection = true
        tableView.style = .inset
        tableView.selectionHighlightStyle = .regular
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.onContextMenu = { [weak self] row, event in
            self?.showContextMenu(row: row, event: event)
        }

        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.title = "Name"
        nameColumn.headerCell = FileListHeaderCell(textCell: "Name")
        nameColumn.width = 260
        nameColumn.minWidth = 120
        nameColumn.sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)
        tableView.addTableColumn(nameColumn)

        let sizeColumn = NSTableColumn(identifier: .init("size"))
        sizeColumn.title = "Size"
        sizeColumn.headerCell = FileListHeaderCell(textCell: "Size")
        sizeColumn.headerCell.alignment = .right
        sizeColumn.width = 80
        sizeColumn.minWidth = 60
        sizeColumn.sortDescriptorPrototype = NSSortDescriptor(key: "size", ascending: false)
        tableView.addTableColumn(sizeColumn)

        let dateColumn = NSTableColumn(identifier: .init("date"))
        dateColumn.title = "Modified"
        dateColumn.headerCell = FileListHeaderCell(textCell: "Modified")
        dateColumn.width = 150
        dateColumn.minWidth = 100
        dateColumn.sortDescriptorPrototype = NSSortDescriptor(key: "date", ascending: false)
        tableView.addTableColumn(dateColumn)

        tableView.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(toolbar)
        containerView.addSubview(scrollView)
        installThemeObserver()
        applyTheme()

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 30),

            toolStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            toolStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])
    }

    func reload() {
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
        pathLabel.stringValue = currentURL.path

        let newTitle = currentURL.lastPathComponent.isEmpty ? currentURL.path : currentURL.lastPathComponent
        if newTitle != title {
            title = newTitle
            onTitleChange?(newTitle)
        }
    }

    var canGoUp: Bool {
        currentURL.deletingLastPathComponent().path != currentURL.path
    }

    var hasRows: Bool {
        !rows.isEmpty
    }

    var hasSelection: Bool {
        !tableView.selectedRowIndexes.isEmpty
    }

    private func showContextMenu(row: Int, event: NSEvent) {
        guard rows.indices.contains(row) else { return }
        let point = tableView.convert(event.locationInWindow, from: nil)
        onFileContextMenu?(rows[row].url, currentURL, tableView, point)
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

    @objc func goUp() {
        let parent = currentURL.deletingLastPathComponent()
        guard parent.path != currentURL.path else { return }
        currentURL = parent
        reload()
    }

    @objc func openTerminalHere() {
        onOpenTerminalHere?(currentURL)
    }

    @objc private func rowDoubleClicked() {
        let row = tableView.clickedRow
        guard rows.indices.contains(row) else { return }
        open(row: row)
    }

    func openSelectedRow() {
        open(row: selectedRowOrDefault)
    }

    private func open(row: Int) {
        guard rows.indices.contains(row) else { return }
        let entry = rows[row]
        if entry.isDirectory {
            currentURL = entry.url
            reload()
        } else {
            onOpenFile?(entry.url)
        }
    }

    private var selectedRowOrDefault: Int {
        if rows.isEmpty { return -1 }
        let row = tableView.selectedRow
        return rows.indices.contains(row) ? row : 0
    }

    private var visibleRowCount: Int {
        max(1, Int(scrollView.contentView.bounds.height / max(1, tableView.rowHeight)))
    }

    private func moveSelection(by delta: Int, mode: VimMode) {
        selectRow(selectedRowOrDefault + delta, mode: mode)
    }

    private func selectRow(_ row: Int, mode: VimMode) {
        guard !rows.isEmpty else { return }
        let clamped = min(max(row, 0), rows.count - 1)
        if mode == .visual {
            selectVisualRange(to: clamped)
        } else {
            tableView.selectRowIndexes(IndexSet(integer: clamped), byExtendingSelection: false)
        }
        tableView.scrollRowToVisible(clamped)
    }

    private func selectVisualRange(to row: Int) {
        guard !rows.isEmpty else { return }
        let anchor = visualAnchorRow ?? selectedRowOrDefault
        visualAnchorRow = anchor
        let lower = min(anchor, row)
        let upper = max(anchor, row)
        tableView.selectRowIndexes(IndexSet(integersIn: lower...upper), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    func copySelectedPaths() {
        let selected = tableView.selectedRowIndexes
            .compactMap { rows.indices.contains($0) ? rows[$0].url.path : nil }
        guard !selected.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selected.joined(separator: "\n"), forType: .string)
    }

    private func installThemeObserver() {
        guard themeObserverToken == nil else { return }
        themeObserverToken = NotificationCenter.default.addObserver(
            forName: CormacThemeManager.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyTheme()
            }
        }
    }

    private func removeThemeObserver() {
        if let themeObserverToken {
            NotificationCenter.default.removeObserver(themeObserverToken)
            self.themeObserverToken = nil
        }
    }

    deinit {
        // Backstop for entries torn down without willClose(); removeObserver
        // is thread-safe so this is fine from a nonisolated deinit.
        if let themeObserverToken {
            NotificationCenter.default.removeObserver(themeObserverToken)
        }
    }

    private func applyTheme() {
        containerView.layer?.backgroundColor = CormacDesign.Color.fileListBackground.cgColor
        toolbar.layer?.backgroundColor = CormacDesign.Color.fileListToolbarBackground.cgColor
        pathLabel.textColor = CormacDesign.Color.fileListSecondaryText
        tableView.backgroundColor = CormacDesign.Color.fileListBackground
        tableView.gridColor = CormacDesign.Color.fileListGrid
        tableView.headerView?.needsDisplay = true
        tableView.reloadData()
        scrollView.drawsBackground = true
        scrollView.backgroundColor = CormacDesign.Color.fileListBackground
        scrollView.contentView.backgroundColor = CormacDesign.Color.fileListBackground
        scrollView.needsDisplay = true
    }

    private func textColor(for row: Int, secondary: Bool = false) -> NSColor {
        if tableView.isRowSelected(row) {
            return CormacDesign.Color.fileListSelectedRowText
        }
        return secondary ? CormacDesign.Color.fileListSecondaryText : CormacDesign.Color.fileListText
    }

    private func updateVisibleSelectionAppearance() {
        let visibleRows = tableView.rows(in: tableView.visibleRect)
        guard visibleRows.location != NSNotFound, visibleRows.length > 0 else { return }

        let end = min(rows.count, visibleRows.location + visibleRows.length)
        guard visibleRows.location < end else { return }

        for row in visibleRows.location..<end {
            updateSelectionAppearance(for: row)
        }
    }

    private func updateSelectionAppearance(for row: Int) {
        guard rows.indices.contains(row) else { return }

        for column in 0..<tableView.numberOfColumns {
            guard let cell = tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView else {
                continue
            }

            let columnID = tableView.tableColumns[column].identifier.rawValue
            let secondary = columnID == "size" || columnID == "date"
            cell.textField?.textColor = textColor(for: row, secondary: secondary)
        }

        tableView.rowView(atRow: row, makeIfNecessary: false)?.needsDisplay = true
    }

    private func cell(for identifier: String, hasImage: Bool = false) -> NSTableCellView {
        if let reused = tableView.makeView(withIdentifier: .init(identifier), owner: nil) as? NSTableCellView {
            return reused
        }
        let cell = NSTableCellView()
        cell.identifier = NSUserInterfaceItemIdentifier(identifier)

        let imageView: NSImageView?
        if hasImage {
            let view = NSImageView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            view.contentTintColor = CormacDesign.Color.fileListIcon
            cell.addSubview(view)
            cell.imageView = view
            imageView = view
        } else {
            imageView = nil
        }

        let text = NSTextField(labelWithString: "")
        text.translatesAutoresizingMaskIntoConstraints = false
        text.applyCormacLabelStyle(.caption)
        text.lineBreakMode = .byTruncatingTail
        cell.addSubview(text)
        cell.textField = text

        if let imageView {
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 16),
                imageView.heightAnchor.constraint(equalToConstant: 16),

                text.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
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

    func willClose() {
        removeThemeObserver()
    }
}

@MainActor
private final class FileListTableView: NSTableView {
    var onContextMenu: ((Int, NSEvent) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        guard row >= 0 else {
            super.rightMouseDown(with: event)
            return
        }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        onContextMenu?(row, event)
    }

    override func drawBackground(inClipRect clipRect: NSRect) {
        CormacDesign.Color.fileListBackground.setFill()
        clipRect.fill()
    }
}

@MainActor
private final class FileListRowView: NSTableRowView {
    var rowIndex = 0

    override func drawBackground(in dirtyRect: NSRect) {
        guard !isSelected else { return }
        let background = rowIndex.isMultiple(of: 2)
            ? CormacDesign.Color.fileListRowBackground
            : CormacDesign.Color.fileListAlternateRowBackground
        background.setFill()
        dirtyRect.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let rect = bounds.insetBy(dx: 4, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: CormacDesign.CornerRadius.sidebarRow, yRadius: CormacDesign.CornerRadius.sidebarRow)
        CormacDesign.Color.fileListSelectedRowBackground.setFill()
        path.fill()
    }
}

@MainActor
private final class FileListHeaderCell: NSTableHeaderCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        CormacDesign.Color.fileListHeaderBackground.setFill()
        cellFrame.fill()

        let bottomLine = NSRect(x: cellFrame.minX, y: cellFrame.maxY - 1, width: cellFrame.width, height: 1)
        CormacDesign.Color.fileListGrid.setFill()
        bottomLine.fill()

        let rightLine = NSRect(x: cellFrame.maxX - 1, y: cellFrame.minY + 4, width: 1, height: cellFrame.height - 8)
        rightLine.fill()

        let font = NSFont.systemFont(ofSize: CormacDesign.Typography.caption, weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: CormacDesign.Color.fileListHeaderText,
            .paragraphStyle: paragraph,
        ]
        let title = stringValue as NSString
        let titleHeight = ceil(font.ascender - font.descender)
        let titleRect = NSRect(
            x: cellFrame.minX + 8,
            y: cellFrame.midY - titleHeight / 2,
            width: max(0, cellFrame.width - 16),
            height: titleHeight
        )
        title.draw(in: titleRect, withAttributes: attributes)
    }
}

extension FileListContent: VimCommandHandling {
    var vimCapabilities: VimCapabilities {
        [
            .verticalNavigation,
            .horizontalNavigation,
            .boundaryNavigation,
            .pageNavigation,
            .activation,
            .visualSelection,
            .clipboard,
        ]
    }

    func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(.down, let count):
            moveSelection(by: count, mode: context.mode)
            return .handled
        case .move(.up, let count):
            moveSelection(by: -count, mode: context.mode)
            return .handled
        case .move(.left, _):
            goUp()
            return .handled
        case .move(.right, _), .activate:
            openSelectedRow()
            return .handled
        case .page(.down, let count):
            moveSelection(by: visibleRowCount * count, mode: context.mode)
            return .handled
        case .page(.up, let count):
            moveSelection(by: -visibleRowCount * count, mode: context.mode)
            return .handled
        case .jump(.first, let count):
            selectRow((count ?? 1) - 1, mode: context.mode)
            return .handled
        case .jump(.last, let count):
            selectRow(count.map { $0 - 1 } ?? rows.count - 1, mode: context.mode)
            return .handled
        case .jump(.lineStart, _):
            goUp()
            return .handled
        case .jump(.lineEnd, _):
            selectRow(rows.count - 1, mode: context.mode)
            return .handled
        case .enterVisualMode:
            visualAnchorRow = selectedRowOrDefault
            selectVisualRange(to: selectedRowOrDefault)
            return .handled
        case .exitVisualMode:
            visualAnchorRow = nil
            return .handled
        case .copySelection:
            copySelectedPaths()
            visualAnchorRow = nil
            return .handled
        default:
            return .ignored
        }
    }

    func vimModeDidChange(to mode: VimMode) {
        if mode != .visual {
            visualAnchorRow = nil
        }
    }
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
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = FileListRowView()
        rowView.rowIndex = row
        return rowView
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateVisibleSelectionAppearance()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row), let id = tableColumn?.identifier.rawValue else {
            return nil
        }
        let entry = rows[row]
        let cellView = cell(for: id + "Cell", hasImage: id == "name")

        switch id {
        case "name":
            let symbolName = entry.isDirectory ? "folder.fill" : "doc"
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.copy() as? NSImage
            image?.isTemplate = true
            cellView.imageView?.image = image
            cellView.imageView?.contentTintColor = entry.isDirectory
                ? CormacDesign.Color.fileListFolderIcon
                : CormacDesign.Color.fileListIcon
            cellView.textField?.stringValue = entry.name
            cellView.textField?.alignment = .left
            cellView.textField?.textColor = textColor(for: row)
        case "size":
            cellView.textField?.stringValue = entry.isDirectory ? "—" : Self.byteFormatter.string(fromByteCount: entry.size ?? 0)
            cellView.textField?.alignment = .right
            cellView.textField?.textColor = textColor(for: row, secondary: true)
        case "date":
            if let date = entry.modificationDate {
                cellView.textField?.stringValue = Self.dateFormatter.string(from: date)
            } else {
                cellView.textField?.stringValue = "—"
            }
            cellView.textField?.alignment = .left
            cellView.textField?.textColor = textColor(for: row, secondary: true)
        default:
            cellView.textField?.stringValue = ""
        }
        return cellView
    }
}
