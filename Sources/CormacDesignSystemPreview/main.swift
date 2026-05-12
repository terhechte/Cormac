import AppKit
import CormacDesignSystem

@main
@MainActor
final class DesignSystemPreviewApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = DesignSystemPreviewApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()

        let visibleFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 920, height: 760)
        let windowSize = NSSize(
            width: min(920, max(640, visibleFrame.width - 96)),
            height: min(680, max(480, visibleFrame.height - 96))
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Cormac Design System"
        window.minSize = NSSize(width: 640, height: 420)
        window.center()
        window.contentView = DesignSystemCatalogView()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func makeMainMenu() -> NSMenu {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Quit Cormac Design System",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appItem.submenu = appMenu
        menu.addItem(appItem)
        return menu
    }
}

@MainActor
private final class DesignSystemCatalogView: NSView {
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        applyCormacLayer(backgroundColor: CormacDesign.Color.appBackground)
        setupViews()
        populateCatalog()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        addSubview(scrollView)

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = CormacDesign.Margin.PreviewCatalog.rowGap
        stackView.edgeInsets = CormacDesign.Padding.PreviewCatalog.content.nsEdgeInsets
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let documentView = NSView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stackView)
        scrollView.documentView = documentView

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            stackView.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: documentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: documentView.bottomAnchor),
        ])
    }

    private func populateCatalog() {
        stackView.addArrangedSubview(makeTitleBlock())
        stackView.addArrangedSubview(sectionTitle("Colors"))

        let colorGrid = makeWrappingGrid()
        stackView.addArrangedSubview(colorGrid)

        stackView.addArrangedSubview(sectionTitle("Layout"))
        stackView.addArrangedSubview(row(name: "Corner radii", sample: makeLayoutTokenSample([
            ("control", CormacDesign.CornerRadius.control),
            ("card", CormacDesign.CornerRadius.card),
            ("overlay", CormacDesign.CornerRadius.overlay),
            ("pill", CormacDesign.CornerRadius.pill),
        ], rounded: true)))
        stackView.addArrangedSubview(row(name: "Padding", sample: makeLayoutTokenSample([
            ("small", CormacDesign.Padding.small),
            ("medium", CormacDesign.Padding.medium),
            ("panel", CormacDesign.Padding.panel),
            ("settings", CormacDesign.Padding.settings),
        ])))
        stackView.addArrangedSubview(row(name: "Margins", sample: makeLayoutTokenSample([
            ("sidebarTop", CormacDesign.Margin.WindowChrome.sidebarTop),
            ("entryHelp", CormacDesign.Margin.EntryCard.helpHorizontal),
            ("section", CormacDesign.Margin.PreviewCatalog.sectionGap),
        ])))

        stackView.addArrangedSubview(sectionTitle("Typography"))
        CormacLabelStyle.previewCases.forEach { style in
            stackView.addArrangedSubview(row(name: "CormacLabelStyle.\(style.name)", sample: {
                let label = NSTextField.cormacLabel("The quick brown fox jumps over 13 panes", style: style.style)
                label.textColor = .labelColor
                return label
            }()))
        }

        stackView.addArrangedSubview(sectionTitle("Buttons"))
        CormacButtonStyle.previewCases.forEach { item in
            stackView.addArrangedSubview(row(name: "CormacButtonStyle.\(item.name)", sample: {
                NSButton.cormacButton(title: item.title, target: nil, action: nil, style: item.style)
            }()))
        }
        stackView.addArrangedSubview(row(
            name: "NSButton.cormacIconButton (toolbar)",
            sample: makeIconButtonSample(style: .toolbarToggle, symbolName: "sidebar.left", active: true)
        ))
        stackView.addArrangedSubview(row(
            name: "NSButton.cormacIconButton (sidebar)",
            sample: makeIconButtonSample(style: .sidebarControl, symbolName: "clock", active: false)
        ))

        stackView.addArrangedSubview(sectionTitle("Inputs"))
        stackView.addArrangedSubview(row(name: "NSSearchField.applyCormacOverlaySearchStyle", sample: makeSearchField()))
        stackView.addArrangedSubview(row(name: "NSPopUpButton.applyCormacPopupStyle", sample: makePopup()))
        stackView.addArrangedSubview(row(name: "CormacSettingsControls.configureIntegerField", sample: makeIntegerControl()))
        stackView.addArrangedSubview(row(name: "CormacSettingsControls.resetButton", sample: {
            CormacSettingsControls.resetButton(target: self, action: #selector(noopAction(_:)))
        }()))

        stackView.addArrangedSubview(sectionTitle("Containers"))
        stackView.addArrangedSubview(row(name: "CormacToolbarView", sample: makeToolbarSample()))
        stackView.addArrangedSubview(row(name: "CormacOverlayPanelView", sample: makeOverlayPanelSample()))
        stackView.addArrangedSubview(row(name: "CormacStatusBarChromeView", sample: makeStatusBarChromeSample()))
        stackView.addArrangedSubview(row(name: "CormacEntryCardChrome", sample: makeEntryCardChromeSample()))
        stackView.addArrangedSubview(row(name: "CormacSidebar row cells", sample: makeSidebarRowsSample()))
        stackView.addArrangedSubview(row(name: "CormacSeparator.make", sample: CormacSeparator.make(width: 320)))
        stackView.addArrangedSubview(row(name: "NSView.applyCormacLayer", sample: makeLayerSample()))
        stackView.addArrangedSubview(row(name: "Status and kind dots", sample: makeDotSample()))

        stackView.addArrangedSubview(sectionTitle("Indicators"))
        stackView.addArrangedSubview(row(name: "CormacAccentDot", sample: makeAccentDotSample()))
        stackView.addArrangedSubview(row(name: "CormacRunningIndicator", sample: CormacRunningIndicator()))
        stackView.addArrangedSubview(row(name: "CormacLetterPill (idle)", sample: CormacLetterPill(letter: "a")))
        stackView.addArrangedSubview(row(name: "CormacLetterPill (active)", sample: CormacLetterPill(letter: "B", state: .active)))
        stackView.addArrangedSubview(row(name: "CormacLetterPill (pending)", sample: CormacLetterPill(letter: "c", state: .pending)))

        stackView.addArrangedSubview(sectionTitle("Workspace tabs"))
        stackView.addArrangedSubview(row(name: "CormacWorkspaceTabPill (active)", sample: makeTabPillSample(active: true)))
        stackView.addArrangedSubview(row(name: "CormacWorkspaceTabPill (inactive, running)", sample: makeTabPillSample(active: false, running: true)))

        stackView.addArrangedSubview(sectionTitle("Diff primitives"))
        stackView.addArrangedSubview(row(name: "Diff added line", sample: makeDiffLineSample(.added, prefix: "+", text: "let foo = 42")))
        stackView.addArrangedSubview(row(name: "Diff removed line", sample: makeDiffLineSample(.removed, prefix: "-", text: "let foo = 41")))
        stackView.addArrangedSubview(row(name: "Diff context line", sample: makeDiffLineSample(.context, prefix: " ", text: "// surrounding code")))

        stackView.addArrangedSubview(sectionTitle("Overlays"))
        stackView.addArrangedSubview(row(name: "CormacKeyRecorderField (idle)", sample: makeKeyRecorderSample(recording: false)))
        stackView.addArrangedSubview(row(name: "CormacKeyRecorderField (recording)", sample: makeKeyRecorderSample(recording: true)))
        stackView.addArrangedSubview(row(name: "CormacHelpOverlay", sample: makeHelpOverlaySample()))
    }

    private func makeAccentDotSample() -> NSView {
        let stack = NSStackView(views: [
            CormacAccentDot(color: .systemGreen),
            CormacAccentDot(color: .systemPurple, diameter: CormacDesign.Size.statusDot),
            CormacAccentDot(color: .systemTeal, diameter: 12),
        ])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.medium
        return stack
    }

    private func makeTabPillSample(active: Bool, running: Bool = false) -> NSView {
        let pill = CormacWorkspaceTabPill()
        pill.configure(.init(
            title: active ? "Cormac" : "Notes",
            count: 3,
            accentColor: active ? .systemGreen : .systemPurple,
            hasRunningProcess: running,
            isActive: active
        ))
        return pill
    }

    private func makeIconButtonSample(style: CormacIconButtonStyle, symbolName: String, active: Bool) -> NSView {
        let button = NSButton.cormacIconButton(
            symbolName: symbolName,
            accessibilityLabel: symbolName,
            target: self,
            action: #selector(noopAction(_:)),
            style: style
        )
        button.constrainToCormacIconButtonSize(style)
        button.setCormacIconButtonActive(active)
        return button
    }

    private func makeStatusBarChromeSample() -> NSView {
        let statusBar = CormacStatusBarChromeView()
        let path = NSTextField.cormacLabel("~/Developer/Cormac", style: .caption, color: CormacDesign.Color.statusBarText)
        let branch = NSTextField.cormacLabel("branch main", style: .captionMedium, color: CormacDesign.Color.statusBarText)
        let stack = NSStackView(views: [path, branch])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.xlarge
        stack.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(stack)

        NSLayoutConstraint.activate([
            statusBar.widthAnchor.constraint(equalToConstant: 380),
            statusBar.heightAnchor.constraint(equalToConstant: 24),
            stack.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: statusBar.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
        ])
        return statusBar
    }

    private func makeEntryCardChromeSample() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let background = CormacEntryCardBackgroundView()
        let border = CormacEntryCardBorderView()
        let label = NSTextField.cormacLabel("Editor card", style: .captionMedium, color: .labelColor)
        [background, border, label].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview($0)
        }
        background.state = .active
        border.state = .active

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 240),
            container.heightAnchor.constraint(equalToConstant: 84),
            background.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            background.topAnchor.constraint(equalTo: container.topAnchor),
            background.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            border.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            border.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            border.topAnchor.constraint(equalTo: background.topAnchor),
            border.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    private func makeSidebarRowsSample() -> NSView {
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
        NSLayoutConstraint.activate([
            file.widthAnchor.constraint(equalToConstant: 320),
            file.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarRowHeight),
            interaction.widthAnchor.constraint(equalToConstant: 320),
            interaction.heightAnchor.constraint(equalToConstant: CormacDesign.Size.sidebarInteractionRowHeight),
        ])
        return stack
    }

    private func makeDiffLineSample(_ kind: CormacDiffStyling.LineKind, prefix: String, text: String) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.applyCormacLayer(backgroundColor: CormacDiffStyling.backgroundColor(for: kind))
        let prefixLabel = NSTextField.cormacLabel(prefix, style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        prefixLabel.translatesAutoresizingMaskIntoConstraints = false
        let textLabel = NSTextField.cormacLabel(text, style: .monospaceBody, color: CormacDiffStyling.textColor(for: kind))
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(prefixLabel)
        row.addSubview(textLabel)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: CormacDesign.Size.diffLineHeight),
            row.widthAnchor.constraint(equalToConstant: 320),
            prefixLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            prefixLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            textLabel.leadingAnchor.constraint(equalTo: prefixLabel.trailingAnchor, constant: 8),
            textLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        return row
    }

    private func makeLayoutTokenSample(_ values: [(String, CGFloat)], rounded: Bool = false) -> NSView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Padding.xlarge

        for (name, value) in values {
            let block = NSView()
            block.translatesAutoresizingMaskIntoConstraints = false
            block.applyCormacLayer(
                backgroundColor: CormacDesign.Color.floatingChromeBackground,
                cornerRadius: rounded ? value : CormacDesign.CornerRadius.control,
                borderColor: CormacDesign.Color.elevatedBorder,
                borderWidth: 1
            )

            let label = NSTextField.cormacLabel("\(name) \(Int(value))", style: .monospaceCaption, color: .secondaryLabelColor)
            let item = NSStackView(views: [block, label])
            item.orientation = .horizontal
            item.alignment = .centerY
            item.spacing = CormacDesign.Padding.medium

            NSLayoutConstraint.activate([
                block.widthAnchor.constraint(equalToConstant: max(20, value * 2)),
                block.heightAnchor.constraint(equalToConstant: 20),
            ])
            stack.addArrangedSubview(item)
        }
        return stack
    }

    private func makeKeyRecorderSample(recording: Bool) -> NSView {
        let field = CormacKeyRecorderField(frame: .zero)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.label.stringValue = recording ? "Press a key…" : "⌘K"
        field.setRecording(recording)
        NSLayoutConstraint.activate([
            field.widthAnchor.constraint(equalToConstant: 160),
            field.heightAnchor.constraint(equalToConstant: 24),
        ])
        return field
    }

    private func makeHelpOverlaySample() -> NSView {
        let overlay = CormacHelpOverlay(frame: .zero)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.titleLabel.stringValue = "Vim shortcuts"
        overlay.bodyLabel.stringValue = "j  next pane\nk  prev pane\nq  close card"
        NSLayoutConstraint.activate([
            overlay.widthAnchor.constraint(equalToConstant: 240),
            overlay.heightAnchor.constraint(equalToConstant: 96),
        ])
        return overlay
    }

    private func makeTitleBlock() -> NSView {
        let title = NSTextField.cormacLabel("Cormac Design System", style: .largeTitle, color: .labelColor)
        let subtitle = CormacSettingsControls.noteLabel(
            "A live catalog of the shared AppKit tokens and components exported by CormacDesignSystem.",
            maxWidth: 720
        )

        let stack = NSStackView(views: [title, subtitle])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = CormacDesign.Spacing.small
        return stack
    }

    private func sectionTitle(_ text: String) -> NSView {
        let label = NSTextField.cormacLabel(text, style: .title, color: .labelColor)
        label.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func row(name: String, sample: NSView) -> NSView {
        let nameLabel = NSTextField.cormacLabel(name, style: .monospaceSmall, color: .secondaryLabelColor)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let sampleHost = NSView()
        sampleHost.translatesAutoresizingMaskIntoConstraints = false
        sampleHost.applyCormacLayer(
            backgroundColor: CormacDesign.Color.stripBackground,
            cornerRadius: CormacDesign.Radius.small,
            borderColor: CormacDesign.Color.inactiveBorder,
            borderWidth: 1
        )

        sample.translatesAutoresizingMaskIntoConstraints = false
        sampleHost.addSubview(sample)

        let row = NSStackView(views: [nameLabel, sampleHost])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = CormacDesign.Spacing.xlarge
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            nameLabel.widthAnchor.constraint(equalToConstant: 300),
            sampleHost.widthAnchor.constraint(greaterThanOrEqualToConstant: 420),
            sampleHost.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            sample.leadingAnchor.constraint(equalTo: sampleHost.leadingAnchor, constant: 14),
            sample.trailingAnchor.constraint(lessThanOrEqualTo: sampleHost.trailingAnchor, constant: -14),
            sample.centerYAnchor.constraint(equalTo: sampleHost.centerYAnchor),
        ])

        return row
    }

    private func makeWrappingGrid() -> NSGridView {
        let grid = NSGridView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = CormacDesign.Spacing.medium
        grid.columnSpacing = CormacDesign.Spacing.medium

        let samples = colorSamples().map { makeColorSwatch(name: $0.name, color: $0.color) }
        for chunkStart in stride(from: 0, to: samples.count, by: 3) {
            let chunk = Array(samples[chunkStart..<min(chunkStart + 3, samples.count)])
            grid.addRow(with: chunk)
        }
        return grid
    }

    private func makeColorSwatch(name: String, color: NSColor) -> NSView {
        let swatch = NSView()
        swatch.translatesAutoresizingMaskIntoConstraints = false
        swatch.applyCormacLayer(
            backgroundColor: color,
            cornerRadius: CormacDesign.Radius.small,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )

        let label = NSTextField.cormacLabel(name, style: .caption, color: .labelColor)

        let stack = NSStackView(views: [swatch, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.medium
        stack.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            swatch.widthAnchor.constraint(equalToConstant: 34),
            swatch.heightAnchor.constraint(equalToConstant: 24),
            stack.widthAnchor.constraint(equalToConstant: 260),
        ])
        return stack
    }

    private func makeSearchField() -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search live terminals..."
        field.stringValue = "command"
        field.applyCormacOverlaySearchStyle()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        field.heightAnchor.constraint(equalToConstant: CormacDesign.Size.overlaySearchHeight).isActive = true
        return field
    }

    private func makePopup() -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: ["Claude Code", "Codex", "OpenCode"])
        popup.applyCormacPopupStyle()
        return popup
    }

    private func makeIntegerControl() -> NSView {
        let field = NSTextField()
        let stepper = NSStepper()
        CormacSettingsControls.configureIntegerField(
            field,
            stepper: stepper,
            min: 320,
            max: 1200,
            increment: 20,
            value: 640,
            target: self,
            action: #selector(noopAction(_:)),
            width: 70
        )
        return CormacSettingsControls.horizontalStack([
            field,
            stepper,
            CormacSettingsControls.unitLabel("pt"),
        ])
    }

    private func makeToolbarSample() -> NSView {
        let toolbar = CormacToolbarView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField.cormacLabel("~/Developer/Cormac", style: .captionMedium, color: .secondaryLabelColor)
        let refresh = NSButton.cormacButton(title: "Refresh", target: nil, action: nil, style: .toolbarCompact)
        let copy = NSButton.cormacButton(title: "Copy", target: nil, action: nil, style: .toolbarCompact)
        let stack = NSStackView(views: [label, refresh, copy])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.medium
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(stack)

        NSLayoutConstraint.activate([
            toolbar.widthAnchor.constraint(equalToConstant: 380),
            toolbar.heightAnchor.constraint(equalToConstant: CormacDesign.Size.toolbarHeight),
            stack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: toolbar.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
        ])
        return toolbar
    }

    private func makeOverlayPanelSample() -> NSView {
        let panel = CormacOverlayPanelView(frame: NSRect(x: 0, y: 0, width: 360, height: 112))
        panel.translatesAutoresizingMaskIntoConstraints = false

        let search = makeSearchField()
        search.stringValue = ""
        let result = NSTextField.cormacLabel("Open Command Palette", style: .body, color: .labelColor)
        let hint = NSTextField.cormacLabel("⌘K", style: .monospaceCaptionMedium, color: .secondaryLabelColor)

        let resultRow = NSStackView(views: [result, hint])
        resultRow.orientation = .horizontal
        resultRow.alignment = .centerY
        resultRow.spacing = CormacDesign.Spacing.medium
        resultRow.translatesAutoresizingMaskIntoConstraints = false

        panel.addSubview(search)
        panel.addSubview(resultRow)

        NSLayoutConstraint.activate([
            panel.widthAnchor.constraint(equalToConstant: 360),
            panel.heightAnchor.constraint(equalToConstant: 112),
            search.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            search.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            search.topAnchor.constraint(equalTo: panel.topAnchor, constant: 14),
            resultRow.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            resultRow.trailingAnchor.constraint(lessThanOrEqualTo: search.trailingAnchor),
            resultRow.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 16),
        ])
        return panel
    }

    private func makeLayerSample() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.applyCormacLayer(
            backgroundColor: CormacDesign.Color.helpBackground,
            cornerRadius: CormacDesign.Radius.small,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )

        let label = NSTextField.cormacLabel("Layered surface", style: .captionMedium, color: .labelColor)
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: 180),
            view.heightAnchor.constraint(equalToConstant: 44),
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        return view
    }

    private func makeDotSample() -> NSView {
        let kindDot = dot(size: CormacDesign.Size.kindDot, color: .systemGreen)
        let statusDot = dot(size: CormacDesign.Size.statusDot, color: .systemYellow)
        let label = NSTextField.cormacLabel("kind + status", style: .captionMedium, color: .secondaryLabelColor)

        let stack = NSStackView(views: [kindDot, statusDot, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = CormacDesign.Spacing.medium
        return stack
    }

    private func dot(size: CGFloat, color: NSColor) -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.applyCormacLayer(backgroundColor: color, cornerRadius: size / 2)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: size),
            view.heightAnchor.constraint(equalToConstant: size),
        ])
        return view
    }

    private func colorSamples() -> [(name: String, color: NSColor)] {
        [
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
            ("sidebarControlInactive", CormacDesign.Color.sidebarControlInactive),
            ("sidebarControlActive", CormacDesign.Color.sidebarControlActive),
            ("statusBarBorder", CormacDesign.Color.statusBarBorder),
            ("statusBarText", CormacDesign.Color.statusBarText),
            ("overlayScrim", CormacDesign.Color.overlayScrim),
            ("activeBorder", CormacDesign.Color.activeBorder),
            ("inactiveBorder", CormacDesign.Color.inactiveBorder),
            ("elevatedBorder", CormacDesign.Color.elevatedBorder),
            ("helpBackground", CormacDesign.Color.helpBackground),
            ("runningIndicator", CormacDesign.Color.runningIndicator),
            ("vimModeAccent", CormacDesign.Color.vimModeAccent),
            ("pendingBorder", CormacDesign.Color.pendingBorder),
            ("splitDividerBackground", CormacDesign.Color.splitDividerBackground),
            ("minimapTileBackground", CormacDesign.Color.minimapTileBackground),
            ("minimapLetterPillBackground", CormacDesign.Color.minimapLetterPillBackground),
            ("minimapTileBorder", CormacDesign.Color.minimapTileBorder),
            ("diffFileBackground", CormacDesign.Color.diffFileBackground),
            ("diffFileHeaderBackground", CormacDesign.Color.diffFileHeaderBackground),
            ("diffHunkHeaderBackground", CormacDesign.Color.diffHunkHeaderBackground),
            ("diffAddedLineBackground", CormacDesign.Color.diffAddedLineBackground),
            ("diffRemovedLineBackground", CormacDesign.Color.diffRemovedLineBackground),
            ("diffContextLineBackground", CormacDesign.Color.diffContextLineBackground),
            ("composerBackground", CormacDesign.Color.composerBackground),
            ("composerPromptBackground", CormacDesign.Color.composerPromptBackground),
            ("composerResponseBackground", CormacDesign.Color.composerResponseBackground),
            ("quickTerminalBorder", CormacDesign.Color.quickTerminalBorder),
            ("keyRecorderRecordingBackground", CormacDesign.Color.keyRecorderRecordingBackground),
            ("keyRecorderIdleBackground", CormacDesign.Color.keyRecorderIdleBackground),
        ]
    }

    @objc private func noopAction(_ sender: Any?) {}
}

