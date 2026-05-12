import AppKit
import CormacDesignSystem
import UniformTypeIdentifiers

@MainActor
final class ThemingSettingsViewController: NSViewController, NSTextFieldDelegate {
    private struct BundledTheme {
        var url: URL
        var document: CormacThemeFile
    }

    private final class TokenControls {
        weak var colorWell: NSColorWell?
        weak var field: NSTextField?
        weak var slider: NSSlider?

        init(colorWell: NSColorWell? = nil, field: NSTextField? = nil, slider: NSSlider? = nil) {
            self.colorWell = colorWell
            self.field = field
            self.slider = slider
        }
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    @MainActor
    private final class ComponentPreviewHost: NSView {
        private weak var owner: ThemingSettingsViewController?
        private let component: CormacThemeComponent
        private var sampleView: NSView?
        private var sampleConstraints: [NSLayoutConstraint] = []
        private var heightConstraint: NSLayoutConstraint?

        init(component: CormacThemeComponent, owner: ThemingSettingsViewController) {
            self.component = component
            self.owner = owner
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            widthAnchor.constraint(equalToConstant: 620).isActive = true
            heightConstraint = heightAnchor.constraint(equalToConstant: owner.previewHeight(for: component))
            heightConstraint?.isActive = true
            refresh()
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func refresh() {
            applyCormacLayer(
                backgroundColor: CormacDesign.Color.stripBackground,
                cornerRadius: CormacDesign.CornerRadius.card,
                borderColor: CormacDesign.Color.elevatedBorder,
                borderWidth: 1
            )
            heightConstraint?.constant = owner?.previewHeight(for: component) ?? 96

            NSLayoutConstraint.deactivate(sampleConstraints)
            sampleView?.removeFromSuperview()
            sampleConstraints = []

            guard let sample = owner?.makePreviewSample(for: component) else { return }
            sample.translatesAutoresizingMaskIntoConstraints = false
            addSubview(sample)
            sampleView = sample

            sampleConstraints = [
                sample.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
                sample.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
                sample.centerYAnchor.constraint(equalTo: centerYAnchor),
            ]
            NSLayoutConstraint.activate(sampleConstraints)
        }
    }

    private let tokens = CormacThemeManager.tokens
    private let manager = CormacThemeManager.shared
    private let presetPopup = NSPopUpButton()
    private var controlsByTokenID: [String: TokenControls] = [:]
    private var previewHosts: [ComponentPreviewHost] = []
    private var bundledThemes: [BundledTheme] = []
    private var observerToken: NSObjectProtocol?
    private var isSyncingControls = false

    override func loadView() {
        bundledThemes = Self.loadBundledThemes()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 700, height: 560))
        root.autoresizingMask = [.width, .height]
        view = root

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)

