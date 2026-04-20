import Foundation

enum JSONHelpers {
    /// Parse a single JSON document into a `JSONValue` tree. Returns `nil` on
    /// malformed input so callers can skip the line/file and keep going.
    static func parse(_ data: Data) -> JSONValue? {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return JSONValue.from(any: obj)
    }

    static func parse(_ string: String) -> JSONValue? {
        guard let data = string.data(using: .utf8) else { return nil }
        return parse(data)
    }

    /// Mirrors `franken_agent_detection::parse_timestamp`.
    ///
    /// Accepts epoch seconds/milliseconds as either number or numeric string,
    /// plus several ISO 8601 / RFC 3339 flavours. Always returns epoch
    /// milliseconds so connectors can normalize to `Date` at the end.
    static func parseTimestampMillis(_ val: JSONValue) -> Int64? {
        switch val {
        case .int(let i):
            return normalizeEpoch(i)
        case .double(let d):
            guard d.isFinite, d > 0 else { return nil }
            if d < 100_000_000_000 {
                return Int64((d * 1000.0).rounded())
            }
            return Int64(d.rounded())
        case .string(let s):
            if let num = Int64(s) { return normalizeEpoch(num) }
            if let num = Double(s), num.isFinite {
                if (0.0..<100_000_000_000.0).contains(num) {
                    return Int64((num * 1000.0).rounded())
                }
                return Int64(num.rounded())
            }
            return parseISO8601Millis(s)
        default:
            return nil
        }
    }

    static func parseTimestamp(_ val: JSONValue) -> Date? {
        guard let ms = parseTimestampMillis(val) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
    }

    private static func normalizeEpoch(_ ts: Int64) -> Int64 {
        // Values under ~100 billion look like epoch seconds (pre-year 5138);
        // everything else is assumed to already be milliseconds.
        if (0..<100_000_000_000).contains(ts) { return ts &* 1000 }
        return ts
    }

    // ISO 8601 parsing pool. `ISO8601DateFormatter` is thread-safe for reads
    // after configuration, but creating one per call is cheap enough here.
    private static func parseISO8601Millis(_ s: String) -> Int64? {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }

        // RFC 3339 / ISO 8601 with offset (e.g. "2025-11-12T18:31:32+00:00").
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFractional.date(from: trimmed) {
            return Int64((d.timeIntervalSince1970 * 1000.0).rounded())
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: trimmed) {
            return Int64((d.timeIntervalSince1970 * 1000.0).rounded())
        }

        // Formats the Rust version accepts that ISO8601DateFormatter rejects
        // (naive datetime without zone, space separator used by SQLite).
        let naiveFormats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
        ]
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        for f in naiveFormats {
            fmt.dateFormat = f
            if let d = fmt.date(from: trimmed) {
                return Int64((d.timeIntervalSince1970 * 1000.0).rounded())
            }
        }
        return nil
    }

    /// Mirrors `franken_agent_detection::flatten_content`.
    ///
    /// Agent providers either store message bodies as a plain string or as an
    /// array of typed content blocks (Claude/Codex style). This returns a
    /// human-readable text representation suitable for search.
    static func flattenContent(_ val: JSONValue) -> String {
        if let s = val.asString { return s }
        guard let arr = val.asArray else { return "" }
        var out = ""
        for item in arr {
            guard let part = extractContentPart(item), !part.isEmpty else { continue }
            if !out.isEmpty { out.append("\n") }
            out.append(part)
        }
        return out
    }

    private static func extractContentPart(_ item: JSONValue) -> String? {
        if let s = item.asString { return s }
        let itemType = item["type"].asString
        if let text = item["text"].asString {
            if itemType == nil || itemType == "text" || itemType == "input_text" {
                return text
            }
        }
        if itemType == "tool_use" {
            let name = item["name"].asString ?? "unknown"
            let desc = item.path("input", "description").asString
                ?? item.path("input", "file_path").asString
                ?? ""
            return desc.isEmpty ? "[Tool: \(name)]" : "[Tool: \(name) - \(desc)]"
        }
        return nil
    }

    /// Extract structured tool invocations from a Claude-API-style content
    /// block array. Returns an empty list if `val` isn't an array.
    static func extractInvocationsFromContentBlocks(_ val: JSONValue) -> [Invocation] {
        guard let arr = val.asArray else { return [] }
        var out: [Invocation] = []
        for item in arr {
            guard item["type"].asString == "tool_use",
                  let rawName = item["name"].asString
            else { continue }
            let callID = item["id"].asString
            let input = item["input"]
            let arguments: JSONValue? = input.isNull ? nil : input
            out.append(Invocation(kind: "tool", name: rawName, rawName: nil, callID: callID, arguments: arguments))
        }
        return out
    }

    /// Pi-Agent-specific content flattener. Pi stores text, thinking, and
    /// `toolCall` blocks and this mirrors the Rust version's labelling.
    static func flattenPiAgentContent(_ val: JSONValue) -> String {
        if let s = val.asString { return s }
        guard let arr = val.asArray else { return "" }
        var parts: [String] = []
        for item in arr {
            let itemType = item["type"].asString
            switch itemType {
            case "text":
                if let t = item["text"].asString { parts.append(t) }
            case "thinking":
                if let t = item["thinking"].asString { parts.append("[Thinking] \(t)") }
            case "toolCall":
                let name = item["name"].asString ?? "unknown"
                var argsDesc = ""
                if let args = item["arguments"].asObject {
                    let kvs = args.compactMap { (k, v) -> String? in
                        guard let s = v.asString else { return nil }
                        return "\(k)=\(s)"
                    }.prefix(3)
                    argsDesc = kvs.joined(separator: ", ")
                }
                parts.append(argsDesc.isEmpty ? "[Tool: \(name)]" : "[Tool: \(name)] \(argsDesc)")
            default:
                continue
            }
        }
        return parts.joined(separator: "\n")
    }
}
