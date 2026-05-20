import AppKit
import CormacAI

@MainActor
final class AISettingsViewController: NSViewController {
    var attentionMessage: String? {
        didSet { updateAttentionMessage() }
    }

    private let settings: LocalAIModelSettings
    private let resolver = LocalAIModelResolver()
    private let downloader: AIModelDownloading

    private let messageLabel = NSTextField(labelWithString: "")
    private let providerPopup = NSPopUpButton()
    private let localSection = NSStackView()
    private let appleSection = NSStackView()
    private let apiSection = NSStackView()
    private let agentSection = NSStackView()
    private let modelPopup = NSPopUpButton()
    private let repoLabel = NSTextField(labelWithString: "")
    private let storagePathField = NSTextField()
    private let externalPathField = NSTextField()
    private let apiPresetPopup = NSPopUpButton()
    private let apiHostField = NSTextField()
    private let apiKeyField = NSSecureTextField()
    private let apiModelField = NSTextField()
    private let apiStatusLabel = NSTextField(labelWithString: "")
    private let agentPopup = NSPopUpButton()
    private let agentStatusLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let progressIndicator = NSProgressIndicator()
    private let downloadButton = NSButton(title: "Download", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    private var downloadTask: Task<Void, Never>?

    init(
        settings: LocalAIModelSettings,
        downloader: AIModelDownloading = HuggingFaceAIModelDownloader()
    ) {
        self.settings = settings
        self.downloader = downloader
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        downloadTask?.cancel()
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 500))
        root.autoresizingMask = [.width, .height]
        self.view = root

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)

        let documentView = NSView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: root.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            documentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -24)
        ])

        messageLabel.font = .systemFont(ofSize: 13, weight: .medium)
        messageLabel.textColor = .systemOrange
        messageLabel.maximumNumberOfLines = 2
        messageLabel.lineBreakMode = .byWordWrapping
        messageLabel.preferredMaxLayoutWidth = 560
        stack.addArrangedSubview(messageLabel)

        providerPopup.target = self
        providerPopup.action = #selector(providerChanged(_:))
        for provider in AIModelProvider.allCases {
            providerPopup.addItem(withTitle: provider.displayName)
            providerPopup.lastItem?.representedObject = provider.rawValue
        }
        let providerRow = NSStackView(views: [makeLabel("Provider:"), providerPopup])
        providerRow.orientation = .horizontal
        providerRow.spacing = 8
        providerRow.alignment = .centerY
        stack.addArrangedSubview(providerRow)

        stack.addArrangedSubview(makeDivider(width: 560))

        modelPopup.target = self
        modelPopup.action = #selector(modelChanged(_:))
        modelPopup.addItem(withTitle: "No model selected")
        for model in LocalAIModel.supported {
            modelPopup.addItem(withTitle: model.displayName)
            modelPopup.lastItem?.representedObject = model.id
        }

        configureSection(localSection)
        localSection.addArrangedSubview(makeSectionLabel("Local SwiftLM"))

        let modelRow = NSStackView(views: [makeLabel("Model:"), modelPopup])
        modelRow.orientation = .horizontal
        modelRow.spacing = 8
        modelRow.alignment = .centerY
        localSection.addArrangedSubview(modelRow)

        repoLabel.font = .systemFont(ofSize: 11)
        repoLabel.textColor = .secondaryLabelColor
        localSection.addArrangedSubview(repoLabel)

        localSection.addArrangedSubview(makeDivider(width: 560))

        storagePathField.isEditable = false
        configurePathField(storagePathField, placeholder: "Default model storage")
        let chooseStorageButton = NSButton(title: "Choose…", target: self, action: #selector(chooseStorageFolder(_:)))
        let resetStorageButton = NSButton(title: "Reset", target: self, action: #selector(resetStorageFolder(_:)))
        let storageRow = NSStackView(views: [
            storagePathField,
            chooseStorageButton,
            resetStorageButton
        ])
        storageRow.orientation = .horizontal
        storageRow.spacing = 8
        localSection.addArrangedSubview(makeLabeledBlock(title: "Download folder:", content: storageRow))

        externalPathField.isEditable = false
        configurePathField(externalPathField, placeholder: "No existing model folder selected")
        let chooseExternalButton = NSButton(title: "Use Existing…", target: self, action: #selector(chooseExternalFolder(_:)))
        let clearExternalButton = NSButton(title: "Clear", target: self, action: #selector(clearExternalFolder(_:)))
        let externalRow = NSStackView(views: [
            externalPathField,
            chooseExternalButton,
            clearExternalButton
        ])
        externalRow.orientation = .horizontal
        externalRow.spacing = 8
        localSection.addArrangedSubview(makeLabeledBlock(title: "Existing model folder:", content: externalRow))

        localSection.addArrangedSubview(makeDivider(width: 560))

        progressIndicator.isIndeterminate = false
        progressIndicator.minValue = 0
        progressIndicator.maxValue = 1
        progressIndicator.doubleValue = 0
        progressIndicator.controlSize = .small
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.widthAnchor.constraint(equalToConstant: 360).isActive = true

        downloadButton.target = self
        downloadButton.action = #selector(downloadSelectedModel(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelDownload(_:))
        cancelButton.isEnabled = false

        let actionRow = NSStackView(views: [
            downloadButton,
            cancelButton,
            progressIndicator
        ])
        actionRow.orientation = .horizontal
        actionRow.spacing = 10
        actionRow.alignment = .centerY
        localSection.addArrangedSubview(actionRow)

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.preferredMaxLayoutWidth = 560
        localSection.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(localSection)

        configureSection(appleSection)
        appleSection.addArrangedSubview(makeSectionLabel("Apple Foundation Models"))
        appleSection.addArrangedSubview(makeInfoLabel("Uses the system language model through Apple Intelligence. Availability depends on macOS, hardware eligibility, and Apple Intelligence being enabled."))
        stack.addArrangedSubview(appleSection)

        configureSection(agentSection)
        agentSection.addArrangedSubview(makeSectionLabel("Agent"))
        agentSection.addArrangedSubview(makeInfoLabel("Uses an installed command-line agent for one-shot command suggestions."))
        agentPopup.target = self
        agentPopup.action = #selector(agentChanged(_:))
        agentSection.addArrangedSubview(makeFormRow(label: "Agent:", content: agentPopup))
        agentStatusLabel.font = .systemFont(ofSize: 12)
        agentStatusLabel.textColor = .secondaryLabelColor
        agentStatusLabel.maximumNumberOfLines = 3
        agentStatusLabel.lineBreakMode = .byWordWrapping
        agentStatusLabel.preferredMaxLayoutWidth = 560
        agentSection.addArrangedSubview(agentStatusLabel)
        stack.addArrangedSubview(agentSection)

        configureSection(apiSection)
        apiSection.addArrangedSubview(makeSectionLabel("OpenAI-compatible API"))
        apiPresetPopup.target = self
        apiPresetPopup.action = #selector(apiPresetChanged(_:))
        for preset in OpenAICompatibleProviderPreset.supported {
            apiPresetPopup.addItem(withTitle: preset.displayName)
            apiPresetPopup.lastItem?.representedObject = preset.id
        }

        apiHostField.delegate = self
        apiKeyField.delegate = self
        apiModelField.delegate = self
        configureTextField(apiHostField, placeholder: "https://api.example.com/v1")
        configureTextField(apiKeyField, placeholder: "API key")
        configureTextField(apiModelField, placeholder: "Model name")

        apiSection.addArrangedSubview(makeFormRow(label: "Preset:", content: apiPresetPopup))
        apiSection.addArrangedSubview(makeLabeledBlock(title: "Host:", content: apiHostField))
        apiSection.addArrangedSubview(makeLabeledBlock(title: "API key:", content: apiKeyField))
        apiSection.addArrangedSubview(makeLabeledBlock(title: "Model:", content: apiModelField))

        apiStatusLabel.font = .systemFont(ofSize: 12)
        apiStatusLabel.textColor = .secondaryLabelColor
        apiStatusLabel.maximumNumberOfLines = 2
        apiStatusLabel.lineBreakMode = .byWordWrapping
        apiStatusLabel.preferredMaxLayoutWidth = 560
        apiSection.addArrangedSubview(apiStatusLabel)
        stack.addArrangedSubview(apiSection)

        updateAttentionMessage()
        refresh()
    }

    // MARK: - Helpers

    private func makeLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13)
        return label
    }

    private func makeSectionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        return label
    }

    private func makeInfoLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.maximumNumberOfLines = 3
        label.lineBreakMode = .byWordWrapping
        label.preferredMaxLayoutWidth = 560
        return label
    }

    private func configureSection(_ section: NSStackView) {
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 12
        section.translatesAutoresizingMaskIntoConstraints = false
    }

    private func makeDivider(width: CGFloat) -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        return line
    }

    private func configurePathField(_ field: NSTextField, placeholder: String) {
        field.isEditable = false
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.drawsBackground = true
        field.placeholderString = placeholder
        field.lineBreakMode = .byTruncatingMiddle
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
    }

    private func configureTextField(_ field: NSTextField, placeholder: String) {
        field.placeholderString = placeholder
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.drawsBackground = true
        field.lineBreakMode = .byTruncatingMiddle
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
    }

    private func makeLabeledBlock(title: String, content: NSView) -> NSStackView {
        let label = makeLabel(title)
        let stack = NSStackView(views: [label, content])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
    }

    private func makeFormRow(label: String, content: NSView) -> NSStackView {
        let row = NSStackView(views: [makeLabel(label), content])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func selectedModelFromPopup() -> LocalAIModel? {
        guard let id = modelPopup.selectedItem?.representedObject as? String else { return nil }
        return LocalAIModel.model(id: id)
    }

    private func updateAttentionMessage() {
        guard isViewLoaded else { return }
        let message = attentionMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        messageLabel.stringValue = message
        messageLabel.isHidden = message.isEmpty
    }

    private func refresh() {
        guard isViewLoaded else { return }

        if let index = AIModelProvider.allCases.firstIndex(of: settings.provider) {
            providerPopup.selectItem(at: index)
        }
        localSection.isHidden = settings.provider != .local
        appleSection.isHidden = settings.provider != .appleFoundation
        apiSection.isHidden = settings.provider != .openAICompatible
        agentSection.isHidden = settings.provider != .agent

        if let selected = settings.selectedModelID,
           let index = LocalAIModel.supported.firstIndex(where: { $0.id == selected }) {
            modelPopup.selectItem(at: index + 1)
        } else {
            modelPopup.selectItem(at: 0)
        }

        if let presetIndex = OpenAICompatibleProviderPreset.supported.firstIndex(where: { $0.id == settings.openAICompatiblePresetID }) {
            apiPresetPopup.selectItem(at: presetIndex)
        }
        apiHostField.stringValue = settings.openAICompatibleBaseURLString
        apiKeyField.stringValue = settings.openAICompatibleAPIKey
        apiModelField.stringValue = settings.openAICompatibleModel
        refreshAPIStatus()
        refreshAgentStatus()

        storagePathField.stringValue = settings.modelStorageDirectory.path
        externalPathField.stringValue = settings.externalModelDirectory?.path ?? ""

        guard let model = selectedModelFromPopup() else {
            repoLabel.stringValue = "No Hugging Face repository selected."
            statusLabel.stringValue = "No local AI model is configured."
            downloadButton.isEnabled = false
            return
        }

        repoLabel.stringValue = "Hugging Face: \(model.repositoryID)"
        if let location = resolver.resolvedLocation(
            for: model,
            modelStorageDirectory: settings.modelStorageDirectory,
            externalModelDirectory: settings.externalModelDirectory
        ) {
            let source = location.source == .external ? "existing folder" : "download folder"
            statusLabel.stringValue = "Ready from \(source): \(location.url.path)"
        } else {
            statusLabel.stringValue = "\(model.displayName) is not downloaded yet."
        }
        downloadButton.isEnabled = downloadTask == nil
    }

    private func refreshAPIStatus() {
        let host = settings.openAICompatibleBaseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = settings.openAICompatibleAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = settings.openAICompatibleModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.isEmpty || key.isEmpty || model.isEmpty {
            apiStatusLabel.stringValue = "Enter a host, API key, and model before using the command composer."
        } else if URL(string: host) == nil {
            apiStatusLabel.stringValue = "Host must be a valid URL."
        } else {
            apiStatusLabel.stringValue = "Ready to call \(model) at \(host)."
        }
    }

    private func refreshAgentStatus() {
        let resolver = CommandLineAgentResolver()
        let configurations = resolver.resolvedConfigurations()
        agentPopup.removeAllItems()

        guard !configurations.isEmpty else {
            agentPopup.addItem(withTitle: "No installed agents")
            agentPopup.isEnabled = false
            let supported = CommandLineAgentResolver.supportedClients.map(\.executableName).joined(separator: ", ")
            agentStatusLabel.stringValue = "Install one of: \(supported). Make it available on PATH before using the command composer."
            return
        }

        agentPopup.isEnabled = true
        for configuration in configurations {
            agentPopup.addItem(withTitle: configuration.client.displayName)
            agentPopup.lastItem?.representedObject = configuration.client.rawValue
            agentPopup.lastItem?.toolTip = configuration.executableURL.path
        }

        let preferredClient = settings.selectedAgentClient
        let selectedIndex = configurations.firstIndex { $0.client == preferredClient } ?? 0
        agentPopup.selectItem(at: selectedIndex)

        let configuration = configurations[selectedIndex]
        let remaining = configurations
            .filter { $0.client != configuration.client }
            .map { $0.client.displayName }
        let fallback = remaining.isEmpty ? "" : " Other installed agents: \(remaining.joined(separator: ", "))."
        if let preferredClient, preferredClient != configuration.client {
            agentStatusLabel.stringValue = "\(preferredClient.displayName) is not installed. Ready to call \(configuration.client.displayName): \(configuration.executableURL.path).\(fallback)"
        } else {
            agentStatusLabel.stringValue = "Ready to call \(configuration.client.displayName): \(configuration.executableURL.path).\(fallback)"
        }
    }

    private func setDownloading(_ isDownloading: Bool) {
        downloadButton.isEnabled = !isDownloading && selectedModelFromPopup() != nil
        cancelButton.isEnabled = isDownloading
        modelPopup.isEnabled = !isDownloading
    }

    fileprivate func updateProgress(_ progress: AIModelDownloadProgress) {
        progressIndicator.doubleValue = progress.fractionCompleted
        let percent = Int((progress.fractionCompleted * 100).rounded())
        let speed = progress.throughputBytesPerSecond.map { " · \(ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file))/s" } ?? ""
        statusLabel.stringValue = "Downloading \(percent)%\(speed)"
    }

    private func chooseDirectory(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = message
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: - Actions

    @objc private func modelChanged(_ sender: NSPopUpButton) {
        settings.selectedModel = selectedModelFromPopup()
        progressIndicator.doubleValue = 0
        refresh()
    }

    @objc private func providerChanged(_ sender: NSPopUpButton) {
        guard let rawValue = sender.selectedItem?.representedObject as? String,
              let provider = AIModelProvider(rawValue: rawValue) else { return }
        settings.provider = provider
        refresh()
    }

    @objc private func apiPresetChanged(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        settings.openAICompatiblePresetID = id
        refresh()
    }

    @objc private func agentChanged(_ sender: NSPopUpButton) {
        guard let rawValue = sender.selectedItem?.representedObject as? String,
              let client = CommandLineAgentClient(rawValue: rawValue) else { return }
        settings.selectedAgentClient = client
        refresh()
    }

    @objc private func chooseStorageFolder(_ sender: Any?) {
        guard let url = chooseDirectory(message: "Choose where Cormac stores downloaded AI models.") else { return }
        settings.modelStorageDirectory = url
        refresh()
    }

    @objc private func resetStorageFolder(_ sender: Any?) {
        settings.resetModelStorageDirectory()
        refresh()
    }

    @objc private func chooseExternalFolder(_ sender: Any?) {
        guard let url = chooseDirectory(message: "Choose an existing local model folder.") else { return }
        settings.externalModelDirectory = url
        refresh()
    }

    @objc private func clearExternalFolder(_ sender: Any?) {
        settings.clearExternalModelDirectory()
        refresh()
    }

    @objc private func downloadSelectedModel(_ sender: Any?) {
        guard let model = selectedModelFromPopup() else { return }
        let directory = settings.modelStorageDirectory
        let downloader = downloader
        let progressRelay = AISettingsProgressRelay(controller: self)
        progressIndicator.doubleValue = 0
        setDownloading(true)
        statusLabel.stringValue = "Preparing download..."

        downloadTask = Task { [weak self, downloader, progressRelay] in
            guard let self else { return }
            do {
                let url = try await downloader.download(model, to: directory) { progress in
                    progressRelay.update(progress)
                }
                guard !Task.isCancelled else { return }
                progressIndicator.doubleValue = 1
                statusLabel.stringValue = "Ready: \(url.path)"
            } catch is CancellationError {
                statusLabel.stringValue = "Download cancelled."
            } catch {
                statusLabel.stringValue = "Download failed: \(error.localizedDescription)"
            }
            downloadTask = nil
            setDownloading(false)
            refresh()
        }
    }

    @objc private func cancelDownload(_ sender: Any?) {
        downloadTask?.cancel()
        downloadTask = nil
        setDownloading(false)
        statusLabel.stringValue = "Download cancelled."
    }
}

extension AISettingsViewController: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        settings.openAICompatibleBaseURLString = apiHostField.stringValue
        settings.openAICompatibleAPIKey = apiKeyField.stringValue
        settings.openAICompatibleModel = apiModelField.stringValue
        refreshAPIStatus()
    }
}

private final class AISettingsProgressRelay: @unchecked Sendable {
    weak var controller: AISettingsViewController?

    init(controller: AISettingsViewController) {
        self.controller = controller
    }

    func update(_ progress: AIModelDownloadProgress) {
        Task { @MainActor [weak controller] in
            controller?.updateProgress(progress)
        }
    }
}
