import Foundation

/// Parser adapted from Tornike Gomareli's MIT-licensed `gitdiff` package,
/// extended to keep raw patch lines for partial git operations.
public enum DiffParser {
    public static func parse(_ diffText: String) -> [DiffFile] {
        let lines = diffText.components(separatedBy: .newlines)
        var files: [DiffFile] = []
        var currentFileLines: [String] = []

        for line in lines {
            if line.hasPrefix("diff --git") {
                if !currentFileLines.isEmpty {
                    if let file = parseFile(currentFileLines) {
                        files.append(file)
                    }
                    currentFileLines = []
                }
                currentFileLines.append(line)
            } else if !currentFileLines.isEmpty {
                currentFileLines.append(line)
            }
        }

        if !currentFileLines.isEmpty, let file = parseFile(currentFileLines) {
            files.append(file)
        }

        return files
    }

    private static func parseFile(_ lines: [String]) -> DiffFile? {
        guard !lines.isEmpty else { return nil }

        var oldPath = ""
        var newPath = ""
        var hunks: [DiffHunk] = []
        var isBinary = false
        var isRenamed = false
        var headerEnd = lines.count
        var i = 0

        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("diff --git") {
                let paths = extractPaths(from: line)
                oldPath = paths.old
                newPath = paths.new
            } else if line.hasPrefix("rename from ") {
                isRenamed = true
                oldPath = String(line.dropFirst("rename from ".count))
            } else if line.hasPrefix("rename to ") {
                newPath = String(line.dropFirst("rename to ".count))
            } else if line.hasPrefix("--- ") {
                oldPath = normalizedPath(from: String(line.dropFirst(4)))
            } else if line.hasPrefix("+++ ") {
                newPath = normalizedPath(from: String(line.dropFirst(4)))
            } else if line.contains("Binary files") {
                isBinary = true
                headerEnd = min(lines.count, i + 1)
                break
            } else if line.hasPrefix("@@") {
                headerEnd = i
                break
            }
            i += 1
        }

        while i < lines.count {
            if lines[i].hasPrefix("@@") {
                let rest = Array(lines[i..<lines.count])
                if let hunk = parseHunk(rest) {
                    hunks.append(hunk)
                    i += hunk.rawLines.count
                } else {
                    i += 1
                }
            } else {
                i += 1
            }
        }

        return DiffFile(
            oldPath: oldPath,
            newPath: newPath,
            hunks: hunks,
            isBinary: isBinary,
            isRenamed: isRenamed,
            patchHeaderLines: Array(lines.prefix(headerEnd))
        )
    }

    private static func parseHunk(_ lines: [String]) -> DiffHunk? {
        guard let header = lines.first, header.hasPrefix("@@") else { return nil }
        let hunkInfo = parseHunkHeader(header)
        var hunkLines: [DiffLine] = []
        var rawLines = [header]
        var oldLineNum = hunkInfo.oldStart
        var newLineNum = hunkInfo.newStart
        var precedingOld = hunkInfo.oldStart - 1
        var precedingNew = hunkInfo.newStart - 1

        for index in 1..<lines.count {
            let line = lines[index]
            if line.hasPrefix("@@") || line.hasPrefix("diff --git") {
                break
            }
            rawLines.append(line)

            if line == "\\ No newline at end of file" {
                continue
            }

            let firstChar = line.first ?? " "
            let content = line.isEmpty ? "" : String(line.dropFirst())
            let rowIndex = hunkLines.count

            switch firstChar {
            case "+":
                hunkLines.append(DiffLine(
                    type: .added,
                    content: content,
                    oldLineNumber: nil,
                    newLineNumber: newLineNum,
                    raw: line,
                    indexInHunk: rowIndex,
                    precedingOldLineNumber: precedingOld,
                    precedingNewLineNumber: precedingNew
                ))
                newLineNum += 1
            case "-":
                hunkLines.append(DiffLine(
                    type: .removed,
                    content: content,
                    oldLineNumber: oldLineNum,
                    newLineNumber: nil,
                    raw: line,
                    indexInHunk: rowIndex,
                    precedingOldLineNumber: precedingOld,
                    precedingNewLineNumber: precedingNew
                ))
                oldLineNum += 1
            default:
                let normalized = line.hasPrefix(" ") ? String(line.dropFirst()) : line
                hunkLines.append(DiffLine(
                    type: .context,
                    content: normalized,
                    oldLineNumber: oldLineNum,
                    newLineNumber: newLineNum,
                    raw: line,
                    indexInHunk: rowIndex,
                    precedingOldLineNumber: precedingOld,
                    precedingNewLineNumber: precedingNew
                ))
                precedingOld = oldLineNum
                precedingNew = newLineNum
                oldLineNum += 1
                newLineNum += 1
            }
        }

        return DiffHunk(
            oldStart: hunkInfo.oldStart,
            oldCount: hunkInfo.oldCount,
            newStart: hunkInfo.newStart,
            newCount: hunkInfo.newCount,
            header: header,
            lines: hunkLines,
            rawLines: rawLines
        )
    }

    private static func parseHunkHeader(_ header: String) -> (oldStart: Int, oldCount: Int, newStart: Int, newCount: Int) {
        let pattern = #"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)),
              let oldStartRange = Range(match.range(at: 1), in: header),
              let newStartRange = Range(match.range(at: 3), in: header) else {
            return (1, 0, 1, 0)
        }

        let oldStart = Int(header[oldStartRange]) ?? 1
        let oldCount = value(at: 2, in: header, match: match) ?? 1
        let newStart = Int(header[newStartRange]) ?? 1
        let newCount = value(at: 4, in: header, match: match) ?? 1
        return (oldStart, oldCount, newStart, newCount)
    }

    private static func value(at index: Int, in string: String, match: NSTextCheckingResult) -> Int? {
        guard match.range(at: index).location != NSNotFound,
              let range = Range(match.range(at: index), in: string) else {
            return nil
        }
        return Int(string[range])
    }

    private static func extractPaths(from diffLine: String) -> (old: String, new: String) {
        let parts = diffLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 4 else { return ("", "") }
        return (normalizedPath(from: String(parts[2])), normalizedPath(from: String(parts[3])))
    }

    private static func normalizedPath(from path: String) -> String {
        if path == "/dev/null" { return path }
        if path.hasPrefix("a/") || path.hasPrefix("b/") {
            return String(path.dropFirst(2))
        }
        return path
    }
}
