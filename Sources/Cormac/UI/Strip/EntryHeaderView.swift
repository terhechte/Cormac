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
    var codingAgentItems: [CodingAgentPickerItem] = []
    var codingAgentSelectedClientID: UUID? = nil

    @ObservationIgnored var onSplit: (() -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onHistory: (() -> Void)?
    @ObservationIgnored var onCodingAgentSelection: ((CodingAgentPickerSelection) -> Void)?
    @ObservationIgnored var onCodingAgentPastConversations: (() -> Void)?
}

struct EntryHeaderView: View {
    @Bindable var model: EntryHeaderModel

    var body: some View {
        HStack(spacing: 6) {
            Text(model.title)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

            if !model.codingAgentItems.isEmpty {
                codingAgentPicker
                pastConversationsButton
            }

            Spacer(minLength: 4)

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
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(backgroundColor)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: CormacDesign.Radius.small,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: CormacDesign.Radius.small
            )
        )
    }

    private var isHighlighted: Bool {
        model.isActive || model.hasAttention
    }

    private var textColor: Color {
        Color(nsColor: isHighlighted
            ? CormacDesign.Color.activeCardHeaderText
            : CormacDesign.Color.inactiveCardHeaderText)
    }

    private var backgroundColor: Color {
        Color(nsColor: isHighlighted
            ? CormacDesign.Color.activeCardHeaderBackground
            : CormacDesign.Color.inactiveCardHeaderBackground)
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
            HStack(spacing: 4) {
                Text(currentCodingAgentTitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .medium))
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

    private var pastConversationsButton: some View {
        headerSymbolButton(
            systemName: "clock.arrow.circlepath",
            tooltip: "Resume past conversation",
            action: { model.onCodingAgentPastConversations?() }
        )
    }

    private var vimBadge: some View {
        let label = model.vimMode == .normal ? "NOR" : "INS"
        let color: Color = model.vimMode == .normal
            ? .blue
            : Color(nsColor: CormacDesign.Color.vimModeAccent)
        let tooltip = model.vimMode == .normal
            ? "Vim Normal mode is active for this card. Press Ctrl+; to return to Insert mode."
            : "Vim Insert mode is active for this card. Press Ctrl+; to enter Normal mode."
        return Text(label)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .opacity(isHighlighted ? 1.0 : 0.78)
            .padding(.horizontal, 4)
            .help(tooltip)
    }

    private func headerSymbolButton(
        systemName: String,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(textColor)
                .frame(
                    width: CormacDesign.Size.headerButton.width,
                    height: CormacDesign.Size.headerButton.height
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }
}
