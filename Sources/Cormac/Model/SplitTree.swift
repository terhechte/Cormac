import Foundation

typealias PaneID = UUID

enum SplitAxis: String, Codable, Sendable {
    case horizontal
    case vertical
}

indirect enum SplitTree: Codable, Sendable {
    case leaf(PaneID)
    case split(axis: SplitAxis, children: [Child])

    struct Child: Codable, Sendable {
        var tree: SplitTree
        var ratio: Double
    }

    var firstPaneID: PaneID {
        switch self {
        case .leaf(let id):
            return id
        case .split(_, let children):
            return children.first?.tree.firstPaneID ?? UUID()
        }
    }

    func allPaneIDs() -> [PaneID] {
        switch self {
        case .leaf(let id):
            return [id]
        case .split(_, let children):
            return children.flatMap { $0.tree.allPaneIDs() }
        }
    }

    func contains(_ paneID: PaneID) -> Bool {
        allPaneIDs().contains(paneID)
    }
}
