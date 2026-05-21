import AppKit

/// Aggregates every command the palette can run: static actions from the
/// shortcut manager, plus context-dependent commands (go-to-entry) derived
/// from the active workspace.
@MainActor
final class CommandRouter {
    private let shortcutManager: ShortcutManager
    private let dispatch: (ShortcutCommand) -> Void
    private weak var controller: WorkspaceWindowController?

    init(
        shortcutManager: ShortcutManager,
        controller: WorkspaceWindowController?,
        dispatch: @escaping (ShortcutCommand) -> Void
    ) {
        self.shortcutManager = shortcutManager
        self.controller = controller
        self.dispatch = dispatch
    }

    func snapshot(restrictTo section: Command.Section? = nil) -> [Command] {
        var commands: [Command] = []

        if section == nil || section == .action || section == .open {
#if DEBUG
            if section == nil || section == .action {
                commands.append(
                    Command(
                        id: "debug.testNotification",
                        title: "Test Notification",
                        subtitle: "Debug",
                        section: .action,
                        keybindHint: nil,
                        handler: { [dispatch] in
                            dispatch(.testNotification)
                        }
                    )
                )
            }
#endif

            let workspaceCount = controller?.workspaceCount ?? 0
            for shortcut in ShortcutCommand.allCases {
#if DEBUG
                if shortcut == .testNotification {
                    continue
                }
#endif
                if let requiredIndex = shortcut.workspaceShortcutIndex,
                   requiredIndex >= workspaceCount {
                    continue
                }
                let sec: Command.Section = isOpenAction(shortcut) ? .open : .action
                if let section, section != sec { continue }
                let binding = shortcutManager.binding(for: shortcut)
                commands.append(
                    Command(
                        id: shortcut.rawValue,
                        title: shortcut.title,
                        subtitle: nil,
                        section: sec,
                        keybindHint: Self.formatKeybind(binding),
                        handler: { [dispatch] in
                            dispatch(shortcut)
                        }
                    )
                )
            }
        }

        if section == nil || section == .action,
           controller?.activeEntryID() != nil {
            for preset in Self.cardSizePresets {
                commands.append(
                    Command(
                        id: "card.size.\(preset.label)",
                        title: "Set Card Size to \(preset.label)",
                        subtitle: "Current card",
                        section: .action,
                        keybindHint: nil,
                        handler: { [weak controller] in
                            _ = controller?.setActiveEntryWidthMultiplier(preset.multiplier)
                        }
                    )
                )
            }
        }

        if section == nil || section == .navigate, let workspace = controller?.workspace {
            for (index, entry) in workspace.entries.enumerated() {
                let hint = index < 9 ? "⌃\(index + 1)" : nil
                let workspaceID = workspace.id
                let entryID = entry.id
                commands.append(
                    Command(
                        id: "goto.\(entry.id)",
                        title: "Go to \(entry.title)",
                        subtitle: "Entry \(index + 1)",
                        section: .navigate,
                        keybindHint: hint,
                        handler: { [weak controller] in
                            controller?.focusEntry(entryID, in: workspaceID)
                        }
                    )
                )
            }
        }

        if section == nil || section == .recent {
            for url in RecentFolders.shared.urls {
                let path = url.path
                let title = url.lastPathComponent.isEmpty ? path : url.lastPathComponent
                commands.append(
                    Command(
                        id: "recent.\(path)",
                        title: title,
                        subtitle: path,
                        section: .recent,
                        keybindHint: nil,
                        handler: { [weak controller] in
                            controller?.rootActiveWorkspace(at: url)
                        }
                    )
                )
            }
        }

        return commands
    }

    private static let cardSizePresets: [(label: String, multiplier: Double)] = [
        ("2x", 2),
        ("3x", 3),
        ("0.5x", 0.5),
        ("4x", 4),
    ]

    func search(_ query: String, restrictTo section: Command.Section? = nil) -> [Command] {
        let all = snapshot(restrictTo: section)
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return all }

        var scored: [(Command, Int)] = []
        scored.reserveCapacity(all.count)
        for command in all {
            // For recent folders, match on the full path so typing part of
            // the directory structure still narrows the list.
            let target = command.section == .recent
                ? "\(command.title) \(command.subtitle ?? "")"
                : command.title
            guard let score = FuzzyMatcher.score(query: trimmed, target: target) else { continue }
            scored.append((command, score))
        }
        scored.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.title < rhs.0.title
        }
        return scored.map(\.0)
    }

    private func isOpenAction(_ command: ShortcutCommand) -> Bool {
        switch command {
        case .openWebViewEntry, .openImageEntry, .openFileListEntry, .openGitDiffEntry, .openCodingAgentEntry:
            return true
        default:
            return false
        }
    }

    static func formatKeybind(_ binding: ShortcutBinding) -> String {
        let binding = binding.displayBinding
        var result = ""
        if binding.modifiers.contains(.control) { result += "⌃" }
        if binding.modifiers.contains(.option) { result += "⌥" }
        if binding.modifiers.contains(.shift) { result += "⇧" }
        if binding.modifiers.contains(.command) { result += "⌘" }

        let key = binding.keyEquivalent
        if let scalar = key.unicodeScalars.first {
            switch scalar {
            case NSEvent.SpecialKey.leftArrow.unicodeScalar: result += "←"
            case NSEvent.SpecialKey.rightArrow.unicodeScalar: result += "→"
            case NSEvent.SpecialKey.upArrow.unicodeScalar: result += "↑"
            case NSEvent.SpecialKey.downArrow.unicodeScalar: result += "↓"
            case "\t": result += "⇥"
            case "\r", "\n": result += "⏎"
            case " ": result += "Space"
            default: result += key.uppercased()
            }
        }
        return result
    }
}
