import AppKit
import CormacDesignSystem
import CormacVimBindings
import SwiftUI

/// Backing model for `EntryHeaderView`. `EntryContainerView` mutates this
/// directly; SwiftUI re-renders the header on each property change. Closure
/// callbacks fire when the user interacts with controls (split / close /
/// history / coding-agent picker / past conversations).
@Observable
@MainActor
final class EntryHeaderModel {
    var title: String = ""
    var isActive: Bool = false
    var hasAttention: Bool = false
    var hasHistory: Bool = false
    var vimModeVisible: Bool = false
    var vimMode: VimMode = .insert
    var editorControlsVisible: Bool = false
    var codingAgentItems: [CodingAgentPickerItem] = []
    var codingAgentSelectedClientID: UUID? = nil
    var themeRevision: Int = 0

    @ObservationIgnored var onSplit: (() -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onHistory: (() -> Void)?
    @ObservationIgnored var onVimModeToggle: (() -> Void)?
    @ObservationIgnored var onEditorSave: (() -> Void)?
    @ObservationIgnored var onEditorActionMenu: ((NSView?) -> Void)?
    @ObservationIgnored var onCodingAgentSelection: ((CodingAgentPickerSelection) -> Void)?
    @ObservationIgnored var onCodingAgentPastConversations: (() -> Void)?
}

struct EntryHeaderView: View {
    @Bindable var model: EntryHeaderModel
    @State private var editorActionMenuAnchor: NSView?

    var body: some View {
        HStack(spacing: CormacDesign.Padding.CardHeader.itemSpacing) {
            Text(model.title)
                .font(.system(size: CormacDesign.Typography.monospaceBody, design: .monospaced))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

            if !model.codingAgentItems.isEmpty {
                codingAgentPicker
                pastConversationsButton
            }

            Spacer(minLength: 4)

            if model.editorControlsVisible {
                editorSaveButton
                editorActionButton
            }

            if model.vimModeVisible {
                vimBadge
            }

            if model.hasHistory {
                headerSymbolButton(
                    systemName: "clock.fill",
                    tooltip: "Show last session's scrollback",
                    action: { model.onHistory?() }
                )
            }
            headerSymbolButton(
                systemName: "square.split.1x2",
                tooltip: "Split card",
                action: { model.onSplit?() }
            )
            headerSymbolButton(
                systemName: "xmark",
                tooltip: "Close card",
                action: { model.onClose?() }
            )
        }
        .padding(.horizontal, CormacDesign.Padding.CardHeader.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(backgroundColor)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: CormacDesign.CornerRadius.cardHeader,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: CormacDesign.CornerRadius.cardHeader
            )
        )
        .id(model.themeRevision)
    }

    private var isHighlighted: Bool {
        model.isActive || model.hasAttention
    }

    private var textColor: Color {
        CormacCardHeaderStyling.textColor(isHighlighted: isHighlighted)
    }

    private var backgroundColor: Color {
        CormacCardHeaderStyling.backgroundColor(isHighlighted: isHighlighted)
    }

    private var codingAgentPicker: some View {
        Menu {
            ForEach(model.codingAgentItems, id: \.id) { item in
                Button(item.title) {
                    model.onCodingAgentSelection?(.client(item.id))
                }
            }
            Divider()
            Button("Manage…") {
                model.onCodingAgentSelection?(.manage)
            }
        } label: {
            HStack(spacing: CormacDesign.Padding.CardHeader.compactItemSpacing) {
                Text(currentCodingAgentTitle)
                    .font(.system(size: CormacDesign.Typography.captionSmall, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: max(8, CormacDesign.Typography.captionSmall - 3), weight: .medium))
            }
            .foregroundStyle(textColor)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Change ACP agent")
    }

    private var currentCodingAgentTitle: String {
        if let id = model.codingAgentSelectedClientID,
           let item = model.codingAgentItems.first(where: { $0.id == id }) {
            return item.title
        }
        return model.codingAgentItems.first?.title ?? ""
    }

    private var editorSaveButton: some View {
        Button {
            model.onEditorSave?()
        } label: {
            Text("Save")
                .font(.system(size: CormacDesign.Typography.captionSmall, weight: .semibold))
                .foregroundStyle(textColor)
                .padding(.horizontal, 6)
                .frame(height: CormacDesign.Size.headerButton.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Save")
    }

    private var editorActionButton: some View {
        Button {
            model.onEditorActionMenu?(editorActionMenuAnchor)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: CormacDesign.Typography.body, weight: .semibold))
                .foregroundStyle(textColor)
                .frame(
                    width: CormacDesign.Size.headerButton.width,
                    height: CormacDesign.Size.headerButton.height
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HeaderActionMenuAnchor { view in
            editorActionMenuAnchor = view
        })
        .help("Editor actions")
    }

    private var pastConversationsButton: some View {
        headerSymbolButton(
            systemName: "clock.arrow.circlepath",
            tooltip: "Resume past conversation",
            action: { model.onCodingAgentPastConversations?() }
        )
    }

    private var vimBadge: some View {
        let label = model.vimMode == .normal ? "NORM" : "INS"
        let color: Color = model.vimMode == .normal
            ? .blue
            : Color(nsColor: CormacDesign.Color.vimModeAccent)
        let tooltip = model.vimMode == .normal
            ? "Vim Normal mode is active for this card. Click or press Ctrl+; to return to Insert mode."
            : "Vim Insert mode is active for this card. Click or press Ctrl+; to enter Normal mode."
        return Button {
            model.onVimModeToggle?()
        } label: {
            CormacCardHeaderBadge(
                label: label,
                color: color,
                opacity: isHighlighted ? 1.0 : 0.78,
                tooltip: tooltip
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    private func headerSymbolButton(
        systemName: String,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        CormacCardHeaderSymbolButton(
            systemName: systemName,
            tooltip: tooltip,
            tint: textColor,
            action: action
        )
    }
}

private struct HeaderActionMenuAnchor: NSViewRepresentable {
    let onResolve: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            onResolve(view)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            onResolve(view)
        }
    }
}
