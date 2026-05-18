public enum VimMode: String, Sendable, Equatable {
    case insert
    case normal
    case visual
}

public enum VimDirection: String, Sendable, Equatable {
    case up
    case down
    case left
    case right
}

public enum VimBoundary: String, Sendable, Equatable {
    case first
    case last
    case lineStart
    case lineEnd
}

public enum VimCommand: Sendable, Equatable {
    public enum HistoryDirection: String, Sendable, Equatable {
        case back
        case forward
    }

    case move(VimDirection, count: Int)
    case page(VimDirection, count: Int)
    case jump(VimBoundary, count: Int?)
    case activate
    case history(HistoryDirection)
    case reload
    case focusPrimaryInput
    case search
    case cancel
    case stageSelection
    case stashSelection
    case commentSelection
    case enterInsertMode
    case enterNormalMode
    case enterVisualMode
    case exitVisualMode
    case copySelection
    case deleteSelection
    case paste
}

public struct VimCommandContext: Sendable, Equatable {
    public let mode: VimMode
    public let count: Int
    public let rawKeys: [VimKeyStroke]

    public init(mode: VimMode, count: Int, rawKeys: [VimKeyStroke]) {
        self.mode = mode
        self.count = count
        self.rawKeys = rawKeys
    }
}

public enum VimCommandHandlingResult: Sendable, Equatable {
    case handled
    case ignored
}

@MainActor
public protocol VimCommandHandling: AnyObject {
    var vimCapabilities: VimCapabilities { get }
    func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult
    func vimModeDidChange(to mode: VimMode)
}

public extension VimCommandHandling {
    func vimModeDidChange(to mode: VimMode) {}
}
