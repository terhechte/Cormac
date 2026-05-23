import AppKit
import CormacDesignSystem
import SwiftUI

@MainActor
struct OnboardingTourView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("The Cormac window at a glance")
                    .font(.system(size: 24, weight: .semibold))
                Text("The workspace is built around cards, sidebars, a toolbar, and the quick terminal.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            WindowWireframeView()
                .frame(maxWidth: .infinity)
                .frame(height: 390)
        }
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
    OnboardingTourView()
        .padding(28)
        .frame(width: 670, height: 520)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
        .preferredColorScheme(.dark)
}

#Preview("Onboarding Tour - Narrow") {
    OnboardingTourView()
        .padding(28)
        .frame(width: 570, height: 520)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
        .preferredColorScheme(.dark)
}
