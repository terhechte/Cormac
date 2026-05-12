import AppKit
import SwiftUI

private struct CormacDesignSystemPreviewCatalog: View {
    private let colors: [(String, NSColor)] = [
        ("appBackground", CormacDesign.Color.appBackground),
        ("stripBackground", CormacDesign.Color.stripBackground),
        ("cardBackground", CormacDesign.Color.cardBackground),
        ("headerBackground", CormacDesign.Color.headerBackground),
        ("toolbarBackground", CormacDesign.Color.toolbarBackground),
        ("floatingChromeBackground", CormacDesign.Color.floatingChromeBackground),
        ("sidebarBorder", CormacDesign.Color.sidebarBorder),
        ("sidebarIcon", CormacDesign.Color.sidebarIcon),
        ("sidebarFolderIcon", CormacDesign.Color.sidebarFolderIcon),
        ("sidebarSecondaryText", CormacDesign.Color.sidebarSecondaryText),
        ("statusBarText", CormacDesign.Color.statusBarText),
        ("activeBorder", CormacDesign.Color.activeBorder),
        ("inactiveBorder", CormacDesign.Color.inactiveBorder),
        ("elevatedBorder", CormacDesign.Color.elevatedBorder),
        ("agentAttentionBorder", CormacDesign.Color.agentAttentionBorder),
        ("runningIndicator", CormacDesign.Color.runningIndicator),
        ("vimModeAccent", CormacDesign.Color.vimModeAccent),
        ("diffAddedLine", CormacDesign.Color.diffAddedLineBackground),
        ("diffRemovedLine", CormacDesign.Color.diffRemovedLineBackground),
        ("diffHunkHeader", CormacDesign.Color.diffHunkHeaderBackground),
    ]

    private let labelStyles: [(String, CormacLabelStyle)] = [
        ("largeTitle", .largeTitle),
        ("title", .title),
        ("titleSmall", .titleSmall),
        ("body", .body),
        ("bodyMedium", .bodyMedium),
        ("caption", .caption),
        ("captionMedium", .captionMedium),
        ("captionSemibold", .captionSemibold),
        ("monospaceBody", .monospaceBody),
        ("monospaceSmall", .monospaceSmall),
        ("monospaceDigitCaption", .monospaceDigitCaption),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                title("Cormac Design System")
                colorSection
                typographySection
                appKitControlSection
                swiftUIBridgeSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(CormacDesign.SwiftUI.Colors.appBackground)
    }

