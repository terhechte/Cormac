import Foundation

struct Command {
    enum Section: Int, CaseIterable {
        case action
        case navigate
        case open
        case recent

        var title: String {
            switch self {
            case .action: return "Actions"
            case .navigate: return "Go to Entry"
            case .open: return "Open"
            case .recent: return "Recent Folders"
            }
        }
    }

    let id: String
    let title: String
    let subtitle: String?
    let section: Section
    let keybindHint: String?
    let handler: @MainActor () -> Void
}

enum FuzzyMatcher {
    /// Returns a score when `query` is a case-insensitive subsequence of
    /// `target`, otherwise nil. Higher scores match better. Word-boundary
    /// matches (after space/underscore/dash, or the first character) and
    /// consecutive-character runs are boosted.
    static func score(query: String, target: String) -> Int? {
        guard !query.isEmpty else { return 0 }

        let q = Array(query.lowercased())
        let t = Array(target.lowercased())
        var qi = 0
        var score = 0
        var consecutive = 0
        var prevWasBoundary = true

        for ti in 0..<t.count {
            if qi >= q.count { break }
            let ch = t[ti]
            if q[qi] == ch {
                score += 1
                if prevWasBoundary { score += 5 }
                score += consecutive
                consecutive += 1
                qi += 1
            } else {
                consecutive = 0
            }
            prevWasBoundary = (ch == " " || ch == "_" || ch == "-" || ch == "/")
        }

        guard qi == q.count else { return nil }
        // Prefer shorter targets.
        score -= max(0, t.count - q.count) / 4
        return score
    }
}
