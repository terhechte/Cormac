import Foundation
import VikerKit

public enum DiffChangeKind: Sendable, Equatable {
    case added
    case modified
    case deleted
    case renamed
    case copied
    case typechange
    case untracked
    case conflicted
    case unknown

    public var displayName: String {
        switch self {
        case .added: return "Added"
        case .modified: return "Modified"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .copied: return "Copied"
        case .typechange: return "Type"
        case .untracked: return "Untracked"
        case .conflicted: return "Conflict"
        case .unknown: return "Changed"
        }
    }
}

public struct DiffFile: Identifiable, Sendable, Equatable {
    public let id: String
    public let sourceID: String
    public let oldPath: String
    public let newPath: String
    public let change: DiffChangeKind
    public let hunks: [DiffHunk]
    public let isBinary: Bool
    public let isRenamed: Bool
    public let patchHeaderLines: [String]

    public init(
        sourceID: String? = nil,
        oldPath: String,
        newPath: String,
        change: DiffChangeKind = .modified,
        hunks: [DiffHunk],
        isBinary: Bool,
        isRenamed: Bool,
        patchHeaderLines: [String]
    ) {
        self.oldPath = oldPath
        self.newPath = newPath
        self.change = change
        self.hunks = hunks
        self.isBinary = isBinary
        self.isRenamed = isRenamed
        self.patchHeaderLines = patchHeaderLines
        self.sourceID = sourceID ?? (newPath.isEmpty ? oldPath : newPath)
        self.id = self.sourceID
    }

    public var displayName: String {
        if isRenamed {
            return "\(oldPath) -> \(newPath)"
        }
        if newPath == "/dev/null" {
            return oldPath
        }
        return newPath.isEmpty ? oldPath : newPath
    }

    public var pathForGit: String {
        if newPath == "/dev/null" { return oldPath }
        return newPath.isEmpty ? oldPath : newPath
    }

    public var addedLineCount: Int {
        hunks.reduce(0) { total, hunk in
            total + hunk.lines.filter { $0.type == .added }.count
        }
    }

    public var removedLineCount: Int {
        hunks.reduce(0) { total, hunk in
            total + hunk.lines.filter { $0.type == .removed }.count
        }
    }
}

public struct DiffHunk: Identifiable, Sendable, Equatable {
    public let id: String
    public let sourceID: String
    public let oldStart: Int
    public let oldCount: Int
    public let newStart: Int
    public let newCount: Int
    public let header: String
    public let lines: [DiffLine]
    public let rawLines: [String]
    public let rawPatch: String

    public init(
        sourceID: String? = nil,
        oldStart: Int,
        oldCount: Int,
        newStart: Int,
        newCount: Int,
        header: String,
        lines: [DiffLine],
        rawLines: [String],
        rawPatch: String = ""
    ) {
        self.sourceID = sourceID ?? "\(oldStart):\(oldCount):\(newStart):\(newCount):\(header)"
        self.oldStart = oldStart
        self.oldCount = oldCount
        self.newStart = newStart
        self.newCount = newCount
        self.header = header
        self.lines = lines
        self.rawLines = rawLines
        self.rawPatch = rawPatch
        self.id = self.sourceID
    }
}

public struct DiffLine: Identifiable, Sendable, Equatable {
    public enum LineType: Sendable, Equatable {
        case added
        case removed
        case context
        case other
    }

    public let id: String
    public let sourceID: String
    public let type: LineType
    public let prefix: String
    public let content: String
    public let rawContent: String
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let raw: String
    public let indexInHunk: Int
    public let precedingOldLineNumber: Int
    public let precedingNewLineNumber: Int
    public let highlights: [VikerGitPatchHighlight]

    public init(
        sourceID: String? = nil,
        type: LineType,
        prefix: String? = nil,
        content: String,
        rawContent: String? = nil,
        oldLineNumber: Int?,
        newLineNumber: Int?,
        raw: String,
        indexInHunk: Int,
        precedingOldLineNumber: Int,
        precedingNewLineNumber: Int,
        highlights: [VikerGitPatchHighlight] = []
    ) {
        self.type = type
        self.prefix = prefix ?? Self.defaultPrefix(for: type)
        self.content = content
        self.rawContent = rawContent ?? content
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.raw = raw
        self.indexInHunk = indexInHunk
        self.precedingOldLineNumber = precedingOldLineNumber
        self.precedingNewLineNumber = precedingNewLineNumber
        self.highlights = highlights
        self.sourceID = sourceID ?? "\(indexInHunk):\(oldLineNumber.map(String.init) ?? "-"):\(newLineNumber.map(String.init) ?? "-"):\(raw)"
        self.id = self.sourceID
    }

    public var isChange: Bool {
        type == .added || type == .removed
    }

    private static func defaultPrefix(for type: LineType) -> String {
        switch type {
        case .added: return "+"
        case .removed: return "-"
        case .context, .other: return " "
        }
    }
}

