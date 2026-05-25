import AppKit
import CormacACP
import CormacDesignSystem
import SwiftUI

// MARK: - View models

enum MinimapScope: CaseIterable, Hashable {
    case currentWorkspace
    case allWorkspaces

    var title: String {
        switch self {
        case .currentWorkspace: return "Current"
        case .allWorkspaces: return "All"
        }
    }

    var iconName: String {
        switch self {
        case .currentWorkspace: return "rectangle"
        case .allWorkspaces: return "rectangle.3.group"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .currentWorkspace: return "Current workspace minimap"
        case .allWorkspaces: return "All workspaces minimap"
        }
    }
}

/// Backing model for `MinimapContentView`. Driven by `MinimapOverlayView`
/// — every call to `update(_:hasWorkspaceAttention:)` mutates this state
/// and SwiftUI re-renders the tiles.
@Observable
@MainActor
final class MinimapContentModel {
    var tiles: [MinimapTileData] = []
    var selectedScope: MinimapScope = .currentWorkspace

    @ObservationIgnored var onSelect: ((WorkspaceEntry.ID) -> Void)?
    @ObservationIgnored var onSelectScope: ((MinimapScope) -> Void)?
}

/// Backing model for `WorkspaceMinimapContentView`. Same pattern as
/// `MinimapContentModel` but for the multi-workspace extended minimap.
@Observable
@MainActor
final class WorkspaceMinimapContentModel {
    var rows: [WorkspaceMinimapRowData] = []
    var selectedScope: MinimapScope = .allWorkspaces

    @ObservationIgnored var onSelectWorkspace: ((Workspace.ID) -> Void)?
    @ObservationIgnored var onSelectEntry: ((Workspace.ID, WorkspaceEntry.ID) -> Void)?
    @ObservationIgnored var onSelectScope: ((MinimapScope) -> Void)?
}

// MARK: - Single-workspace minimap

struct MinimapContentView: View {
    @Bindable var model: MinimapContentModel

    var body: some View {
        VStack(alignment: .leading, spacing: MinimapOverlayView.scopeControlBottomSpacing) {
            MinimapScopeSelector(selectedScope: model.selectedScope) { scope in
                selectScope(scope)
            }
            .frame(maxWidth: .infinity, alignment: .center)

            HStack(alignment: .center, spacing: MinimapOverlayView.tileSpacing) {
                ForEach(model.tiles, id: \.entryID) { tile in
                    MinimapTile(data: tile)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { model.onSelect?(tile.entryID) }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(EdgeInsets(
            top: MinimapOverlayView.scopeControlTopInset,
            leading: MinimapOverlayView.horizontalInset,
            bottom: 10,
            trailing: MinimapOverlayView.horizontalInset
        ))
    }

    private func selectScope(_ scope: MinimapScope) {
        guard scope != model.selectedScope else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            model.selectedScope = scope
        }
        model.onSelectScope?(scope)
    }
}

// MARK: - Extended (all-workspaces) minimap

struct WorkspaceMinimapContentView: View {
    @Bindable var model: WorkspaceMinimapContentModel

    var body: some View {
        VStack(alignment: .leading, spacing: WorkspaceMinimapOverlayView.scopeControlBottomSpacing) {
            MinimapScopeSelector(selectedScope: model.selectedScope) { scope in
                selectScope(scope)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, WorkspaceMinimapOverlayView.scopeControlTopInset)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: WorkspaceMinimapOverlayView.rowSpacing) {
                    ForEach(model.rows, id: \.workspaceID) { row in
                        WorkspaceMinimapRow(
                            data: row,
                            onSelectWorkspace: { model.onSelectWorkspace?(row.workspaceID) },
                            onSelectEntry: { entryID in
                                model.onSelectEntry?(row.workspaceID, entryID)
                            }
                        )
                    }
                }
                .padding(EdgeInsets(
                    top: 0,
                    leading: WorkspaceMinimapOverlayView.horizontalInset,
                    bottom: WorkspaceMinimapOverlayView.verticalInset,
                    trailing: WorkspaceMinimapOverlayView.horizontalInset
                ))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func selectScope(_ scope: MinimapScope) {
        guard scope != model.selectedScope else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            model.selectedScope = scope
        }
        model.onSelectScope?(scope)
    }
}

private struct MinimapScopeSelector: View {
    let selectedScope: MinimapScope
    let onSelect: (MinimapScope) -> Void

    @Namespace private var selectionNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(MinimapScope.allCases, id: \.self) { scope in
                Button {
                    onSelect(scope)
                } label: {
                    scopeButtonLabel(for: scope)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(scope.accessibilityLabel)
            }
        }
        .padding(2)
        .frame(height: MinimapOverlayView.scopeControlHeight)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.26))
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
        )
        .animation(.easeInOut(duration: 0.18), value: selectedScope)
    }

    private func scopeButtonLabel(for scope: MinimapScope) -> some View {
        let selected = scope == selectedScope
        return HStack(spacing: 5) {
            Image(systemName: scope.iconName)
                .font(.system(size: 10, weight: .semibold))
            Text(scope.title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
        }
        .foregroundStyle(selected ? Color(nsColor: .labelColor) : Color(nsColor: .secondaryLabelColor))
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background {
            if selected {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.13))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color(nsColor: CormacDesign.Color.vimModeAccent.withAlphaComponent(0.46)), lineWidth: 1)
                    )
                    .matchedGeometryEffect(id: "selectedMinimapScope", in: selectionNamespace)
            }
        }
        .contentShape(Capsule(style: .continuous))
    }
}

