import AppKit
import CormacDesignSystem
import SwiftUI

@MainActor
struct OnboardingTourView: View {
    @Binding var vimBindingsEnabled: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The Cormac window at a glance")
                        .font(.system(size: 22, weight: .semibold))
                }

                WindowWireframeView()
                    .frame(maxWidth: .infinity)
                    .frame(height: 310)

                ShortcutHighlightsView()
                VimBindingsTourRow(isEnabled: $vimBindingsEnabled)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

@MainActor
private struct VimBindingsTourRow: View {
    @Binding var isEnabled: Bool
    @State private var showsHelp = false

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: $isEnabled) {
                Label("Enable Vim", systemImage: "keyboard")
                    .font(.system(size: 13, weight: .semibold))
            }
            .toggleStyle(.switch)

            Spacer(minLength: 0)

            Button {
                showsHelp.toggle()
            } label: {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .help("What Vim bindings do")
            .popover(isPresented: $showsHelp, arrowEdge: .top) {
                VimBindingsHelpView()
                    .padding(14)
                    .frame(width: 310)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }
}

private struct VimBindingsHelpView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Vim bindings")
                .font(.system(size: 13, weight: .semibold))
            helpLine("Ctrl+;", "Switches supported cards between Insert and Normal mode.")
            helpLine("Normal mode", "Adds familiar navigation commands like j/k, h/l, gg, G, search, copy, and paste where a card supports them.")
            helpLine("Scope", "Works in browser, file-list, image/PDF, git-diff, editor, and coding-agent cards. Terminal cards keep raw input.")
        }
    }

    private func helpLine(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor
private func onboardingShortcutLabel(for command: ShortcutCommand) -> String {
    CommandRouter.formatKeybind(SharedShortcutManagerAccessor.shared.binding(for: command))
}

@MainActor
private struct ShortcutHighlightsView: View {
    private let columns = [
        GridItem(.adaptive(minimum: 230), spacing: 5, alignment: .top)
    ]

    private let shortcuts: [ShortcutHighlight] = [
        ShortcutHighlight(
            title: "Command Palette",
            detail: "Find actions, cards, and settings.",
            commands: [.toggleCommandPalette]
        ),
        ShortcutHighlight(
            title: "Quick Terminal",
            detail: "Open the bottom terminal from anywhere.",
            commands: [.toggleQuickTerminal]
        ),
        ShortcutHighlight(
            title: "New Card",
            detail: "Add a card next to the active one.",
            commands: [.newEntryAfterActive]
        ),
        ShortcutHighlight(
            title: "Minimap",
            detail: "Switch cards or workspaces by keyboard.",
            commands: [.toggleMinimap, .toggleWorkspaceMinimap]
        )
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(shortcuts) { shortcut in
                    shortcutCard(shortcut)
                }
            }
        }
    }

    private func shortcutCard(_ shortcut: ShortcutHighlight) -> some View {
        HStack(alignment: .top, spacing: 5) {
            HStack(spacing: 2) {
                ForEach(shortcut.commands, id: \.rawValue) { command in
                    KeycapView(label: shortcutLabel(for: command))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(shortcut.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(shortcut.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private func shortcutLabel(for command: ShortcutCommand) -> String {
        onboardingShortcutLabel(for: command)
    }
}

@MainActor
struct MinimapExplainerCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            minimapMock
                .frame(width: 230)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Minimap")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    KeycapView(label: onboardingShortcutLabel(for: .toggleMinimap))
                    KeycapView(label: onboardingShortcutLabel(for: .toggleWorkspaceMinimap))
                }

                explainerLine(
                    symbolName: "rectangle.3.group",
                    title: "Current cards",
                    detail: "Press the minimap shortcut to pin a strip of the current workspace. Click a tile badge, or press its letter and pane number, to jump."
                )
                explainerLine(
                    symbolName: "rectangle.stack",
                    title: "All workspaces",
                    detail: "Press the workspace minimap shortcut to show every workspace row. Click a row or tile, or use workspace number then card letter."
                )
                explainerLine(
                    symbolName: "bell.badge",
                    title: "Attention",
                    detail: "Cards, panes, and workspace rows highlight when an agent prompt, question, or reply needs attention."
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private var minimapMock: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                KeycapView(label: onboardingShortcutLabel(for: .toggleMinimap))
                Text("cards")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 7) {
                miniTile(letter: "a", title: "Terminal", attention: false)
                miniTile(letter: "b", title: "AI", attention: true)
                miniTile(letter: "c", title: "Editor", attention: false)
            }

            HStack(spacing: 6) {
                KeycapView(label: onboardingShortcutLabel(for: .toggleWorkspaceMinimap))
                Text("workspaces")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)

            workspaceRow(number: "1", title: "Cormac", attention: false)
            workspaceRow(number: "2", title: "Agent run", attention: true)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.82))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private func miniTile(letter: String, title: String, attention: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(letter)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(attention ? Color.white : Color.primary)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(attention ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(Circle().stroke(tileBorderColor(attention: attention), lineWidth: 1))

            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 3) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 3)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 34, height: 3)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color(cormacHex: attention ? "#263744" : "#202832"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(tileBorderColor(attention: attention), lineWidth: attention ? 2 : 1)
        )
    }

    private func workspaceRow(number: String, title: String, attention: Bool) -> some View {
        HStack(spacing: 8) {
            Text(number)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(attention ? Color.white : Color.primary)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(attention ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(Circle().stroke(tileBorderColor(attention: attention), lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.primary)
                HStack(spacing: 4) {
                    ForEach(["a", "b", "c"], id: \.self) { letter in
                        Text(letter)
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .frame(width: 15, height: 15)
                            .background(
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                            )
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color(cormacHex: "#202832"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(tileBorderColor(attention: attention), lineWidth: attention ? 2 : 1)
        )
    }

    private func explainerLine(symbolName: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tileBorderColor(attention: Bool) -> Color {
        attention ? Color.accentColor.opacity(0.95) : Color(nsColor: .separatorColor).opacity(0.65)
    }
}

private struct ShortcutHighlight: Identifiable {
    var id: String { title }
    var title: String
    var detail: String
    var commands: [ShortcutCommand]
}

private struct KeycapView: View {
    var label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 7)
            .frame(minWidth: 34, minHeight: 24)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.82))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 1)
            )
    }
}

