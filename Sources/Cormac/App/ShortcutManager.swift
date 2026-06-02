import AppKit
import Foundation

enum ShortcutMenuSection {
    case app
    case file
    case edit
    case navigate
    case split
    case view
    case window
    case help
    case card
}

/// Where a `ShortcutCommand` lives in the main menu. Driving menu
/// construction off this — instead of bespoke menu builders — makes
/// adding a new command a one-stop change: add the case, fill in
/// `title`, `defaultBinding`, and `menuPlacement`, and the compiler
/// rejects you forgetting any of them.
struct ShortcutMenuPlacement {
    enum Menu {
        case app
        case file
        case edit
        case view
        case navigate
        case window
        case help
    }

    let menu: Menu
    /// Position within the menu. Smaller numbers come first.
    let order: Int
    /// Commands that share a `group` are kept adjacent; a separator is
    /// inserted between adjacent commands whose groups differ.
    let group: Int
}

enum ShortcutCommand: String, CaseIterable {
    case newWorkspace
    case newEntryAfterActive
    case newEntryAtEnd
    case closeActiveWorkspace
    case closeActiveEntry
    case activateNextWorkspace
    case activatePreviousWorkspace
    case activateWorkspace1
    case activateWorkspace2
    case activateWorkspace3
    case activateWorkspace4
    case activateWorkspace5
    case activateWorkspace6
    case activateWorkspace7
    case activateWorkspace8
    case activateWorkspace9
    case focusNextEntry
    case focusPreviousEntry
    case moveActiveEntryRight
    case moveActiveEntryLeft
    case splitPaneVertical
    case splitPaneHorizontal
    case closeActivePane
    case focusNextPane
    case focusPreviousPane
    case openWebViewEntry
    case openImageEntry
    case openFileListEntry
    case openGitDiffEntry
    case openCodingAgentEntry
    case toggleQuickTerminal
    case toggleCommandPalette
    case showShortcutOverview
    case toggleWorkspaceSearch
    case showFileSearch
    case toggleFileNavigatorSidebar
    case showFileNavigatorFiles
    case showFileNavigatorInteractions
    case toggleWorkNotesSidebar
    case toggleGitReviewScreen
    case toggleGitBranchReviewScreen
    case composeTerminalCommand
    case toggleMinimap
    case toggleWorkspaceMinimap
    case toggleMaximizeActiveEntry
    case openAgentControlCenter
    case openClipboardRing
    case markScrollbackPosition
    case nextScrollbackBookmark
    case previousScrollbackBookmark
    case zoomImageIn
    case zoomImageOut
    case zoomImageReset
    case resetState
    case openRecentFolders
    case openSettings
#if DEBUG
    case testNotification
#endif