// MARK: - Workspace row

private struct WorkspaceMinimapRow: View {
    let data: WorkspaceMinimapRowData
    let onSelectWorkspace: () -> Void
    let onSelectEntry: (WorkspaceEntry.ID) -> Void

    static let rowHeight: CGFloat = 130
    private static let metadataWidth: CGFloat = 230
    private static let rowInset: CGFloat = 12
    private static let tileSpacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            metadataColumn
                .padding(.vertical, 8)
            tileColumn
        }
        .padding(.horizontal, Self.rowInset)
        .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
        .background(rowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: CormacDesign.Radius.medium)
                .stroke(rowBorderColor, lineWidth: rowBorderWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: CormacDesign.Radius.medium))
        .contentShape(Rectangle())
        .onTapGesture { onSelectWorkspace() }
    }

    private var metadataColumn: some View {
        HStack(alignment: .center, spacing: 11) {
            numberPill
//            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    accentSwatch
                    Text(String.sanitizedForAppKit(data.title))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(data.workingDirectory)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(pathColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
//            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
//        .frame(width: Self.metadataWidth, alignment: .leading)
    }

    private var numberPill: some View {
        Text(data.selector ?? "")
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(numberColor)
            .frame(width: 18, height: 18)
            .background(
                Circle()
                    .fill(Color.black.opacity(0.78))
                    .overlay(Circle().stroke(numberPillBorderColor, lineWidth: 1))
            )
    }

    private var accentSwatch: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Color(nsColor: data.accentColor))
            .frame(width: 10, height: 10)
    }

    @ViewBuilder
    private var tileColumn: some View {
        if data.tiles.isEmpty {
            Text("No cards")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .center, spacing: Self.tileSpacing) {
                ForEach(data.tiles, id: \.entryID) { tile in
                    MinimapTile(data: tile)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectEntry(tile.entryID) }
                }
            }
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rowBackground: Color {
        if data.hasAgentAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionBackground)
        }
        if data.isSelected {
            return Color(nsColor: data.accentColor.withAlphaComponent(0.16))
        }
        if data.isActive {
            return Color.white.opacity(0.055)
        }
        return Color.black.opacity(0.22)
    }

    private var rowBorderColor: Color {
        if data.hasAgentAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionBorder)
        }
        if data.isSelected {
            return Color(nsColor: data.accentColor)
        }
        if data.isActive {
            return Color.white.opacity(0.20)
        }
        return Color.white.opacity(0.10)
    }

    private var rowBorderWidth: CGFloat {
        if data.hasAgentAttention {
            return CormacDesign.AgentAttention.minimapWorkspaceBorderWidth
        }
        return data.isSelected ? 2 : 1
    }

    private var titleColor: Color {
        (data.isSelected || data.isActive) ? Color(nsColor: .labelColor) : Color(nsColor: .secondaryLabelColor)
    }

    private var pathColor: Color {
        data.isSelected ? Color(nsColor: .secondaryLabelColor) : Color(nsColor: .tertiaryLabelColor)
    }

    private var numberColor: Color {
        if data.hasAgentAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionIcon)
        }
        if data.isSelected {
            return Color(nsColor: .labelColor)
        }
        if data.isActive {
            return Color(nsColor: CormacDesign.Color.vimModeAccent)
        }
        return Color(nsColor: .secondaryLabelColor)
    }

    private var numberPillBorderColor: Color {
        if data.hasAgentAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionBorder.withAlphaComponent(0.65))
        }
        if data.isSelected {
            return Color(nsColor: data.accentColor.withAlphaComponent(0.75))
        }
        if data.isActive {
            return Color.white.opacity(0.18)
        }
        return Color.white.opacity(0.14)
    }
}

