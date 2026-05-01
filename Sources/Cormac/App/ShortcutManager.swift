import AppKit
import Foundation

enum ShortcutMenuSection {
    case app
    case file
    case navigate
    case split
    case view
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
    case toggleWorkspaceSearch
    case composeTerminalCommand
    case toggleMinimap
    case toggleWorkspaceMinimap
    case toggleMaximizeActiveEntry
    case openAgentControlCenter
    case openClipboardRing
    case markScrollbackPosition
    case nextScrollbackBookmark
    case previousScrollbackBookmark
    case resetState
    case openRecentFolders
    case openSettings

    var title: String {
        switch self {
        case .newWorkspace:
            return "New Workspace"
        case .newEntryAfterActive:
            return "New Terminal"
        case .newEntryAtEnd:
            return "New Terminal at End"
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
        case .toggleWorkspaceSearch:
            return "Search Workspace…"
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
        case .resetState:
            return "Reset Workspaces…"
        case .openRecentFolders:
            return "Open Recent Folder…"
        case .openSettings:
            return "Settings…"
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
        case .toggleQuickTerminal, .toggleCommandPalette, .toggleWorkspaceSearch, .composeTerminalCommand, .toggleMinimap, .toggleWorkspaceMinimap, .toggleMaximizeActiveEntry, .openAgentControlCenter, .openClipboardRing, .markScrollbackPosition, .nextScrollbackBookmark, .previousScrollbackBookmark:
            return .view
        case .openSettings:
            return .app
        }
    }
}

struct ShortcutBinding {
    var keyEquivalent: String
    var modifiers: NSEvent.ModifierFlags

    func matches(_ event: NSEvent) -> Bool {
        normalized(modifiers: event.modifierFlags) == normalized(modifiers: modifiers)
            && normalized(keyEquivalent: event.charactersIgnoringModifiers ?? "") == normalized(keyEquivalent: keyEquivalent)
    }

    private func normalized(modifiers: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        modifiers.intersection([.command, .control, .option, .shift])
    }

    private func normalized(keyEquivalent: String) -> String {
        keyEquivalent.lowercased()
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
            var merged = Self.defaultBindings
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
        bindings[command] ?? Self.defaultBindings[command]!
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
        let normalizedModifiers = modifiers.intersection([.command, .control, .option, .shift])
        let normalizedKey = keyEquivalent.lowercased()
        for (command, binding) in bindings {
            let bm = binding.modifiers.intersection([.command, .control, .option, .shift])
            if bm == normalizedModifiers && binding.keyEquivalent.lowercased() == normalizedKey {
                return command
            }
        }
        return nil
    }

    /// Revert every command back to its factory default. Clears the
    /// persisted override dictionary.
    func resetAllToDefaults() {
        bindings = Self.defaultBindings
        AppPreferences.shared.shortcutOverrides = [:]
        onChange?()
    }

    func defaultBinding(for command: ShortcutCommand) -> ShortcutBinding {
        Self.defaultBindings[command]!
    }

