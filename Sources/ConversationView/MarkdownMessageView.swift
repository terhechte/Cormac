import Foundation
import MarkdownUI
import SwiftUI
#if canImport(AppKit)
    import AppKit
#endif

public enum MarkdownSafetyPolicy: Equatable, Sendable {
    case trusted
    case untrusted
}

enum MarkdownMessageSegment: Hashable {
    case markdown(String)
    case mermaid(String)
}

enum MarkdownMessageProcessor {
    private static let markdownImagePattern = #"!\[([^\]]*)\]\(([^)]+)\)"#
    private static let markdownLinkPattern = #"(?<!!)\[([^\]]+)\]\(([^)]+)\)"#
    private static let backtickTokenPattern = #"`([^`\n]+)`"#

    struct FileReference: Hashable, Sendable {
        let path: String
        let line: Int?
        let column: Int?
    }

    static func sanitize(_ input: String, policy: MarkdownSafetyPolicy) -> String {
        guard policy == .untrusted else { return input }
        return sanitizeOutsideCodeFences(input) { block in
            blockExternalLinks(in: blockExternalImages(in: block))
        }
    }

    static func parseSegments(_ input: String) -> [MarkdownMessageSegment] {
        let lines = input.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var segments: [MarkdownMessageSegment] = []
        var markdownBuffer: [String] = []
        var mermaidBuffer: [String] = []
        var insideMermaid = false

        func flushMarkdown() {
            guard !markdownBuffer.isEmpty else { return }
            let block = markdownBuffer.joined(separator: "\n")
            if !block.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                segments.append(.markdown(block))
            }
            markdownBuffer.removeAll(keepingCapacity: true)
        }

        func flushMermaid() {
            segments.append(.mermaid(mermaidBuffer.joined(separator: "\n")))
            mermaidBuffer.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if insideMermaid {
                if trimmed == "```" {
                    flushMermaid()
                    insideMermaid = false
                } else {
                    mermaidBuffer.append(line)
                }
                continue
            }

            if trimmed.lowercased() == "```mermaid" {
                flushMarkdown()
                insideMermaid = true
                continue
            }

            markdownBuffer.append(line)
        }

