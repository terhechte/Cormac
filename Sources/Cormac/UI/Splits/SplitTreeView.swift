import AppKit
import CormacDesignSystem

/// Renders a `SplitTree` recursively: leaves host pane content views, splits
/// draw draggable dividers. The view preserves pane views across relayouts so
/// terminal state is not dropped when dividers move.
@MainActor
final class SplitTreeView: NSView {
    /// Provider that returns (and if needed creates) the content view for a
    /// given pane id. The returned NSView is added as a subview of this tree.
    var paneViewProvider: ((PaneID) -> NSView?)?

    /// Called when a divider is dragged. `path` locates the parent split
    /// (sequence of child indices from the root), `dividerIndex` is the gap
    /// between child index `dividerIndex` and `dividerIndex + 1`. `delta` is
    /// in points along the split axis (positive grows children[dividerIndex]).
    /// `pairLength` is the total on-axis length of the two children being
    /// adjusted, so the caller can translate a point-delta into a ratio shift.
    var onDividerDrag: ((_ path: [Int], _ dividerIndex: Int, _ delta: CGFloat, _ pairLength: CGFloat) -> Void)?

    private(set) var tree: SplitTree = .leaf(UUID())
    private var highlightedPaneIDs: Set<PaneID> = []
    private var attentionBorderViews: [PaneID: PaneAttentionBorderView] = [:]

    override var isFlipped: Bool { false }

    func setTree(_ newTree: SplitTree) {
        tree = newTree
        needsLayout = true
        layoutSubtreeIfNeeded()
        applyLayout()
    }

    func setHighlightedPaneIDs(_ paneIDs: Set<PaneID>) {
        guard paneIDs != highlightedPaneIDs else { return }
        highlightedPaneIDs = paneIDs
        needsLayout = true
        applyLayout()
    }

    override func layout() {
        super.layout()
        applyLayout()
    }

    private func applyLayout() {
        for view in subviews where view is SplitDividerView {
            view.removeFromSuperview()
        }

        let activePaneIDs = Set(tree.allPaneIDs())
        attentionBorderViews = attentionBorderViews.filter { activePaneIDs.contains($0.key) }
        var touched: Set<ObjectIdentifier> = []

        recursiveLayout(tree: tree, path: [], rect: bounds, touched: &touched)

        for view in subviews where !(view is SplitDividerView) {
            if !touched.contains(ObjectIdentifier(view)) {
                view.removeFromSuperview()
            }
        }
        _ = activePaneIDs
    }

    private func recursiveLayout(
        tree: SplitTree,
        path: [Int],
        rect: NSRect,
        touched: inout Set<ObjectIdentifier>
    ) {
        switch tree {
        case .leaf(let paneID):
            guard let view = paneViewProvider?(paneID) else { return }
            if view.superview !== self {
                view.removeFromSuperview()
                addSubview(view)
            }
            view.autoresizingMask = []
            view.frame = rect
            touched.insert(ObjectIdentifier(view))
            if highlightedPaneIDs.contains(paneID) {
                let borderView = attentionBorderViews[paneID] ?? PaneAttentionBorderView()
                attentionBorderViews[paneID] = borderView
                if borderView.superview !== self {
                    addSubview(borderView, positioned: .above, relativeTo: view)
                }
                borderView.autoresizingMask = []
                borderView.frame = rect.insetBy(dx: 1, dy: 1)
                touched.insert(ObjectIdentifier(borderView))
            }

        case .split(let axis, let children):
            let totalRatio = max(children.reduce(0.0) { $0 + $1.ratio }, 0.0001)
            let dividerThickness = SplitDividerView.thickness
            let axisLength = axis == .horizontal ? rect.width : rect.height
            let availableLength = max(0, axisLength - CGFloat(children.count - 1) * dividerThickness)

            var offset: CGFloat = 0
            for (index, child) in children.enumerated() {
                let fraction = CGFloat(child.ratio / totalRatio)
                let childLength = availableLength * fraction
                let childRect: NSRect
                switch axis {
                case .horizontal:
                    childRect = NSRect(
                        x: rect.minX + offset,
                        y: rect.minY,
                        width: childLength,
                        height: rect.height
                    )
                case .vertical:
                    // children[0] is top; AppKit is y-up, so the first child
                    // sits at the larger y coordinate.
                    let topY = rect.maxY - offset - childLength
                    childRect = NSRect(
                        x: rect.minX,
                        y: topY,
                        width: rect.width,
                        height: childLength
                    )
                }

                recursiveLayout(tree: child.tree, path: path + [index], rect: childRect, touched: &touched)
                offset += childLength

                if index < children.count - 1 {
                    let dividerRect: NSRect
                    switch axis {
                    case .horizontal:
                        dividerRect = NSRect(
                            x: rect.minX + offset,
                            y: rect.minY,
                            width: dividerThickness,
                            height: rect.height
                        )
                    case .vertical:
                        let topY = rect.maxY - offset - dividerThickness
                        dividerRect = NSRect(
                            x: rect.minX,
                            y: topY,
                            width: rect.width,
                            height: dividerThickness
                        )
                    }

                    let divider = SplitDividerView(axis: axis)
                    divider.frame = dividerRect
                    let capturedPath = path
                    let capturedIndex = index
                    let pairLength = (CGFloat(children[index].ratio + children[index + 1].ratio) / totalRatio) * availableLength
                    divider.onDrag = { [weak self] delta in
                        self?.onDividerDrag?(capturedPath, capturedIndex, delta, pairLength)
                    }
                    addSubview(divider)
                    offset += dividerThickness
                }
            }
        }
    }
}

@MainActor
private final class PaneAttentionBorderView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyCormacLayer(
            backgroundColor: .clear,
            cornerRadius: CormacDesign.Radius.small,
            borderColor: CormacDesign.Color.agentAttentionBorder,
            borderWidth: CormacDesign.AgentAttention.paneBorderWidth,
            masksToBounds: false
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