    var title: String {
        switch self {
        case .newWorkspace:
            return "New Workspace"
        case .newEntryAfterActive:
            return "New Card…"
        case .newEntryAtEnd:
            return "New Card at End…"
        case .closeActiveWorkspace:
            return "Close Workspace"
        case .closeActiveEntry:
            return "Close Entry"
        case .activateNextWorkspace:
            return "Next Workspace"
        case .activatePreviousWorkspace:
            return "Previous Workspace"
        case .activateWorkspace1:
            return "Go to Workspace 1"
        case .activateWorkspace2:
            return "Go to Workspace 2"
        case .activateWorkspace3:
            return "Go to Workspace 3"
        case .activateWorkspace4:
            return "Go to Workspace 4"
        case .activateWorkspace5:
            return "Go to Workspace 5"
        case .activateWorkspace6:
            return "Go to Workspace 6"
        case .activateWorkspace7:
            return "Go to Workspace 7"
        case .activateWorkspace8:
            return "Go to Workspace 8"
        case .activateWorkspace9:
            return "Go to Workspace 9"
        case .focusNextEntry:
            return "Focus Next Entry"
        case .focusPreviousEntry:
            return "Focus Previous Entry"
        case .moveActiveEntryRight:
            return "Move Entry Right"
        case .moveActiveEntryLeft:
            return "Move Entry Left"
        case .splitPaneVertical:
            return "Split Pane Top / Bottom"
        case .splitPaneHorizontal:
            return "Split Pane Left / Right"
        case .closeActivePane:
            return "Close Pane"
        case .focusNextPane:
            return "Focus Next Pane"
        case .focusPreviousPane:
            return "Focus Previous Pane"
        case .openWebViewEntry:
            return "Open URL…"
        case .openImageEntry:
            return "Open Image or PDF…"
        case .openFileListEntry:
            return "Open Folder as List…"
        case .openGitDiffEntry:
            return "Open Git Diff"
        case .openCodingAgentEntry:
            return "New Coding Agent…"
        case .toggleQuickTerminal:
            return "Toggle Quick Terminal"
        case .toggleCommandPalette:
            return "Command Palette"
        case .showShortcutOverview:
            return "Shortcut Overview"
        case .toggleWorkspaceSearch:
            return "Search Workspace…"
        case .showFileSearch:
            return "File Search…"
        case .toggleFileNavigatorSidebar:
            return "Toggle File Navigator"
        case .showFileNavigatorFiles:
            return "Show File Navigator Files"
        case .showFileNavigatorInteractions:
            return "Show File Navigator AI Interactions"
        case .toggleWorkNotesSidebar:
            return "Toggle Work Notes"
        case .toggleGitReviewScreen:
            return "Toggle Git Review"
        case .toggleGitBranchReviewScreen:
            return "Toggle Git Branch Review"
        case .composeTerminalCommand:
            return "Command Composer…"
        case .toggleMinimap:
            return "Toggle Minimap"
        case .toggleWorkspaceMinimap:
            return "Toggle Workspace Minimap"
        case .toggleMaximizeActiveEntry:
            return "Toggle Maximize Card"
        case .openAgentControlCenter:
            return "Agent Control Center"
        case .openClipboardRing:
            return "Clipboard History"
        case .markScrollbackPosition:
            return "Mark Scrollback Position"
        case .nextScrollbackBookmark:
            return "Next Scrollback Bookmark"
        case .previousScrollbackBookmark:
            return "Previous Scrollback Bookmark"
        case .zoomImageIn:
            return "Zoom Image In"
        case .zoomImageOut:
            return "Zoom Image Out"
        case .zoomImageReset:
            return "Actual Size"
        case .resetState:
            return "Reset Workspaces…"
        case .openRecentFolders:
            return "Open Recent Folder…"
        case .openSettings:
            return "Settings…"
#if DEBUG
        case .testNotification:
            return "Test Notification"
#endif
        }
    }

    var menuSection: ShortcutMenuSection {
        switch self {
        case .newWorkspace, .newEntryAfterActive, .newEntryAtEnd, .closeActiveWorkspace, .closeActiveEntry, .openWebViewEntry, .openImageEntry, .openFileListEntry, .openGitDiffEntry, .openCodingAgentEntry, .resetState, .openRecentFolders:
            return .file
        case .activateNextWorkspace,
             .activatePreviousWorkspace,
             .activateWorkspace1,
             .activateWorkspace2,
             .activateWorkspace3,
             .activateWorkspace4,
             .activateWorkspace5,
             .activateWorkspace6,
             .activateWorkspace7,
             .activateWorkspace8,
             .activateWorkspace9,
             .focusNextEntry,
             .focusPreviousEntry,
             .moveActiveEntryRight,
             .moveActiveEntryLeft,
             .focusNextPane,
             .focusPreviousPane:
            return .navigate
        case .splitPaneVertical,
             .splitPaneHorizontal,
             .closeActivePane:
            return .split
        case .toggleWorkspaceSearch,
             .showFileSearch,
             .openClipboardRing:
            return .edit
        case .toggleQuickTerminal,
             .openAgentControlCenter:
            return .window
        case .toggleCommandPalette,
             .showShortcutOverview:
            return .help
        case .toggleFileNavigatorSidebar,
             .showFileNavigatorFiles,
             .showFileNavigatorInteractions,
             .toggleWorkNotesSidebar,
             .toggleGitReviewScreen,
             .toggleGitBranchReviewScreen,
             .toggleMinimap,
             .toggleWorkspaceMinimap,
             .toggleMaximizeActiveEntry:
            return .view
        case .composeTerminalCommand,
             .markScrollbackPosition,
             .nextScrollbackBookmark,
             .previousScrollbackBookmark,
             .zoomImageIn,
             .zoomImageOut,
             .zoomImageReset:
            return .card
        case .openSettings:
            return .app
#if DEBUG
        case .testNotification:
            return .help
#endif
        }
    }

