import AppKit
import CormacVimBindings
import CormacWorkspaceUI

@MainActor
public final class ACPAgentContent: NSObject, WorkspaceEntryContent {
    public let rootView = ACPAgentRootView()

    public var onTitleChange: ((String) -> Void)?
    public var onBecomeActive: (() -> Void)?
    public var onSessionIDChange: ((String) -> Void)?

    private let configuration: ACPAgentEntryConfiguration
    private let workingDirectory: String
    private let session: ACPAgentSessionController
    private let transcriptStack = NSStackView()
    private let scrollView = NSScrollView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let composerScrollView = NSScrollView()
    private let composer = NSTextView()
    private let sendButton = NSButton(title: "Send", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var lastRole: ACPTranscriptRole?
    private weak var lastRow: ACPTranscriptRowView?
    private var busy = false
    private var hasStarted = false

    public init(configuration: ACPAgentEntryConfiguration, workingDirectory: String) {
        self.configuration = configuration
        self.workingDirectory = workingDirectory
        var controller: ACPAgentSessionController!
        let eventRelay = ACPAgentEventRelay()
        controller = ACPAgentSessionController(
            configuration: configuration,
            workingDirectory: workingDirectory,
            eventSink: { event in
                Task { @MainActor in
                    eventRelay.handle(event)
                }
            }
        )
        self.session = controller
        super.init()
        eventRelay.owner = self
        setupViews()
        appendSystem("ACP client: \(configuration.client.displayCommand)")
        appendSystem("Working directory: \(workingDirectory)")
        startIfNeeded()
    }

    public var view: NSView { rootView }
    public var title: String { configuration.client.name }
    public var isProcessAlive: Bool { busy }

    public func makeFirstResponder() {
        rootView.window?.makeFirstResponder(composer)
    }

    public func willClose() {
        Task { await session.close() }
    }

    public func viewportDidChange() {
        scrollToBottom()
    }

    private func setupViews() {
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor(calibratedWhite: 0.085, alpha: 1).cgColor
        rootView.onActivate = { [weak self] in
            self?.onBecomeActive?()
        }

        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = NSColor(calibratedWhite: 0.11, alpha: 1).cgColor
        header.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: configuration.client.name)
        nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.stringValue = "Starting"

        header.addSubview(nameLabel)
        header.addSubview(statusLabel)

        transcriptStack.orientation = .vertical
        transcriptStack.alignment = .leading
        transcriptStack.spacing = 10
        transcriptStack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        transcriptStack.translatesAutoresizingMaskIntoConstraints = false

        let documentView = NSView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(transcriptStack)

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.documentView = documentView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        composer.isRichText = false
        composer.font = .systemFont(ofSize: 13)
        composer.textColor = .labelColor
        composer.backgroundColor = NSColor(calibratedWhite: 0.13, alpha: 1)
        composer.insertionPointColor = .labelColor
        composer.textContainerInset = NSSize(width: 8, height: 8)
        composer.minSize = NSSize(width: 0, height: 64)
        composer.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 96)
        composer.isVerticallyResizable = true
        composer.isHorizontallyResizable = false
        composer.autoresizingMask = [.width]

        composerScrollView.drawsBackground = false
        composerScrollView.borderType = .noBorder
        composerScrollView.documentView = composer
        composerScrollView.hasVerticalScroller = true
        composerScrollView.translatesAutoresizingMaskIntoConstraints = false
        composerScrollView.wantsLayer = true
        composerScrollView.layer?.cornerRadius = 8
        composerScrollView.layer?.borderWidth = 1
        composerScrollView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor

        sendButton.target = self
        sendButton.action = #selector(sendPressed(_:))
        sendButton.keyEquivalent = "\r"
        sendButton.bezelStyle = .rounded

        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        cancelButton.bezelStyle = .rounded
        cancelButton.isEnabled = false