    private func persistOverrides() {
        var overrides: [String: ShortcutBindingRecord] = [:]
        for (command, binding) in bindings {
            let defaultBinding = Self.defaultBindings[command]!
            if binding.keyEquivalent == defaultBinding.keyEquivalent
                && binding.modifiers == defaultBinding.modifiers {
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
        let item = NSMenuItem(
            title: command.title,
            action: action,
            keyEquivalent: binding.keyEquivalent
        )
        item.target = target
        item.keyEquivalentModifierMask = binding.modifiers
        item.representedObject = command.rawValue
        return item
    }

    func command(for event: NSEvent) -> ShortcutCommand? {
        guard event.type == .keyDown else { return nil }
        return bindings.first(where: { $0.value.matches(event) })?.key
    }

    private static let defaultBindings: [ShortcutCommand: ShortcutBinding] = [
        .newWorkspace: ShortcutBinding(keyEquivalent: "n", modifiers: [.command]),
        .newEntryAfterActive: ShortcutBinding(keyEquivalent: "t", modifiers: [.command]),
        .newEntryAtEnd: ShortcutBinding(keyEquivalent: "t", modifiers: [.command, .shift]),
        .closeActiveWorkspace: ShortcutBinding(keyEquivalent: "w", modifiers: [.command, .shift]),
        .closeActiveEntry: ShortcutBinding(keyEquivalent: "w", modifiers: [.command]),
        .activateNextWorkspace: ShortcutBinding(
            keyEquivalent: String(NSEvent.SpecialKey.rightArrow.unicodeScalar),
            modifiers: [.command, .option]
        ),
        .activatePreviousWorkspace: ShortcutBinding(
            keyEquivalent: String(NSEvent.SpecialKey.leftArrow.unicodeScalar),
            modifiers: [.command, .option]
        ),
        .activateWorkspace1: ShortcutBinding(keyEquivalent: "1", modifiers: [.command]),
        .activateWorkspace2: ShortcutBinding(keyEquivalent: "2", modifiers: [.command]),
        .activateWorkspace3: ShortcutBinding(keyEquivalent: "3", modifiers: [.command]),
        .activateWorkspace4: ShortcutBinding(keyEquivalent: "4", modifiers: [.command]),
        .activateWorkspace5: ShortcutBinding(keyEquivalent: "5", modifiers: [.command]),
        .activateWorkspace6: ShortcutBinding(keyEquivalent: "6", modifiers: [.command]),
        .activateWorkspace7: ShortcutBinding(keyEquivalent: "7", modifiers: [.command]),
        .activateWorkspace8: ShortcutBinding(keyEquivalent: "8", modifiers: [.command]),
        .activateWorkspace9: ShortcutBinding(keyEquivalent: "9", modifiers: [.command]),
        .focusNextEntry: ShortcutBinding(keyEquivalent: "\t", modifiers: [.control]),
        .focusPreviousEntry: ShortcutBinding(keyEquivalent: "\t", modifiers: [.control, .shift]),
        .moveActiveEntryRight: ShortcutBinding(
            keyEquivalent: String(NSEvent.SpecialKey.rightArrow.unicodeScalar),
            modifiers: [.command, .control]
        ),
        .moveActiveEntryLeft: ShortcutBinding(
            keyEquivalent: String(NSEvent.SpecialKey.leftArrow.unicodeScalar),
            modifiers: [.command, .control]
        ),
        .splitPaneVertical: ShortcutBinding(keyEquivalent: "d", modifiers: [.command]),
        .splitPaneHorizontal: ShortcutBinding(keyEquivalent: "d", modifiers: [.command, .shift]),
        .closeActivePane: ShortcutBinding(keyEquivalent: "w", modifiers: [.command, .control]),
        .focusNextPane: ShortcutBinding(keyEquivalent: "\t", modifiers: [.option]),
        .focusPreviousPane: ShortcutBinding(keyEquivalent: "\t", modifiers: [.option, .shift]),
        .openWebViewEntry: ShortcutBinding(keyEquivalent: "l", modifiers: [.command, .shift]),
        .openImageEntry: ShortcutBinding(keyEquivalent: "i", modifiers: [.command, .shift]),
        .openFileListEntry: ShortcutBinding(keyEquivalent: "f", modifiers: [.command, .shift]),
        .openGitDiffEntry: ShortcutBinding(keyEquivalent: "g", modifiers: [.command, .shift]),
        .openCodingAgentEntry: ShortcutBinding(keyEquivalent: "", modifiers: []),
        .toggleQuickTerminal: ShortcutBinding(keyEquivalent: "`", modifiers: [.command]),
        .toggleCommandPalette: ShortcutBinding(keyEquivalent: "k", modifiers: [.command]),
        .toggleWorkspaceSearch: ShortcutBinding(keyEquivalent: "f", modifiers: [.command]),
        .composeTerminalCommand: ShortcutBinding(keyEquivalent: "j", modifiers: [.command]),
        .toggleMinimap: ShortcutBinding(keyEquivalent: ".", modifiers: [.command]),
        .toggleWorkspaceMinimap: ShortcutBinding(keyEquivalent: ".", modifiers: [.command, .shift]),
        .toggleMaximizeActiveEntry: ShortcutBinding(keyEquivalent: " ", modifiers: [.control]),
        .openAgentControlCenter: ShortcutBinding(keyEquivalent: "a", modifiers: [.command, .shift]),
        .openClipboardRing: ShortcutBinding(keyEquivalent: "v", modifiers: [.command, .shift]),
        .markScrollbackPosition: ShortcutBinding(keyEquivalent: "b", modifiers: [.command, .control]),
        .nextScrollbackBookmark: ShortcutBinding(keyEquivalent: "]", modifiers: [.command, .option]),
        .previousScrollbackBookmark: ShortcutBinding(keyEquivalent: "[", modifiers: [.command, .option]),
        .resetState: ShortcutBinding(keyEquivalent: "", modifiers: []),
        .openRecentFolders: ShortcutBinding(keyEquivalent: "r", modifiers: [.command]),
        .openSettings: ShortcutBinding(keyEquivalent: ",", modifiers: [.command]),
    ]
}
