import Foundation

struct Workspace: Identifiable, Codable, Sendable {
    let id: UUID
    var title: String
    var rootFolder: URL?
    var accentColor: WorkspaceAccentColor
    var entries: [WorkspaceEntry]
    var activeEntryID: WorkspaceEntry.ID?
    var activePaneID: PaneID?

    init(
        id: UUID = UUID(),
        title: String = "Workspace",
        rootFolder: URL? = nil,
        accentColor: WorkspaceAccentColor = .preset(0),
        entries: [WorkspaceEntry] = [],
        activeEntryID: WorkspaceEntry.ID? = nil,
        activePaneID: PaneID? = nil
    ) {
        self.id = id
        self.title = title
        self.rootFolder = rootFolder
        self.accentColor = accentColor
        self.entries = entries
        self.activeEntryID = activeEntryID ?? entries.first?.id
        self.activePaneID = activePaneID ?? entries.first?.splitTree.firstPaneID
    }

    static func empty(
        title: String = "Workspace",
        rootFolder: URL? = nil,
        accentColor: WorkspaceAccentColor = .preset(0)
    ) -> Workspace {
        Workspace(title: title, rootFolder: rootFolder, accentColor: accentColor, entries: [])
    }

    static func withOneTerminal(
        title: String = "Workspace",
        rootFolder: URL? = nil,
        accentColor: WorkspaceAccentColor = .preset(0)
    ) -> Workspace {
        let entry = WorkspaceEntry.terminal()
        return Workspace(
            title: title,
            rootFolder: rootFolder,
            accentColor: accentColor,
            entries: [entry],
            activeEntryID: entry.id
        )
    }

    func entry(with id: WorkspaceEntry.ID) -> WorkspaceEntry? {
        entries.first(where: { $0.id == id })
    }

    func activeEntry() -> WorkspaceEntry? {
        guard let activeEntryID else { return entries.first }
        return entry(with: activeEntryID) ?? entries.first
    }
}
