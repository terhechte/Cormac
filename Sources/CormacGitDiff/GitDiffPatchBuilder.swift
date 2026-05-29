import Foundation

public enum GitDiffPatchBuilder {
    public static func patch(for file: DiffFile, hunk: DiffHunk) -> String {
        normalizedPatch(lines: file.patchHeaderLines + hunk.rawLines)
    }

    public static func patch(for file: DiffFile, hunk: DiffHunk, line: DiffLine) -> String? {
        guard line.isChange else { return nil }
        let header: String
        switch line.type {
        case .added:
            guard let newLine = line.newLineNumber else { return nil }
            header = "@@ -\(line.precedingOldLineNumber),0 +\(newLine),1 @@"
        case .removed:
            guard let oldLine = line.oldLineNumber else { return nil }
            header = "@@ -\(oldLine),1 +\(line.precedingNewLineNumber),0 @@"
        case .context, .other:
            return nil
        }
        return normalizedPatch(lines: file.patchHeaderLines + [header, line.raw])
    }

    private static func normalizedPatch(lines: [String]) -> String {
        var patch = lines.joined(separator: "\n")
        if !patch.hasSuffix("\n") {
            patch.append("\n")
        }
        return patch
    }
}