    private var colorSection: some View {
        section("Colors") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(colors, id: \.0) { name, color in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: color))
                            .frame(height: 42)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.12)))
                        Text(name)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var typographySection: some View {
        section("Typography") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(labelStyles, id: \.0) { name, style in
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        Text(name)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .frame(width: 170, alignment: .leading)
                        Text("The quick brown fox jumps over 13 panes")
                            .font(Font(style.font))
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var appKitControlSection: some View {
        section("AppKit Components") {
            VStack(alignment: .leading, spacing: 14) {
                AppKitPreviewRow(title: "Buttons") {
                    NSStackView(views: [
                        NSButton.cormacButton(title: "Chrome", target: nil, action: nil, style: .chrome),
                        NSButton.cormacButton(title: "Toolbar", target: nil, action: nil, style: .toolbar),
                        NSButton.cormacButton(title: "Compact", target: nil, action: nil, style: .toolbarCompact),
                        NSButton.cormacButton(title: "Inline", target: nil, action: nil, style: .inline),
                        NSButton.cormacButton(title: "Large Rounded", target: nil, action: nil, style: .largeRounded),
                    ]).configuredHorizontal()
                }

                AppKitPreviewRow(title: "Icon Buttons") {
                    let left = NSButton.cormacIconButton(
                        symbolName: "sidebar.left",
                        accessibilityLabel: "Toggle File Navigator",
                        target: nil,
                        action: nil,
                        style: .toolbarToggle
                    )
                    left.constrainToCormacIconButtonSize(.toolbarToggle)
                    left.setCormacIconButtonActive(true)

                    let recent = NSButton.cormacIconButton(
                        symbolName: "clock",
                        accessibilityLabel: "Only show recent files",
                        target: nil,
                        action: nil,
                        style: .sidebarControl
                    )
                    recent.constrainToCormacIconButtonSize(.sidebarControl)

                    let refresh = NSButton.cormacIconButton(
                        symbolName: "arrow.clockwise",
                        accessibilityLabel: "Refresh files",
                        target: nil,
                        action: nil,
                        style: .sidebarControl
                    )
                    refresh.constrainToCormacIconButtonSize(.sidebarControl)

                    return NSStackView(views: [left, recent, refresh]).configuredHorizontal()
                }

                AppKitPreviewRow(title: "Indicators") {
                    NSStackView(views: [
                        CormacAccentDot(color: .systemGreen),
                        CormacAccentDot(color: .systemPurple, diameter: 12),
                        CormacRunningIndicator(),
                        CormacLetterPill(letter: "a"),
                        CormacLetterPill(letter: "B", state: .active),
                        CormacLetterPill(letter: "c", state: .pending),
                    ]).configuredHorizontal()
                }

                AppKitPreviewRow(title: "Workspace Tabs") {
                    let active = CormacWorkspaceTabPill()
                    active.configure(.init(title: "Cormac", count: 5, accentColor: .systemGreen, hasRunningProcess: true, isActive: true))
                    let inactive = CormacWorkspaceTabPill()
                    inactive.configure(.init(title: "Experiments", count: 2, accentColor: .systemPurple, hasRunningProcess: false, isActive: false))
                    return NSStackView(views: [active, inactive]).configuredHorizontal()
                }

                AppKitPreviewRow(title: "Sidebar Rows") {
                    let file = CormacSidebarFileCellView()
                    file.configure(.init(
                        title: "WorkspaceWindowController.swift",
                        symbolName: "doc",
                        symbolAccessibilityDescription: "File",
                        trailingText: "M",
                        trailingColor: .systemOrange
                    ))

                    let interaction = CormacSidebarTwoLineCellView()
                    interaction.configure(.init(
                        title: "Resume editor card polish",
                        subtitle: "Codex",
                        trailingText: "12m",
                        toolTip: nil
                    ))

                    let stack = NSStackView(views: [file, interaction])
                    stack.orientation = .vertical
                    stack.alignment = .leading
                    stack.spacing = CormacDesign.Spacing.small
                    for row in [file, interaction] {
                        row.widthAnchor.constraint(equalToConstant: 300).isActive = true
                    }
                    file.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarRowHeight).isActive = true
                    interaction.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarInteractionRowHeight).isActive = true
                    return stack
                }

                AppKitPreviewRow(title: "Input + Overlay") {
                    let search = NSSearchField()
                    search.placeholderString = "Search workspace"
                    search.applyCormacOverlaySearchStyle()
                    search.frame.size.width = 220
                    let panel = CormacOverlayPanelView(frame: NSRect(x: 0, y: 0, width: 280, height: 56))
                    panel.addSubview(search)
                    search.frame = NSRect(x: 16, y: 12, width: 248, height: 32)
                    return panel
                }
            }
        }
    }

    private var swiftUIBridgeSection: some View {
        section("SwiftUI Bridge") {
            HStack(spacing: 14) {
                tokenCard("Background", CormacDesign.SwiftUI.Colors.conversationBackground)
                tokenCard("Panel", CormacDesign.SwiftUI.Colors.conversationPanel)
                tokenCard("User Bubble", CormacDesign.SwiftUI.Colors.conversationUserBubble)
                tokenCard("Accent", CormacDesign.SwiftUI.Colors.conversationAccent)
            }
        }
    }

    private func tokenCard(_ title: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: CormacDesign.SwiftUI.Radii.small)
                .fill(color)
                .frame(width: 130, height: 46)
                .overlay(RoundedRectangle(cornerRadius: CormacDesign.SwiftUI.Radii.small).stroke(.white.opacity(0.12)))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.primary)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content()
        }
    }
}

private struct AppKitPreviewRow: NSViewRepresentable {
    var title: String
    var makeSample: @MainActor () -> NSView

    init(title: String, makeSample: @escaping @MainActor () -> NSView) {
        self.title = title
        self.makeSample = makeSample
    }

    func makeNSView(context: Context) -> NSView {
        let titleLabel = NSTextField.cormacLabel(title, style: .captionMedium, color: .secondaryLabelColor)
        titleLabel.frame = NSRect(x: 0, y: 0, width: 130, height: 24)
        let sample = makeSample()
        sample.frame.origin = NSPoint(x: 150, y: 0)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: max(64, sample.fittingSize.height + 8)))
        container.addSubview(titleLabel)
        container.addSubview(sample)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private extension NSStackView {
    func configuredHorizontal() -> NSStackView {
        orientation = .horizontal
        alignment = .centerY
        spacing = CormacDesign.Spacing.medium
        return self
    }
}

#Preview("Cormac Design System") {
    CormacDesignSystemPreviewCatalog()
        .frame(width: 920, height: 760)
        .preferredColorScheme(.dark)
}