        let composerBar = NSStackView(views: [composerScrollView, sendButton, cancelButton])
        composerBar.orientation = .horizontal
        composerBar.alignment = .bottom
        composerBar.spacing = 8
        composerBar.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        composerBar.translatesAutoresizingMaskIntoConstraints = false
        composerBar.wantsLayer = true
        composerBar.layer?.backgroundColor = NSColor(calibratedWhite: 0.1, alpha: 1).cgColor

        rootView.addSubview(header)
        rootView.addSubview(scrollView)
        rootView.addSubview(composerBar)

        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            header.topAnchor.constraint(equalTo: rootView.topAnchor),
            header.heightAnchor.constraint(equalToConstant: 36),

            nameLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            nameLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            scrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: composerBar.topAnchor),

            documentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            documentView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            documentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            transcriptStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            transcriptStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            transcriptStack.topAnchor.constraint(equalTo: documentView.topAnchor),
            transcriptStack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor),

            composerBar.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            composerBar.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            composerBar.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            composerScrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
            composerScrollView.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            sendButton.widthAnchor.constraint(equalToConstant: 72),
            cancelButton.widthAnchor.constraint(equalToConstant: 72),
        ])
    }

    private func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        Task { await session.start() }
    }

    @objc private func sendPressed(_ sender: Any?) {
        let text = composer.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        composer.string = ""
        Task { await session.send(text) }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        Task { await session.cancel() }
    }

    fileprivate func handle(_ event: ACPAgentEvent) {
        switch event {
        case .status(let text):
            statusLabel.stringValue = text
        case .userText(let text):
            append(.user, text)
        case .agentText(let text):
            append(.assistant, text)
        case .thoughtText(let text):
            append(.thought, text)
        case .toolCall(_, let title, let status):
            append(.tool, [title, status].compactMap { $0 }.joined(separator: " · "))
        case .toolUpdate(_, let title, let status):
            append(.tool, [title, status].compactMap { $0 }.joined(separator: " · "))
        case .plan(let entries):
            append(.plan, entries.joined(separator: "\n"))
        case .mode(let mode):
            statusLabel.stringValue = "Mode: \(mode)"
        case .model(let model):
            statusLabel.stringValue = "Model: \(model)"
        case .error(let message):
            append(.error, message)
        case .busy(let isBusy):
            busy = isBusy
            sendButton.isEnabled = !isBusy
            cancelButton.isEnabled = isBusy
        case .sessionID(let id):
            onSessionIDChange?(id)
        }
    }

    private func appendSystem(_ text: String) {
        append(.system, text)
    }

    private func append(_ role: ACPTranscriptRole, _ text: String) {
        guard !text.isEmpty else { return }
        if role == lastRole, role.canCoalesce, let lastRow {
            lastRow.append(text)
        } else {
            let row = ACPTranscriptRowView(role: role, text: text)
            transcriptStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: transcriptStack.widthAnchor, constant: -28).isActive = true
            lastRole = role
            lastRow = row
        }
        scrollToBottom()
    }

    private func scrollToBottom() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let documentView = self.scrollView.documentView else { return }
            let clipHeight = self.scrollView.contentView.bounds.height
            let y = max(0, documentView.bounds.height - clipHeight)
            self.scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
        }
    }

    private func scrollTranscriptBy(_ deltaY: CGFloat) {
        guard let documentView = scrollView.documentView else { return }
        let visible = scrollView.contentView.bounds
        let maxY = max(0, documentView.bounds.height - visible.height)
        let point = NSPoint(x: visible.origin.x, y: min(max(visible.origin.y + deltaY, 0), maxY))
        scrollView.contentView.scroll(to: point)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func jumpTranscript(toBottom: Bool) {
        guard let documentView = scrollView.documentView else { return }
        let visible = scrollView.contentView.bounds
        let y = toBottom ? max(0, documentView.bounds.height - visible.height) : 0
        scrollView.contentView.scroll(to: NSPoint(x: visible.origin.x, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}

extension ACPAgentContent: VimCommandHandling {
    public var vimCapabilities: VimCapabilities {
        [
            .verticalNavigation,
            .boundaryNavigation,
            .pageNavigation,
            .primaryInput,
            .activation,
        ]
    }

    public func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(.down, let count):
            scrollTranscriptBy(CGFloat(72 * count))
            return .handled
        case .move(.up, let count):
            scrollTranscriptBy(CGFloat(-72 * count))
            return .handled
        case .page(.down, let count):
            scrollTranscriptBy(scrollView.contentView.bounds.height * 0.85 * CGFloat(count))
            return .handled
        case .page(.up, let count):
            scrollTranscriptBy(-scrollView.contentView.bounds.height * 0.85 * CGFloat(count))
            return .handled
        case .jump(.first, _):
            jumpTranscript(toBottom: false)
            return .handled
        case .jump(.last, _):
            jumpTranscript(toBottom: true)
            return .handled
        case .focusPrimaryInput, .activate:
            rootView.window?.makeFirstResponder(composer)
            composer.scrollRangeToVisible(NSRange(location: composer.string.count, length: 0))
            return .handled
        default:
            return .ignored
        }
    }

    public func vimModeDidChange(to mode: VimMode) {
        if mode == .insert {
            rootView.window?.makeFirstResponder(composer)
        }
    }
}

@MainActor
private final class ACPAgentEventRelay {
    weak var owner: ACPAgentContent?
    func handle(_ event: ACPAgentEvent) {
        owner?.handle(event)
    }
}

@MainActor
public final class ACPAgentRootView: NSView {
    var onActivate: (() -> Void)?

    public override var acceptsFirstResponder: Bool { true }

    public override func mouseDown(with event: NSEvent) {
        onActivate?()
        super.mouseDown(with: event)
    }
}

private enum ACPTranscriptRole: Equatable {
    case system
    case user
    case assistant
    case thought
    case tool
    case plan
    case error

    var title: String {
        switch self {
        case .system: return "System"
        case .user: return "You"
        case .assistant: return "Agent"
        case .thought: return "Thinking"
        case .tool: return "Tool"
        case .plan: return "Plan"
        case .error: return "Error"
        }
    }

    var canCoalesce: Bool {
        switch self {
        case .assistant, .thought:
            return true
        case .system, .user, .tool, .plan, .error:
            return false
        }
    }

    var accent: NSColor {
        switch self {
        case .system: return .secondaryLabelColor
        case .user: return .systemBlue
        case .assistant: return .systemGreen
        case .thought: return .systemPurple
        case .tool: return .systemOrange
        case .plan: return .systemCyan
        case .error: return .systemRed
        }
    }
}

@MainActor
private final class ACPTranscriptRowView: NSView {
    private let body = NSTextField(labelWithString: "")
    private var text: String

    init(role: ACPTranscriptRole, text: String) {
        self.text = text
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: role.title)
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        title.textColor = role.accent

        body.stringValue = text
        body.font = .systemFont(ofSize: 13)
        body.textColor = .labelColor
        body.maximumNumberOfLines = 0
        body.lineBreakMode = .byWordWrapping
        body.allowsDefaultTighteningForTruncation = false

        let stack = NSStackView(views: [title, body])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false

        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = background(for: role).cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
        layer?.borderWidth = 1

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func append(_ chunk: String) {
        text += chunk
        body.stringValue = text
    }

    private func background(for role: ACPTranscriptRole) -> NSColor {
        switch role {
        case .user:
            return NSColor.systemBlue.withAlphaComponent(0.16)
        case .assistant:
            return NSColor(calibratedWhite: 0.13, alpha: 1)
        case .thought:
            return NSColor.systemPurple.withAlphaComponent(0.12)
        case .tool, .plan:
            return NSColor(calibratedWhite: 0.12, alpha: 1)
        case .error:
            return NSColor.systemRed.withAlphaComponent(0.14)
        case .system:
            return NSColor(calibratedWhite: 0.105, alpha: 1)
        }
    }
}
