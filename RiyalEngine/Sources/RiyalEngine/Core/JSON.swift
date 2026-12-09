import Foundation

/// Android's `org.json`, as far as the store and backups use it: objects keep their keys in
/// the order they were put, numbers stay whole where they were written whole, and the
/// getters coerce the way Android's do (`optString` of a null is "null", `getLong` of
/// "12" is 12). Objects and arrays are references, as in `org.json`, so code that puts an
/// array into an object and then fills it reads the same here.
public enum JSONValue: Equatable, CustomStringConvertible {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case object(JSONObject)
    case array(JSONArray)

    public static func == (a: JSONValue, b: JSONValue) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case let (.bool(x), .bool(y)): return x == y
        case let (.int(x), .int(y)): return x == y
        case let (.double(x), .double(y)): return x == y
        case let (.int(x), .double(y)), let (.double(y), .int(x)): return Double(x) == y
        case let (.string(x), .string(y)): return x == y
        case let (.object(x), .object(y)): return x.description == y.description
        case let (.array(x), .array(y)): return x.description == y.description
        default: return false
        }
    }

    /// Android's `JSON.toString`: a string as it is, anything else as Java prints it.
    var asString: String? {
        switch self {
        case .string(let s): return s
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .int(let n): return String(n)
        case .double(let d): return JSONValue.numberText(d)
        case .object, .array: return description
        }
    }

    /// Android's `JSON.toLong` / `toInteger`: a number cut to a whole one, or a string read as one.
    var asLong: Int64? {
        switch self {
        case .int(let n): return n
        case .double(let d): return d.isFinite ? Int64(exactly: d.rounded(.towardZero)) ?? (d < 0 ? .min : .max) : nil
        case .string(let s): return Double(s.kTrim).flatMap { JSONValue.double($0).asLong }
        default: return nil
        }
    }

    var asDouble: Double? {
        switch self {
        case .int(let n): return Double(n)
        case .double(let d): return d
        case .string(let s): return Double(s.kTrim)
        default: return nil
        }
    }

    var asBool: Bool? {
        switch self {
        case .bool(let b): return b
        case .string(let s):
            switch s.lowercased() { case "true": return true; case "false": return false; default: return nil }
        default: return nil
        }
    }

    public var description: String {
        var out = ""
        write(to: &out)
        return out
    }

    func write(to out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let n): out += String(n)
        case .double(let d): out += JSONValue.numberText(d)
        case .string(let s): JSONValue.quote(s, into: &out)
        case .object(let o): o.write(to: &out)
        case .array(let a): a.write(to: &out)
        }
    }

    /// `JSONObject.numberToString`: a whole double is written as a whole number.
    static func numberText(_ d: Double) -> String {
        if d.isFinite, d == d.rounded(.towardZero), abs(d) < 9.2e18 { return String(Int64(d)) }
        return "\(d)"
    }

    /// Android's `JSONStringer.string`.
    static func quote(_ s: String, into out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "/": out += "\\/"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\u{0C}": out += "\\f"
            case "\u{2028}", "\u{2029}": out += String(format: "\\u%04x", u.value)
            default:
                if u.value <= 0x1F { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }

    /// A deep copy: `JSONObject(other.toString())`.
    func copy() -> JSONValue {
        switch self {
        case .object(let o): return .object(o.copy())
        case .array(let a): return .array(a.copy())
        default: return self
        }
    }
}

public struct JSONError: Error, CustomStringConvertible {
    public let description: String
    init(_ message: String) { description = message }
}

public final class JSONObject: CustomStringConvertible {
    public private(set) var keys: [String] = []
    private var values: [String: JSONValue] = [:]

    public init() {}

    /// `JSONObject(text)`: throws when the text is not a JSON object.
    public convenience init(_ text: String) throws {
        var parser = JSONParser(text)
        guard case .object(let o) = try parser.parseDocument() else { throw JSONError("not a JSON object") }
        self.init()
        keys = o.keys
        values = o.values
    }

    public var length: Int { keys.count }

    /// Puts `value` under `key`, in place if the key is already there.
    @discardableResult
    public func put(_ key: String, _ value: JSONValue) -> JSONObject {
        if values.updateValue(value, forKey: key) == nil { keys.append(key) }
        return self
    }

    @discardableResult public func put(_ key: String, _ s: String?) -> JSONObject { put(key, s.map(JSONValue.string) ?? .null) }
    @discardableResult public func put(_ key: String, _ n: Int64) -> JSONObject { put(key, .int(n)) }
    @discardableResult public func put(_ key: String, _ n: Int) -> JSONObject { put(key, .int(Int64(n))) }
    @discardableResult public func put(_ key: String, _ n: Int32) -> JSONObject { put(key, .int(Int64(n))) }
    @discardableResult public func put(_ key: String, _ d: Double) -> JSONObject { put(key, .double(d)) }
    @discardableResult public func put(_ key: String, _ b: Bool) -> JSONObject { put(key, .bool(b)) }
    @discardableResult public func put(_ key: String, _ o: JSONObject) -> JSONObject { put(key, .object(o)) }
    @discardableResult public func put(_ key: String, _ a: JSONArray) -> JSONObject { put(key, .array(a)) }

