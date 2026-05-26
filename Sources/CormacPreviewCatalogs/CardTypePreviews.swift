import AppKit
import CormacACP
import CormacDesignSystem
import SwiftUI

private enum PreviewCardKind: String, CaseIterable, Identifiable {
    case terminal = "Terminal"
    case webView = "Web View"
    case image = "Image / PDF"
    case fileList = "File List"
    case editor = "Editor"
    case gitDiff = "Git Diff"
    case codingAgent = "Coding Agent"

    var id: String { rawValue }

    var color: NSColor {
        switch self {
        case .terminal: .systemGreen
        case .webView: .systemBlue
        case .image: .systemPurple
        case .fileList: .systemTeal
        case .editor: .systemYellow
        case .gitDiff: .systemOrange
        case .codingAgent: .systemIndigo
        }
    }

    var title: String {
        switch self {
        case .terminal: "zsh - Cormac"
        case .webView: "OpenAI Docs"
        case .image: "Wireframe.pdf"
        case .fileList: "Sources"
        case .editor: "WorkspaceWindowController.swift"
        case .gitDiff: "Git Diff"
        case .codingAgent: "Codex"
        }
    }

    var bodyTitle: String {
        switch self {
        case .terminal: "Terminal header preview"
        case .webView: "Web View"
        case .image: "Image / PDF"
        case .fileList: "File List"
        case .editor: "Editor"
        case .gitDiff: "Git Diff"
        case .codingAgent: "Coding Agent"
        }
    }

    var bodyLines: [String] {
        switch self {
        case .terminal:
            [
                "Terminal body intentionally mocked.",
                "The real Ghostty surface is skipped for previews.",
            ]
        case .webView:
            [
                "https://platform.openai.com/docs",
                "Back / forward / reload controls live inside the pane toolbar.",
                "Long page titles should leave header controls usable.",
            ]
        case .image:
            [
                "Toolbar: filename, zoom out, 1:1, zoom in.",
                "Empty state supports picker, drop target, and recents.",
            ]
        case .fileList:
            [
                "Name                         Size      Modified",
                "Cormac                       --        Today",
                "ConversationView             --        Today",
                "CormacDesignSystem           --        Yesterday",
            ]
        case .editor:
            [
                "NORMAL    Sources/Cormac/App/WorkspaceWindowController.swift",
                "    private func makeEditorContent(...) throws -> EditorContent {",
                "        let content = try EditorContent(url: url, workspaceRootURL: rootURL)",
                "        return content",
            ]
        case .gitDiff:
            [
                "Sources/ConversationView/ConversationUIPreviews.swift",
                "+ #Preview(\"Conversation - Full\")",
                "Sources/CormacPreviewCatalogs/CardTypePreviews.swift",
                "+ Preview card catalog",
            ]
        case .codingAgent:
            [
                "User: add visual previews for each card type",
                "Assistant: creating mock cards and design catalogs",
                "Status: Working...",
            ]
        }
    }

    var isRunning: Bool {
        self == .terminal || self == .codingAgent
    }

    var hasHistory: Bool {
        self == .terminal
    }
}

private enum PreviewCardState: String, CaseIterable, Identifiable {
    case inactive = "Inactive"
    case active = "Active"
    case agentRequiresInteraction = "Agent Requires Interaction"

    var id: String { rawValue }
}

private struct CardTypePreviewCatalog: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Cormac Card Types")
                    .font(.system(size: 24, weight: .semibold))
                Text("Preview-safe card shells for manual visual tuning. Terminal body is mocked; only the terminal header is represented.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Card States")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 18)], alignment: .leading, spacing: 18) {
                        ForEach(PreviewCardState.allCases) { state in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(state.rawValue)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                PreviewCardShell(
                                    kind: state == .agentRequiresInteraction ? .codingAgent : .terminal,
                                    state: state
                                )
                                .frame(width: 360, height: 170)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Card Types")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 18)], alignment: .leading, spacing: 18) {
                        ForEach(PreviewCardKind.allCases) { kind in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(kind.rawValue)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                PreviewCardShell(kind: kind, state: .inactive)
                                    .frame(width: 360, height: kind == .terminal ? 92 : 270)
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .black))
    }
}