@MainActor
private struct WindowWireframeView: View {
    var body: some View {
        GeometryReader { proxy in
            let layout = WireframeLayout(size: proxy.size)

            ZStack {
                wireframe(in: layout.windowRect)

                Canvas { context, _ in
                    for placement in WireframeCalloutPlacement.allCases {
                        drawConnector(for: placement, in: layout, context: &context)
                    }
                }

                ForEach(WireframeCalloutPlacement.allCases, id: \.self) { placement in
                    calloutLabel(placement)
                        .frame(
                            width: layout.labelWidth(for: placement),
                            alignment: placement.alignment == .trailing ? .trailing : .leading
                        )
                        .position(layout.labelCenter(for: placement))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .padding(.vertical, 4)
    }

    private func drawConnector(
        for placement: WireframeCalloutPlacement,
        in layout: WireframeLayout,
        context: inout GraphicsContext
    ) {
        let start = layout.connectorStart(for: placement)
        let end = layout.targetPoint(for: placement)
        var path = Path()
        path.move(to: start)

        switch placement {
        case .toolbar:
            path.addCurve(
                to: end,
                control1: CGPoint(x: start.x, y: start.y + 34),
                control2: CGPoint(x: end.x, y: end.y - 34)
            )
        case .leftSidebar, .quickTerminal:
            let midX = (start.x + end.x) / 2
            path.addCurve(
                to: end,
                control1: CGPoint(x: midX, y: start.y),
                control2: CGPoint(x: midX, y: end.y)
            )
        case .rightSidebar, .cards:
            let midX = (start.x + end.x) / 2
            path.addCurve(
                to: end,
                control1: CGPoint(x: midX, y: start.y),
                control2: CGPoint(x: midX, y: end.y)
            )
        }

        context.stroke(path, with: .color(.secondary.opacity(0.44)), lineWidth: 1)
        context.fill(
            Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)),
            with: .color(.accentColor)
        )
    }

    private func wireframe(in rect: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 12, y: 6)

            Rectangle()
                .fill(Color(nsColor: .controlBackgroundColor))
                .frame(height: rect.height * 0.15)
                .overlay(alignment: .leading) {
                    HStack(spacing: 6) {
                        toolbarIcon("sidebar.left")
                        workspaceButton("Proj1", selected: true)
                        workspaceButton("Proj2", selected: false)
                        toolbarIcon("rectangle.portrait.badge.plus")

                        Spacer(minLength: 8)

                        toolbarIcon("questionmark.circle")
                        toolbarIcon("sidebar.right")
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                }

            Rectangle()
                .fill(Color(cormacHex: "#23303A"))
                .frame(width: rect.width * 0.22, height: rect.height * 0.72)
                .offset(y: rect.height * 0.15)

            Rectangle()
                .fill(Color(cormacHex: "#23303A"))
                .frame(width: rect.width * 0.20, height: rect.height * 0.72)
                .offset(x: rect.width * 0.80, y: rect.height * 0.15)

            HStack(spacing: 8) {
                cardTile(title: "Terminal", color: Color(cormacHex: "#1D252C"))
                aiCardTile()
            }
            .frame(width: rect.width * 0.54, height: rect.height * 0.46)
            .offset(x: rect.width * 0.24, y: rect.height * 0.22)

            RoundedRectangle(cornerRadius: 6)
                .fill(Color(cormacHex: "#141B20"))
                .overlay(alignment: .leading) {
                    Text("$ git status")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(cormacHex: "#D0E8D2"))
                        .padding(.leading, 10)
                }
                .frame(width: rect.width * 0.54, height: rect.height * 0.13)
                .offset(x: rect.width * 0.24, y: rect.height * 0.79)

            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.45))
                .frame(height: rect.height * 0.06)
                .offset(y: rect.height * 0.94)
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    private func toolbarIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 20, height: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlColor).opacity(0.55)))
    }

    private func workspaceButton(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .frame(width: 34, height: 20)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(selected ? Color.accentColor.opacity(0.20) : Color(nsColor: .controlColor).opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(selected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
            )
    }

    private func cardTile(title: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
                .frame(height: 22)
                .overlay(alignment: .leading) {
                    Text(title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }
            color
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(0..<5, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.white.opacity(index == 0 ? 0.34 : 0.18))
                                .frame(width: index == 2 ? 58 : 78, height: 4)
                        }
                    }
                    .padding(10)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1))
    }

    private func aiCardTile() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
                .frame(height: 22)
                .overlay(alignment: .leading) {
                    Text("AI")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }
            Color(cormacHex: "#23262F")
                .overlay(alignment: .topLeading) {
                    VStack(spacing: 7) {
                        chatBubble(width: 58, isReply: false, opacity: 0.24)
                        chatBubble(width: 76, isReply: true, opacity: 0.34)
                        chatBubble(width: 48, isReply: false, opacity: 0.20)
                    }
                    .padding(10)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1))
    }

    private func chatBubble(width: CGFloat, isReply: Bool, opacity: Double) -> some View {
        HStack {
            if isReply {
                Spacer(minLength: 0)
            }
            RoundedRectangle(cornerRadius: 7)
                .fill((isReply ? Color.accentColor : Color.white).opacity(opacity))
                .frame(width: width, height: 14)
            if !isReply {
                Spacer(minLength: 0)
            }
        }
    }

    private func calloutLabel(_ placement: WireframeCalloutPlacement) -> some View {
        VStack(alignment: placement.alignment, spacing: 4) {
            Text(placement.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
            Text(placement.detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(2)
        .background(Color(nsColor: CormacDesign.Color.appBackground).opacity(0.92))
    }
}

private enum WireframeCalloutPlacement: CaseIterable {
    case toolbar
    case leftSidebar
    case rightSidebar
    case cards
    case quickTerminal

    var title: String {
        switch self {
        case .toolbar: return "Window toolbar"
        case .leftSidebar: return "Left sidebar"
        case .rightSidebar: return "Right sidebar"
        case .cards: return "Cards"
        case .quickTerminal: return "Quick terminal"
        }
    }

    var detail: String {
        switch self {
        case .toolbar:
            return "Tabs, sidebar toggles, new cards, and shortcuts."
        case .leftSidebar:
            return "Files, sessions, and workspace context."
        case .rightSidebar:
            return "Notes and focused context when enabled."
        case .cards:
            return "Terminals, editors, browsers, diffs, and agents."
        case .quickTerminal:
            return "Open a bottom terminal without changing cards."
        }
    }

    var alignment: HorizontalAlignment {
        switch self {
        case .rightSidebar, .cards:
            return .trailing
        default:
            return .leading
        }
    }
}

private struct WireframeLayout {
    let size: CGSize

    var sideColumnWidth: CGFloat {
        min(max(size.width * 0.22, 130), 166)
    }

    var horizontalGap: CGFloat {
        size.width < 620 ? 10 : 16
    }

    var labelWidth: CGFloat {
        min(max(sideColumnWidth - 4, 132), 162)
    }

    var safeSideCenterX: CGFloat {
        max(8 + labelWidth / 2, sideColumnWidth / 2)
    }

    var windowRect: CGRect {
        let availableWidth = max(280, size.width - sideColumnWidth * 2 - horizontalGap * 2)
        let maxWindowWidth: CGFloat = size.width < 620 ? 320 : 390
        let width = min(max(availableWidth, 288), maxWindowWidth)
        let height = min(max(width * 0.72, 214), size.height * 0.64)
        let y = min(max(size.height * 0.15, 58), 68)
        return CGRect(
            x: (size.width - width) / 2,
            y: y,
            width: width,
            height: height
        )
    }

    func labelWidth(for placement: WireframeCalloutPlacement) -> CGFloat {
        switch placement {
        case .toolbar:
            return min(max(windowRect.width * 0.74, 210), 260)
        case .leftSidebar, .rightSidebar, .cards, .quickTerminal:
            return labelWidth
        }
    }

    func labelCenter(for placement: WireframeCalloutPlacement) -> CGPoint {
        switch placement {
        case .toolbar:
            return CGPoint(x: windowRect.midX, y: 28)
        case .leftSidebar:
            return CGPoint(x: safeSideCenterX, y: windowRect.minY + windowRect.height * 0.40)
        case .rightSidebar:
            return CGPoint(x: size.width - safeSideCenterX, y: windowRect.minY + windowRect.height * 0.36)
        case .cards:
            return CGPoint(x: size.width - safeSideCenterX, y: bottomLabelY)
        case .quickTerminal:
            return CGPoint(x: safeSideCenterX, y: bottomLabelY)
        }
    }

    func connectorStart(for placement: WireframeCalloutPlacement) -> CGPoint {
        let center = labelCenter(for: placement)
        let width = labelWidth(for: placement)
        switch placement {
        case .toolbar:
            return CGPoint(x: center.x, y: center.y + 28)
        case .leftSidebar, .quickTerminal:
            return CGPoint(x: center.x + width / 2 + 6, y: center.y)
        case .rightSidebar, .cards:
            return CGPoint(x: center.x - width / 2 - 6, y: center.y)
        }
    }

    func targetPoint(for placement: WireframeCalloutPlacement) -> CGPoint {
        switch placement {
        case .toolbar:
            return CGPoint(x: windowRect.midX, y: windowRect.minY + windowRect.height * 0.15)
        case .leftSidebar:
            return CGPoint(x: windowRect.minX + windowRect.width * 0.22, y: windowRect.minY + windowRect.height * 0.46)
        case .rightSidebar:
            return CGPoint(x: windowRect.minX + windowRect.width * 0.80, y: windowRect.minY + windowRect.height * 0.44)
        case .cards:
            return CGPoint(x: windowRect.minX + windowRect.width * 0.56, y: windowRect.minY + windowRect.height * 0.48)
        case .quickTerminal:
            return CGPoint(x: windowRect.minX + windowRect.width * 0.50, y: windowRect.minY + windowRect.height * 0.86)
        }
    }

    private var bottomLabelY: CGFloat {
        min(size.height - 42, max(windowRect.maxY + 38, size.height * 0.84))
    }
}

#Preview("Onboarding Tour") {
    OnboardingTourView(vimBindingsEnabled: .constant(true))
        .padding(28)
        .frame(width: 670, height: 520)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
        .preferredColorScheme(.dark)
}

#Preview("Onboarding Tour - Narrow") {
    OnboardingTourView(vimBindingsEnabled: .constant(false))
        .padding(28)
        .frame(width: 570, height: 520)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
        .preferredColorScheme(.dark)
}
