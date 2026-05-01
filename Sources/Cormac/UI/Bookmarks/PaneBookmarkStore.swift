import Foundation

/// Snapshot of a pane's scrollback at the moment the user pressed the
/// "mark this position" shortcut. Bookmarks are transient — they live for
/// the lifetime of the process, never persisted to disk. The captured
/// `text` is a trimmed slice of the surface's full screen + scrollback so
/// the user can peek at past output without scrolling the live terminal.
struct PaneBookmark: Identifiable, Sendable {
    let id: UUID
    let label: String
    let capturedAt: Date
    let text: String
}

@MainActor
final class PaneBookmarkStore {
    static let shared = PaneBookmarkStore()

    /// How many lines of scrollback we retain per bookmark. Big enough to
    /// catch a typical command's full output, small enough that the HUD
    /// doesn't try to render an entire compile log.
    static let capturedLineCount = 80
    /// Cap per-pane bookmark count so a long-running pane can't grow
    /// unbounded. Oldest entries roll off.
    static let perPaneLimit = 40

    private var bookmarksByPane: [PaneID: [PaneBookmark]] = [:]
    /// Cursor index into `bookmarksByPane[paneID]` used by step-prev/next.
    /// `nil` means the cursor will land on the most recent bookmark on
    /// the next step call.
    private var cursorByPane: [PaneID: Int] = [:]

    private init() {}

    func bookmarks(for paneID: PaneID) -> [PaneBookmark] {
        bookmarksByPane[paneID] ?? []
    }

    @discardableResult
    func record(paneID: PaneID, fullText: String) -> PaneBookmark {
        let trimmed = Self.trimToTail(fullText, lines: Self.capturedLineCount)
        let bookmark = PaneBookmark(
            id: UUID(),
            label: Self.deriveLabel(from: trimmed),
            capturedAt: Date(),
            text: trimmed
        )
        var list = bookmarksByPane[paneID] ?? []
        list.append(bookmark)
        if list.count > Self.perPaneLimit {
            list.removeFirst(list.count - Self.perPaneLimit)
        }
        bookmarksByPane[paneID] = list
        cursorByPane[paneID] = list.count - 1
        return bookmark
    }

    /// Step the cursor by `delta` (-1 for previous, +1 for next) and
    /// return the bookmark the cursor now points at. Returns nil when the
    /// pane has no bookmarks. Wraps at both ends.
    func step(paneID: PaneID, by delta: Int) -> (bookmark: PaneBookmark, index: Int, total: Int)? {
        let list = bookmarksByPane[paneID] ?? []
        guard !list.isEmpty else { return nil }
        let current = cursorByPane[paneID] ?? list.count - 1
        let next = ((current + delta) % list.count + list.count) % list.count
        cursorByPane[paneID] = next
        return (list[next], next, list.count)
    }

    /// Drop bookmarks for a pane that's about to disappear so we don't
    /// hold onto memory for closed panes.
    func clear(paneID: PaneID) {
        bookmarksByPane.removeValue(forKey: paneID)
        cursorByPane.removeValue(forKey: paneID)
    }

    private static func trimToTail(_ text: String, lines: Int) -> String {
        // Walk backwards counting newlines so we keep the *most recent*
        // `lines` lines — which is what scrollback users expect.
        var count = 0
        var index = text.endIndex
        while index > text.startIndex, count < lines {
            let prior = text.index(before: index)
            if text[prior] == "\n" {
                count += 1
                if count == lines {
                    index = prior
                    break
                }
            }
            index = prior
        }
        let slice = String(text[index...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return String.sanitizedForAppKit(slice, maxScalars: 8_000)
    }

    private static func deriveLabel(from text: String) -> String {
        // Use the last non-empty line as the label — that's typically the
        // prompt or final output of the captured slice.
        let lines = text.split(whereSeparator: \.isNewline)
        let candidate = lines.reversed().first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        let raw = candidate.map(String.init) ?? "Bookmark"
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return String.sanitizedForAppKit(trimmed, maxScalars: 80)
    }
}