    @discardableResult
    public func remove(_ key: String) -> JSONValue? {
        guard let v = values.removeValue(forKey: key) else { return nil }
        keys.removeAll { $0 == key }
        return v
    }

    /// The value under `key`, a null included; nil only when the key is missing.
    public func opt(_ key: String) -> JSONValue? { values[key] }
    public func has(_ key: String) -> Bool { values[key] != nil }
    /// Missing or null.
    public func isNull(_ key: String) -> Bool { values[key] == nil || values[key] == .null }

    public func get(_ key: String) throws -> JSONValue {
        guard let v = values[key] else { throw JSONError("No value for \(key)") }
        return v
    }

    public func getString(_ key: String) throws -> String {
        guard let s = try get(key).asString else { throw JSONError("\(key) is not a string") }
        return s
    }

    public func getLong(_ key: String) throws -> Int64 {
        guard let n = try get(key).asLong else { throw JSONError("\(key) is not a number") }
        return n
    }

    public func getInt(_ key: String) throws -> Int { Int(truncatingIfNeeded: try getLong(key)) }

    public func getBoolean(_ key: String) throws -> Bool {
        guard let b = try get(key).asBool else { throw JSONError("\(key) is not a boolean") }
        return b
    }

    public func getJSONObject(_ key: String) throws -> JSONObject {
        guard case .object(let o) = try get(key) else { throw JSONError("\(key) is not an object") }
        return o
    }

    public func getJSONArray(_ key: String) throws -> JSONArray {
        guard case .array(let a) = try get(key) else { throw JSONError("\(key) is not an array") }
        return a
    }

    public func optString(_ key: String, _ fallback: String = "") -> String { values[key]?.asString ?? fallback }
    public func optLong(_ key: String, _ fallback: Int64 = 0) -> Int64 { values[key]?.asLong ?? fallback }
    public func optInt(_ key: String, _ fallback: Int = 0) -> Int { values[key]?.asLong.map { Int(truncatingIfNeeded: $0) } ?? fallback }
    public func optBoolean(_ key: String, _ fallback: Bool = false) -> Bool { values[key]?.asBool ?? fallback }
    public func optDouble(_ key: String, _ fallback: Double = .nan) -> Double { values[key]?.asDouble ?? fallback }

    public func optJSONObject(_ key: String) -> JSONObject? {
        if case .object(let o)? = values[key] { return o }
        return nil
    }

    public func optJSONArray(_ key: String) -> JSONArray? {
        if case .array(let a)? = values[key] { return a }
        return nil
    }

    /// Kotlin's `optNullableString` in the store: null, missing or blank is nil.
    func optNullableString(_ key: String) -> String? {
        if isNull(key) { return nil }
        let s = optString(key)
        return s.kIsBlank ? nil : s
    }

    public func copy() -> JSONObject {
        let o = JSONObject()
        for k in keys { o.put(k, values[k]!.copy()) }
        return o
    }

    public var description: String {
        var out = ""
        write(to: &out)
        return out
    }

    func write(to out: inout String) {
        out += "{"
        for (i, k) in keys.enumerated() {
            if i > 0 { out += "," }
            JSONValue.quote(k, into: &out)
            out += ":"
            values[k]!.write(to: &out)
        }
        out += "}"
    }
}

public final class JSONArray: CustomStringConvertible {
    public private(set) var items: [JSONValue] = []

    public init() {}

    public init(_ items: [JSONValue]) { self.items = items }

    public convenience init(strings: [String]) { self.init(strings.map(JSONValue.string)) }

    /// `JSONArray(text)`: throws when the text is not a JSON array.
    public convenience init(json text: String) throws {
        var parser = JSONParser(text)
        guard case .array(let a) = try parser.parseDocument() else { throw JSONError("not a JSON array") }
        self.init(a.items)
    }

    public var length: Int { items.count }

    @discardableResult public func put(_ value: JSONValue) -> JSONArray { items.append(value); return self }
    @discardableResult public func put(_ s: String) -> JSONArray { put(.string(s)) }
    @discardableResult public func put(_ o: JSONObject) -> JSONArray { put(.object(o)) }

    public func opt(_ i: Int) -> JSONValue? { items.indices.contains(i) ? items[i] : nil }
    public func optString(_ i: Int, _ fallback: String = "") -> String { opt(i)?.asString ?? fallback }

    public func getString(_ i: Int) throws -> String {
        guard let s = opt(i)?.asString else { throw JSONError("No string at \(i)") }
        return s
    }

