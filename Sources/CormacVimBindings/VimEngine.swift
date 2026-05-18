@MainActor
public final class VimEngine {
    public private(set) var mode: VimMode
    public private(set) var pendingCount: Int?

    private var pendingPrefix: PendingPrefix?
    private var pendingRawKeys: [VimKeyStroke] = []
    private let maximumCount: Int

    public init(mode: VimMode = .insert, maximumCount: Int = 9999) {
        self.mode = mode
        self.maximumCount = max(1, maximumCount)
    }

    @discardableResult
    public func reset(to mode: VimMode = .insert, notifying target: (any VimCommandHandling)? = nil) -> VimKeyHandlingResult {
        let before = self.mode
        clearPending()
        self.mode = mode
        target?.vimModeDidChange(to: mode)
        return VimKeyHandlingResult(
            disposition: before == mode ? .ignored : .handled,
            command: commandForModeChange(to: mode),
            modeBefore: before,
            modeAfter: mode,
            pendingCount: nil
        )
    }

    @discardableResult
    public func handle(_ key: VimKeyStroke, target: any VimCommandHandling) -> VimKeyHandlingResult {
        let modeBefore = mode

        if key == .modeToggle {
            let nextMode: VimMode = mode == .insert ? .normal : .insert
            clearPending()
            mode = nextMode
            target.vimModeDidChange(to: nextMode)
            return VimKeyHandlingResult(
                disposition: .handled,
                command: commandForModeChange(to: nextMode),
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: pendingCount
            )
        }

        guard mode != .insert else {
            return VimKeyHandlingResult(
                disposition: .passedThrough,
                command: nil,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: pendingCount
            )
        }

        pendingRawKeys.append(key)

        if let digit = digitValue(for: key) {
            if digit == 0, pendingCount == nil {
                return dispatch(.jump(.lineStart, count: nil), target: target, rawKeys: takeRawKeys())
            }
            let current = pendingCount ?? 0
            pendingCount = min(maximumCount, current * 10 + digit)
            return VimKeyHandlingResult(
                disposition: .pending,
                command: nil,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: pendingCount
            )
        }

        if pendingPrefix == .g {
            pendingPrefix = nil
            if key == .character("g") {
                return dispatch(.jump(.first, count: takeCountOrNil()), target: target, rawKeys: takeRawKeys())
            }
            clearPending()
            return VimKeyHandlingResult(
                disposition: .ignored,
                command: nil,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: nil
            )
        }

        switch key {
        case .character("g"):
            pendingPrefix = .g
            return VimKeyHandlingResult(
                disposition: .pending,
                command: nil,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: pendingCount
            )
        case .character("j"), .special(.downArrow):
            return dispatch(.move(.down, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .character("k"), .special(.upArrow):
            return dispatch(.move(.up, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .character("h"), .special(.leftArrow):
            return dispatch(.move(.left, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .character("l"), .special(.rightArrow):
            return dispatch(.move(.right, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .character("H"):
            return dispatch(.history(.back), target: target, rawKeys: takeRawKeys())
        case .character("L"):
            return dispatch(.history(.forward), target: target, rawKeys: takeRawKeys())
        case .character("G"), .special(.end):
            return dispatch(.jump(.last, count: takeCountOrNil()), target: target, rawKeys: takeRawKeys())
        case .character("$"):
            return dispatch(.jump(.lineEnd, count: nil), target: target, rawKeys: takeRawKeys())
        case .special(.pageUp):
            return dispatch(.page(.up, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .character("u"):
            return dispatch(.page(.up, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .character("d"), .special(.pageDown):
            if key == .character("d") {
                if !supports(.deleteSelection, target: target), supports(.page(.down, count: 1), target: target) {
                    return dispatch(.page(.down, count: takeCount()), target: target, rawKeys: takeRawKeys())
                }
                return dispatch(.deleteSelection, target: target, rawKeys: takeRawKeys(), exitVisualAfterHandling: true)
            }
            return dispatch(.page(.down, count: takeCount()), target: target, rawKeys: takeRawKeys())
        case .special(.enter):
            return dispatch(.activate, target: target, rawKeys: takeRawKeys())
        case .character("/"):
            return dispatch(.search, target: target, rawKeys: takeRawKeys())
        case .character("r"):
            return dispatch(.reload, target: target, rawKeys: takeRawKeys())
        case .character("o"):
            return dispatch(.focusPrimaryInput, target: target, rawKeys: takeRawKeys(), enterInsertAfterHandling: true)
        case .character("s"):
            return dispatch(.stageSelection, target: target, rawKeys: takeRawKeys())
        case .character("S"):
            return dispatch(.stashSelection, target: target, rawKeys: takeRawKeys())
        case .character("c"):
            return dispatch(.commentSelection, target: target, rawKeys: takeRawKeys())
        case .character("x"):
            return dispatch(.deleteSelection, target: target, rawKeys: takeRawKeys(), exitVisualAfterHandling: true)
        case .character("i"):
            return enterInsertMode(target: target, modeBefore: modeBefore)
        case .character("v"):
            return toggleVisualMode(target: target, modeBefore: modeBefore)
        case .character("y"):
            return dispatch(.copySelection, target: target, rawKeys: takeRawKeys(), exitVisualAfterHandling: true)
        case .character("p"):
            return dispatch(.paste, target: target, rawKeys: takeRawKeys())
        case .special(.escape):
            if mode == .visual, supports(.exitVisualMode, target: target) {
                return exitVisualMode(target: target, modeBefore: modeBefore)
            } else if supports(.cancel, target: target) {
                return dispatch(.cancel, target: target, rawKeys: takeRawKeys())
            } else {
                clearPending()
                return VimKeyHandlingResult(
                    disposition: .ignored,
                    command: nil,
                    modeBefore: modeBefore,
                    modeAfter: mode,
                    pendingCount: nil
                )
            }
        default:
            clearPending()
            return VimKeyHandlingResult(
                disposition: .ignored,
                command: nil,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: nil
            )
        }
    }

    @discardableResult
    public func handle(_ keys: [VimKeyStroke], target: any VimCommandHandling) -> [VimKeyHandlingResult] {
        keys.map { handle($0, target: target) }
    }

    private func enterInsertMode(target: any VimCommandHandling, modeBefore: VimMode) -> VimKeyHandlingResult {
        clearPending()
        mode = .insert
        target.vimModeDidChange(to: mode)
        return VimKeyHandlingResult(
            disposition: .handled,
            command: .enterInsertMode,
            modeBefore: modeBefore,
            modeAfter: mode,
            pendingCount: nil
        )
    }

    private func toggleVisualMode(target: any VimCommandHandling, modeBefore: VimMode) -> VimKeyHandlingResult {
        let command: VimCommand = mode == .visual ? .exitVisualMode : .enterVisualMode
        let rawKeys = takeRawKeys()
        guard supports(command, target: target) else {
            clearPending()
            return VimKeyHandlingResult(
                disposition: .unsupported,
                command: command,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: nil
            )
        }

        let result = target.handleVimCommand(command, context: VimCommandContext(mode: mode, count: 1, rawKeys: rawKeys))
        guard result == .handled else {
            clearPending()
            return VimKeyHandlingResult(
                disposition: .ignored,
                command: command,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: nil
            )
        }

        mode = mode == .visual ? .normal : .visual
        target.vimModeDidChange(to: mode)
        return VimKeyHandlingResult(
            disposition: .handled,
            command: command,
            modeBefore: modeBefore,
            modeAfter: mode,
            pendingCount: nil
        )
    }

    private func exitVisualMode(target: any VimCommandHandling, modeBefore: VimMode) -> VimKeyHandlingResult {
        let rawKeys = takeRawKeys()
        let result = target.handleVimCommand(.exitVisualMode, context: VimCommandContext(mode: mode, count: 1, rawKeys: rawKeys))
        guard result == .handled else {
            clearPending()
            return VimKeyHandlingResult(
                disposition: .ignored,
                command: .exitVisualMode,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: nil
            )
        }

        mode = .normal
        clearPending()
        target.vimModeDidChange(to: mode)
        return VimKeyHandlingResult(
            disposition: .handled,
            command: .exitVisualMode,
            modeBefore: modeBefore,
            modeAfter: mode,
            pendingCount: nil
        )
    }

    private func dispatch(
        _ command: VimCommand,
        target: any VimCommandHandling,
        rawKeys: [VimKeyStroke],
        exitVisualAfterHandling: Bool = false,
        enterInsertAfterHandling: Bool = false
    ) -> VimKeyHandlingResult {
        let modeBefore = mode
        let count = command.countValue ?? 1
        clearPending(keepingRawKeys: false)

        guard supports(command, target: target) else {
            return VimKeyHandlingResult(
                disposition: .unsupported,
                command: command,
                modeBefore: modeBefore,
                modeAfter: mode,
                pendingCount: nil
            )
        }

        let context = VimCommandContext(mode: mode, count: count, rawKeys: rawKeys)
        let result = target.handleVimCommand(command, context: context)
        let disposition: VimKeyHandlingDisposition = result == .handled ? .handled : .ignored

        if result == .handled, exitVisualAfterHandling, mode == .visual {
            mode = .normal
            target.vimModeDidChange(to: mode)
        }

        if result == .handled, enterInsertAfterHandling {
            mode = .insert
            target.vimModeDidChange(to: mode)
        }

        return VimKeyHandlingResult(
            disposition: disposition,
            command: command,
            modeBefore: modeBefore,
            modeAfter: mode,
            pendingCount: nil
        )
    }

    private func supports(_ command: VimCommand, target: any VimCommandHandling) -> Bool {
        guard let required = command.requiredCapabilities else { return true }
        return target.vimCapabilities.contains(required)
    }

    private func takeCount() -> Int {
        defer { pendingCount = nil }
        return max(1, pendingCount ?? 1)
    }

    private func takeCountOrNil() -> Int? {
        defer { pendingCount = nil }
        return pendingCount
    }

    private func takeRawKeys() -> [VimKeyStroke] {
        defer { pendingRawKeys.removeAll(keepingCapacity: true) }
        return pendingRawKeys
    }

    private func clearPending(keepingRawKeys: Bool = false) {
        pendingCount = nil
        pendingPrefix = nil
        if !keepingRawKeys {
            pendingRawKeys.removeAll(keepingCapacity: true)
        }
    }

    private func digitValue(for key: VimKeyStroke) -> Int? {
        guard case .character(let character) = key else { return nil }
        guard let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
        return value
    }

    private func commandForModeChange(to mode: VimMode) -> VimCommand {
        switch mode {
        case .insert: return .enterInsertMode
        case .normal: return .enterNormalMode
        case .visual: return .enterVisualMode
        }
    }
}

private enum PendingPrefix {
    case g
}

public enum VimKeyHandlingDisposition: String, Sendable, Equatable {
    case passedThrough
    case handled
    case pending
    case ignored
    case unsupported
}

public struct VimKeyHandlingResult: Sendable, Equatable {
    public let disposition: VimKeyHandlingDisposition
    public let command: VimCommand?
    public let modeBefore: VimMode
    public let modeAfter: VimMode
    public let pendingCount: Int?

    public init(
        disposition: VimKeyHandlingDisposition,
        command: VimCommand?,
        modeBefore: VimMode,
        modeAfter: VimMode,
        pendingCount: Int?
    ) {
        self.disposition = disposition
        self.command = command
        self.modeBefore = modeBefore
        self.modeAfter = modeAfter
        self.pendingCount = pendingCount
    }
}

private extension VimCommand {
    var countValue: Int? {
        switch self {
        case .move(_, let count), .page(_, let count):
            return count
        case .jump(_, let count):
            return count
        case .activate,
             .history,
             .reload,
             .focusPrimaryInput,
             .search,
             .cancel,
             .stageSelection,
             .stashSelection,
             .commentSelection,
             .enterInsertMode,
             .enterNormalMode,
             .enterVisualMode,
             .exitVisualMode,
             .copySelection,
             .deleteSelection,
             .paste:
            return nil
        }
    }

    var requiredCapabilities: VimCapabilities? {
        switch self {
        case .move(.up, _), .move(.down, _):
            return .verticalNavigation
        case .move(.left, _), .move(.right, _):
            return .horizontalNavigation
        case .page:
            return .pageNavigation
        case .jump:
            return .boundaryNavigation
        case .activate:
            return .activation
        case .history:
            return .historyNavigation
        case .reload:
            return .reload
        case .focusPrimaryInput:
            return .primaryInput
        case .search:
            return .search
        case .cancel:
            return .cancellation
        case .stageSelection:
            return .staging
        case .stashSelection:
            return .stash
        case .commentSelection:
            return .commenting
        case .enterVisualMode, .exitVisualMode:
            return .visualSelection
        case .copySelection:
            return .clipboard
        case .deleteSelection:
            return .deletion
        case .paste:
            return .paste
        case .enterInsertMode, .enterNormalMode:
            return nil
        }
    }
}
