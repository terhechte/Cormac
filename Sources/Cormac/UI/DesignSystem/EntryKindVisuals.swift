import AppKit

/// Maps `EntryKind` to its visual identity: accent role + SF Symbol. Keeps
/// the entry-kind language consistent across tab bar, cards, minimap, palette,
/// and search results.
enum EntryKindVisuals {
    static func role(for kind: EntryKind) -> Theme.AccentRole {
        switch kind {
        case .terminal: return .terminal
        case .webView: return .web
        case .image: return .image
        case .fileList: return .fileList
        }
    }

    static func symbol(for kind: EntryKind) -> String {
        switch kind {
        case .terminal: return "terminal"
        case .webView: return "globe"
        case .image: return "photo"
        case .fileList: return "folder"
        }
    }

    static func label(for kind: EntryKind) -> String {
        switch kind {
        case .terminal: return "Terminal"
        case .webView: return "Web"
        case .image: return "Image"
        case .fileList: return "Files"
        }
    }

    static func color(for kind: EntryKind) -> NSColor {
        Theme.accent(role(for: kind))
    }
}
