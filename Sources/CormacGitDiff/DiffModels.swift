import Foundation

public struct DiffFile: Identifiable, Sendable, Equatable {
    public let id: String
    public let oldPath: String
    public let newPath: String
    public let hunks: [DiffHunk]
    public let isBinary: Bool
    public let isRenamed: Bool
    public let patchHeaderLines: [String]

    public init(
        oldPath: String,
        newPath: String,
        hunks: [DiffHunk],
        isBinary: Bool,
        isRenamed: Bool,
        patchHeaderLines: [String]
    ) {
        self.oldPath = oldPath
        self.newPath = newPath
        self.hunks = hunks
        self.isBinary = isBinary
        self.isRenamed = isRenamed
        self.patchHeaderLines = patchHeaderLines
        self.id = newPath.isEmpty ? oldPath : newPath
    }

    public var displayName: String {
        if isRenamed {
            return "\(oldPath) -> \(newPath)"
        }
        return newPath.isEmpty ? oldPath : newPath
    }

    public var pathForGit: String {
        if newPath == "/dev/null" { return oldPath }
        return newPath.isEmpty ? oldPath : newPath
    }
}

public struct DiffHunk: Identifiable, Sendable, Equatable {
    public let id: String
    public let oldStart: Int
    public let oldCount: Int
    public let newStart: Int
    public let newCount: Int
    public let header: String
    public let lines: [DiffLine]
    public let rawLines: [String]

    public init(
        oldStart: Int,
        oldCount: Int,
        newStart: Int,
        newCount: Int,
        header: String,
        lines: [DiffLine],
        rawLines: [String]
    ) {
        self.oldStart = oldStart
        self.oldCount = oldCount
        self.newStart = newStart
        self.newCount = newCount
        self.header = header
        self.lines = lines
        self.rawLines = rawLines
        self.id = "\(oldStart):\(oldCount):\(newStart):\(newCount):\(header)"
    }
}

public struct DiffLine: Identifiable, Sendable, Equatable {
    public enum LineType: Sendable, Equatable {
        case added
        case removed
        case context
    }

    public let id: String
    public let type: LineType
    public let content: String
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let raw: String
    public let indexInHunk: Int
    public let precedingOldLineNumber: Int
    public let precedingNewLineNumber: Int

    public init(
        type: LineType,
        content: String,
        oldLineNumber: Int?,
        newLineNumber: Int?,
        raw: String,
        indexInHunk: Int,
        precedingOldLineNumber: Int,
        precedingNewLineNumber: Int
    ) {
        self.type = type
        self.content = content
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.raw = raw
        self.indexInHunk = indexInHunk
        self.precedingOldLineNumber = precedingOldLineNumber
        self.precedingNewLineNumber = precedingNewLineNumber
        self.id = "\(indexInHunk):\(oldLineNumber.map(String.init) ?? "-"):\(newLineNumber.map(String.init) ?? "-"):\(raw)"
    }

    public var isChange: Bool {
        type == .added || type == .removed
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