public struct DiffLocation: Hashable, Sendable {
    public let filePath: String
    public let hunkHeader: String
    public let oldLine: Int?
    public let newLine: Int?
    public let kind: String

    public init(filePath: String, hunkHeader: String, oldLine: Int?, newLine: Int?, kind: String) {
        self.filePath = filePath
        self.hunkHeader = hunkHeader
        self.oldLine = oldLine
        self.newLine = newLine
        self.kind = kind
    }

    public var displayString: String {
        let line: String
        if let newLine {
            line = "+\(newLine)"
        } else if let oldLine {
            line = "-\(oldLine)"
        } else {
            line = hunkHeader
        }
        return "\(filePath):\(line)"
    }
}

public extension DiffFile {
    static func files(from diff: VikerGitDiff) -> [DiffFile] {
        diff.files.map(DiffFile.init(viker:))
    }

    init(viker file: VikerGitFileDiff) {
        let change = DiffChangeKind(viker: file.change)
        let oldPath = file.oldPath ?? (change == .added || change == .untracked ? "/dev/null" : "")
        let newPath = file.newPath ?? (change == .deleted ? "/dev/null" : oldPath)
        self.init(
            sourceID: file.id,
            oldPath: oldPath,
            newPath: newPath,
            change: change,
            hunks: file.hunks.map(DiffHunk.init(viker:)),
            isBinary: file.binary,
            isRenamed: change == .renamed,
            patchHeaderLines: Self.patchHeaderLines(oldPath: oldPath, newPath: newPath)
        )
    }

    private static func patchHeaderLines(oldPath: String, newPath: String) -> [String] {
        let displayOld = oldPath == "/dev/null" || oldPath.isEmpty ? newPath : oldPath
        let displayNew = newPath == "/dev/null" || newPath.isEmpty ? oldPath : newPath
        let oldMarker = oldPath == "/dev/null" ? "/dev/null" : "a/\(displayOld)"
        let newMarker = newPath == "/dev/null" ? "/dev/null" : "b/\(displayNew)"
        return [
            "diff --git a/\(displayOld) b/\(displayNew)",
            "--- \(oldMarker)",
            "+++ \(newMarker)",
        ]
    }
}

public extension DiffHunk {
    init(viker hunk: VikerGitDiffHunk) {
        var lines: [DiffLine] = []
        var rawLines = [hunk.header]
        var precedingOld = Int.clampedFromUInt64(hunk.oldStart) - 1
        var precedingNew = Int.clampedFromUInt64(hunk.newStart) - 1

        for line in hunk.lines {
            let type = DiffLine.LineType(viker: line.kind)
            let prefix = line.prefix.isEmpty ? DiffLine.LineType.defaultPrefix(for: type) : line.prefix
            let oldLine = line.oldLine.map(Int.clampedFromUInt64)
            let newLine = line.newLine.map(Int.clampedFromUInt64)
            let raw = "\(prefix)\(line.content)"
            let diffLine = DiffLine(
                sourceID: line.id,
                type: type,
                prefix: prefix,
                content: line.content,
                rawContent: line.rawContent,
                oldLineNumber: oldLine,
                newLineNumber: newLine,
                raw: raw,
                indexInHunk: lines.count,
                precedingOldLineNumber: precedingOld,
                precedingNewLineNumber: precedingNew,
                highlights: line.highlights
            )
            lines.append(diffLine)
            rawLines.append(raw)

            if type == .context, let oldLine, let newLine {
                precedingOld = oldLine
                precedingNew = newLine
            }
        }

        self.init(
            sourceID: hunk.id,
            oldStart: Int.clampedFromUInt64(hunk.oldStart),
            oldCount: Int.clampedFromUInt64(hunk.oldLines),
            newStart: Int.clampedFromUInt64(hunk.newStart),
            newCount: Int.clampedFromUInt64(hunk.newLines),
            header: hunk.header,
            lines: lines,
            rawLines: rawLines,
            rawPatch: hunk.rawPatch
        )
    }
}

private extension DiffChangeKind {
    init(viker change: VikerGitChangeKind) {
        switch change {
        case .added: self = .added
        case .modified: self = .modified
        case .deleted: self = .deleted
        case .renamed: self = .renamed
        case .copied: self = .copied
        case .typechange: self = .typechange
        case .untracked: self = .untracked
        case .conflicted: self = .conflicted
        case .unknown: self = .unknown
        }
    }
}

private extension DiffLine.LineType {
    init(viker kind: VikerGitLineKind) {
        switch kind {
        case .addition: self = .added
        case .deletion: self = .removed
        case .context: self = .context
        case .other: self = .other
        }
    }

    static func defaultPrefix(for type: DiffLine.LineType) -> String {
        switch type {
        case .added: return "+"
        case .removed: return "-"
        case .context, .other: return " "
        }
    }
}

private extension Int {
    static func clampedFromUInt64(_ value: UInt64) -> Int {
        Int(Swift.min(value, UInt64(Int.max)))
    }
}
