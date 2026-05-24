import Foundation
import CormacACP

enum EntryKind: Codable, Sendable, Equatable {
    case terminal
    case webView(URL)
    case image(URL?)
    case fileList(URL)
    case editor(URL)
    case gitDiff(URL)
    case codingAgent(ACPAgentEntryConfiguration)
}

struct WorkspaceEntry: Identifiable, Codable, Sendable, Equatable {
    static let defaultWidth: Double = 640
    static let minimumWidth: Double = 320
    static let maximumWidth: Double = defaultWidth * 4

    let id: UUID
    var title: String
    var kind: EntryKind
    var splitTree: SplitTree
    var paneKinds: [PaneID: EntryKind]
    var width: Double

    init(
        id: UUID = UUID(),
        title: String,
        kind: EntryKind,
        splitTree: SplitTree,
        paneKinds: [PaneID: EntryKind] = [:],
        width: Double = WorkspaceEntry.defaultWidth
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.splitTree = splitTree
        self.paneKinds = paneKinds
        self.width = width.clamped(to: WorkspaceEntry.minimumWidth...WorkspaceEntry.maximumWidth)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(EntryKind.self, forKey: .kind)
        splitTree = try c.decode(SplitTree.self, forKey: .splitTree)
        paneKinds = try c.decodeIfPresent([PaneID: EntryKind].self, forKey: .paneKinds) ?? [:]
        let decodedWidth = try c.decode(Double.self, forKey: .width)
        width = decodedWidth.clamped(to: WorkspaceEntry.minimumWidth...WorkspaceEntry.maximumWidth)
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, kind, splitTree, paneKinds, width
    }

    /// Returns the content kind for a pane in this entry.
    ///
    /// Older snapshots did not persist per-pane kinds. In that case, the
    /// first pane is the card's main kind and split panes are terminals,
    /// matching how split panes are created at runtime.
    func kind(for paneID: PaneID) -> EntryKind {
        if let kind = paneKinds[paneID] {
            return kind
        }
        return paneID == splitTree.firstPaneID ? kind : .terminal
    }

    mutating func setKind(_ kind: EntryKind, for paneID: PaneID) {
        if paneID == splitTree.firstPaneID {
            self.kind = kind
            paneKinds.removeValue(forKey: paneID)
        } else {
            paneKinds[paneID] = kind
        }
    }

    mutating func removePaneKind(for paneID: PaneID) {
        paneKinds.removeValue(forKey: paneID)
    }

    static func terminal(title: String = "Terminal") -> WorkspaceEntry {
        WorkspaceEntry(
            title: title,
            kind: .terminal,
            splitTree: .leaf(UUID())
        )
    }

    static func webView(url: URL, title: String? = nil) -> WorkspaceEntry {
        WorkspaceEntry(
            title: title ?? url.host ?? "Web",
            kind: .webView(url),
            splitTree: .leaf(UUID())
        )
    }

    static func blankWebView(title: String = "New Web") -> WorkspaceEntry {
        WorkspaceEntry(
            title: title,
            kind: .webView(URL(string: "about:blank")!),
            splitTree: .leaf(UUID())
        )
    }

    static func image(url: URL? = nil) -> WorkspaceEntry {
        WorkspaceEntry(
            title: url?.lastPathComponent ?? "Image / PDF",
            kind: .image(url),
            splitTree: .leaf(UUID())
        )
    }

    static func fileList(url: URL) -> WorkspaceEntry {
        WorkspaceEntry(
            title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
            kind: .fileList(url),
            splitTree: .leaf(UUID())
        )
    }

    static func editor(url: URL) -> WorkspaceEntry {
        WorkspaceEntry(
            title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
            kind: .editor(url),
            splitTree: .leaf(UUID()),
            width: 820
        )
    }

    static func gitDiff(repositoryURL: URL) -> WorkspaceEntry {
        WorkspaceEntry(
            title: "Git Diff",
            kind: .gitDiff(repositoryURL),
            splitTree: .leaf(UUID()),
            width: 900
        )
    }

    static func codingAgent(configuration: ACPAgentEntryConfiguration) -> WorkspaceEntry {
        WorkspaceEntry(
            title: configuration.client.name,
            kind: .codingAgent(configuration),
            splitTree: .leaf(UUID()),
            width: 760
        )
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
