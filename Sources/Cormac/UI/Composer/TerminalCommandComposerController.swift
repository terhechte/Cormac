import AppKit
import CormacAI

@MainActor
final class TerminalCommandComposerController: NSObject {
    static let contentWidth: CGFloat = 640
    static let contentHeight: CGFloat = 420

    private let contentView = TerminalCommandComposerContentView(
        frame: NSRect(
            x: 0,
            y: 0,
            width: TerminalCommandComposerController.contentWidth,
            height: TerminalCommandComposerController.contentHeight
        )
    )
    private let promptTextView = NSTextView()
    private let commandField = NSTextField(labelWithString: "")
    private let explanationLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let progressIndicator = NSProgressIndicator()
    private let generateButton = NSButton(title: "Generate", target: nil, action: nil)
    private let acceptButton = NSButton(title: "Accept", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    private weak var activeHost: WorkspaceOverlayHost?
    private var modelLocation: LocalAIModelLocation?
    private var terminalContext = ""
    private var suggestion: TerminalCommandSuggestion?
    private var onAccept: ((String) -> Void)?
    private var task: Task<Void, Never>?
    private let suggester: any TerminalCommandSuggesting

    init(suggester: any TerminalCommandSuggesting = MLXTerminalCommandSuggester.shared) {
        self.suggester = suggester
        super.init()
        setupViews()
        contentView.onCancel = { [weak self] in self?.dismiss() }
    }

    func show(
        in host: WorkspaceOverlayHost?,
        modelLocation: LocalAIModelLocation,
        terminalContext: String,
        onAccept: @escaping (String) -> Void
    ) {
        guard let host else { return }
        self.modelLocation = modelLocation
        self.terminalContext = terminalContext
        self.onAccept = onAccept
        suggestion = nil
        promptTextView.string = ""
        commandField.stringValue = ""
        explanationLabel.stringValue = ""
        statusLabel.stringValue = "Using \(modelLocation.model.displayName)"
        setGenerating(false)
        updateAcceptState()

        activeHost = host
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.present(contentView, width: Self.contentWidth, height: Self.contentHeight)
        host.window?.makeFirstResponder(promptTextView)
    }

    func dismiss() {
        activeHost?.dismiss()
    }

    private func handleHostDismiss() {
        task?.cancel()
        task = nil
        activeHost = nil
        modelLocation = nil
        onAccept = nil
    }

    private func setupViews() {
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = 12
        contentView.layer?.masksToBounds = true

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(background)

        let titleLabel = NSTextField(labelWithString: "Command Composer")
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        let promptScroll = NSScrollView()
        promptScroll.hasVerticalScroller = true
        promptScroll.drawsBackground = false
        promptScroll.translatesAutoresizingMaskIntoConstraints = false
        promptTextView.minSize = NSSize(width: 0, height: 0)
        promptTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        promptTextView.isVerticallyResizable = true
        promptTextView.isHorizontallyResizable = false
        promptTextView.autoresizingMask = [.width]
        promptTextView.textContainer?.containerSize = NSSize(width: promptScroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        promptTextView.textContainer?.widthTracksTextView = true
        promptTextView.font = .systemFont(ofSize: 14)
        promptTextView.delegate = self
        promptScroll.documentView = promptTextView
        contentView.addSubview(promptScroll)

        commandField.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
        commandField.textColor = .labelColor
        commandField.lineBreakMode = .byTruncatingMiddle
        commandField.maximumNumberOfLines = 2
        commandField.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(commandField)

        explanationLabel.font = .systemFont(ofSize: 12)
        explanationLabel.textColor = .secondaryLabelColor
        explanationLabel.maximumNumberOfLines = 2
        explanationLabel.lineBreakMode = .byWordWrapping
        explanationLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(explanationLabel)

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(statusLabel)

        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isDisplayedWhenStopped = false
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(progressIndicator)

        generateButton.target = self
        generateButton.action = #selector(generate(_:))
        acceptButton.target = self
        acceptButton.action = #selector(accept(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))

        let buttonRow = NSStackView(views: [generateButton, acceptButton, cancelButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        buttonRow.alignment = .centerY
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            background.topAnchor.constraint(equalTo: contentView.topAnchor),
            background.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),

            promptScroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            promptScroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            promptScroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
            promptScroll.heightAnchor.constraint(equalToConstant: 120),

            commandField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            commandField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            commandField.topAnchor.constraint(equalTo: promptScroll.bottomAnchor, constant: 18),

            explanationLabel.leadingAnchor.constraint(equalTo: commandField.leadingAnchor),
            explanationLabel.trailingAnchor.constraint(equalTo: commandField.trailingAnchor),
            explanationLabel.topAnchor.constraint(equalTo: commandField.bottomAnchor, constant: 8),

            progressIndicator.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            progressIndicator.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -18),

            statusLabel.leadingAnchor.constraint(equalTo: progressIndicator.trailingAnchor, constant: 8),
            statusLabel.centerYAnchor.constraint(equalTo: progressIndicator.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: buttonRow.leadingAnchor, constant: -12),

            buttonRow.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            buttonRow.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
        ])
    }

    private func setGenerating(_ generating: Bool) {
        promptTextView.isEditable = !generating
        generateButton.isEnabled = !generating && !promptTextView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        cancelButton.isEnabled = true
        if generating {
            progressIndicator.startAnimation(nil)
        } else {
            progressIndicator.stopAnimation(nil)
        }
    }

    private func updateAcceptState() {
        acceptButton.isEnabled = suggestion != nil && task == nil
    }

    @objc private func generate(_ sender: Any?) {
        guard let modelLocation else { return }
        let request = promptTextView.string
        suggestion = nil
        commandField.stringValue = ""
        explanationLabel.stringValue = ""
        statusLabel.stringValue = "Thinking..."
        setGenerating(true)
        updateAcceptState()

        task = Task { [weak self, suggester, modelLocation, terminalContext] in
            do {
                let suggestion = try await suggester.suggestCommand(
                    request: request,
                    terminalContext: terminalContext,
                    modelLocation: modelLocation
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.suggestion = suggestion
                    self?.commandField.stringValue = suggestion.command
                    self?.explanationLabel.stringValue = suggestion.explanation
                    self?.statusLabel.stringValue = "Ready"
                    self?.task = nil
                    self?.setGenerating(false)
                    self?.updateAcceptState()
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.statusLabel.stringValue = error.localizedDescription
                    self?.task = nil
                    self?.setGenerating(false)
                    self?.updateAcceptState()
                }
            }
        }
    }

    @objc private func accept(_ sender: Any?) {
        guard let suggestion else { return }
        let command = suggestion.command
        dismiss()
        DispatchQueue.main.async { [onAccept] in
            onAccept?(command)
        }
    }

    @objc private func cancel(_ sender: Any?) {
        dismiss()
    }
}

extension TerminalCommandComposerController: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        if task == nil {
            suggestion = nil
            commandField.stringValue = ""
            explanationLabel.stringValue = ""
            updateAcceptState()
        }
        setGenerating(task != nil)
    }
}

@MainActor
private final class TerminalCommandComposerContentView: NSView {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override var acceptsFirstResponder: Bool { true }
}