    public func getJSONObject(_ i: Int) throws -> JSONObject {
        guard case .object(let o)? = opt(i) else { throw JSONError("No object at \(i)") }
        return o
    }

    /// The objects in it, anything else skipped.
    public var objects: [JSONObject] {
        items.compactMap { if case .object(let o) = $0 { return o } else { return nil } }
    }

    public func copy() -> JSONArray { JSONArray(items.map { $0.copy() }) }

    public var description: String {
        var out = ""
        write(to: &out)
        return out
    }

    func write(to out: inout String) {
        out += "["
        for (i, v) in items.enumerated() {
            if i > 0 { out += "," }
            v.write(to: &out)
        }
        out += "]"
    }
}

/// A strict JSON reader over UTF-16, keeping whole numbers whole as Android's tokener does.
struct JSONParser {
    private let u: [UInt16]
    private var i = 0

    init(_ text: String) { u = Array(text.utf16) }

    mutating func parseDocument() throws -> JSONValue {
        let v = try value()
        skipSpace()
        if i != u.count { throw JSONError("Unexpected text at \(i)") }
        return v
    }

    private mutating func skipSpace() {
        while i < u.count, u[i] == 0x20 || u[i] == 0x09 || u[i] == 0x0A || u[i] == 0x0D || u[i] == 0xFEFF { i += 1 }
    }

    private mutating func value() throws -> JSONValue {
        skipSpace()
        guard i < u.count else { throw JSONError("Unexpected end of input") }
        switch u[i] {
        case 0x7B: return .object(try object())
        case 0x5B: return .array(try array())
        case 0x22: return .string(try string())
        case 0x74: try literal("true"); return .bool(true)
        case 0x66: try literal("false"); return .bool(false)
        case 0x6E: try literal("null"); return .null
        default: return try number()
        }
    }

    private mutating func literal(_ word: String) throws {
        let w = Array(word.utf16)
        guard i + w.count <= u.count, Array(u[i..<(i + w.count)]) == w else { throw JSONError("Bad literal at \(i)") }
        i += w.count
    }

    private mutating func object() throws -> JSONObject {
        let o = JSONObject()
        i += 1
        skipSpace()
        if i < u.count, u[i] == 0x7D { i += 1; return o }
        while true {
            skipSpace()
            guard i < u.count, u[i] == 0x22 else { throw JSONError("Expected a key at \(i)") }
            let key = try string()
            skipSpace()
            guard i < u.count, u[i] == 0x3A else { throw JSONError("Expected ':' at \(i)") }
            i += 1
            o.put(key, try value())
            skipSpace()
            guard i < u.count else { throw JSONError("Unterminated object") }
            if u[i] == 0x2C { i += 1; continue }
            if u[i] == 0x7D { i += 1; return o }
            throw JSONError("Expected ',' or '}' at \(i)")
        }
    }

    private mutating func array() throws -> JSONArray {
        let a = JSONArray()
        i += 1
        skipSpace()
        if i < u.count, u[i] == 0x5D { i += 1; return a }
        while true {
            a.put(try value())
            skipSpace()
            guard i < u.count else { throw JSONError("Unterminated array") }
            if u[i] == 0x2C { i += 1; continue }
            if u[i] == 0x5D { i += 1; return a }
            throw JSONError("Expected ',' or ']' at \(i)")
        }
    }

    private mutating func string() throws -> String {
        i += 1
        var out: [UInt16] = []
        while i < u.count {
            let c = u[i]
            i += 1
            if c == 0x22 { return String(decoding: out, as: UTF16.self) }
            if c != 0x5C { out.append(c); continue }
            guard i < u.count else { break }
            let e = u[i]
            i += 1
            switch e {
            case 0x22, 0x5C, 0x2F: out.append(e)
            case 0x62: out.append(0x08)
            case 0x66: out.append(0x0C)
            case 0x6E: out.append(0x0A)
            case 0x72: out.append(0x0D)
            case 0x74: out.append(0x09)
            case 0x75:
                guard i + 4 <= u.count, let n = UInt16(String(decoding: u[i..<(i + 4)], as: UTF16.self), radix: 16) else {
                    throw JSONError("Bad \\u escape at \(i)")
                }
                out.append(n)
                i += 4
            default: throw JSONError("Bad escape at \(i)")
            }
        }
        throw JSONError("Unterminated string")
    }

    private mutating func number() throws -> JSONValue {
        let start = i
        while i < u.count, let c = Unicode.Scalar(u[i]), "+-0123456789.eE".unicodeScalars.contains(c) { i += 1 }
        let text = String(decoding: u[start..<i], as: UTF16.self)
        if text.isEmpty { throw JSONError("Unexpected character at \(start)") }
        if !text.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }), let n = Int64(text) { return .int(n) }
        guard let d = Double(text) else { throw JSONError("Bad number \(text)") }
        return .double(d)
    }
}
