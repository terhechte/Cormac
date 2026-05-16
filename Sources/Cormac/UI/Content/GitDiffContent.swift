import AppKit
import CormacGitDiff
import CormacVimBindings

@MainActor
final class GitDiffContent: NSObject, WorkspaceEntryContent, GitDiffViewDelegate {
    let repositoryURL: URL
    private let diffView: GitDiffView
    private(set) var title: String

    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    init(repositoryURL: URL) {
        self.repositoryURL = repositoryURL
        self.diffView = GitDiffView(repositoryURL: repositoryURL)
        self.title = "Git Diff"
        super.init()
        diffView.delegate = self
    }

    var view: NSView { diffView }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        diffView.window?.makeFirstResponder(diffView)
    }

    func willClose() {}

    var hasSelection: Bool {
        diffView.canActOnSelection
    }

    func reload() {
        diffView.reload()
    }

    func copyPromptSummary() {
        diffView.copyPromptSummary()
    }

    func stageSelection() {
        diffView.stageSelection()
    }

    func stashSelection() {
        diffView.stashSelection()
    }

    func discardSelection() {
        diffView.discardSelection()
    }

    func commentSelection() {
        diffView.commentSelection()
    }

    func gitDiffViewDidRequestFocus(_ view: GitDiffView) {
        onBecomeActive?()
    }
}

extension GitDiffContent: VimCommandHandling {
    var vimCapabilities: VimCapabilities {
        diffView.vimCapabilities
    }

    func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        diffView.handleVimCommand(command, context: context)
    }

    func vimModeDidChange(to mode: VimMode) {
        diffView.vimModeDidChange(to: mode)
    }
}