    /// Placement in the main menu. `nil` means "palette / dispatch only";
    /// the command is reachable via `⌘K` and key chords but does not appear
    /// as a menu item.
    var menuPlacement: ShortcutMenuPlacement? {
        switch self {
        case .openSettings:
            return .init(menu: .app, order: 0, group: 0)

        case .newWorkspace:
            return .init(menu: .file, order: 0, group: 0)
        case .newEntryAfterActive:
            return .init(menu: .file, order: 10, group: 1)
        case .newEntryAtEnd:
            return .init(menu: .file, order: 11, group: 1)
        case .openWebViewEntry:
            return .init(menu: .file, order: 12, group: 1)
        case .openImageEntry:
            return .init(menu: .file, order: 13, group: 1)
        case .openFileListEntry:
            return .init(menu: .file, order: 14, group: 1)
        case .openGitDiffEntry:
            return .init(menu: .file, order: 15, group: 1)
        case .openCodingAgentEntry:
            return .init(menu: .file, order: 16, group: 1)
        case .closeActiveEntry:
            return .init(menu: .file, order: 20, group: 2)
        case .closeActiveWorkspace:
            return .init(menu: .file, order: 21, group: 2)
        case .openRecentFolders:
            return .init(menu: .file, order: 30, group: 3)
        case .resetState:
            return .init(menu: .file, order: 31, group: 3)

        case .toggleWorkspaceSearch:
            return .init(menu: .edit, order: 0, group: 0)
        case .showFileSearch:
            return .init(menu: .edit, order: 1, group: 0)
        case .openClipboardRing:
            return .init(menu: .edit, order: 10, group: 1)

        case .toggleQuickTerminal:
            return .init(menu: .window, order: 0, group: 0)
        case .openAgentControlCenter:
            return .init(menu: .window, order: 1, group: 0)

        case .toggleCommandPalette:
            return .init(menu: .help, order: 0, group: 0)
        case .showShortcutOverview:
            return .init(menu: .help, order: 1, group: 0)

        case .toggleFileNavigatorSidebar:
            return .init(menu: .view, order: 0, group: 0)
        case .showFileNavigatorFiles:
            return .init(menu: .view, order: 1, group: 0)
        case .showFileNavigatorInteractions:
            return .init(menu: .view, order: 2, group: 0)
        case .toggleWorkNotesSidebar:
            return .init(menu: .view, order: 10, group: 1)
        case .toggleGitReviewScreen:
            return .init(menu: .view, order: 11, group: 1)
        case .toggleGitBranchReviewScreen:
            return .init(menu: .view, order: 12, group: 1)
        case .toggleMinimap:
            return .init(menu: .view, order: 20, group: 2)
        case .toggleWorkspaceMinimap:
            return .init(menu: .view, order: 21, group: 2)
        case .toggleMaximizeActiveEntry:
            return .init(menu: .view, order: 30, group: 3)

        case .composeTerminalCommand,
             .markScrollbackPosition,
             .nextScrollbackBookmark,
             .previousScrollbackBookmark,
             .zoomImageIn,
             .zoomImageOut,
             .zoomImageReset:
            return nil

        case .focusNextEntry:
            return .init(menu: .navigate, order: 0, group: 0)
        case .focusPreviousEntry:
            return .init(menu: .navigate, order: 1, group: 0)
        case .moveActiveEntryRight:
            return .init(menu: .navigate, order: 10, group: 1)
        case .moveActiveEntryLeft:
            return .init(menu: .navigate, order: 11, group: 1)
        case .focusNextPane:
            return .init(menu: .navigate, order: 20, group: 2)
        case .focusPreviousPane:
            return .init(menu: .navigate, order: 21, group: 2)
        case .splitPaneVertical:
            return .init(menu: .navigate, order: 30, group: 3)
        case .splitPaneHorizontal:
            return .init(menu: .navigate, order: 31, group: 3)
        case .closeActivePane:
            return .init(menu: .navigate, order: 32, group: 3)
        case .activateNextWorkspace:
            return .init(menu: .navigate, order: 40, group: 4)
        case .activatePreviousWorkspace:
            return .init(menu: .navigate, order: 41, group: 4)
        case .activateWorkspace1:
            return .init(menu: .navigate, order: 50, group: 5)
        case .activateWorkspace2:
            return .init(menu: .navigate, order: 51, group: 5)
        case .activateWorkspace3:
            return .init(menu: .navigate, order: 52, group: 5)
        case .activateWorkspace4:
            return .init(menu: .navigate, order: 53, group: 5)
        case .activateWorkspace5:
            return .init(menu: .navigate, order: 54, group: 5)
        case .activateWorkspace6:
            return .init(menu: .navigate, order: 55, group: 5)
        case .activateWorkspace7:
            return .init(menu: .navigate, order: 56, group: 5)
        case .activateWorkspace8:
            return .init(menu: .navigate, order: 57, group: 5)
        case .activateWorkspace9:
            return .init(menu: .navigate, order: 58, group: 5)

#if DEBUG
        case .testNotification:
            return nil
#endif
        }
    }