        if insideMermaid {
            markdownBuffer.append("```mermaid")
            markdownBuffer.append(contentsOf: mermaidBuffer)
        }
        flushMarkdown()
        return segments.isEmpty ? [.markdown(input)] : segments
    }

    static func linkifyProjectFileReferences(_ input: String) -> String {
        sanitizeOutsideCodeFences(input) { block in
            replaceMatches(pattern: backtickTokenPattern, in: block) { match, source in
                guard match.numberOfRanges >= 2,
                      let matchRange = Range(match.range, in: source),
                      let tokenRange = Range(match.range(at: 1), in: source)
                else { return nil }
                if isWrappedAsMarkdownLinkLabel(source: source, matchRange: matchRange) {
                    return nil
                }
                let token = String(source[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let reference = parseFileReference(token),
                      let link = projectFileURLString(reference: reference)
                else { return nil }
                return "[`\(token)`](\(link))"
            }
        }
    }

    static func resolveProjectFileURL(_ url: URL, projectPath: String?) -> URL? {
        if url.scheme?.lowercased() == "conversation-file",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let path = components.queryItems?.first(where: { $0.name == "path" })?.value
        {
            let line = components.queryItems?.first(where: { $0.name == "line" })?.value.flatMap(Int.init)
            let column = components.queryItems?.first(where: { $0.name == "column" })?.value.flatMap(Int.init)
            return resolveAbsoluteURL(for: FileReference(path: path, line: line, column: column), projectPath: projectPath)
        }

        if url.isFileURL {
            return url
        }

        guard url.scheme == nil else { return nil }
        let raw = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        guard let reference = parseFileReference(raw) else { return nil }
        return resolveAbsoluteURL(for: reference, projectPath: projectPath)
    }

    static func isExternalURL(_ url: URL?) -> Bool {
        let scheme = url?.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }

    private static func sanitizeOutsideCodeFences(_ input: String, transform: (String) -> String) -> String {
        let lines = input.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var output: [String] = []
        var buffer: [String] = []
        var insideCodeFence = false

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            output.append(transform(buffer.joined(separator: "\n")))
            buffer.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if insideCodeFence {
                    output.append(line)
                    insideCodeFence = false
                } else {
                    flushBuffer()
                    output.append(line)
                    insideCodeFence = true
                }
            } else if insideCodeFence {
                output.append(line)
            } else {
                buffer.append(line)
            }
        }

        flushBuffer()
        return output.joined(separator: "\n")
    }

    private static func blockExternalImages(in input: String) -> String {
        replaceMatches(pattern: markdownImagePattern, in: input) { match, source in
            guard match.numberOfRanges >= 3,
                  let altRange = Range(match.range(at: 1), in: source),
                  let destinationRange = Range(match.range(at: 2), in: source)
            else { return nil }
            let alt = String(source[altRange])
            let destination = String(source[destinationRange])
            guard isExternalURL(URL(string: destination)) else { return nil }
            return alt.isEmpty ? "[blocked external image]" : "[blocked external image: \(alt)]"
        }
    }

    private static func blockExternalLinks(in input: String) -> String {
        replaceMatches(pattern: markdownLinkPattern, in: input) { match, source in
            guard match.numberOfRanges >= 3,
                  let labelRange = Range(match.range(at: 1), in: source),
                  let destinationRange = Range(match.range(at: 2), in: source)
            else { return nil }
            let label = String(source[labelRange])
            let destination = String(source[destinationRange])
            guard isExternalURL(URL(string: destination)) else { return nil }
            return "\(label) (external link blocked)"
        }
    }

    private static func replaceMatches(
        pattern: String,
        in input: String,
        replacement: (NSTextCheckingResult, String) -> String?
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let matches = regex.matches(in: input, range: NSRange(input.startIndex..., in: input))
        guard !matches.isEmpty else { return input }
        // Build the result forward from slices of the original string so
        // every NSRange is only ever resolved against the string it was
        // computed from — mixing ranges and mutated copies corrupts output
        // once multi-scalar characters (emoji, CJK) are involved.
        var output = ""
        var cursor = input.startIndex
        for match in matches {
            guard let matchRange = Range(match.range, in: input),
                  matchRange.lowerBound >= cursor,
                  let next = replacement(match, input)
            else { continue }
            output += input[cursor..<matchRange.lowerBound]
            output += next
            cursor = matchRange.upperBound
        }
        output += input[cursor...]
        return output
    }

    private static func parseFileReference(_ raw: String) -> FileReference? {
        var token = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'"))
        guard !token.isEmpty, !token.contains(" ") else { return nil }

        var line: Int?
        var column: Int?
        if let values = firstMatch(pattern: #"^(.*)#L(\d+)(?:C(\d+))?$"#, in: token) {
            token = values[0]
            line = Int(values[1])
            if values.count > 2 { column = Int(values[2]) }
        } else if let values = firstMatch(pattern: #"^(.*?):(\d+)(?::(\d+))?$"#, in: token) {
            token = values[0]
            line = Int(values[1])
            if values.count > 2 { column = Int(values[2]) }
        }

        let normalized = token.replacingOccurrences(of: "\\", with: "/")
        guard normalized.contains("/") || normalized.contains(".") else { return nil }
        return FileReference(path: normalized, line: line, column: column)
    }

    private static func firstMatch(pattern: String, in input: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(input.startIndex..., in: input)
        guard let match = regex.firstMatch(in: input, range: range) else { return nil }
        var values: [String] = []
        for index in 1 ..< match.numberOfRanges {
            guard let capture = Range(match.range(at: index), in: input) else { continue }
            values.append(String(input[capture]))
        }
        return values
    }

    private static func projectFileURLString(reference: FileReference) -> String? {
        var components = URLComponents()
        components.scheme = "conversation-file"
        components.host = "open"
        var items = [URLQueryItem(name: "path", value: reference.path)]
        if let line = reference.line {
            items.append(URLQueryItem(name: "line", value: String(line)))
        }
        if let column = reference.column {
            items.append(URLQueryItem(name: "column", value: String(column)))
        }
        components.queryItems = items
        return components.url?.absoluteString
    }

    private static func resolveAbsoluteURL(for reference: FileReference, projectPath: String?) -> URL? {
        let path = NSString(string: reference.path).expandingTildeInPath
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
        }
        guard let projectPath else { return nil }
        return URL(fileURLWithPath: projectPath).appendingPathComponent(path)
    }

    private static func isWrappedAsMarkdownLinkLabel(source: String, matchRange: Range<String.Index>) -> Bool {
        guard matchRange.lowerBound > source.startIndex else { return false }
        let previous = source[source.index(before: matchRange.lowerBound)]
        let after = source[matchRange.upperBound...]
        return previous == "[" && after.hasPrefix("](")
    }
}

public struct MarkdownMessageView: View {
    private let text: String
    private let allowsExternalContent: Bool
    private let projectPath: String?

    public init(text: String, allowsExternalContent: Bool, projectPath: String? = nil) {
        self.text = text
        self.allowsExternalContent = allowsExternalContent
        self.projectPath = projectPath
    }

    public var body: some View {
        let policy: MarkdownSafetyPolicy = allowsExternalContent ? .trusted : .untrusted
        let linked = MarkdownMessageProcessor.linkifyProjectFileReferences(text)
        let sanitized = MarkdownMessageProcessor.sanitize(linked, policy: policy)
        let segments = MarkdownMessageProcessor.parseSegments(sanitized)

        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case let .markdown(markdown):
                    Markdown(markdown)
                        .markdownTextStyle {
                            FontSize(14)
                        }
                        .environment(\.openURL, OpenURLAction { url in
                            open(url)
                        })
                case let .mermaid(source):
                    MermaidSourceView(source: source)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(_ url: URL) -> OpenURLAction.Result {
        if let fileURL = MarkdownMessageProcessor.resolveProjectFileURL(url, projectPath: projectPath) {
            #if canImport(AppKit)
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                return .handled
            #else
                return .systemAction(fileURL)
            #endif
        }

        if MarkdownMessageProcessor.isExternalURL(url), !allowsExternalContent {
            return .discarded
        }

        return .systemAction(url)
    }
}

private struct MermaidSourceView: View {
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Mermaid diagram", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                Text(source.isEmpty ? "(empty diagram)" : source)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
    }
}
