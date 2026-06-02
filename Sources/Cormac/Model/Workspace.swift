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

enum WorkspaceTabTitleDisplay: String, Codable, Sendable, Equatable, CaseIterable {
    case folderName
    case branchName
    case folderAndBranch

    var title: String {
        switch self {
        case .folderName:
            return "Folder Name"
        case .branchName:
            return "Branch Name"
        case .folderAndBranch:
            return "Folder and Branch"
        }
    }

    var showsBranch: Bool {
        switch self {
        case .folderName:
            return false
        case .branchName, .folderAndBranch:
            return true
        }
    }
}

struct Workspace: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    var title: String
    var rootFolder: URL?
    var accentColor: WorkspaceAccentColor
    var tabTitleDisplay: WorkspaceTabTitleDisplay?
    var entries: [WorkspaceEntry]
    var activeEntryID: WorkspaceEntry.ID?
    var activePaneID: PaneID?
    var quickTerminal: QuickTerminalState
    var recentDocumentURLs: [URL]
    /// Captured scrollback from the previous session, keyed by pane.
    /// Populated on app quit. A pane whose id appears here will show a
    /// "Session History" button in the container header until the entry
    /// is closed or a new capture overwrites it.
    var paneHistories: [PaneHistory]

    init(
        id: UUID = UUID(),
        title: String = "Workspace",
        rootFolder: URL? = nil,
        accentColor: WorkspaceAccentColor = .preset(0),
        tabTitleDisplay: WorkspaceTabTitleDisplay? = nil,
        entries: [WorkspaceEntry] = [],
        activeEntryID: WorkspaceEntry.ID? = nil,
        activePaneID: PaneID? = nil,
        quickTerminal: QuickTerminalState = QuickTerminalState(),
        recentDocumentURLs: [URL] = [],
        paneHistories: [PaneHistory] = []
    ) {
        self.id = id
        self.title = title
        self.rootFolder = rootFolder
        self.accentColor = accentColor
        self.tabTitleDisplay = tabTitleDisplay
        self.entries = entries
        self.activeEntryID = activeEntryID ?? entries.first?.id
        self.activePaneID = activePaneID ?? entries.first?.splitTree.firstPaneID
        self.quickTerminal = quickTerminal
        self.recentDocumentURLs = Array(recentDocumentURLs.prefix(10))
        self.paneHistories = paneHistories
    }

    /// Tolerant decode so `paneHistories` can be missing from older
    /// `state.json` files without invalidating the whole snapshot.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        rootFolder = try c.decodeIfPresent(URL.self, forKey: .rootFolder)
        accentColor = try c.decode(WorkspaceAccentColor.self, forKey: .accentColor)
        tabTitleDisplay = try c.decodeIfPresent(WorkspaceTabTitleDisplay.self, forKey: .tabTitleDisplay)
        entries = try c.decode([WorkspaceEntry].self, forKey: .entries)
        activeEntryID = try c.decodeIfPresent(WorkspaceEntry.ID.self, forKey: .activeEntryID)
        activePaneID = try c.decodeIfPresent(PaneID.self, forKey: .activePaneID)
        quickTerminal = try c.decode(QuickTerminalState.self, forKey: .quickTerminal)
        recentDocumentURLs = try c.decodeIfPresent([URL].self, forKey: .recentDocumentURLs) ?? []
        paneHistories = try c.decodeIfPresent([PaneHistory].self, forKey: .paneHistories) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, rootFolder, accentColor, tabTitleDisplay, entries, activeEntryID, activePaneID, quickTerminal, recentDocumentURLs, paneHistories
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
