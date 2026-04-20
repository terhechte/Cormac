import Foundation

/// A single hit inside a ``Conversation``.
public struct SearchMatch: Sendable, Hashable {
    public let conversation: Conversation
    /// Index into `conversation.messages` where the match was found.
    public let messageIndex: Int
    /// A short excerpt of `message.content` around the match.
    public let snippet: String
    /// Byte offset inside `message.content` where the match starts.
    public let contentOffset: Int

    public init(conversation: Conversation, messageIndex: Int, snippet: String, contentOffset: Int) {
        self.conversation = conversation
        self.messageIndex = messageIndex
        self.snippet = snippet
        self.contentOffset = contentOffset
    }
}

public struct SearchOptions: Sendable {
    public var caseSensitive: Bool
    /// How many characters of surrounding context to include in ``SearchMatch/snippet``.
    public var contextChars: Int
    /// Cap on matches emitted per message (so a query that appears 1,000 times
    /// in one message doesn't drown out hits from other sessions).
    public var maxMatchesPerMessage: Int

    public init(caseSensitive: Bool = false, contextChars: Int = 60, maxMatchesPerMessage: Int = 3) {
        self.caseSensitive = caseSensitive
        self.contextChars = contextChars
        self.maxMatchesPerMessage = maxMatchesPerMessage
    }
}

public enum Search {
    /// Substring search across a pre-loaded collection of conversations. Use
    /// this when you've already called ``GridLinked/scanConversations(_:)``
    /// and want to filter the result in memory.
    public static func search(
        in conversations: [Conversation],
        query: String,
        options: SearchOptions = SearchOptions()
    ) -> [SearchMatch] {
        let needle = options.caseSensitive ? query : query.lowercased()
        if needle.isEmpty { return [] }
        var results: [SearchMatch] = []
        for conv in conversations {
            for (i, msg) in conv.messages.enumerated() {
                let haystack = options.caseSensitive ? msg.content : msg.content.lowercased()
                var searchStart = haystack.startIndex
                var matchesInMessage = 0
                while let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex) {
                    let offset = haystack.distance(from: haystack.startIndex, to: range.lowerBound)
                    let snippet = makeSnippet(in: msg.content, around: range, context: options.contextChars, haystack: haystack)
                    results.append(SearchMatch(
                        conversation: conv,
                        messageIndex: i,
                        snippet: snippet,
                        contentOffset: offset
                    ))
                    matchesInMessage += 1
                    if matchesInMessage >= options.maxMatchesPerMessage { break }
                    searchStart = range.upperBound
                }
            }
        }
        return results
    }

    private static func makeSnippet(
        in original: String,
        around range: Range<String.Index>,
        context: Int,
        haystack: String
    ) -> String {
        // `range` is computed on `haystack` (possibly lowercased), so map it
        // back to the original string using integer offsets — equal in length
        // as long as we don't apply Unicode folding.
        let startOff = haystack.distance(from: haystack.startIndex, to: range.lowerBound)
        let endOff = haystack.distance(from: haystack.startIndex, to: range.upperBound)
        let ctxStart = max(0, startOff - context)
        let ctxEnd = min(original.count, endOff + context)
        let startIdx = original.index(original.startIndex, offsetBy: ctxStart)
        let endIdx = original.index(original.startIndex, offsetBy: ctxEnd)
        var snippet = String(original[startIdx..<endIdx])
        if ctxStart > 0 { snippet = "…" + snippet }
        if ctxEnd < original.count { snippet += "…" }
        // Collapse interior whitespace so snippets render on one line.
        return snippet.replacingOccurrences(of: "\n", with: " ")
    }
}
