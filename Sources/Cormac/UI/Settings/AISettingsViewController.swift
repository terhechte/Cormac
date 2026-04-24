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
    private let modelPopup = NSPopUpButton()
    private let repoLabel = NSTextField(labelWithString: "")
    private let storagePathField = NSTextField()
    private let externalPathField = NSTextField()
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

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24)
        ])

        messageLabel.font = .systemFont(ofSize: 13, weight: .medium)
        messageLabel.textColor = .systemOrange
        messageLabel.maximumNumberOfLines = 2
        messageLabel.lineBreakMode = .byWordWrapping
        messageLabel.preferredMaxLayoutWidth = 560
        stack.addArrangedSubview(messageLabel)

        modelPopup.target = self
        modelPopup.action = #selector(modelChanged(_:))
        modelPopup.addItem(withTitle: "No model selected")
        for model in LocalAIModel.supported {
            modelPopup.addItem(withTitle: model.displayName)
            modelPopup.lastItem?.representedObject = model.id
        }

        let modelRow = NSStackView(views: [makeLabel("Model:"), modelPopup])
        modelRow.orientation = .horizontal
        modelRow.spacing = 8
        modelRow.alignment = .centerY
        stack.addArrangedSubview(modelRow)

        repoLabel.font = .systemFont(ofSize: 11)
        repoLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(repoLabel)

        stack.addArrangedSubview(makeDivider(width: 560))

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
        stack.addArrangedSubview(makeLabeledBlock(title: "Download folder:", content: storageRow))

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
        stack.addArrangedSubview(makeLabeledBlock(title: "Existing model folder:", content: externalRow))

        stack.addArrangedSubview(makeDivider(width: 560))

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
        stack.addArrangedSubview(actionRow)

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.preferredMaxLayoutWidth = 560
        stack.addArrangedSubview(statusLabel)

        updateAttentionMessage()
        refresh()
    }

    // MARK: - Helpers

    private func makeLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13)
        return label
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

    private func makeLabeledBlock(title: String, content: NSView) -> NSStackView {
        let label = makeLabel(title)
        let stack = NSStackView(views: [label, content])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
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

        if let selected = settings.selectedModelID,
           let index = LocalAIModel.supported.firstIndex(where: { $0.id == selected }) {
            modelPopup.selectItem(at: index + 1)
        } else {
            modelPopup.selectItem(at: 0)
        }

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