// MARK: - Minimap tile

private struct MinimapTile: View {
    let data: MinimapTileData

    private static let tileCornerRadius: CGFloat = 8
    private static let tileHorizontalInset: CGFloat = 12
    private static let tileBottomInset: CGFloat = 9
    private static let letterPillHeight: CGFloat = 28
    private static let letterPillMinWidth: CGFloat = 28
    private static let iconPillSize: CGFloat = 25
    static let topOverhang: CGFloat = 10
    static let bottomOverhang: CGFloat = 7

    var body: some View {
        tileBody
            .padding(.top, Self.topOverhang)
            .padding(.bottom, Self.bottomOverhang)
            .overlay(alignment: .top) {
                if let letter = data.letter {
                    letterPill(letter: letter)
                }
            }
            .overlay(alignment: .bottom) {
                iconPill
            }
    }

    private var tileBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            kindBar
            tileContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, Self.tileHorizontalInset)
        .padding(.top, 8)
        .padding(.bottom, Self.tileBottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: CormacDesign.Color.minimapTileBackground))
        .overlay(
            RoundedRectangle(cornerRadius: Self.tileCornerRadius)
                .stroke(borderColor, lineWidth: borderWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: Self.tileCornerRadius))
    }

    private var kindBar: some View {
        Capsule(style: .continuous)
            .fill(Color(nsColor: kindColor))
            .frame(height: CormacDesign.Size.minimapKindBarHeight)
    }

    @ViewBuilder
    private var tileContent: some View {
        switch data.kind {
        case .terminal:
            MinimapSplit(
                tree: data.splitTree,
                panes: data.panes,
                showDigits: data.isActive || data.isPending
            )
        case .webView, .image, .fileList, .editor, .gitDiff, .codingAgent:
            let paneID = data.splitTree.firstPaneID
            let info = data.panes[paneID] ?? MinimapTileData.PaneInfo(
                title: "",
                isAlive: false,
                digit: nil,
                isActivePane: true,
                hasAgentAttention: data.hasAgentAttention
            )
            PaneLabel(info: info, stylesCommand: false)
        }
    }

    private func letterPill(letter: String) -> some View {
        Text(letter)
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .multilineTextAlignment(.center)
            .foregroundStyle(letterColor)
            .padding(.horizontal, 6)
            .frame(minWidth: Self.letterPillMinWidth, minHeight: Self.letterPillHeight)
            .background(
                Circle()
                    .fill(Color(nsColor: CormacDesign.Color.minimapLetterPillBackground))
                    .overlay(
                        Circle()
                            .stroke(letterPillBorderColor, lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.30), radius: 5)
    }

    private var iconPill: some View {
        Image(systemName: kindIconName)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(letterColor)
            .frame(width: Self.iconPillSize, height: Self.iconPillSize)
            .background(
                Circle()
                    .fill(Color(nsColor: CormacDesign.Color.minimapLetterPillBackground))
                    .overlay(
                        Circle()
                            .stroke(letterPillBorderColor, lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.30), radius: 5)
    }

    private var kindIconName: String {
        switch data.kind {
        case .terminal: return "terminal"
        case .webView: return "globe"
        case .image: return "photo"
        case .fileList: return "list.bullet"
        case .editor: return "doc.text"
        case .gitDiff: return "arrow.triangle.branch"
        case .codingAgent: return "sparkles"
        }
    }

    private var hasResolvedAttention: Bool {
        let hasPaneAttention = data.panes.values.contains { $0.hasAgentAttention }
        return data.hasAgentAttention &&
            (data.splitTree.allPaneIDs().count <= 1 || !hasPaneAttention)
    }

    private var borderColor: Color {
        if hasResolvedAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionBorder)
        }
        if data.isPending {
            return Color(nsColor: CormacDesign.Color.pendingBorder)
        }
        if data.isActive {
            return Color(nsColor: CormacDesign.Color.runningIndicator)
        }
        return Color(nsColor: CormacDesign.Color.minimapTileBorder)
    }

    private var borderWidth: CGFloat {
        if hasResolvedAttention {
            return CormacDesign.AgentAttention.cardBorderWidth
        }
        return (data.isPending || data.isActive) ? 2 : 1
    }

    private var letterColor: Color {
        if hasResolvedAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionIcon)
        }
        if data.isPending {
            return Color(nsColor: CormacDesign.Color.pendingBorder)
        }
        if data.isActive {
            return Color(nsColor: CormacDesign.Color.vimModeAccent)
        }
        return Color(nsColor: .secondaryLabelColor)
    }

    private var letterPillBorderColor: Color {
        if hasResolvedAttention {
            return Color(nsColor: CormacDesign.Color.agentAttentionBorder.withAlphaComponent(0.65))
        }
        if data.isPending {
            return Color(nsColor: CormacDesign.Color.pendingBorder.withAlphaComponent(0.5))
        }
        if data.isActive {
            return Color(nsColor: CormacDesign.Color.runningIndicator.withAlphaComponent(0.5))
        }
        return Color(nsColor: CormacDesign.Color.minimapTileBorder)
    }

    private var kindColor: NSColor {
        switch data.kind {
        case .terminal: return .systemGreen
        case .webView: return .systemBlue
        case .image: return .systemPurple
        case .fileList: return .systemTeal
        case .editor: return .systemYellow
        case .gitDiff: return .systemOrange
        case .codingAgent: return .systemIndigo
        }
    }
}

