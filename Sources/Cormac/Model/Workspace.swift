import Foundation

struct Workspace: Identifiable, Codable, Sendable {
    let id: UUID
    var title: String
    var rootFolder: URL?
    var entries: [WorkspaceEntry]
    var activeEntryID: WorkspaceEntry.ID?

    init(
        id: UUID = UUID(),
        title: String = "Workspace",
        rootFolder: URL? = nil,
        entries: [WorkspaceEntry] = [],
        activeEntryID: WorkspaceEntry.ID? = nil
    ) {
        self.id = id
        self.title = title
        self.rootFolder = rootFolder
        self.entries = entries
        self.activeEntryID = activeEntryID ?? entries.first?.id
    }

    static func empty(title: String = "Workspace", rootFolder: URL? = nil) -> Workspace {
        Workspace(title: title, rootFolder: rootFolder, entries: [])
    }

    static func withOneTerminal(title: String = "Workspace", rootFolder: URL? = nil) -> Workspace {
        let entry = WorkspaceEntry.terminal()
        return Workspace(
            title: title,
            rootFolder: rootFolder,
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
