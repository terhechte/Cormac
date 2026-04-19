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

    func snapshot() -> [Command] {
        var commands: [Command] = []

        for shortcut in ShortcutCommand.allCases {
            let binding = shortcutManager.binding(for: shortcut)
            let section: Command.Section = isOpenAction(shortcut) ? .open : .action
            commands.append(
                Command(
                    id: shortcut.rawValue,
                    title: shortcut.title,
                    subtitle: nil,
                    section: section,
                    keybindHint: Self.formatKeybind(binding),
                    handler: { [dispatch] in
                        dispatch(shortcut)
                    }
                )
            )
        }

        if let workspace = controller?.workspace {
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

        return commands
    }

    func search(_ query: String) -> [Command] {
        let all = snapshot()
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return all }

        var scored: [(Command, Int)] = []
        scored.reserveCapacity(all.count)
        for command in all {
            guard let score = FuzzyMatcher.score(query: trimmed, target: command.title) else { continue }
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
        case .openWebViewEntry, .openImageEntry, .openFileListEntry:
            return true
        default:
            return false
        }
    }

    static func formatKeybind(_ binding: ShortcutBinding) -> String {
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
            default: result += key.uppercased()
            }
        }
        return result
    }
}
