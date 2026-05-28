import AppKit

@MainActor
final class ShortcutsSettingsViewController: NSViewController {
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let resetButton = NSButton(title: "Reset all to defaults", target: nil, action: nil)
    private let conflictLabel = NSTextField(labelWithString: "")
    private let allCommands: [ShortcutCommand] = ShortcutCommand.allCases
    private var commands: [ShortcutCommand] = ShortcutCommand.allCases

    /// Index used to route recorder commits back to the right row without
    /// stashing state on the recorder itself.
    private var recorderRowMap: [ObjectIdentifier: Int] = [:]

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 440))
        root.autoresizingMask = [.width, .height]
        self.view = root

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholderString = "Search shortcuts"
        searchField.delegate = self
        root.addSubview(searchField)

        // Table columns
        let titleColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
        titleColumn.title = "Command"
        titleColumn.width = 220

        let sectionColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section"))
        sectionColumn.title = "Menu"
        sectionColumn.width = 90

        let chordColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("chord"))
        chordColumn.title = "Shortcut"
        chordColumn.width = 180

        tableView.addTableColumn(titleColumn)
        tableView.addTableColumn(sectionColumn)
        tableView.addTableColumn(chordColumn)
        tableView.rowHeight = 28
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.gridStyleMask = [.solidHorizontalGridLineMask]
        tableView.headerView = NSTableHeaderView()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = tableView
        root.addSubview(scrollView)

        conflictLabel.translatesAutoresizingMaskIntoConstraints = false
        conflictLabel.font = .systemFont(ofSize: 11)
        conflictLabel.textColor = .systemRed
        conflictLabel.maximumNumberOfLines = 2
        conflictLabel.lineBreakMode = .byWordWrapping
        conflictLabel.preferredMaxLayoutWidth = 480
        conflictLabel.stringValue = ""
        root.addSubview(conflictLabel)

        resetButton.translatesAutoresizingMaskIntoConstraints = false
        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetAll(_:))
        root.addSubview(resetButton)

        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            searchField.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            searchField.heightAnchor.constraint(equalToConstant: 28),

            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 12),
            scrollView.bottomAnchor.constraint(equalTo: conflictLabel.topAnchor, constant: -10),

            conflictLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            conflictLabel.trailingAnchor.constraint(equalTo: resetButton.leadingAnchor, constant: -12),
            conflictLabel.centerYAnchor.constraint(equalTo: resetButton.centerYAnchor),

            resetButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            resetButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16)
        ])
    }

    // MARK: - Actions

    @objc private func resetAll(_ sender: Any?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Reset all shortcuts?"
        alert.informativeText = "This reverts every keybind to its factory default."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        shortcutManager.resetAllToDefaults()
        conflictLabel.stringValue = ""
        tableView.reloadData()
    }

    private var shortcutManager: ShortcutManager {
        SharedShortcutManagerAccessor.shared
    }

    private func clearConflictAfterDelay() {
        let text = conflictLabel.stringValue
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            if self.conflictLabel.stringValue == text {
                self.conflictLabel.stringValue = ""
            }
        }
    }

    private func applySearchFilter() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            commands = allCommands
            tableView.reloadData()
            return
        }

        let folded = query.lowercased()
        commands = allCommands.filter { command in
            let binding = shortcutManager.binding(for: command)
            return command.title.lowercased().contains(folded)
                || labelForSection(command.menuSection).lowercased().contains(folded)
                || CommandRouter.formatKeybind(binding).lowercased().contains(folded)
        }
        tableView.reloadData()
    }
}

// MARK: - NSTableView

extension ShortcutsSettingsViewController: NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        commands.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let command = commands[row]
        guard let column = tableColumn else { return nil }

        switch column.identifier.rawValue {
        case "title":
            return makeTextCell(command.title)
        case "section":
            return makeTextCell(labelForSection(command.menuSection))
        case "chord":
            return makeChordCell(for: command, row: row)
        default:
            return nil
        }
    }

    private func makeTextCell(_ text: String) -> NSView {
        let id = NSUserInterfaceItemIdentifier("cell.text")
        let field: NSTextField
        if let cached = tableView.makeView(withIdentifier: id, owner: self) as? NSTextField {
            field = cached
        } else {
            field = NSTextField(labelWithString: "")
            field.identifier = id
            field.font = .systemFont(ofSize: 12)
        }
        field.stringValue = text
        return field
    }

    private func makeChordCell(for command: ShortcutCommand, row: Int) -> NSView {
        let container = NSView()
        let recorder = KeyRecorderView(frame: NSRect(x: 0, y: 0, width: 160, height: 22))
        recorder.translatesAutoresizingMaskIntoConstraints = false
        let binding = shortcutManager.binding(for: command)
        recorder.setBinding(binding)
        recorder.didRecord = { [weak self] newBinding in
            self?.commit(binding: newBinding, for: command, recorder: recorder)
        }
        recorder.didCancel = { [weak self] in
            self?.conflictLabel.stringValue = ""
            recorder.setBinding(self?.shortcutManager.binding(for: command) ?? binding)
        }
        recorderRowMap[ObjectIdentifier(recorder)] = row

        container.addSubview(recorder)
        NSLayoutConstraint.activate([
            recorder.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            recorder.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            recorder.widthAnchor.constraint(equalToConstant: 160),
            recorder.heightAnchor.constraint(equalToConstant: 22)
        ])
        return container
    }

    private func commit(binding: ShortcutBinding, for command: ShortcutCommand, recorder: KeyRecorderView) {
        if let existing = shortcutManager.command(boundTo: binding.keyEquivalent, modifiers: binding.modifiers),
           existing != command {
            conflictLabel.stringValue = "\(CommandRouter.formatKeybind(binding)) is already assigned to \(existing.title)."
            recorder.setBinding(shortcutManager.binding(for: command))
            clearConflictAfterDelay()
            NSSound.beep()
            return
        }

        shortcutManager.setBinding(binding, for: command)
        conflictLabel.stringValue = ""
        if let row = commands.firstIndex(of: command) {
            tableView.reloadData(
                forRowIndexes: IndexSet(integer: row),
                columnIndexes: IndexSet(integersIn: 0..<tableView.tableColumns.count)
            )
        }
    }

    private func labelForSection(_ section: ShortcutMenuSection) -> String {
        switch section {
        case .app: return "App"
        case .file: return "File"
        case .edit: return "Edit"
        case .navigate: return "Navigate"
        case .split: return "Split"
        case .view: return "View"
        case .window: return "Window"
        case .help: return "Help"
        case .card: return "Card"
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSSearchField) === searchField else { return }
        applySearchFilter()
    }
}

// MARK: - Shared manager access

/// The AppDelegate owns the sole `ShortcutManager` and registers it
/// here so the Settings window can reach it without threading the
/// dependency through the toolbar-driven view-controller hierarchy.
@MainActor
enum SharedShortcutManagerAccessor {
    private static var _shared: ShortcutManager?

    static func register(_ manager: ShortcutManager) {
        _shared = manager
    }

    static var shared: ShortcutManager {
        if let existing = _shared { return existing }
        let fallback = ShortcutManager()
        _shared = fallback
        return fallback
    }
}