private struct PreviewCardShell: NSViewRepresentable {
    var kind: PreviewCardKind
    var state: PreviewCardState

    func makeNSView(context: Context) -> NSView {
        PreviewCardShellView(kind: kind, state: state)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? PreviewCardShellView else { return }
        view.configure(kind: kind, state: state)
    }
}

private final class PreviewCardShellView: NSView {
    private var kind: PreviewCardKind
    private var state: PreviewCardState
    private let cardDecorationView = NSView()
    private let borderOverlayView = NSView()
    private let headerView = NSView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let splitButton = NSButton(title: "", target: nil, action: nil)
    private let closeButton = NSButton(title: "", target: nil, action: nil)
    private let historyButton = NSButton(title: "", target: nil, action: nil)
    private let bodyView: MockPaneBodyView

    init(kind: PreviewCardKind, state: PreviewCardState) {
        self.kind = kind
        self.state = state
        self.bodyView = MockPaneBodyView(title: kind.bodyTitle, lines: kind.bodyLines, accent: kind.color)
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let cardInset: CGFloat = 6
        let headerHeight = CormacDesign.Size.entryHeaderHeight
        let cardRect = bounds.insetBy(dx: cardInset, dy: cardInset)
        cardDecorationView.frame = cardRect
        borderOverlayView.frame = cardRect
        headerView.frame = NSRect(x: cardRect.minX, y: cardRect.maxY - headerHeight, width: cardRect.width, height: headerHeight)
        bodyView.frame = NSRect(x: cardRect.minX, y: cardRect.minY, width: cardRect.width, height: max(0, cardRect.height - headerHeight))

        let inset: CGFloat = 10
        let buttonSize = CormacDesign.Size.headerButton
        closeButton.frame = NSRect(x: headerView.bounds.maxX - inset - buttonSize.width, y: 5, width: buttonSize.width, height: buttonSize.height)
        splitButton.frame = NSRect(x: closeButton.frame.minX - 6 - buttonSize.width, y: 5, width: buttonSize.width, height: buttonSize.height)
        if kind.hasHistory {
            historyButton.isHidden = false
            historyButton.frame = NSRect(x: splitButton.frame.minX - 6 - buttonSize.width, y: 5, width: buttonSize.width, height: buttonSize.height)
        } else {
            historyButton.isHidden = true
            historyButton.frame = .zero
        }

        let labelX = inset
        let controlsLeftX = kind.hasHistory ? historyButton.frame.minX : splitButton.frame.minX
        let labelRight = controlsLeftX - 8
        let labelSize = headerLabel.intrinsicContentSize
        headerLabel.frame = NSRect(x: labelX, y: (headerView.bounds.height - labelSize.height) / 2, width: max(0, labelRight - labelX), height: labelSize.height)
    }

    func configure(kind: PreviewCardKind, state: PreviewCardState) {
        self.kind = kind
        self.state = state
        headerLabel.stringValue = kind.title
        bodyView.configure(title: kind.bodyTitle, lines: kind.bodyLines, accent: kind.color)
        applyState()
        needsLayout = true
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        cardDecorationView.applyCormacLayer(
            backgroundColor: CormacDesign.Color.cardBackground,
            cornerRadius: CormacDesign.Radius.small,
            borderWidth: 0
        )
        addSubview(cardDecorationView)

        borderOverlayView.applyCormacLayer(
            cornerRadius: CormacDesign.Radius.small,
            borderWidth: 0
        )

        headerView.applyCormacLayer(
            backgroundColor: CormacDesign.Color.inactiveCardHeaderBackground,
            cornerRadius: CormacDesign.Radius.small,
            masksToBounds: true
        )
        headerView.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        addSubview(headerView)

        headerLabel.stringValue = kind.title
        headerLabel.applyCormacLabelStyle(.monospaceBody)
        headerLabel.lineBreakMode = .byTruncatingTail
        headerView.addSubview(headerLabel)

        for button in [splitButton, closeButton, historyButton] {
            button.applyCormacButtonStyle(.chrome)
            headerView.addSubview(button)
        }
        applyHeaderSymbol("square.split.1x2", fallbackTitle: "▤", accessibilityDescription: "Split card", to: splitButton)
        applyHeaderSymbol("xmark", fallbackTitle: "✕", accessibilityDescription: "Close card", to: closeButton)
        applyHeaderSymbol("clock.fill", fallbackTitle: "⏱", accessibilityDescription: "Show last session's scrollback", to: historyButton)

        addSubview(bodyView)
        addSubview(borderOverlayView)
        applyState()
    }