private extension CormacLabelStyle {
    static var previewCases: [(name: String, style: CormacLabelStyle)] {
        [
            ("largeTitle", .largeTitle),
            ("title", .title),
            ("titleSmall", .titleSmall),
            ("body", .body),
            ("bodyMedium", .bodyMedium),
            ("caption", .caption),
            ("captionMedium", .captionMedium),
            ("captionSemibold", .captionSemibold),
            ("monospaceCaption", .monospaceCaption),
            ("monospaceSmall", .monospaceSmall),
            ("monospaceCaptionMedium", .monospaceCaptionMedium),
            ("monospaceCaptionSemibold", .monospaceCaptionSemibold),
            ("monospaceBody", .monospaceBody),
            ("monospaceDigitCaption", .monospaceDigitCaption),
            ("monospaceDigitSmall", .monospaceDigitSmall),
            ("monospaceSmallBold", .monospaceSmallBold),
            ("monospaceBodyBold", .monospaceBodyBold),
        ]
    }
}

private extension CormacButtonStyle {
    static var previewCases: [(name: String, title: String, style: CormacButtonStyle)] {
        [
            ("chrome", "✕", .chrome),
            ("toolbar", "Reload", .toolbar),
            ("toolbarCompact", "Split", .toolbarCompact),
            ("inline", "Reset", .inline),
            ("largeRounded", "Open Image / PDF", .largeRounded),
        ]
    }
}
