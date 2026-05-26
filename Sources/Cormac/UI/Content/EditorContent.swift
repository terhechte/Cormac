import AppKit
import ConversationView
import CormacDesignSystem
import VikerKit

typealias EditorLocation = VikerEditorLocation

@MainActor
final class EditorContent: NSObject, WorkspaceEntryContent {
    private let component: VikerEditorComponent

    private(set) var title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onOpenFile: ((URL) -> Void)?
    var onOpenLocation: ((EditorLocation) -> Void)?
    var onFileURLChange: ((URL) -> Void)?

    var currentDocumentURL: URL? { component.currentDocumentURL }
    var view: NSView { component.view }
    var isProcessAlive: Bool { component.isProcessAlive }

    init(
        url: URL,
        showsToolbar: Bool = true,
        autosaves: Bool = false,
        autosaveDelay: TimeInterval = 0.7,
        forcedSyntaxLanguage: VikerSyntaxLanguage? = nil,
        workspaceRootURL: URL? = nil,
        loadsLSPs: Bool = true,
        vimBindingsEnabled: Bool = AppPreferences.shared.vimBindingsEnabled
    ) throws {
        let configuration = VikerEditorConfiguration(
            colorScheme: .dark,
            showsStatusBar: true,
            toolbarItems: showsToolbar ? .all : [],
            loadsLSPs: loadsLSPs,
            initialMode: .normal,
            disablesNormalMode: !vimBindingsEnabled,
            showsLineNumbers: true,
            autosaves: autosaves,
            autosaveDelay: autosaveDelay,
            forcedSyntaxLanguage: forcedSyntaxLanguage,
            workspaceRootURL: workspaceRootURL,
            enablesAutosuggestions: true,
            enablesMentionSuggestions: true
        )
        self.component = try VikerEditorComponent(url: url, configuration: configuration)
        self.title = component.title
        super.init()

        component.contextSuggestionProvider = { request in
            Self.pathContextSuggestions(for: request)
        }

        component.onTitleChange = { [weak self] newTitle in
            self?.title = newTitle
            self?.onTitleChange?(newTitle)
        }
        component.onBecomeActive = { [weak self] in
            self?.onBecomeActive?()
        }
        component.onOpenFile = { [weak self] url in
            self?.onOpenFile?(url)
        }
        component.onOpenLocation = { [weak self] location in
            self?.onOpenLocation?(location)
        }
        component.onFileURLChange = { [weak self] url in
            self?.onFileURLChange?(url)
        }
    }

    func makeFirstResponder() {
        component.makeFirstResponder()
    }

    func viewportDidChange() {
        component.viewportDidChange()
    }

    func willClose() {
        component.willClose()
    }

    func flushPendingAutosave() {
        component.flushPendingAutosave()
    }

    func setWorkspaceRoot(_ rootURL: URL?) {
        component.setWorkspaceRoot(rootURL)
    }

    func jumpTo(row: UInt64, column: UInt64) {
        component.jumpTo(row: row, column: column)
    }

    func save() {
        component.save()
    }

    private static func pathContextSuggestions(
        for request: VikerEditorContextSuggestionRequest
    ) -> [VikerEditorContextSuggestion] {
        let baseDirectory = request.workspaceRootURL
            ?? request.currentFileURL?.deletingLastPathComponent().standardizedFileURL
        let completer = ConversationPathMentionCompleter(baseDirectory: baseDirectory)
        let token = "@\(request.query)"
        let includesFiles = request.query.contains("/")
            || request.query.hasPrefix("~")
            || request.query.hasPrefix(".")

        return completer.suggestions(for: token)
            .filter { includesFiles || $0.kind == .directory }
            .map { suggestion in
                VikerEditorContextSuggestion(
                    id: "cormac:path:\(suggestion.path)",
                    title: suggestion.name,
                    subtitle: suggestion.displayPath,
                    detail: suggestion.path,
                    category: suggestion.kind == .directory ? "Folders" : "Paths",
                    systemImageName: suggestion.kind == .directory ? "folder" : "doc.text",
                    insertText: suggestion.replacementText,
                    fileURL: URL(fileURLWithPath: suggestion.path)
                )
            }
    }
}

@MainActor
final class EditorErrorContent: WorkspaceEntryContent {
    private let containerView = NSView()
    private let titleLabel = NSTextField.cormacLabel("Editor unavailable", style: .titleSmall)
    private let detailLabel = NSTextField.cormacLabel("", style: .caption, color: .secondaryLabelColor)

    let title: String
    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    init(url: URL, error: Error) {
        self.title = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        detailLabel.stringValue = "\(url.path)\n\n\(error.localizedDescription)"
        setupViews()
    }

    var view: NSView { containerView }
    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        containerView.window?.makeFirstResponder(containerView)
    }

    func willClose() {}

    private func setupViews() {
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.alignment = .center
        detailLabel.maximumNumberOfLines = 4
        detailLabel.lineBreakMode = .byWordWrapping
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(titleLabel)
        containerView.addSubview(detailLabel)

        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor, constant: -24),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            detailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: containerView.leadingAnchor, constant: 32),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -32),
            detailLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
        ])
    }
}