    private func applyState() {
        let isActive = state == .active || state == .agentRequiresInteraction
        let textColor = isActive ? CormacDesign.Color.activeCardHeaderText : CormacDesign.Color.inactiveCardHeaderText

        headerView.layer?.backgroundColor = (isActive
            ? CormacDesign.Color.activeCardHeaderBackground
            : CormacDesign.Color.inactiveCardHeaderBackground).cgColor
        headerLabel.textColor = textColor
        splitButton.contentTintColor = textColor
        historyButton.contentTintColor = textColor
        closeButton.contentTintColor = textColor

        let cardLayer = cardDecorationView.layer
        let borderLayer = borderOverlayView.layer
        cardLayer?.backgroundColor = CormacDesign.Color.cardBackground.cgColor
        cardLayer?.masksToBounds = false
        switch state {
        case .inactive:
            borderLayer?.borderColor = nil
            borderLayer?.borderWidth = 0
            cardLayer?.shadowOpacity = 0
        case .active:
            borderLayer?.borderColor = CormacDesign.Color.activeBorder.cgColor
            borderLayer?.borderWidth = 1
            cardLayer?.shadowOpacity = 0
        case .agentRequiresInteraction:
            borderLayer?.borderColor = CormacDesign.Color.agentAttentionBorder.cgColor
            borderLayer?.borderWidth = CormacDesign.AgentAttention.cardBorderWidth
            cardLayer?.shadowColor = CormacDesign.Color.agentAttentionBorder.cgColor
            cardLayer?.shadowOpacity = 0.32
            cardLayer?.shadowRadius = 10
            cardLayer?.shadowOffset = .zero
        }
    }

    private func applyHeaderSymbol(
        _ symbolName: String,
        fallbackTitle: String,
        accessibilityDescription: String,
        to button: NSButton
    ) {
        if let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription) {
            let image = baseImage.withSymbolConfiguration(.init(pointSize: 13, weight: .semibold)) ?? baseImage
            image.isTemplate = true
            button.title = ""
            button.image = image
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
        } else {
            button.image = nil
            button.title = fallbackTitle
        }
        button.toolTip = accessibilityDescription
    }
}

private final class MockPaneBodyView: NSView {
    private var title: String
    private var lines: [String]
    private var accent: NSColor
    private let titleLabel = NSTextField.cormacLabel("", style: .titleSmall, color: .labelColor)
    private let accentDot = CormacAccentDot(color: .systemGreen, diameter: 8)
    private let bodyStack = NSStackView()

    init(title: String, lines: [String], accent: NSColor) {
        self.title = title
        self.lines = lines
        self.accent = accent
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = CormacDesign.Color.cardBackground.cgColor
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        let header = NSStackView(views: [accentDot, titleLabel])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 8
        header.translatesAutoresizingMaskIntoConstraints = false

        bodyStack.orientation = .vertical
        bodyStack.alignment = .leading
        bodyStack.spacing = 7
        bodyStack.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [header, bodyStack])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -18),
        ])
        configure(title: title, lines: lines, accent: accent)
    }

    func configure(title: String, lines: [String], accent: NSColor) {
        self.title = title
        self.lines = lines
        self.accent = accent
        titleLabel.stringValue = title
        accentDot.color = accent

        for view in bodyStack.arrangedSubviews {
            bodyStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for line in lines {
            let label = NSTextField.cormacLabel(line, style: .monospaceSmall, color: .secondaryLabelColor)
            label.maximumNumberOfLines = 2
            label.lineBreakMode = .byTruncatingTail
            bodyStack.addArrangedSubview(label)
        }
    }
}

#Preview("Card Types") {
    CardTypePreviewCatalog()
        .frame(width: 920, height: 760)
        .preferredColorScheme(.dark)
}

#Preview("Terminal Card Header") {
    PreviewCardShell(kind: .terminal, state: .active)
        .frame(width: 420, height: 92)
        .preferredColorScheme(.dark)
}