        let componentCount = CormacThemeComponent.allCases.filter { component in
            tokens.contains { $0.component == component }
        }.count
        let previewCount = CormacThemeComponent.allCases.filter { hasPreview(for: $0) }.count
        let documentHeight = CGFloat(tokens.count * 38 + componentCount * 72 + previewCount * 112 + 88)
        let documentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 700, height: max(900, documentHeight)))
        documentView.autoresizingMask = [.width]
        scrollView.documentView = documentView

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: root.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: CormacDesign.Padding.settings),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -CormacDesign.Padding.settings),
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: CormacDesign.Padding.settings),
        ])

        let header = makeHeader()
        stack.addArrangedSubview(header)

        previewHosts.removeAll()
        for component in CormacThemeComponent.allCases {
            let componentTokens = tokens.filter { $0.component == component }
            guard !componentTokens.isEmpty else { continue }
            stack.addArrangedSubview(makeSection(component: component, tokens: componentTokens))
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        syncControlsFromTheme()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        installThemeObserver()
        syncControlsFromTheme()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        removeThemeObserver()
    }

    private func installThemeObserver() {
        guard observerToken == nil else { return }
        observerToken = NotificationCenter.default.addObserver(
            forName: CormacThemeManager.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncControlsFromTheme()
            }
        }
    }

    private func removeThemeObserver() {
        if let observerToken {
            NotificationCenter.default.removeObserver(observerToken)
            self.observerToken = nil
        }
    }

    private func makeHeader() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField.cormacLabel("Theming", style: .title)
        title.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(title)

        let presetLabel = CormacSettingsControls.label("Preset:", alignment: .right)
        presetLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(presetLabel)

        presetPopup.applyCormacPopupStyle(fontSize: 12)
        presetPopup.target = self
        presetPopup.action = #selector(presetChanged(_:))
        presetPopup.translatesAutoresizingMaskIntoConstraints = false
        presetPopup.widthAnchor.constraint(equalToConstant: 220).isActive = true
        container.addSubview(presetPopup)
        populatePresetPopup()

        let importButton = CormacSettingsControls.resetButton(title: "Import JSON...", target: self, action: #selector(importTheme(_:)))
        importButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(importButton)

        let exportButton = CormacSettingsControls.resetButton(title: "Export JSON...", target: self, action: #selector(exportTheme(_:)))
        exportButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(exportButton)

        let resetButton = CormacSettingsControls.resetButton(title: "Reset All", target: self, action: #selector(resetAll(_:)))
        resetButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(resetButton)

        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            title.topAnchor.constraint(equalTo: container.topAnchor),
            title.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            resetButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            resetButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),

            presetLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            presetLabel.centerYAnchor.constraint(equalTo: presetPopup.centerYAnchor),
            presetLabel.widthAnchor.constraint(equalToConstant: 58),

            presetPopup.leadingAnchor.constraint(equalTo: presetLabel.trailingAnchor, constant: CormacDesign.Padding.medium),
            presetPopup.topAnchor.constraint(equalTo: title.bottomAnchor, constant: CormacDesign.Padding.large),
            presetPopup.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            importButton.leadingAnchor.constraint(equalTo: presetPopup.trailingAnchor, constant: CormacDesign.Padding.medium),
            importButton.centerYAnchor.constraint(equalTo: presetPopup.centerYAnchor),

            exportButton.leadingAnchor.constraint(equalTo: importButton.trailingAnchor, constant: CormacDesign.Padding.small),
            exportButton.centerYAnchor.constraint(equalTo: presetPopup.centerYAnchor),
            exportButton.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),

            container.widthAnchor.constraint(greaterThanOrEqualToConstant: 600),
        ])

        return container
    }

    private func makeSection(component: CormacThemeComponent, tokens: [CormacThemeToken]) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField.cormacLabel(component.label, style: .bodyMedium, color: .secondaryLabelColor)
        label.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(label)

        if let preview = makePreview(for: component) {
            stack.addArrangedSubview(preview)
        }

        let grid = NSGridView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 8
        grid.columnSpacing = 14
        grid.yPlacement = .center
        grid.xPlacement = .leading

        for token in tokens {
            let label = CormacSettingsControls.label("\(token.label):", alignment: .right)
            label.widthAnchor.constraint(equalToConstant: 230).isActive = true
            grid.addRow(with: [label, makeControl(for: token)])
        }

        stack.addArrangedSubview(grid)
        return stack
    }

    private func makePreview(for component: CormacThemeComponent) -> NSView? {
        guard hasPreview(for: component) else { return nil }
        let host = ComponentPreviewHost(component: component, owner: self)
        previewHosts.append(host)
        return host
    }

    private func hasPreview(for component: CormacThemeComponent) -> Bool {
        switch component {
        case .windowChrome,
             .entryCards,
             .workspaceTabs,
             .sidebar,
             .statusBar,
             .diff,
             .fileList,
             .editor,
             .terminal,
             .composer,
             .overlays,
             .minimap,
             .agentAttention:
            return true
        case .foundations, .previewCatalog:
            return false
        }
    }

    private func previewHeight(for component: CormacThemeComponent) -> CGFloat {
        switch component {
        case .diff:
            return CormacDesign.Size.diffFileHeaderHeight
                + CormacDesign.Size.diffHunkHeaderHeight
                + CormacDesign.Size.diffLineHeight * 4
                + 46
        case .fileList:
            return CormacDesign.Size.toolbarHeight + 142
        case .editor:
            return 166
        case .terminal:
            return 146
        case .sidebar:
            return CormacDesign.Size.sidebarSearchHeight
                + CormacDesign.Size.sidebarRowHeight
                + CormacDesign.Size.sidebarInteractionRowHeight
                + 58
        case .composer:
            return 148
        case .minimap:
            return 132
        case .entryCards:
            return max(126, CormacDesign.Size.entryHeaderHeight + 98)
        case .overlays:
            return 126
        case .windowChrome, .workspaceTabs, .statusBar, .agentAttention:
            return 96
        case .foundations, .previewCatalog:
            return 0
        }
    }

    private func makePreviewSample(for component: CormacThemeComponent) -> NSView? {
        switch component {
        case .windowChrome:
            return makeWindowChromePreview()
        case .entryCards:
            return makeEntryCardsPreview()
        case .workspaceTabs:
            return makeWorkspaceTabsPreview()
        case .sidebar:
            return makeSidebarPreview()
        case .statusBar:
            return makeStatusBarPreview()
        case .diff:
            return makeDiffPreview()
        case .fileList:
            return makeFileListPreview()
        case .editor:
            return makeEditorPreview()
        case .terminal:
            return makeTerminalPreview()
        case .composer:
            return makeComposerPreview()
        case .overlays:
            return makeOverlaysPreview()
        case .minimap:
            return makeMinimapPreview()
        case .agentAttention:
            return makeAgentAttentionPreview()
        case .foundations, .previewCatalog:
            return nil
        }
    }

    private func makeWindowChromePreview() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.applyCormacLayer(backgroundColor: CormacDesign.Color.appBackground)

        let toolbar = CormacToolbarView()
        toolbar.layer?.backgroundColor = CormacDesign.Color.toolbarBackground.cgColor
        let toggle = NSButton.cormacIconButton(
            symbolName: "sidebar.left",
            accessibilityLabel: "Sidebar",
            target: nil,
            action: nil,
            style: .toolbarToggle
        )
        toggle.constrainToCormacIconButtonSize(.toolbarToggle)
        toggle.setCormacIconButtonActive(true)

        let title = NSTextField.cormacLabel("~/Developer/Cormac", style: .captionMedium, color: .secondaryLabelColor)
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let add = NSButton.cormacButton(title: "New", target: nil, action: nil, style: .toolbarCompact)
        let stack = NSStackView(views: [toggle, title, spacer, add])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.medium
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(stack)
        container.addSubview(toolbar)

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.applyCormacLayer(backgroundColor: CormacDesign.Color.splitDividerBackground)
        container.addSubview(divider)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 560),
            container.heightAnchor.constraint(equalToConstant: 56),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: container.topAnchor, constant: CormacDesign.Margin.WindowChrome.toolbarButtonTop),
            toolbar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarHeight),
            stack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: CormacDesign.Padding.medium),
            stack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -CormacDesign.Padding.medium),
            stack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            divider.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: CormacDesign.Size.splitDividerThickness),
        ])
        return container
    }

    private func makeEntryCardsPreview() -> NSView {
        let stack = NSStackView(views: [
            makeEntryCardPreview(title: "Editor", subtitle: "active", state: .active),
            makeEntryCardPreview(title: "Terminal", subtitle: "idle", state: .inactive),
        ])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.xlarge
        return stack
    }

    private func makeEntryCardPreview(title: String, subtitle: String, state: CormacEntryCardState) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let background = CormacEntryCardBackgroundView()
        background.state = state
        let border = CormacEntryCardBorderView()
        border.state = state
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.applyCormacLayer(
            backgroundColor: state == .active
                ? CormacDesign.Color.activeCardHeaderBackground
                : CormacDesign.Color.inactiveCardHeaderBackground,
            cornerRadius: CormacDesign.CornerRadius.cardHeader
        )

        let titleLabel = NSTextField.cormacLabel(
            title,
            style: .captionMedium,
            color: state == .active
                ? CormacDesign.Color.activeCardHeaderText
                : CormacDesign.Color.inactiveCardHeaderText
        )
        let subtitleLabel = NSTextField.cormacLabel(subtitle, style: .monospaceCaption, color: .secondaryLabelColor)
        let headerStack = NSStackView(views: [titleLabel, subtitleLabel])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = CormacDesign.Padding.CardHeader.itemSpacing
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerStack)

        let body = NSTextField.cormacLabel("let selection = editor.currentRange", style: .monospaceSmall, color: .secondaryLabelColor)
        body.translatesAutoresizingMaskIntoConstraints = false

        for view in [background, border, header, body] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 252),
            container.heightAnchor.constraint(equalToConstant: max(82, CormacDesign.Size.entryHeaderHeight + 52)),
            background.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            background.topAnchor.constraint(equalTo: container.topAnchor),
            background.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            border.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            border.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            border.topAnchor.constraint(equalTo: background.topAnchor),
            border.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.heightAnchor.constraint(equalToConstant: CormacDesign.Size.entryHeaderHeight),
            headerStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: CormacDesign.Padding.CardHeader.horizontal),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -CormacDesign.Padding.CardHeader.horizontal),
            headerStack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            body.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            body.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -14),
            body.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
        ])
        return container
    }

    private func makeWorkspaceTabsPreview() -> NSView {
        let active = CormacWorkspaceTabPill()
        active.configure(.init(title: "Cormac", count: 5, accentColor: .systemGreen, hasRunningProcess: true, isActive: true))
        active.layer?.cornerRadius = CormacDesign.CornerRadius.workspaceTab

        let inactive = CormacWorkspaceTabPill()
        inactive.configure(.init(title: "Research", count: 2, accentColor: .systemPurple, isActive: false))
        inactive.layer?.cornerRadius = CormacDesign.CornerRadius.workspaceTab

        let stack = NSStackView(views: [active, inactive])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Margin.WindowChrome.tabBarHorizontalGap
        return stack
    }

    private func makeSidebarPreview() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.applyCormacLayer(
            backgroundColor: CormacDesign.Color.floatingChromeBackground,
            borderColor: CormacDesign.Color.sidebarBorder,
            borderWidth: CormacDesign.Size.internalDividerThickness
        )

        let controls = NSStackView()
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = CormacDesign.Padding.Sidebar.controlGap
        controls.translatesAutoresizingMaskIntoConstraints = false

        let recent = NSButton.cormacIconButton(symbolName: "clock", accessibilityLabel: "Recent", target: nil, action: nil, style: .sidebarControl)
        recent.constrainToCormacIconButtonSize(.sidebarControl)
        recent.setCormacIconButtonActive(true)
        let files = NSButton.cormacIconButton(symbolName: "folder", accessibilityLabel: "Files", target: nil, action: nil, style: .sidebarControl)
        files.constrainToCormacIconButtonSize(.sidebarControl)
        controls.addArrangedSubview(recent)
        controls.addArrangedSubview(files)

        let searchShell = NSView()
        searchShell.translatesAutoresizingMaskIntoConstraints = false
        searchShell.applyCormacLayer(
            backgroundColor: CormacDesign.Color.cardBackground.withAlphaComponent(0.55),
            cornerRadius: CormacDesign.CornerRadius.control,
            borderColor: CormacDesign.Color.sidebarBorder,
            borderWidth: 1
        )
        let searchLabel = NSTextField.cormacLabel("Search files", style: .caption, color: CormacDesign.Color.sidebarSecondaryText)
        searchLabel.translatesAutoresizingMaskIntoConstraints = false
        searchShell.addSubview(searchLabel)

        let file = CormacSidebarFileCellView()
        file.configure(.init(
            title: "ThemingSettingsViewController.swift",
            symbolName: "doc",
            symbolAccessibilityDescription: "File",
            symbolTintColor: CormacDesign.Color.sidebarIcon,
            trailingText: "M",
            trailingColor: .systemOrange
        ))

        let folder = CormacSidebarFileCellView()
        folder.configure(.init(
            title: "Sources",
            symbolName: "folder.fill",
            symbolAccessibilityDescription: "Folder",
            symbolTintColor: CormacDesign.Color.sidebarFolderIcon
        ))

        let interaction = CormacSidebarTwoLineCellView()
        interaction.configure(.init(title: "Theme preview polish", subtitle: "Codex", trailingText: "12m"))

        for view in [controls, searchShell, folder, file, interaction] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 292),
            container.heightAnchor.constraint(equalToConstant: previewHeight(for: .sidebar) - 30),
            controls.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: CormacDesign.Padding.Sidebar.controlHorizontal),
            controls.topAnchor.constraint(equalTo: container.topAnchor, constant: CormacDesign.Padding.Sidebar.controlTop),
            searchShell.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: CormacDesign.Padding.Sidebar.searchLeading),
            searchShell.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -CormacDesign.Padding.Sidebar.searchLeading),
            searchShell.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: CormacDesign.Margin.Sidebar.searchToControlsGap),
            searchShell.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarSearchHeight),
            searchLabel.leadingAnchor.constraint(equalTo: searchShell.leadingAnchor, constant: CormacDesign.Padding.medium),
            searchLabel.centerYAnchor.constraint(equalTo: searchShell.centerYAnchor),
            folder.leadingAnchor.constraint(equalTo: searchShell.leadingAnchor),
            folder.trailingAnchor.constraint(equalTo: searchShell.trailingAnchor),
            folder.topAnchor.constraint(equalTo: searchShell.bottomAnchor, constant: CormacDesign.Margin.Sidebar.modeToListGap),
            folder.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarRowHeight),
            file.leadingAnchor.constraint(equalTo: folder.leadingAnchor, constant: CormacDesign.Size.sidebarIndentation),
            file.trailingAnchor.constraint(equalTo: folder.trailingAnchor),
            file.topAnchor.constraint(equalTo: folder.bottomAnchor),
            file.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarRowHeight),
            interaction.leadingAnchor.constraint(equalTo: searchShell.leadingAnchor),
            interaction.trailingAnchor.constraint(equalTo: searchShell.trailingAnchor),
            interaction.topAnchor.constraint(equalTo: file.bottomAnchor, constant: CormacDesign.Margin.Sidebar.interactionBottom),
            interaction.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarInteractionRowHeight),
        ])
        return container
    }

    private func makeStatusBarPreview() -> NSView {
        let statusBar = CormacStatusBarChromeView()
        let path = NSTextField.cormacLabel("~/Developer/Cormac", style: .caption, color: CormacDesign.Color.statusBarText)
        let branch = NSTextField.cormacLabel("main +4", style: .captionMedium, color: CormacDesign.Color.statusBarText)
        let indicator = CormacRunningIndicator(diameter: CormacDesign.Size.statusDot)

        let stack = NSStackView(views: [path, branch, indicator])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Padding.StatusBar.gitItemGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(stack)

        NSLayoutConstraint.activate([
            statusBar.widthAnchor.constraint(equalToConstant: 560),
            statusBar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.statusPillHeight),
            stack.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: CormacDesign.Padding.StatusBar.horizontal),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: statusBar.trailingAnchor, constant: -CormacDesign.Padding.StatusBar.horizontal),
            stack.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
        ])
        return statusBar
    }

    private func makeDiffPreview() -> NSView {
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 0
        outer.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileContainerStyle(outer)

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyFileHeaderStyle(header)
        let title = NSTextField.cormacLabel("Sources/CormacTheme.swift", style: .captionMedium, color: .labelColor)
        let stage = NSButton.cormacButton(title: "Stage File", target: nil, action: nil, style: .toolbarCompact)
        let headerStack = NSStackView(views: [title, stage])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = CormacDesign.Spacing.medium
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerStack)

        let hunk = NSView()
        hunk.translatesAutoresizingMaskIntoConstraints = false
        CormacDiffStyling.applyHunkHeaderStyle(hunk)
        let hunkTitle = NSTextField.cormacLabel("@@ -42,6 +42,8 @@", style: .monospaceCaptionMedium, color: .secondaryLabelColor)
        hunkTitle.translatesAutoresizingMaskIntoConstraints = false
        hunk.addSubview(hunkTitle)

        outer.addArrangedSubview(header)
        outer.addArrangedSubview(hunk)
        outer.addArrangedSubview(makeDiffPreviewLine(.context, old: 42, new: 42, prefix: " ", text: "public enum CormacThemeComponent {"))
        outer.addArrangedSubview(makeDiffPreviewLine(.removed, old: 43, new: nil, prefix: "-", text: "    case colors"))
        outer.addArrangedSubview(makeDiffPreviewLine(.added, old: nil, new: 43, prefix: "+", text: "    case sidebar"))
        outer.addArrangedSubview(makeDiffPreviewLine(.added, old: nil, new: 44, prefix: "+", text: "    case diff"))

        NSLayoutConstraint.activate([
            outer.widthAnchor.constraint(equalToConstant: 560),
            header.widthAnchor.constraint(equalTo: outer.widthAnchor),
            header.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffFileHeaderHeight),
            headerStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            headerStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            headerStack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            hunk.widthAnchor.constraint(equalTo: outer.widthAnchor),
            hunk.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffHunkHeaderHeight),
            hunkTitle.leadingAnchor.constraint(equalTo: hunk.leadingAnchor, constant: 10),
            hunkTitle.centerYAnchor.constraint(equalTo: hunk.centerYAnchor),
        ])
        return outer
    }

    private func makeDiffPreviewLine(
        _ kind: CormacDiffStyling.LineKind,
        old: Int?,
        new: Int?,
        prefix: String,
        text: String
    ) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.applyCormacLayer(backgroundColor: CormacDiffStyling.backgroundColor(for: kind))

        let oldNumber = CormacDiffStyling.lineNumberLabel(old)
        let newNumber = CormacDiffStyling.lineNumberLabel(new)
        let prefixLabel = NSTextField.cormacLabel(prefix, style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        prefixLabel.alignment = .center
        let textLabel = NSTextField.cormacLabel(text, style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        textLabel.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [oldNumber, newNumber, prefixLabel, textLabel])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)

        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalToConstant: 560),
            row.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
            stack.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            oldNumber.widthAnchor.constraint(equalToConstant: 44),
            newNumber.widthAnchor.constraint(equalToConstant: 44),
            prefixLabel.widthAnchor.constraint(equalToConstant: 22),
        ])
        return row
    }

    private func makeFileListPreview() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.applyCormacLayer(backgroundColor: CormacDesign.Color.fileListBackground)

        let toolbar = CormacToolbarView()
        toolbar.layer?.backgroundColor = CormacDesign.Color.fileListToolbarBackground.cgColor
        let path = NSTextField.cormacLabel("~/Developer/Cormac", style: .captionMedium, color: CormacDesign.Color.fileListSecondaryText)
        let open = NSButton.cormacButton(title: "Terminal Here", target: nil, action: nil, style: .toolbarCompact)
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let toolbarStack = NSStackView(views: [path, spacer, open])
        toolbarStack.orientation = .horizontal
        toolbarStack.alignment = .centerY
        toolbarStack.spacing = CormacDesign.Spacing.medium
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarStack)

        let table = NSStackView()
        table.orientation = .vertical
        table.alignment = .leading
        table.spacing = 0
        table.translatesAutoresizingMaskIntoConstraints = false
        table.addArrangedSubview(makeFileListHeaderRow())
        table.addArrangedSubview(makeFileListRow(name: "Sources", size: "--", date: "Today", folder: true, selected: false))
        table.addArrangedSubview(makeFileListRow(name: "CormacTheme.swift", size: "31 KB", date: "12:41", folder: false, selected: true))
        table.addArrangedSubview(makeFileListRow(name: "Package.swift", size: "4 KB", date: "Yesterday", folder: false, selected: false))

        container.addSubview(toolbar)
        container.addSubview(table)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 560),
            container.heightAnchor.constraint(equalToConstant: previewHeight(for: .fileList) - 30),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: container.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarHeight),
            toolbarStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolbarStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            toolbarStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            table.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            table.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
        ])
        return container
    }

    private func makeFileListHeaderRow() -> NSView {
        let row = makeFileListRowShell(background: CormacDesign.Color.fileListHeaderBackground, height: 28)
        let name = NSTextField.cormacLabel("Name", style: .captionMedium, color: CormacDesign.Color.fileListHeaderText)
        let size = NSTextField.cormacLabel("Size", style: .captionMedium, color: CormacDesign.Color.fileListHeaderText)
        let date = NSTextField.cormacLabel("Modified", style: .captionMedium, color: CormacDesign.Color.fileListHeaderText)
        addFileListColumns(to: row, name: name, size: size, date: date)
        return row
    }

    private func makeFileListRow(name: String, size: String, date: String, folder: Bool, selected: Bool) -> NSView {
        let row = makeFileListRowShell(
            background: selected ? CormacDesign.Color.fileListSelectedRowBackground : CormacDesign.Color.fileListRowBackground,
            height: 26
        )
        let textColor = selected ? CormacDesign.Color.fileListSelectedRowText : CormacDesign.Color.fileListText
        let secondary = selected ? CormacDesign.Color.fileListSelectedRowText : CormacDesign.Color.fileListSecondaryText
        let nameField = NSTextField.cormacLabel(name, style: .caption, color: textColor)
        let image = NSImageView()
        image.image = NSImage(systemSymbolName: folder ? "folder.fill" : "doc", accessibilityDescription: nil)
        image.contentTintColor = folder ? CormacDesign.Color.fileListFolderIcon : CormacDesign.Color.fileListIcon
        image.translatesAutoresizingMaskIntoConstraints = false
        let nameStack = NSStackView(views: [image, nameField])
        nameStack.orientation = .horizontal
        nameStack.alignment = .centerY
        nameStack.spacing = CormacDesign.Spacing.small
        NSLayoutConstraint.activate([
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
        ])
        let sizeField = NSTextField.cormacLabel(size, style: .caption, color: secondary)
        let dateField = NSTextField.cormacLabel(date, style: .caption, color: secondary)
        addFileListColumns(to: row, name: nameStack, size: sizeField, date: dateField)
        return row
    }

    private func makeFileListRowShell(background: NSColor, height: CGFloat) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.applyCormacLayer(backgroundColor: background)
        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalToConstant: 560),
            row.heightAnchor.constraint(equalToConstant: height),
        ])
        return row
    }

    private func addFileListColumns(to row: NSView, name: NSView, size: NSView, date: NSView) {
        let stack = NSStackView(views: [name, size, date])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            size.widthAnchor.constraint(equalToConstant: 84),
            date.widthAnchor.constraint(equalToConstant: 120),
        ])
    }

    private func makeEditorPreview() -> NSView {
        let editor = NSView()
        editor.translatesAutoresizingMaskIntoConstraints = false
        editor.applyCormacLayer(
            backgroundColor: CormacDesign.Color.editorBackground,
            cornerRadius: CormacDesign.CornerRadius.card,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )

        let toolbar = CormacToolbarView()
        toolbar.layer?.backgroundColor = CormacDesign.Color.editorCommandLineBackground.cgColor
        let path = NSTextField.cormacLabel("Sources/CormacTheme.swift", style: .captionMedium, color: CormacDesign.Color.editorToolbarText)
        let mode = NSTextField.cormacLabel("NORMAL", style: .monospaceCaptionSemibold, color: CormacDesign.Color.editorModeText)
        mode.alignment = .center
        mode.translatesAutoresizingMaskIntoConstraints = false
        mode.applyCormacLayer(
            backgroundColor: CormacDesign.Color.editorModeBackground,
            cornerRadius: CormacDesign.CornerRadius.control
        )
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let toolbarStack = NSStackView(views: [path, spacer, mode])
        toolbarStack.orientation = .horizontal
        toolbarStack.alignment = .centerY
        toolbarStack.spacing = CormacDesign.Spacing.medium
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarStack)

        let codeArea = NSView()
        codeArea.translatesAutoresizingMaskIntoConstraints = false
        codeArea.applyCormacLayer(backgroundColor: CormacDesign.Color.editorBackground)

        let gutter = NSView()
        gutter.translatesAutoresizingMaskIntoConstraints = false
        gutter.applyCormacLayer(backgroundColor: CormacDesign.Color.editorGutterBackground)
        codeArea.addSubview(gutter)

        let activeLine = NSView()
        activeLine.translatesAutoresizingMaskIntoConstraints = false
        activeLine.applyCormacLayer(backgroundColor: CormacDesign.Color.editorActiveLineBackground)
        codeArea.addSubview(activeLine)

        let selection = NSView()
        selection.translatesAutoresizingMaskIntoConstraints = false
        selection.applyCormacLayer(backgroundColor: CormacDesign.Color.editorSelectionBackground, cornerRadius: 2)
        codeArea.addSubview(selection)

        let cursor = NSView()
        cursor.translatesAutoresizingMaskIntoConstraints = false
        cursor.applyCormacLayer(backgroundColor: CormacDesign.Color.editorCursor)
        codeArea.addSubview(cursor)

        let lines = [
            ("18", "case sidebar = \"Sidebar\""),
            ("19", "case diff = \"Diff\""),
            ("20", "case editor = \"Editor\""),
        ]
        var previousLine: NSTextField?
        for (index, line) in lines.enumerated() {
            let number = NSTextField.cormacLabel(line.0, style: .monospaceDigitSmall, color: CormacDesign.Color.editorLineNumber)
            let code = NSTextField.cormacLabel(line.1, style: .monospaceBody, color: CormacDesign.Color.editorForeground)
            number.alignment = .right
            number.translatesAutoresizingMaskIntoConstraints = false
            code.translatesAutoresizingMaskIntoConstraints = false
            codeArea.addSubview(number)
            codeArea.addSubview(code)

            let topAnchor: NSLayoutYAxisAnchor = previousLine?.bottomAnchor ?? codeArea.topAnchor
            NSLayoutConstraint.activate([
                number.leadingAnchor.constraint(equalTo: codeArea.leadingAnchor, constant: 8),
                number.topAnchor.constraint(equalTo: topAnchor, constant: index == 0 ? 12 : 8),
                number.widthAnchor.constraint(equalToConstant: 30),
                code.leadingAnchor.constraint(equalTo: gutter.trailingAnchor, constant: 12),
                code.firstBaselineAnchor.constraint(equalTo: number.firstBaselineAnchor),
            ])
            previousLine = number
        }

        let commandLine = NSView()
        commandLine.translatesAutoresizingMaskIntoConstraints = false
        commandLine.applyCormacLayer(backgroundColor: CormacDesign.Color.editorCommandLineBackground)
        let command = NSTextField.cormacLabel(":theme preview", style: .monospaceSmall, color: CormacDesign.Color.editorToolbarText)
        command.translatesAutoresizingMaskIntoConstraints = false
        commandLine.addSubview(command)

        let errorBar = NSView()
        errorBar.translatesAutoresizingMaskIntoConstraints = false
        errorBar.applyCormacLayer(backgroundColor: CormacDesign.Color.editorErrorBackground)
        let error = NSTextField.cormacLabel("No diagnostics", style: .caption, color: CormacDesign.Color.editorErrorForeground)
        error.translatesAutoresizingMaskIntoConstraints = false
        errorBar.addSubview(error)

        editor.addSubview(toolbar)
        editor.addSubview(codeArea)
        editor.addSubview(commandLine)
        editor.addSubview(errorBar)

        NSLayoutConstraint.activate([
            editor.widthAnchor.constraint(equalToConstant: 560),
            editor.heightAnchor.constraint(equalToConstant: 136),
            toolbar.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: editor.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarHeight),
            toolbarStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolbarStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -10),
            toolbarStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            mode.widthAnchor.constraint(equalToConstant: 66),
            mode.heightAnchor.constraint(equalToConstant: 20),
            codeArea.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            codeArea.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            codeArea.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            codeArea.bottomAnchor.constraint(equalTo: commandLine.topAnchor),
            gutter.leadingAnchor.constraint(equalTo: codeArea.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: codeArea.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: codeArea.bottomAnchor),
            gutter.widthAnchor.constraint(equalToConstant: 48),
            activeLine.leadingAnchor.constraint(equalTo: codeArea.leadingAnchor),
            activeLine.trailingAnchor.constraint(equalTo: codeArea.trailingAnchor),
            activeLine.topAnchor.constraint(equalTo: codeArea.topAnchor, constant: 42),
            activeLine.heightAnchor.constraint(equalToConstant: 22),
            selection.leadingAnchor.constraint(equalTo: gutter.trailingAnchor, constant: 104),
            selection.topAnchor.constraint(equalTo: activeLine.topAnchor, constant: 4),
            selection.widthAnchor.constraint(equalToConstant: 124),
            selection.heightAnchor.constraint(equalToConstant: 14),
            cursor.leadingAnchor.constraint(equalTo: selection.trailingAnchor, constant: 4),
            cursor.topAnchor.constraint(equalTo: selection.topAnchor),
            cursor.widthAnchor.constraint(equalToConstant: 2),
            cursor.heightAnchor.constraint(equalTo: selection.heightAnchor),
            commandLine.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            commandLine.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            commandLine.bottomAnchor.constraint(equalTo: errorBar.topAnchor),
            commandLine.heightAnchor.constraint(equalToConstant: 22),
            command.leadingAnchor.constraint(equalTo: commandLine.leadingAnchor, constant: 10),
            command.centerYAnchor.constraint(equalTo: commandLine.centerYAnchor),
            errorBar.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            errorBar.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            errorBar.bottomAnchor.constraint(equalTo: editor.bottomAnchor),
            errorBar.heightAnchor.constraint(equalToConstant: 20),
            error.leadingAnchor.constraint(equalTo: errorBar.leadingAnchor, constant: 10),
            error.centerYAnchor.constraint(equalTo: errorBar.centerYAnchor),
        ])
        return editor
    }

    private func makeTerminalPreview() -> NSView {
        let terminal = NSView()
        terminal.translatesAutoresizingMaskIntoConstraints = false
        terminal.applyCormacLayer(
            backgroundColor: CormacDesign.Color.terminalBackground.withAlphaComponent(CormacDesign.Terminal.backgroundOpacity),
            cornerRadius: CormacDesign.CornerRadius.card,
            borderColor: CormacDesign.Color.terminalSplitDivider,
            borderWidth: 1
        )

        let lines = [
            ("$ swift test", CormacDesign.Color.terminalForeground),
            ("Test Suite 'CormacDesignSystemTests' passed", CormacDesign.Color.terminalAnsiGreen),
            ("warning: theme token preview", CormacDesign.Color.terminalAnsiYellow),
        ].map { text, color in
            NSTextField.cormacLabel(text, style: .monospaceBody, color: color)
        }
        let cursorBox = NSView()
        cursorBox.translatesAutoresizingMaskIntoConstraints = false
        cursorBox.applyCormacLayer(backgroundColor: CormacDesign.Color.terminalCursor, cornerRadius: 1)
        let cursorLabel = NSTextField.cormacLabel("x", style: .monospaceCaption, color: CormacDesign.Color.terminalCursorText)
        cursorLabel.translatesAutoresizingMaskIntoConstraints = false
        cursorBox.addSubview(cursorLabel)

        let textStack = NSStackView(views: lines + [cursorBox])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = CormacDesign.Spacing.small
        textStack.translatesAutoresizingMaskIntoConstraints = false
        terminal.addSubview(textStack)

        let swatches = [
            CormacDesign.Color.terminalAnsiRed,
            CormacDesign.Color.terminalAnsiGreen,
            CormacDesign.Color.terminalAnsiYellow,
            CormacDesign.Color.terminalAnsiBlue,
            CormacDesign.Color.terminalAnsiMagenta,
            CormacDesign.Color.terminalAnsiCyan,
        ].map { color in
            let view = NSView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.applyCormacLayer(backgroundColor: color, cornerRadius: 3)
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(equalToConstant: 18),
                view.heightAnchor.constraint(equalToConstant: 12),
            ])
            return view
        }
        let swatchStack = NSStackView(views: swatches)
        swatchStack.orientation = .horizontal
        swatchStack.alignment = .centerY
        swatchStack.spacing = CormacDesign.Spacing.small
        swatchStack.translatesAutoresizingMaskIntoConstraints = false
        terminal.addSubview(swatchStack)

        NSLayoutConstraint.activate([
            terminal.widthAnchor.constraint(equalToConstant: 560),
            terminal.heightAnchor.constraint(equalToConstant: 116),
            textStack.leadingAnchor.constraint(equalTo: terminal.leadingAnchor, constant: 14),
            textStack.topAnchor.constraint(equalTo: terminal.topAnchor, constant: 14),
            cursorBox.widthAnchor.constraint(equalToConstant: 10),
            cursorBox.heightAnchor.constraint(equalToConstant: 14),
            cursorLabel.centerXAnchor.constraint(equalTo: cursorBox.centerXAnchor),
            cursorLabel.centerYAnchor.constraint(equalTo: cursorBox.centerYAnchor),
            swatchStack.leadingAnchor.constraint(equalTo: textStack.leadingAnchor),
            swatchStack.bottomAnchor.constraint(equalTo: terminal.bottomAnchor, constant: -14),
        ])
        return terminal
    }

    private func makeComposerPreview() -> NSView {
        let composer = CormacComposerSurface(frame: .zero)
        composer.translatesAutoresizingMaskIntoConstraints = false

        let prompt = NSView()
        prompt.translatesAutoresizingMaskIntoConstraints = false
        prompt.applyCormacLayer(
            backgroundColor: CormacDesign.Color.composerPromptBackground,
            cornerRadius: CormacDesign.CornerRadius.overlay,
            borderColor: CormacDesign.Color.composerPromptBorder,
            borderWidth: 1
        )
        let promptLabel = NSTextField.cormacLabel("Group theme atoms by component", style: .body, color: .labelColor)
        promptLabel.translatesAutoresizingMaskIntoConstraints = false
        prompt.addSubview(promptLabel)

        let response = NSView()
        response.translatesAutoresizingMaskIntoConstraints = false
        CormacComposerStyling.applyResponseBoxStyle(response)
        let responseLabel = NSTextField.cormacLabel("Previewing Sidebar, Diff, and Terminal changes.", style: .caption, color: .secondaryLabelColor)
        responseLabel.translatesAutoresizingMaskIntoConstraints = false
        response.addSubview(responseLabel)

        composer.addSubview(prompt)
        composer.addSubview(response)

        NSLayoutConstraint.activate([
            composer.widthAnchor.constraint(equalToConstant: 520),
            composer.heightAnchor.constraint(equalToConstant: 112),
            prompt.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 14),
            prompt.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -14),
            prompt.topAnchor.constraint(equalTo: composer.topAnchor, constant: 14),
            prompt.heightAnchor.constraint(equalToConstant: 36),
            promptLabel.leadingAnchor.constraint(equalTo: prompt.leadingAnchor, constant: 12),
            promptLabel.centerYAnchor.constraint(equalTo: prompt.centerYAnchor),
            response.leadingAnchor.constraint(equalTo: prompt.leadingAnchor),
            response.trailingAnchor.constraint(equalTo: prompt.trailingAnchor),
            response.topAnchor.constraint(equalTo: prompt.bottomAnchor, constant: 10),
            response.heightAnchor.constraint(equalToConstant: 34),
            responseLabel.leadingAnchor.constraint(equalTo: response.leadingAnchor, constant: 12),
            responseLabel.centerYAnchor.constraint(equalTo: response.centerYAnchor),
        ])
        return composer
    }

    private func makeOverlaysPreview() -> NSView {
        let help = CormacHelpOverlay(frame: .zero)
        help.translatesAutoresizingMaskIntoConstraints = false
        help.titleLabel.stringValue = "Vim shortcuts"
        help.bodyLabel.stringValue = "j  next pane\nk  previous pane"

        let recorder = CormacKeyRecorderField(frame: .zero)
        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.label.stringValue = "Press a key..."
        recorder.setRecording(true)

        let stack = NSStackView(views: [help, recorder])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.xlarge
        NSLayoutConstraint.activate([
            help.widthAnchor.constraint(equalToConstant: 240),
            help.heightAnchor.constraint(equalToConstant: 92),
            recorder.widthAnchor.constraint(equalToConstant: 160),
            recorder.heightAnchor.constraint(equalToConstant: 26),
        ])
        return stack
    }

    private func makeMinimapPreview() -> NSView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.xlarge

        for (letter, active) in [("a", false), ("B", true), ("c", false)] {
            let tile = NSView()
            tile.translatesAutoresizingMaskIntoConstraints = false
            tile.applyCormacLayer(
                backgroundColor: CormacDesign.Color.minimapTileBackground,
                cornerRadius: CormacDesign.CornerRadius.tile,
                borderColor: active ? CormacDesign.Color.pendingBorder : CormacDesign.Color.minimapTileBorder,
                borderWidth: active ? CormacDesign.AgentAttention.minimapWorkspaceBorderWidth : 1
            )

            let kindBar = NSView()
            kindBar.translatesAutoresizingMaskIntoConstraints = false
            kindBar.applyCormacLayer(backgroundColor: active ? CormacDesign.Color.runningIndicator : CormacDesign.Color.minimapInternalDivider)
            let pill = CormacLetterPill(letter: letter, state: active ? .active : .idle)
            pill.translatesAutoresizingMaskIntoConstraints = false
            let label = NSTextField.cormacLabel("Pane \(letter)", style: .caption, color: CormacDesign.Color.minimapPaneIdleText)
            label.translatesAutoresizingMaskIntoConstraints = false

            tile.addSubview(kindBar)
            tile.addSubview(pill)
            tile.addSubview(label)
            NSLayoutConstraint.activate([
                tile.widthAnchor.constraint(equalToConstant: min(150, max(110, CormacDesign.Size.minimapTileWidth * 0.62))),
                tile.heightAnchor.constraint(equalToConstant: 88),
                kindBar.leadingAnchor.constraint(equalTo: tile.leadingAnchor),
                kindBar.trailingAnchor.constraint(equalTo: tile.trailingAnchor),
                kindBar.topAnchor.constraint(equalTo: tile.topAnchor),
                kindBar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.minimapKindBarHeight),
                pill.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 10),
                pill.topAnchor.constraint(equalTo: tile.topAnchor, constant: 16),
                label.leadingAnchor.constraint(equalTo: pill.leadingAnchor),
                label.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -12),
            ])
            stack.addArrangedSubview(tile)
        }
        return stack
    }

    private func makeAgentAttentionPreview() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.applyCormacLayer(
            backgroundColor: CormacDesign.Color.agentAttentionBackground,
            cornerRadius: CormacDesign.CornerRadius.card,
            borderColor: CormacDesign.Color.agentAttentionBorder,
            borderWidth: CormacDesign.AgentAttention.cardBorderWidth
        )

        let icon = NSImageView()
        icon.image = NSImage(
            systemSymbolName: CormacDesign.AgentAttention.workspaceTabIconSymbolName,
            accessibilityDescription: "Attention"
        )
        icon.contentTintColor = CormacDesign.Color.agentAttentionIcon
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField.cormacLabel("Codex needs input", style: .captionMedium, color: .labelColor)
        let subtitle = NSTextField.cormacLabel("Permission prompt waiting", style: .caption, color: .secondaryLabelColor)
        let textStack = NSStackView(views: [title, subtitle])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(icon)
        container.addSubview(textStack)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 340),
            container.heightAnchor.constraint(equalToConstant: 58),
            icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: CormacDesign.AgentAttention.workspaceTabIconSize.width),
            icon.heightAnchor.constraint(equalToConstant: CormacDesign.AgentAttention.workspaceTabIconSize.height),
            textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: CormacDesign.Spacing.medium),
            textStack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    private func makeControl(for token: CormacThemeToken) -> NSView {
        switch token.kind {
        case .color:
            return makeColorControl(for: token)
        case .number:
            return makeNumberControl(for: token)
        }
    }

    private func makeColorControl(for token: CormacThemeToken) -> NSView {
        let defaultColor = colorDefault(for: token)
        let currentHex = manager.colorHex(id: token.id, default: defaultColor)
        let color = NSColor(cormacHex: currentHex) ?? defaultColor

        let colorWell = NSColorWell()
        colorWell.color = color
        colorWell.target = self
        colorWell.action = #selector(colorChanged(_:))
        colorWell.identifier = NSUserInterfaceItemIdentifier(token.id)
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        colorWell.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let field = NSTextField(string: currentHex)
        field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        field.identifier = NSUserInterfaceItemIdentifier(token.id)
        field.target = self
        field.action = #selector(hexFieldChanged(_:))
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 104).isActive = true

        let resetButton = resetButton(for: token.id)

        controlsByTokenID[token.id] = TokenControls(colorWell: colorWell, field: field)
        return CormacSettingsControls.horizontalStack([colorWell, field, resetButton], spacing: CormacDesign.Padding.medium)
    }

    private func makeNumberControl(for token: CormacThemeToken) -> NSView {
        let defaultValue = token.defaultNumber ?? 0
        let value = manager.numberValue(id: token.id, default: defaultValue)
        let minValue = token.minValue ?? 0
        let maxValue = token.maxValue ?? max(defaultValue * 2, 1)

        let slider = NSSlider(value: value, minValue: minValue, maxValue: maxValue, target: self, action: #selector(numberSliderChanged(_:)))
        slider.isContinuous = true
        slider.identifier = NSUserInterfaceItemIdentifier(token.id)
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 180).isActive = true

        let field = NSTextField()
        field.formatter = numberFormatter(for: token)
        field.alignment = .right
        field.doubleValue = value
        field.identifier = NSUserInterfaceItemIdentifier(token.id)
        field.target = self
        field.action = #selector(numberFieldChanged(_:))
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 60).isActive = true

        let unit = CormacSettingsControls.unitLabel(token.unit ?? "")
        unit.widthAnchor.constraint(equalToConstant: 22).isActive = true

        let resetButton = resetButton(for: token.id)

        controlsByTokenID[token.id] = TokenControls(field: field, slider: slider)
        return CormacSettingsControls.horizontalStack([slider, field, unit, resetButton], spacing: CormacDesign.Padding.medium)
    }

    private func resetButton(for tokenID: String) -> NSButton {
        let button = CormacSettingsControls.resetButton(target: self, action: #selector(resetToken(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(tokenID)
        return button
    }

    private func numberFormatter(for token: CormacThemeToken) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimum = (token.minValue ?? 0) as NSNumber
        formatter.maximum = (token.maxValue ?? 240) as NSNumber
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = (token.step ?? 1) < 1 ? 1 : 0
        return formatter
    }

    private func colorDefault(for token: CormacThemeToken) -> NSColor {
        token.defaultColorHex.flatMap(NSColor.init(cormacHex:)) ?? .clear
    }

    private func token(for id: String) -> CormacThemeToken? {
        tokens.first { $0.id == id }
    }

    private func populatePresetPopup() {
        presetPopup.removeAllItems()
        presetPopup.addItem(withTitle: "Custom")
        presetPopup.menu?.items.last?.representedObject = nil

        for theme in bundledThemes {
            presetPopup.addItem(withTitle: theme.document.name)
            presetPopup.menu?.items.last?.representedObject = theme.url
        }
        syncPresetSelection()
        previewHosts.forEach { $0.refresh() }
    }

    private func syncPresetSelection() {
        let current = manager.theme
        if let index = bundledThemes.firstIndex(where: { $0.document.theme == current }) {
            presetPopup.selectItem(at: index + 1)
        } else {
            presetPopup.selectItem(at: 0)
        }
    }

    private func rounded(_ value: Double, for token: CormacThemeToken) -> Double {
        let step = token.step ?? 1
        guard step > 0 else { return value }
        return (value / step).rounded() * step
    }

    private func syncControlsFromTheme() {
        isSyncingControls = true
        defer { isSyncingControls = false }

        for token in tokens {
            guard let controls = controlsByTokenID[token.id] else { continue }
            switch token.kind {
            case .color:
                let hex = manager.colorHex(id: token.id, default: colorDefault(for: token))
                controls.field?.stringValue = hex
                if let color = NSColor(cormacHex: hex) {
                    controls.colorWell?.color = color
                }
            case .number:
                let value = manager.numberValue(id: token.id, default: token.defaultNumber ?? 0)
                controls.field?.doubleValue = value
                controls.slider?.doubleValue = value
            }
        }
        syncPresetSelection()
    }

    private func applyNumber(_ value: Double, id: String) {
        guard let token = token(for: id) else { return }
        let minValue = token.minValue ?? 0
        let maxValue = token.maxValue ?? max(token.defaultNumber ?? 1, 1)
        let next = min(max(rounded(value, for: token), minValue), maxValue)
        controlsByTokenID[id]?.field?.doubleValue = next
        controlsByTokenID[id]?.slider?.doubleValue = next
        manager.setNumber(id: id, value: next)
    }

    private func applyHex(_ hex: String, id: String) {
        guard let color = NSColor(cormacHex: hex) else {
            syncControlsFromTheme()
            return
        }
        let normalized = color.cormacHexString
        controlsByTokenID[id]?.field?.stringValue = normalized
        controlsByTokenID[id]?.colorWell?.color = color
        manager.setColor(id: id, hex: normalized)
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        guard !isSyncingControls, let id = sender.identifier?.rawValue else { return }
        applyHex(sender.color.cormacHexString, id: id)
    }

    @objc private func hexFieldChanged(_ sender: NSTextField) {
        guard !isSyncingControls, let id = sender.identifier?.rawValue else { return }
        applyHex(sender.stringValue, id: id)
    }

    @objc private func numberSliderChanged(_ sender: NSSlider) {
        guard !isSyncingControls, let id = sender.identifier?.rawValue else { return }
        applyNumber(sender.doubleValue, id: id)
    }

    @objc private func numberFieldChanged(_ sender: NSTextField) {
        guard !isSyncingControls, let id = sender.identifier?.rawValue else { return }
        applyNumber(sender.doubleValue, id: id)
    }

    @objc private func resetToken(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        manager.resetToken(id: id)
    }

    @objc private func resetAll(_ sender: Any?) {
        manager.resetAll()
    }

    @objc private func presetChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard index > 0, bundledThemes.indices.contains(index - 1) else { return }
        manager.applyTheme(bundledThemes[index - 1].document.theme)
    }

    @objc private func exportTheme(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "\(currentThemeNameForExport()).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let document = manager.resolvedThemeFile(name: currentThemeNameForExport(), tokens: tokens)
            try document.encodedJSON().write(to: url, options: .atomic)
        } catch {
            presentThemeError("The theme could not be exported.\n\n\(error.localizedDescription)")
        }
    }

    @objc private func importTheme(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let documents = try CormacThemeImporter.decodeThemeFiles(
                from: data,
                fallbackName: url.deletingPathExtension().lastPathComponent
            )
            guard let document = chooseThemeDocument(from: documents) else { return }
            manager.applyTheme(document.theme)
        } catch {
            presentThemeError("The theme could not be imported.\n\n\(error.localizedDescription)")
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField,
              let id = field.identifier?.rawValue,
              let token = token(for: id) else { return }

        switch token.kind {
        case .color:
            applyHex(field.stringValue, id: id)
        case .number:
            applyNumber(field.doubleValue, id: id)
        }
    }

    private func currentThemeNameForExport() -> String {
        if let index = bundledThemes.firstIndex(where: { $0.document.theme == manager.theme }) {
            return bundledThemes[index].document.name
        }
        return "Cormac Custom Theme"
    }

    private func presentThemeError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Theme Error"
        alert.informativeText = message
        if let window = view.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func chooseThemeDocument(from documents: [CormacThemeFile]) -> CormacThemeFile? {
        guard documents.count > 1 else { return documents.first }

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        for document in documents {
            popup.addItem(withTitle: document.name)
        }

        let label = CormacSettingsControls.label("Theme:", alignment: .right)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 58).isActive = true
        popup.translatesAutoresizingMaskIntoConstraints = false
        popup.widthAnchor.constraint(equalToConstant: 260).isActive = true

        let stack = CormacSettingsControls.horizontalStack([label, popup], spacing: CormacDesign.Padding.medium)
        stack.frame = NSRect(x: 0, y: 0, width: 340, height: 32)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Choose Theme Variant"
        alert.informativeText = "This file contains multiple themes."
        alert.accessoryView = stack
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let index = popup.indexOfSelectedItem
        guard documents.indices.contains(index) else { return nil }
        return documents[index]
    }

    private static func loadBundledThemes() -> [BundledTheme] {
        var urls: [URL] = []
        let bundles = bundledThemeBundles()
        for bundle in bundles {
            urls.append(contentsOf: bundle.urls(forResourcesWithExtension: "json", subdirectory: "Themes") ?? [])
            urls.append(contentsOf: bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
        }

        var seen = Set<URL>()
        return urls
            .filter { seen.insert($0.standardizedFileURL).inserted }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            .flatMap { url in
                guard let data = try? Data(contentsOf: url),
                      let documents = try? CormacThemeImporter.decodeThemeFiles(
                        from: data,
                        fallbackName: url.deletingPathExtension().lastPathComponent
                      ) else {
                    return [BundledTheme]()
                }
                return documents.map { BundledTheme(url: url, document: $0) }
            }
    }

    private static func bundledThemeBundles() -> [Bundle] {
        var bundles: [Bundle] = [Bundle.main]
#if SWIFT_PACKAGE
        bundles.append(Bundle.module)
#endif
        return bundles
    }
}
