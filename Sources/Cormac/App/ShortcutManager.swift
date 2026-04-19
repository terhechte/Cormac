import AppKit
import Foundation

enum ShortcutMenuSection {
    case file
    case navigate
}

enum ShortcutCommand: String, CaseIterable {
    case newEntryAfterActive
    case newEntryAtEnd
    case closeActiveEntry
    case focusNextEntry
    case focusPreviousEntry
    case moveActiveEntryRight
    case moveActiveEntryLeft

    var title: String {
        switch self {
        case .newEntryAfterActive:
            return "New Terminal"
        case .newEntryAtEnd:
            return "New Terminal at End"
        case .closeActiveEntry:
            return "Close Entry"
        case .focusNextEntry:
            return "Focus Next Entry"
        case .focusPreviousEntry:
            return "Focus Previous Entry"
        case .moveActiveEntryRight:
            return "Move Entry Right"
        case .moveActiveEntryLeft:
            return "Move Entry Left"
        }
    }

    var menuSection: ShortcutMenuSection {
        switch self {
        case .newEntryAfterActive, .newEntryAtEnd, .closeActiveEntry:
            return .file
        case .focusNextEntry, .focusPreviousEntry, .moveActiveEntryRight, .moveActiveEntryLeft:
            return .navigate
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

    init(bindings: [ShortcutCommand: ShortcutBinding] = defaultBindings) {
        self.bindings = bindings
    }

    func binding(for command: ShortcutCommand) -> ShortcutBinding {
        bindings[command] ?? Self.defaultBindings[command]!
    }

    func setBinding(_ binding: ShortcutBinding, for command: ShortcutCommand) {
        bindings[command] = binding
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
        .newEntryAfterActive: ShortcutBinding(keyEquivalent: "t", modifiers: [.command]),
        .newEntryAtEnd: ShortcutBinding(keyEquivalent: "t", modifiers: [.command, .shift]),
        .closeActiveEntry: ShortcutBinding(keyEquivalent: "w", modifiers: [.command]),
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
    ]
}