    /// Commands whose dispatch only fires when the active pane is of a
    /// specific kind. The shortcut monitor and menu validation both
    /// gate these on the active content type. The menu intentionally
    /// does NOT carry their key equivalent so the chord falls through
    /// to the underlying content (e.g. ⌘= reaches Ghostty's font-size
    /// shortcut on terminals).
    var isContentScoped: Bool {
        switch self {
        case .zoomImageIn, .zoomImageOut, .zoomImageReset:
            return true
        default:
            return false
        }
    }

    /// Whether the action is contextual to a `Go to Workspace N` slot.
    /// Returned as the zero-based workspace index, or nil for everything
    /// else. Used by the menu builder to greys-out / hide slots past the
    /// current workspace count.
    var workspaceShortcutIndex: Int? {
        switch self {
        case .activateWorkspace1: return 0
        case .activateWorkspace2: return 1
        case .activateWorkspace3: return 2
        case .activateWorkspace4: return 3
        case .activateWorkspace5: return 4
        case .activateWorkspace6: return 5
        case .activateWorkspace7: return 6
        case .activateWorkspace8: return 7
        case .activateWorkspace9: return 8
        default: return nil
        }
    }
}

struct ShortcutBinding {
    var keyEquivalent: String
    var modifiers: NSEvent.ModifierFlags

    /// True for commands that have no default chord. Those still appear
    /// in menus + palette but don't try to install a key equivalent.
    var isUnbound: Bool { keyEquivalent.isEmpty }

    func matches(_ event: NSEvent) -> Bool {
        // Refuse to match an empty binding against a real event — every
        // key-down would otherwise look like it triggers every unbound
        // command.
        guard !isUnbound else { return false }
        let eventModifiers = normalized(modifiers: event.modifierFlags)
        let eventKeyIgnoringModifiers = normalized(keyEquivalent: event.charactersIgnoringModifiers ?? "")
        if eventModifiers == normalized(modifiers: modifiers)
            && eventKeyIgnoringModifiers == normalized(keyEquivalent: keyEquivalent) {
            return true
        }

        if isCommandQuestionMarkBinding {
            let eventCharacters = normalized(keyEquivalent: event.characters ?? "")
            return eventModifiers == [.command, .shift]
                && (eventKeyIgnoringModifiers == "/" || eventCharacters == "?")
        }
        return false
    }

    var menuBinding: ShortcutBinding {
        isCommandShiftSlashBinding
            ? ShortcutBinding(keyEquivalent: "?", modifiers: [.command])
            : self
    }

    var displayBinding: ShortcutBinding {
        isCommandShiftSlashBinding
            ? ShortcutBinding(keyEquivalent: "?", modifiers: [.command])
            : self
    }

    private func normalized(modifiers: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        modifiers.intersection([.command, .control, .option, .shift])
    }

    private func normalized(keyEquivalent: String) -> String {
        keyEquivalent.lowercased()
    }

    private var isCommandQuestionMarkBinding: Bool {
        normalized(modifiers: modifiers) == [.command]
            && normalized(keyEquivalent: keyEquivalent) == "?"
    }