// MARK: - Recursive split rendering

private struct MinimapSplit: View {
    let tree: SplitTree
    let panes: [PaneID: MinimapTileData.PaneInfo]
    let showDigits: Bool

    var body: some View {
        switch tree {
        case .leaf(let paneID):
            let info = panes[paneID] ?? MinimapTileData.PaneInfo(
                title: "",
                isAlive: false,
                digit: nil,
                isActivePane: false,
                hasAgentAttention: false
            )
            let effective = MinimapTileData.PaneInfo(
                title: info.title,
                isAlive: info.isAlive,
                digit: showDigits ? info.digit : nil,
                isActivePane: info.isActivePane,
                hasAgentAttention: info.hasAgentAttention
            )
            PaneLabel(info: effective, stylesCommand: true)
        case .split(let axis, let children):
            switch axis {
            case .horizontal:
                HStack(spacing: 0) { renderedChildren(axis: axis, children: children) }
            case .vertical:
                VStack(spacing: 0) { renderedChildren(axis: axis, children: children) }
            }
        }
    }

    @ViewBuilder
    private func renderedChildren(axis: SplitAxis, children: [SplitTree.Child]) -> some View {
        ForEach(Array(children.enumerated()), id: \.offset) { index, child in
            if index > 0 {
                divider(for: axis)
            }
            MinimapSplit(tree: child.tree, panes: panes, showDigits: showDigits)
                .padding(insets(for: axis, leading: index > 0))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func divider(for axis: SplitAxis) -> some View {
        let color = Color(nsColor: CormacDesign.Color.minimapInternalDivider)
        switch axis {
        case .horizontal:
            Rectangle()
                .fill(color)
                .frame(width: 1)
                .padding(.vertical, 3)
        case .vertical:
            Rectangle()
                .fill(color)
                .frame(height: 1)
                .padding(.horizontal, 6)
        }
    }

    private func insets(for axis: SplitAxis, leading: Bool) -> EdgeInsets {
        switch axis {
        case .horizontal:
            return EdgeInsets(top: 0, leading: leading ? 3 : 0, bottom: 0, trailing: 0)
        case .vertical:
            return EdgeInsets(top: leading ? 2 : 0, leading: 0, bottom: 0, trailing: 0)
        }
    }
}

// MARK: - Pane label

private struct PaneLabel: View {
    let info: MinimapTileData.PaneInfo
    let stylesCommand: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(displayedTitle)
                .font(titleFont)
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let digit = info.digit, !digit.isEmpty {
                Text(digit)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(nsColor: CormacDesign.Color.pendingBorder))
                    .frame(minWidth: 10, alignment: .trailing)
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(attentionBackground)
        .overlay(attentionOverlay)
        .clipShape(RoundedRectangle(cornerRadius: CormacDesign.Radius.small))
    }

    private var displayedTitle: String {
        let rendered = stylesCommand
            ? MinimapTitleFormatter.compact(info.title)
            : String.sanitizedForAppKit(info.title)
        return rendered.isEmpty ? "—" : rendered
    }

    private var titleFont: Font {
        if info.isActivePane {
            return .system(size: 11, weight: .medium, design: .monospaced)
        }
        return .system(size: 11, design: .monospaced)
    }

    private var titleColor: Color {
        // Active pane wins over alive/dead because the user cares which
        // pane will receive their next keystroke even when the shell
        // sits at a prompt (Ghostty's `needs_confirm_quit` is "command
        // running," not "shell up").
        if info.isActivePane {
            return Color(nsColor: CormacDesign.Color.vimModeAccent)
        }
        if !info.isAlive {
            return Color(nsColor: .secondaryLabelColor)
        }
        return Color(nsColor: CormacDesign.Color.minimapPaneIdleText)
    }

    @ViewBuilder
    private var attentionBackground: some View {
        if info.hasAgentAttention {
            Color(nsColor: CormacDesign.Color.agentAttentionPaneBackground)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var attentionOverlay: some View {
        if info.hasAgentAttention {
            RoundedRectangle(cornerRadius: CormacDesign.Radius.control)
                .stroke(
                    Color(nsColor: CormacDesign.Color.agentAttentionBorder),
                    lineWidth: CormacDesign.AgentAttention.paneBorderWidth
                )
        }
    }
}

// MARK: - Previews

/// Mock data builders for the SwiftUI previews. Kept inside the module
/// so the previews render against types that are otherwise file- or
/// internal-scoped.
@MainActor
enum MinimapPreviewMocks {
    static func paneInfo(
        title: String = "zsh",
        isAlive: Bool = true,
        digit: String? = nil,
        isActivePane: Bool = false,
        hasAgentAttention: Bool = false
    ) -> MinimapTileData.PaneInfo {
        MinimapTileData.PaneInfo(
            title: title,
            isAlive: isAlive,
            digit: digit,
            isActivePane: isActivePane,
            hasAgentAttention: hasAgentAttention
        )
    }

    /// A single-pane terminal tile.
    static func singleTerminalTile(
        title: String = "zsh ~/Developer/Cormac",
        letter: String? = "a",
        isActive: Bool = false,
        isPending: Bool = false,
        hasAgentAttention: Bool = false
    ) -> MinimapTileData {
        let pane = UUID()
        return MinimapTileData(
            entryID: UUID(),
            index: 1,
            letter: letter,
            kind: .terminal,
            splitTree: .leaf(pane),
            panes: [pane: paneInfo(title: title, isActivePane: isActive)],
            isActive: isActive,
            isPending: isPending,
            hasAgentAttention: hasAgentAttention
        )
    }

    /// A horizontally-split terminal tile (two panes side by side), one
    /// active. Useful for verifying digit badges and the divider line.
    static func horizontalSplitTile(
        letter: String = "b",
        isActive: Bool = true
    ) -> MinimapTileData {
        let leftPane = UUID()
        let rightPane = UUID()
        return MinimapTileData(
            entryID: UUID(),
            index: 2,
            letter: letter,
            kind: .terminal,
            splitTree: .split(axis: .horizontal, children: [
                .init(tree: .leaf(leftPane), ratio: 0.5),
                .init(tree: .leaf(rightPane), ratio: 0.5),
            ]),
            panes: [
                leftPane: paneInfo(
                    title: "npm run dev",
                    digit: "1",
                    isActivePane: true
                ),
                rightPane: paneInfo(
                    title: "tail -f log",
                    isAlive: false,
                    digit: "2"
                ),
            ],
            isActive: isActive,
            isPending: false,
            hasAgentAttention: false
        )
    }

    /// A nested 1+2 split (one leaf on the left, two stacked panes on
    /// the right) — the case that exercises the recursive renderer
    /// most thoroughly.
    static func nestedSplitTile(letter: String = "c") -> MinimapTileData {
        let primary = UUID()
        let topRight = UUID()
        let bottomRight = UUID()
        return MinimapTileData(
            entryID: UUID(),
            index: 3,
            letter: letter,
            kind: .terminal,
            splitTree: .split(axis: .horizontal, children: [
                .init(tree: .leaf(primary), ratio: 0.6),
                .init(tree: .split(axis: .vertical, children: [
                    .init(tree: .leaf(topRight), ratio: 0.5),
                    .init(tree: .leaf(bottomRight), ratio: 0.5),
                ]), ratio: 0.4),
            ]),
            panes: [
                primary: paneInfo(title: "zig build run", isActivePane: false),
                topRight: paneInfo(title: "rg ‑‑json todo", isAlive: false),
                bottomRight: paneInfo(
                    title: "deploy.sh",
                    hasAgentAttention: true
                ),
            ],
            isActive: false,
            isPending: false,
            hasAgentAttention: true
        )
    }

    /// A non-terminal tile (file list / web view / etc).
    static func nonTerminalTile(
        kind: EntryKind,
        title: String,
        letter: String = "d"
    ) -> MinimapTileData {
        let pane = UUID()
        return MinimapTileData(
            entryID: UUID(),
            index: 4,
            letter: letter,
            kind: kind,
            splitTree: .leaf(pane),
            panes: [pane: paneInfo(title: title, isActivePane: true)],
            isActive: false,
            isPending: false,
            hasAgentAttention: false
        )
    }

    /// A representative slice of tiles covering active / pending / dead
    /// / multi-pane / non-terminal / agent-attention states.
    static func diverseTiles() -> [MinimapTileData] {
        [
            singleTerminalTile(
                title: "zsh ~/Developer/Cormac",
                letter: "a",
                isActive: true
            ),
            horizontalSplitTile(letter: "b", isActive: false),
            nestedSplitTile(letter: "c"),
            nonTerminalTile(
                kind: .fileList(URL(fileURLWithPath: "/tmp")),
                title: "safari-tab-usage",
                letter: "d"
            ),
            nonTerminalTile(
                kind: .codingAgent(.init(client: .init(
                    name: "Claude",
                    executablePath: "/usr/local/bin/claude"
                ))),
                title: "Claude · review",
                letter: "e"
            ),
            singleTerminalTile(
                title: "ssh deploy@prod",
                letter: "f",
                isPending: true
            ),
        ]
    }

    static func workspaceRow(
        index: Int,
        selector: String,
        title: String,
        path: String,
        accent: NSColor,
        tiles: [MinimapTileData],
        isActive: Bool = false,
        isSelected: Bool = false,
        hasAgentAttention: Bool = false
    ) -> WorkspaceMinimapRowData {
        WorkspaceMinimapRowData(
            workspaceID: UUID(),
            index: index,
            selector: selector,
            title: title,
            workingDirectory: path,
            accentColor: accent,
            tiles: tiles,
            isActive: isActive,
            isSelected: isSelected,
            hasAgentAttention: hasAgentAttention
        )
    }

    static func diverseRows() -> [WorkspaceMinimapRowData] {
        [
            workspaceRow(
                index: 1,
                selector: "1",
                title: "Cormac",
                path: "~/Developer/Cormac",
                accent: .systemGreen,
                tiles: diverseTiles(),
                isActive: true,
                isSelected: true
            ),
            workspaceRow(
                index: 2,
                selector: "2",
                title: "ghostty",
                path: "~/Developer/ghostty",
                accent: .systemBlue,
                tiles: [
                    singleTerminalTile(title: "zig build", letter: "a"),
                    horizontalSplitTile(letter: "b", isActive: false),
                ],
                isActive: false
            ),
            workspaceRow(
                index: 3,
                selector: "3",
                title: "Workspace 3",
                path: "—",
                accent: .systemOrange,
                tiles: [],
                isActive: false
            ),
            workspaceRow(
                index: 4,
                selector: "4",
                title: "Triage",
                path: "~/Triage/incident-2026-04-29",
                accent: .systemRed,
                tiles: [
                    singleTerminalTile(
                        title: "claude review",
                        letter: "a",
                        hasAgentAttention: true
                    ),
                ],
                isActive: false,
                hasAgentAttention: true
            ),
        ]
    }

    static func makeContentModel(
        tiles: [MinimapTileData] = MinimapPreviewMocks.diverseTiles()
    ) -> MinimapContentModel {
        let model = MinimapContentModel()
        model.tiles = tiles
        return model
    }

    static func makeWorkspaceContentModel(
        rows: [WorkspaceMinimapRowData] = MinimapPreviewMocks.diverseRows()
    ) -> WorkspaceMinimapContentModel {
        let model = WorkspaceMinimapContentModel()
        model.rows = rows
        return model
    }
}

#Preview("Single workspace · diverse tiles") {
    MinimapContentView(model: MinimapPreviewMocks.makeContentModel())
        .frame(width: 1200, height: 112)
        .padding(20)
        .background(Color.black)
        .preferredColorScheme(.dark)
}

#Preview("Single workspace · single active tile") {
    MinimapContentView(
        model: MinimapPreviewMocks.makeContentModel(tiles: [
            MinimapPreviewMocks.singleTerminalTile(
                title: "zsh ~/Developer/Cormac",
                letter: "a",
                isActive: true
            ),
        ])
    )
    .frame(width: 320, height: 112)
    .padding(20)
    .background(Color.black)
    .preferredColorScheme(.dark)
}

#Preview("Extended · multiple workspaces") {
    WorkspaceMinimapContentView(
        model: MinimapPreviewMocks.makeWorkspaceContentModel()
    )
    .frame(width: 920, height: 460)
    .padding(20)
    .background(Color.black)
    .preferredColorScheme(.dark)
}

#Preview("Extended · single row") {
    WorkspaceMinimapContentView(
        model: MinimapPreviewMocks.makeWorkspaceContentModel(rows: [
            MinimapPreviewMocks.workspaceRow(
                index: 1,
                selector: "1",
                title: "Cormac",
                path: "~/Developer/Cormac",
                accent: .systemGreen,
                tiles: MinimapPreviewMocks.diverseTiles(),
                isActive: true,
                isSelected: true
            ),
        ])
    )
    .frame(width: 920, height: 140)
    .padding(20)
    .background(Color.black)
    .preferredColorScheme(.dark)
}
