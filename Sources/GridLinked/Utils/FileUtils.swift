import Foundation

enum FileUtils {
    /// Expand a `~`-prefixed path to the user's home dir.
    static func expand(_ path: String) -> URL {
        let ns = NSString(string: path)
        return URL(fileURLWithPath: ns.expandingTildeInPath)
    }

    static var home: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    /// Return true if the file at `path` was modified at or after `since` (or
    /// if `since` is nil). Mirrors the 1-second slack Rust uses to tolerate
    /// filesystem timestamp rounding.
    static func fileModified(_ path: URL, since: Date?) -> Bool {
        guard let since else { return true }
        let threshold = since.addingTimeInterval(-1)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path.path),
              let mod = attrs[.modificationDate] as? Date
        else { return true }
        return mod >= threshold
    }

    /// Recursively collect regular files under `root` whose predicate returns
    /// true. Paths are returned in deterministic sorted order so scans produce
    /// stable output across runs and filesystems.
    static func findFiles(under root: URL, matching predicate: (URL) -> Bool) -> [URL] {
        var results: [URL] = []
        guard let en = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return results }
        for case let fileURL as URL in en {
            let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard vals?.isRegularFile == true else { continue }
            if predicate(fileURL) { results.append(fileURL) }
        }
        results.sort { $0.path < $1.path }
        return results
    }

    /// Read a file as UTF-8 lines with a streaming parser. Invalid UTF-8 lines
    /// are silently skipped (matching `BufRead::lines` behaviour in the Rust
    /// version).
    static func readLines(_ url: URL, _ visit: (String) -> Void) throws {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        // Fast path for UTF-8-clean files.
        if let str = String(data: data, encoding: .utf8) {
            for line in str.split(separator: "\n", omittingEmptySubsequences: false) {
                // Strip a trailing \r from Windows line endings.
                var s = String(line)
                if s.hasSuffix("\r") { s.removeLast() }
                visit(s)
            }
            return
        }
        // Fallback: split on newline bytes, decode each chunk individually so a
        // single corrupt line doesn't poison the whole file.
        var start = 0
        data.withUnsafeBytes { raw in
            let buf = raw.bindMemory(to: UInt8.self)
            for i in 0..<buf.count {
                if buf[i] == 0x0A {
                    let slice = Data(buf[start..<i])
                    if let s = String(data: slice, encoding: .utf8) {
                        var line = s
                        if line.hasSuffix("\r") { line.removeLast() }
                        visit(line)
                    }
                    start = i + 1
                }
            }
            if start < buf.count {
                let slice = Data(buf[start..<buf.count])
                if let s = String(data: slice, encoding: .utf8) { visit(s) }
            }
        }
    }

    /// Read at most `limit` lines from the head of a file. Stops as soon as
    /// enough lines are found, which lets connectors peek at metadata
    /// (e.g. Codex's `session_meta` first-line trick) without mapping the
    /// entire transcript.
    static func readFirstLines(_ url: URL, limit: Int) throws -> [String] {
        guard limit > 0 else { return [] }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var buffer = Data()
        var lines: [String] = []
        lines.reserveCapacity(limit)

        // Read in ~16KB chunks until we've accumulated `limit` newline-delimited
        // lines or hit EOF. This is much cheaper than mapping the whole file
        // when the caller only needs the first handful of lines.
        let chunkSize = 16 * 1024
        while lines.count < limit {
            let chunk = handle.readData(ofLength: chunkSize)
            if chunk.isEmpty {
                if !buffer.isEmpty, let tail = String(data: buffer, encoding: .utf8) {
                    var s = tail
                    if s.hasSuffix("\r") { s.removeLast() }
                    lines.append(s)
                }
                break
            }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let slice = buffer.subdata(in: buffer.startIndex..<newline)
                if let s = String(data: slice, encoding: .utf8) {
                    var line = s
                    if line.hasSuffix("\r") { line.removeLast() }
                    lines.append(line)
                }
                buffer.removeSubrange(buffer.startIndex...newline)
                if lines.count >= limit { break }
            }
        }
        return lines
    }

    static func fileSize(_ url: URL) -> UInt64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber
        else { return nil }
        return size.uint64Value
    }

    static func isFile(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return exists && !isDir.boolValue
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
