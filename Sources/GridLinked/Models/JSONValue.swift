import Foundation

/// A minimal, `Sendable`/`Hashable` wrapper around generic JSON values.
///
/// `JSONSerialization` returns `Any`, which is awkward to store in value-type
/// models. `JSONValue` is a typed tree that connectors can walk (via
/// ``asString``, ``asArray`` etc.) while still being Codable.
public enum JSONValue: Sendable, Hashable, Codable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int64.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown JSON")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// Build a `JSONValue` from the untyped `Any` tree that `JSONSerialization`
    /// hands back. Unknown bridged types become `.null`.
    public static func from(any: Any?) -> JSONValue {
        guard let any = any else { return .null }
        if any is NSNull { return .null }
        if let n = any as? NSNumber {
            // NSNumber from JSON is either bool, int, or double.
            // Use ObjC type encoding to disambiguate bools.
            let t = String(cString: n.objCType)
            if t == "c" || t == "B" { return .bool(n.boolValue) }
            // Prefer Int if the value is integral.
            if CFNumberIsFloatType(n) {
                return .double(n.doubleValue)
            }
            return .int(n.int64Value)
        }
        if let s = any as? String { return .string(s) }
        if let arr = any as? [Any] { return .array(arr.map { JSONValue.from(any: $0) }) }
        if let dict = any as? [String: Any] {
            var out: [String: JSONValue] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict { out[k] = JSONValue.from(any: v) }
            return .object(out)
        }
        return .null
    }

    public var asString: String? {
        if case .string(let s) = self { return s }
        return nil
    }
    public var asInt: Int64? {
        switch self {
        case .int(let i): return i
        case .double(let d):
            if d.isFinite, d.rounded() == d, d >= Double(Int64.min), d <= Double(Int64.max) {
                return Int64(d)
            }
            return nil
        default: return nil
        }
    }
    public var asDouble: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        default: return nil
        }
    }
    public var asArray: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }
    public var asObject: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }
    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    /// Subscript that resolves `.object` lookups and returns `.null` otherwise.
    public subscript(key: String) -> JSONValue {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }

    /// Lookup a nested path of string keys, e.g. `val.path("message", "usage")`.
    public func path(_ keys: String...) -> JSONValue {
        var curr = self
        for k in keys {
            guard case .object(let o) = curr, let next = o[k] else { return .null }
            curr = next
        }
        return curr
    }
}
