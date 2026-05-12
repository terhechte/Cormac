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

    private let tokens = CormacThemeManager.tokens
    private let manager = CormacThemeManager.shared
    private let presetPopup = NSPopUpButton()
    private var controlsByTokenID: [String: TokenControls] = [:]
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

        let documentHeight = CGFloat(tokens.count * 38 + CormacThemeTokenGroup.allCases.count * 64 + 88)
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

        for group in CormacThemeTokenGroup.allCases {
            let groupTokens = tokens.filter { $0.group == group }
            guard !groupTokens.isEmpty else { continue }
            stack.addArrangedSubview(makeSection(title: group.rawValue, tokens: groupTokens))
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

    private func makeSection(title: String, tokens: [CormacThemeToken]) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField.cormacLabel(title, style: .bodyMedium, color: .secondaryLabelColor)
        label.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(label)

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
