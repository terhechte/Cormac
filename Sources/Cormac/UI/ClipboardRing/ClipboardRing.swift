import Foundation

/// A single previously-copied snippet held in the clipboard ring. The
/// ring records every Cormac-originated copy (explicit ⌘C in a surface
/// view + every shell-side OSC-52 / programmatic clipboard write that
/// goes through Ghostty's `write_clipboard_cb`). Entries that match the
/// most-recent text exactly are coalesced.
struct ClipboardRingEntry: Identifiable, Sendable {
    let id: UUID
    let text: String
    let capturedAt: Date

    /// Single-line preview, sanitized for AppKit display. Used in the
    /// modal's row layout so multi-line clipboard entries don't blow up
    /// the row height.
    var previewLine: String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return String.sanitizedForAppKit(firstLine.trimmingCharacters(in: .whitespaces), maxScalars: 200)
    }

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
final class ClipboardRing {
    static let shared = ClipboardRing()

    /// Maximum entries we keep around. ~30 is plenty for a "did I copy
    /// that earlier?" lookup; older entries fall off the back.
    static let capacity = 30

    /// Shortest text we bother recording. One-character copies are
    /// usually accidents from a triple-click off by one.
    private static let minimumLength = 2

    nonisolated static let didChange = Notification.Name("Cormac.ClipboardRing.didChange")

    private var entries: [ClipboardRingEntry] = []

    private init() {}

    func snapshot() -> [ClipboardRingEntry] {
        entries
    }

    /// Append a new entry to the ring, oldest-first → newest-last. Caller
    /// only needs to provide the text; trimming, dedup, and capacity are
    /// handled here. Safe to call from any clipboard-write site.
    func record(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minimumLength else { return }
        if let last = entries.last, last.trimmedText == trimmed {
            return
        }
        let entry = ClipboardRingEntry(
            id: UUID(),
            text: text,
            capturedAt: Date()
        )
        entries.append(entry)
        if entries.count > Self.capacity {
            entries.removeFirst(entries.count - Self.capacity)
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

}

/// Record from a non-main context — used by the Ghostty C clipboard
/// callback, which is `nonisolated`. Hops to the main actor before
/// touching the ring's state. Free function (rather than a method on
/// `ClipboardRing`) so callers don't have to reach through the
/// MainActor-isolated `shared` getter from a nonisolated context.
func clipboardRingRecordFromAnyContext(_ text: String) {
    Task { @MainActor in
        ClipboardRing.shared.record(text)
    }
}
