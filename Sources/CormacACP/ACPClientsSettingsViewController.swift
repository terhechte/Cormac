import ACPRegistry
import AppKit

@MainActor
public final class ACPClientsSettingsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let store: ACPClientStore
    private let registry = RegistryClient()
    private let installer = AgentInstaller()

    private let tableView = NSTableView()
    private let registryPopup = NSPopUpButton()
    private let defaultClientPopup = NSPopUpButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private var registryAgents: [RegistryAgent] = []

    public init(store: ACPClientStore = .shared) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 500))
        root.autoresizingMask = [.width, .height]
        view = root

        let titleLabel = NSTextField(labelWithString: "ACP Clients")
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)

        let helpLabel = NSTextField(labelWithString: "Install clients from the ACP registry or add an existing executable.")
        helpLabel.font = .systemFont(ofSize: 12)
        helpLabel.textColor = .secondaryLabelColor

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        tableView.addTableColumn(makeColumn(identifier: "name", title: "Name", width: 160))
        tableView.addTableColumn(makeColumn(identifier: "command", title: "Command", width: 360))
        tableView.headerView = nil
        tableView.delegate = self
        tableView.dataSource = self
        tableView.usesAlternatingRowBackgroundColors = true
        scrollView.documentView = tableView

        let addButton = NSButton(title: "Add Existing…", target: self, action: #selector(addExisting(_:)))
        let removeButton = NSButton(title: "Remove", target: self, action: #selector(removeSelected(_:)))
        let refreshButton = NSButton(title: "Refresh Registry", target: self, action: #selector(refreshRegistry(_:)))
        let installButton = NSButton(title: "Install Selected", target: self, action: #selector(installSelected(_:)))

        registryPopup.addItem(withTitle: "No registry clients loaded")
        registryPopup.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 2
        statusLabel.lineBreakMode = .byWordWrapping

        let topStack = NSStackView(views: [titleLabel, helpLabel])
        topStack.orientation = .vertical
        topStack.alignment = .leading
        topStack.spacing = 4

        let installedButtons = NSStackView(views: [addButton, removeButton])
        installedButtons.orientation = .horizontal
        installedButtons.spacing = 8

        let defaultClientLabel = NSTextField(labelWithString: "Default for new cards:")
        defaultClientLabel.font = .systemFont(ofSize: 12)
        defaultClientPopup.target = self
        defaultClientPopup.action = #selector(defaultClientChanged(_:))
        defaultClientPopup.translatesAutoresizingMaskIntoConstraints = false
        let defaultClientRow = NSStackView(views: [defaultClientLabel, defaultClientPopup])
        defaultClientRow.orientation = .horizontal
        defaultClientRow.alignment = .centerY
        defaultClientRow.spacing = 8

        let registryButtons = NSStackView(views: [registryPopup, refreshButton, installButton])
        registryButtons.orientation = .horizontal
        registryButtons.alignment = .centerY
        registryButtons.spacing = 8

        let stack = NSStackView(views: [topStack, scrollView, installedButtons, defaultClientRow, makeDivider(), registryButtons, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24),
            scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scrollView.heightAnchor.constraint(equalToConstant: 250),
            registryPopup.widthAnchor.constraint(equalToConstant: 280),
            defaultClientPopup.widthAnchor.constraint(equalToConstant: 240),
        ])

        refresh()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        store.clients.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard store.clients.indices.contains(row) else { return nil }
        let client = store.clients[row]
        let id = tableColumn?.identifier.rawValue ?? "name"
        let value = id == "command" ? client.displayCommand : client.name
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: value)
        label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func refresh() {
        tableView.reloadData()
        refreshDefaultClientPopup()
        statusLabel.stringValue = store.clients.isEmpty ? "No ACP clients configured." : "\(store.clients.count) client(s) configured."
    }

    private func refreshDefaultClientPopup() {
        defaultClientPopup.removeAllItems()
        defaultClientPopup.isEnabled = !store.clients.isEmpty

        let mostRecentItem = NSMenuItem(title: "Most recently used", action: nil, keyEquivalent: "")
        mostRecentItem.representedObject = nil
        defaultClientPopup.menu?.addItem(mostRecentItem)
        defaultClientPopup.menu?.addItem(.separator())

        for client in store.clients {
            let item = NSMenuItem(title: client.name, action: nil, keyEquivalent: "")
            item.representedObject = client.id.uuidString
            defaultClientPopup.menu?.addItem(item)
        }

        if let defaultID = store.defaultClientID,
           let item = defaultClientPopup.menu?.items.first(where: { ($0.representedObject as? String) == defaultID.uuidString }) {
            defaultClientPopup.select(item)
        } else {
            defaultClientPopup.select(mostRecentItem)
        }
    }

    @objc private func defaultClientChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String, let id = UUID(uuidString: raw) {
            store.setDefaultClient(id: id)
        } else {
            store.setDefaultClient(id: nil)
        }
    }

    private func makeColumn(identifier: String, title: String, width: CGFloat) -> NSTableColumn {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        column.title = title
        column.width = width
        return column
    }

    private func makeDivider() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.separatorColor.cgColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        view.widthAnchor.constraint(equalToConstant: 592).isActive = true
        return view
    }

    @objc private func addExisting(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                let name = url.deletingPathExtension().lastPathComponent
                self?.store.upsert(ACPClientConfiguration(name: name, executablePath: url.path))
                self?.refresh()
            }
        }
        if let window = view.window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(panel.runModal())
        }
    }

    @objc private func removeSelected(_ sender: Any?) {
        let row = tableView.selectedRow
        guard store.clients.indices.contains(row) else { return }
        store.remove(id: store.clients[row].id)
        refresh()
    }

    @objc private func refreshRegistry(_ sender: Any?) {
        statusLabel.stringValue = "Fetching ACP registry…"
        Task {
            do {
                registryAgents = try await registry.agents()
                registryPopup.removeAllItems()
                for agent in registryAgents {
                    registryPopup.addItem(withTitle: "\(agent.name) \(agent.version)")
                }
                statusLabel.stringValue = "Loaded \(registryAgents.count) registry client(s)."
            } catch {
                statusLabel.stringValue = "Registry fetch failed: \(error.localizedDescription)"
            }
        }
    }

    @objc private func installSelected(_ sender: Any?) {
        let index = registryPopup.indexOfSelectedItem
        guard registryAgents.indices.contains(index) else { return }
        let agent = registryAgents[index]
        statusLabel.stringValue = "Installing \(agent.name)…"
        Task {
            do {
                let installed = try await installer.install(agent)
                let client = ACPClientConfiguration(
                    name: installed.name,
                    executablePath: installed.executablePath,
                    arguments: installed.arguments,
                    environment: installed.environment,
                    registryID: installed.id
                )
                store.upsertRegistryClient(client)
                refresh()
                statusLabel.stringValue = "Installed \(installed.name)."
            } catch {
                statusLabel.stringValue = "Install failed: \(error.localizedDescription)"
            }
        }
    }
}
