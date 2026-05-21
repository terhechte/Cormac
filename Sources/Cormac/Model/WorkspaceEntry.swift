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
    var width: Double

    init(
        id: UUID = UUID(),
        title: String,
        kind: EntryKind,
        splitTree: SplitTree,
        width: Double = WorkspaceEntry.defaultWidth
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.splitTree = splitTree
        self.width = width.clamped(to: WorkspaceEntry.minimumWidth...WorkspaceEntry.maximumWidth)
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
