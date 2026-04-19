import Foundation

struct QuickTerminalState: Codable, Sendable, Equatable {
    static let defaultHeight: Double = 180
    static let minimumHeight: Double = 80
    static let maximumHeight: Double = 1200

    var isOpen: Bool
    var height: Double

    init(isOpen: Bool = false, height: Double = QuickTerminalState.defaultHeight) {
        self.isOpen = isOpen
        self.height = height.clamped(to: QuickTerminalState.minimumHeight...QuickTerminalState.maximumHeight)
    }
}

struct Workspace: Identifiable, Codable, Sendable {
    let id: UUID
    var title: String
    var rootFolder: URL?
    var accentColor: WorkspaceAccentColor
    var entries: [WorkspaceEntry]
    var activeEntryID: WorkspaceEntry.ID?
    var activePaneID: PaneID?
    var quickTerminal: QuickTerminalState

    init(
        id: UUID = UUID(),
        title: String = "Workspace",
        rootFolder: URL? = nil,
        accentColor: WorkspaceAccentColor = .preset(0),
        entries: [WorkspaceEntry] = [],
        activeEntryID: WorkspaceEntry.ID? = nil,
        activePaneID: PaneID? = nil,
        quickTerminal: QuickTerminalState = QuickTerminalState()
    ) {
        self.id = id
        self.title = title
        self.rootFolder = rootFolder
        self.accentColor = accentColor
        self.entries = entries
        self.activeEntryID = activeEntryID ?? entries.first?.id
        self.activePaneID = activePaneID ?? entries.first?.splitTree.firstPaneID
        self.quickTerminal = quickTerminal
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

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