    private var isCommandShiftSlashBinding: Bool {
        normalized(modifiers: modifiers) == [.command, .shift]
            && normalized(keyEquivalent: keyEquivalent) == "/"
    }

    func matchesEquivalent(keyEquivalent candidateKeyEquivalent: String, modifiers candidateModifiers: NSEvent.ModifierFlags) -> Bool {
        let candidate = ShortcutBinding(
            keyEquivalent: candidateKeyEquivalent,
            modifiers: candidateModifiers
        )
        return (isCommandQuestionMarkBinding && candidate.isCommandShiftSlashBinding)
            || (isCommandShiftSlashBinding && candidate.isCommandQuestionMarkBinding)
    }
}

@MainActor
final class ShortcutManager {
    private var bindings: [ShortcutCommand: ShortcutBinding]

    /// Invoked on any persisted mutation so the menu bar can be rebuilt
    /// to reflect the new chords.
    var onChange: (() -> Void)?

    init(bindings: [ShortcutCommand: ShortcutBinding]? = nil) {
        if let bindings {
            self.bindings = bindings
        } else {
            var merged = Self.factoryBindings()
            for (rawKey, record) in AppPreferences.shared.shortcutOverrides {
                guard let command = ShortcutCommand(rawValue: rawKey) else { continue }
                merged[command] = ShortcutBinding(
                    keyEquivalent: record.keyEquivalent,
                    modifiers: NSEvent.ModifierFlags(rawValue: record.modifiersRawValue)
                )
            }
            self.bindings = merged
        }
    }

    func binding(for command: ShortcutCommand) -> ShortcutBinding {
        bindings[command] ?? Self.defaultBinding(for: command)
    }

    /// Update a binding in memory *and* on disk. Pass the current
    /// in-memory table to `shortcutOverrides` only for the commands
    /// whose binding diverges from the factory default.
    func setBinding(_ binding: ShortcutBinding, for command: ShortcutCommand) {
        bindings[command] = binding
        persistOverrides()
        onChange?()
    }

    /// Look up a command by an existing chord. Used by the recorder to
    /// detect conflicts before committing.
    func command(boundTo keyEquivalent: String, modifiers: NSEvent.ModifierFlags) -> ShortcutCommand? {
        guard !keyEquivalent.isEmpty else { return nil }
        let normalizedModifiers = modifiers.intersection([.command, .control, .option, .shift])
        let normalizedKey = keyEquivalent.lowercased()
        for (command, binding) in bindings {
            guard !binding.isUnbound else { continue }
            let bm = binding.modifiers.intersection([.command, .control, .option, .shift])
            if bm == normalizedModifiers && binding.keyEquivalent.lowercased() == normalizedKey {
                return command
            }
            if binding.matchesEquivalent(keyEquivalent: normalizedKey, modifiers: normalizedModifiers) {
                return command
            }
        }
        return nil
    }

    /// Revert every command back to its factory default. Clears the
    /// persisted override dictionary.
    func resetAllToDefaults() {
        bindings = Self.factoryBindings()
        AppPreferences.shared.shortcutOverrides = [:]
        onChange?()
    }

    func defaultBinding(for command: ShortcutCommand) -> ShortcutBinding {
        Self.defaultBinding(for: command)
    }

    private func persistOverrides() {
        var overrides: [String: ShortcutBindingRecord] = [:]
        for (command, binding) in bindings {
            let factoryDefault = Self.defaultBinding(for: command)
            if binding.keyEquivalent == factoryDefault.keyEquivalent
                && binding.modifiers == factoryDefault.modifiers {
                continue
            }
            overrides[command.rawValue] = ShortcutBindingRecord(
                keyEquivalent: binding.keyEquivalent,
                modifiersRawValue: binding.modifiers.rawValue
            )
        }
        AppPreferences.shared.shortcutOverrides = overrides
    }

