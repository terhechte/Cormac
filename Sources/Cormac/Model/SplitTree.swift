import Foundation

typealias PaneID = UUID

enum SplitAxis: String, Codable, Sendable, Equatable {
    case horizontal
    case vertical
}

indirect enum SplitTree: Codable, Sendable, Equatable {
    case leaf(PaneID)
    case split(axis: SplitAxis, children: [Child])

    struct Child: Codable, Sendable, Equatable {
        var tree: SplitTree
        var ratio: Double
    }

    var firstPaneID: PaneID {
        switch self {
        case .leaf(let id):
            return id
        case .split(_, let children):
            guard let first = children.first else {
                // Splits are always created with >= 2 children and collapse
                // when reduced to 1, so an empty split means corrupted state.
                // Surface it in development rather than silently handing out
                // a phantom pane id that exists nowhere in the tree.
                assertionFailure("SplitTree.split with no children — corrupted tree state")
                return UUID()
            }
            return first.tree.firstPaneID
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

    /// Returns the pane id immediately following `paneID` in left-to-right,
    /// top-to-bottom order. Wraps to the first pane.
    func nextPaneID(after paneID: PaneID) -> PaneID? {
        let all = allPaneIDs()
        guard let index = all.firstIndex(of: paneID), !all.isEmpty else { return nil }
        return all[(index + 1) % all.count]
    }

    /// Splits the leaf identified by `paneID` into two leaves on `axis`. The
    /// existing pane keeps its id and is placed first; `newPaneID` is second.
    /// If the immediate parent split already uses the same axis, the new pane
    /// is inserted next to the existing one rather than nesting further.
    func splittingPane(_ paneID: PaneID, axis: SplitAxis, newPaneID: PaneID) -> SplitTree {
        switch self {
        case .leaf(let id):
            guard id == paneID else { return self }
            return .split(
                axis: axis,
                children: [
                    Child(tree: .leaf(id), ratio: 0.5),
                    Child(tree: .leaf(newPaneID), ratio: 0.5),
                ]
            )
        case .split(let currentAxis, let children):
            if currentAxis == axis,
               let targetIndex = children.firstIndex(where: { child in
                   if case .leaf(let id) = child.tree { return id == paneID } else { return false }
               }) {
                let existing = children[targetIndex]
                let share = existing.ratio / 2
                var updated = children
                updated[targetIndex] = Child(tree: .leaf(paneID), ratio: share)
                updated.insert(Child(tree: .leaf(newPaneID), ratio: share), at: targetIndex + 1)
                return .split(axis: currentAxis, children: updated)
            }

            let newChildren = children.map { child -> Child in
                Child(tree: child.tree.splittingPane(paneID, axis: axis, newPaneID: newPaneID), ratio: child.ratio)
            }
            return .split(axis: currentAxis, children: newChildren)
        }
    }

    /// Removes the pane identified by `paneID`. If removing it leaves a split
    /// with a single child, the split collapses. Returns `nil` if the whole
    /// tree becomes empty.
    func removingPane(_ paneID: PaneID) -> SplitTree? {
        switch self {
        case .leaf(let id):
            return id == paneID ? nil : self
        case .split(let axis, let children):
            var remaining: [Child] = []
            for child in children {
                if let newTree = child.tree.removingPane(paneID) {
                    remaining.append(Child(tree: newTree, ratio: child.ratio))
                }
            }

            switch remaining.count {
            case 0:
                return nil
            case 1:
                return remaining[0].tree
            default:
                let totalRatio = remaining.reduce(0.0) { $0 + $1.ratio }
                guard totalRatio > 0 else { return .split(axis: axis, children: remaining) }
                let normalized = remaining.map { Child(tree: $0.tree, ratio: $0.ratio / totalRatio) }
                return .split(axis: axis, children: normalized)
            }
        }
    }

    /// Updates the ratio between two sibling children at the divider position
    /// identified by the path. Path is a sequence of child indices leading to
    /// the parent split; `dividerIndex` is the gap between child `dividerIndex`
    /// and `dividerIndex + 1`.
    func updatingRatio(path: [Int], dividerIndex: Int, leftRatio: Double) -> SplitTree {
        if path.isEmpty {
            guard case .split(let axis, var children) = self,
                  dividerIndex >= 0,
                  dividerIndex + 1 < children.count else {
                return self
            }
            let pairTotal = children[dividerIndex].ratio + children[dividerIndex + 1].ratio
            let clamped = max(0.05, min(pairTotal - 0.05, leftRatio))
            children[dividerIndex] = Child(tree: children[dividerIndex].tree, ratio: clamped)
            children[dividerIndex + 1] = Child(tree: children[dividerIndex + 1].tree, ratio: pairTotal - clamped)
            return .split(axis: axis, children: children)
        }

        guard case .split(let axis, var children) = self,
              path[0] < children.count else {
            return self
        }
        let head = path[0]
        let remaining = Array(path.dropFirst())
        children[head] = Child(
            tree: children[head].tree.updatingRatio(path: remaining, dividerIndex: dividerIndex, leftRatio: leftRatio),
            ratio: children[head].ratio
        )
        return .split(axis: axis, children: children)
    }
}
