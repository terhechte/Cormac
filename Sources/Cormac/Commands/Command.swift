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
    /// `target`, otherwise nil. Higher scores match better.
    ///
    /// Scoring rewards:
    /// - base 1 per matching character
    /// - +5 when the matching character sits on a word boundary (start
    ///   of string, after space/underscore/dash/slash)
    /// - +consecutive-run bonus so contiguous matches beat scattered ones
    /// - +10 when every query character landed without a gap (contiguous
    ///   substring match, e.g. "new" → "New ..."), breaking the tie where
    ///   "New Workspace" should outrank "Next Workspace" for query "new"
    /// - -1 per skipped target character between matches, so scattered
    ///   subsequences lose to tight ones
    /// - target-length penalty so shorter hits win when scores are tied
    static func score(query: String, target: String) -> Int? {
        guard !query.isEmpty else { return 0 }

        let q = Array(query.lowercased())
        let t = Array(target.lowercased())
        var qi = 0
        var score = 0
        var consecutive = 0
        var prevWasBoundary = true
        var lastMatchIndex: Int? = nil

        for ti in 0..<t.count {
            if qi >= q.count { break }
            let ch = t[ti]
            if q[qi] == ch {
                score += 1
                if prevWasBoundary { score += 5 }
                score += consecutive
                if let last = lastMatchIndex {
                    let gap = ti - last - 1
                    score -= gap
                }
                consecutive += 1
                lastMatchIndex = ti
                qi += 1
            } else {
                consecutive = 0
            }
            prevWasBoundary = (ch == " " || ch == "_" || ch == "-" || ch == "/")
        }

        guard qi == q.count else { return nil }
        // Bonus when every query character was contiguous in the target —
        // a true prefix / substring match beats a scattered subsequence.
        if consecutive == q.count { score += 10 }
        // Prefer shorter targets.
        score -= max(0, t.count - q.count) / 4
        return score
    }
}