    func menuItem(for command: ShortcutCommand, target: AnyObject, action: Selector) -> NSMenuItem {
        let binding = binding(for: command)
        // Content-scoped commands (e.g. image zoom) deliberately do not
        // install their key equivalent on the menu item — AppKit would
        // match the chord even on disabled items and could swallow the
        // event before it reaches the underlying terminal surface. The
        // global key monitor still dispatches the chord when the
        // content type matches; settings UI still shows / edits the
        // binding.
        let installEquivalent = !binding.isUnbound && !command.isContentScoped
        let menuBinding = binding.menuBinding
        let item = NSMenuItem(
            title: command.title,
            action: action,
            keyEquivalent: installEquivalent ? menuBinding.keyEquivalent : ""
        )
        item.target = target
        item.keyEquivalentModifierMask = installEquivalent ? menuBinding.modifiers : []
        item.representedObject = command.rawValue
        return item
    }

    func command(for event: NSEvent) -> ShortcutCommand? {
        guard event.type == .keyDown else { return nil }
        return bindings.first(where: { $0.value.matches(event) })?.key
    }

    /// Factory default for every command. Switch-exhaustive: adding a
    /// new `ShortcutCommand` case forces the compiler to demand a
    /// default here. Use `ShortcutBinding(keyEquivalent: "", modifiers: [])`
    /// for menu-only / palette-only commands.
    static func defaultBinding(for command: ShortcutCommand) -> ShortcutBinding {
        switch command {
        case .newWorkspace:
            return ShortcutBinding(keyEquivalent: "n", modifiers: [.command, .option])
        case .newEntryAfterActive:
            return ShortcutBinding(keyEquivalent: "n", modifiers: [.command])
        case .newEntryAtEnd:
            return ShortcutBinding(keyEquivalent: "n", modifiers: [.command, .shift])
        case .closeActiveWorkspace:
            return ShortcutBinding(keyEquivalent: "w", modifiers: [.command, .shift])
        case .closeActiveEntry:
            return ShortcutBinding(keyEquivalent: "w", modifiers: [.command])
        case .activateNextWorkspace:
            return ShortcutBinding(
                keyEquivalent: "]",
                modifiers: [.command, .shift]
            )
        case .activatePreviousWorkspace:
            return ShortcutBinding(
                keyEquivalent: "[",
                modifiers: [.command, .shift]
            )
        case .activateWorkspace1:
            return ShortcutBinding(keyEquivalent: "1", modifiers: [.command])
        case .activateWorkspace2:
            return ShortcutBinding(keyEquivalent: "2", modifiers: [.command])
        case .activateWorkspace3:
            return ShortcutBinding(keyEquivalent: "3", modifiers: [.command])
        case .activateWorkspace4:
            return ShortcutBinding(keyEquivalent: "4", modifiers: [.command])
        case .activateWorkspace5:
            return ShortcutBinding(keyEquivalent: "5", modifiers: [.command])
        case .activateWorkspace6:
            return ShortcutBinding(keyEquivalent: "6", modifiers: [.command])
        case .activateWorkspace7:
            return ShortcutBinding(keyEquivalent: "7", modifiers: [.command])
        case .activateWorkspace8:
            return ShortcutBinding(keyEquivalent: "8", modifiers: [.command])
        case .activateWorkspace9:
            return ShortcutBinding(keyEquivalent: "9", modifiers: [.command])
        case .focusNextEntry:
            return ShortcutBinding(keyEquivalent: "]", modifiers: [.command])
        case .focusPreviousEntry:
            return ShortcutBinding(keyEquivalent: "[", modifiers: [.command])
        case .moveActiveEntryRight:
            return ShortcutBinding(
                keyEquivalent: String(NSEvent.SpecialKey.rightArrow.unicodeScalar),
                modifiers: [.command, .control]
            )
        case .moveActiveEntryLeft:
            return ShortcutBinding(
                keyEquivalent: String(NSEvent.SpecialKey.leftArrow.unicodeScalar),
                modifiers: [.command, .control]
            )
        case .splitPaneVertical:
            return ShortcutBinding(keyEquivalent: "d", modifiers: [.command])
        case .splitPaneHorizontal:
            return ShortcutBinding(keyEquivalent: "d", modifiers: [.command, .shift])
        case .closeActivePane:
            return ShortcutBinding(keyEquivalent: "w", modifiers: [.command, .control])
        case .focusNextPane:
            return ShortcutBinding(keyEquivalent: "\t", modifiers: [.option])
        case .focusPreviousPane:
            return ShortcutBinding(keyEquivalent: "\t", modifiers: [.option, .shift])
        case .openWebViewEntry:
            return ShortcutBinding(keyEquivalent: "l", modifiers: [.command, .shift])
        case .openImageEntry:
            return ShortcutBinding(keyEquivalent: "i", modifiers: [.command, .shift])
        case .openFileListEntry:
            return ShortcutBinding(keyEquivalent: "f", modifiers: [.command, .shift])
        case .openGitDiffEntry:
            return ShortcutBinding(keyEquivalent: "g", modifiers: [.command, .shift])
        case .openCodingAgentEntry:
            return ShortcutBinding(keyEquivalent: "c", modifiers: [.command, .shift])
        case .toggleQuickTerminal:
            return ShortcutBinding(keyEquivalent: "`", modifiers: [.command])
        case .toggleCommandPalette:
            return ShortcutBinding(keyEquivalent: "k", modifiers: [.command])
        case .showShortcutOverview:
            return ShortcutBinding(keyEquivalent: "?", modifiers: [.command])
        case .toggleWorkspaceSearch:
            return ShortcutBinding(keyEquivalent: "f", modifiers: [.command])
        case .showFileSearch:
            return ShortcutBinding(keyEquivalent: "p", modifiers: [.command])
        case .toggleFileNavigatorSidebar:
            return ShortcutBinding(keyEquivalent: "0", modifiers: [.command, .shift])
        case .showFileNavigatorFiles:
            return ShortcutBinding(keyEquivalent: "1", modifiers: [.command, .option])
        case .showFileNavigatorInteractions:
            return ShortcutBinding(keyEquivalent: "2", modifiers: [.command, .option])
        case .toggleWorkNotesSidebar:
            return ShortcutBinding(keyEquivalent: "0", modifiers: [.command, .option])
        case .toggleGitReviewScreen:
            return ShortcutBinding(keyEquivalent: "g", modifiers: [.command, .option])
        case .toggleGitBranchReviewScreen:
            return ShortcutBinding(keyEquivalent: "", modifiers: [])
        case .composeTerminalCommand:
            return ShortcutBinding(keyEquivalent: "j", modifiers: [.command])
        case .toggleMinimap:
            return ShortcutBinding(keyEquivalent: ".", modifiers: [.command])
        case .toggleWorkspaceMinimap:
            return ShortcutBinding(keyEquivalent: ".", modifiers: [.command, .shift])
        case .toggleMaximizeActiveEntry:
            return ShortcutBinding(keyEquivalent: " ", modifiers: [.control, .shift])
        case .openAgentControlCenter:
            return ShortcutBinding(keyEquivalent: "a", modifiers: [.command, .shift])
        case .openClipboardRing:
            return ShortcutBinding(keyEquivalent: "v", modifiers: [.command, .shift])
        case .markScrollbackPosition:
            return ShortcutBinding(keyEquivalent: "b", modifiers: [.command, .control])
        case .nextScrollbackBookmark:
            return ShortcutBinding(keyEquivalent: "]", modifiers: [.command, .option])
        case .previousScrollbackBookmark:
            return ShortcutBinding(keyEquivalent: "[", modifiers: [.command, .option])
        case .zoomImageIn:
            return ShortcutBinding(keyEquivalent: "=", modifiers: [.command])
        case .zoomImageOut:
            return ShortcutBinding(keyEquivalent: "-", modifiers: [.command])
        case .zoomImageReset:
            return ShortcutBinding(keyEquivalent: "0", modifiers: [.command])
        case .resetState:
            return ShortcutBinding(keyEquivalent: "", modifiers: [])
        case .openRecentFolders:
            return ShortcutBinding(keyEquivalent: "r", modifiers: [.command])
        case .openSettings:
            return ShortcutBinding(keyEquivalent: ",", modifiers: [.command])
#if DEBUG
        case .testNotification:
            return ShortcutBinding(keyEquivalent: "", modifiers: [])
#endif
        }
    }

    private static func factoryBindings() -> [ShortcutCommand: ShortcutBinding] {
        var result: [ShortcutCommand: ShortcutBinding] = [:]
        result.reserveCapacity(ShortcutCommand.allCases.count)
        for command in ShortcutCommand.allCases {
            result[command] = defaultBinding(for: command)
        }
        return result
    }
}
