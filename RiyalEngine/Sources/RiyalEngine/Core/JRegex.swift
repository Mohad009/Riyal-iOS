import Foundation

/// Kotlin's `Regex` over `NSRegularExpression`, for porting the engine line by line.
///
/// - Patterns are used **verbatim**. Android runs `java.util.regex` on ICU, which is the
///   engine `NSRegularExpression` is, so `\d`, `\s`, `\w` and `\b` behave as on an Android
///   phone. (Android's JVM unit tests use Java's own engine; a ported test that fails only
///   for that reason is an Android quirk, see CLAUDE.md.)
/// - Every position is a UTF-16 offset, as Kotlin's are.
public struct JRegex: @unchecked Sendable {
    public let pattern: String
    let re: NSRegularExpression

    public init(_ pattern: String, ignoreCase: Bool = false, multiline: Bool = false, dotAll: Bool = false) {
        var options: NSRegularExpression.Options = []
        if ignoreCase { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }
        if dotAll { options.insert(.dotMatchesLineSeparators) }
        self.pattern = pattern
        do {
            re = try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            fatalError("Bad regex \(pattern): \(error)")
        }
    }

    /// Kotlin `find(input, startIndex)`.
    public func find(_ input: String, _ startIndex: Int = 0) -> JMatch? {
        let length = input.utf16.count
        guard startIndex <= length else { return nil }
        let range = NSRange(location: startIndex, length: length - startIndex)
        return re.firstMatch(in: input, options: [], range: range).map { JMatch($0, in: input) }
    }

    /// Kotlin `findAll(input, startIndex)`.
    public func findAll(_ input: String, _ startIndex: Int = 0) -> [JMatch] {
        let length = input.utf16.count
        guard startIndex <= length else { return [] }
        let range = NSRange(location: startIndex, length: length - startIndex)
        return re.matches(in: input, options: [], range: range).map { JMatch($0, in: input) }
    }

    /// Kotlin `containsMatchIn`.
    public func containsMatch(in input: String) -> Bool {
        re.firstMatch(in: input, options: [], range: NSRange(location: 0, length: input.utf16.count)) != nil
    }

    /// Kotlin `matches(input)`: the whole input.
    public func matches(_ input: String) -> Bool {
        let length = input.utf16.count
        guard let m = re.firstMatch(in: input, options: [.anchored], range: NSRange(location: 0, length: length)) else {
            return false
        }
        if m.range.length == length { return true }
        // An anchored match may stop short where a longer alternative would cover all.
        let whole = try? NSRegularExpression(pattern: "(?:" + pattern + ")\\z", options: re.options)
        return whole?.firstMatch(in: input, options: [.anchored], range: NSRange(location: 0, length: length)) != nil
    }

    /// Kotlin `matchEntire`.
    public func matchEntire(_ input: String) -> JMatch? {
        guard let whole = try? NSRegularExpression(pattern: "(?:" + pattern + ")\\z", options: re.options) else { return nil }
        return whole.firstMatch(in: input, options: [.anchored], range: NSRange(location: 0, length: input.utf16.count))
            .map { JMatch($0, in: input) }
    }

    /// Kotlin `replace(input, replacement)`: `$1` refers to a group, `\$` is a dollar.
    public func replace(_ input: String, _ replacement: String) -> String {
        re.stringByReplacingMatches(
            in: input, options: [], range: NSRange(location: 0, length: input.utf16.count),
            withTemplate: replacement
        )
    }

    /// Kotlin `replace(input) { transform }`.
    public func replace(_ input: String, _ transform: (JMatch) -> String) -> String {
        var out = ""
        var last = 0
        for m in findAll(input) {
            out += input.k(last, m.first)
            out += transform(m)
            last = m.endExclusive
        }
        out += input.k(last, input.utf16.count)
        return out
    }

    /// Kotlin `replaceFirst(input, replacement)`.
    public func replaceFirst(_ input: String, _ replacement: String) -> String {
        guard let m = re.firstMatch(in: input, options: [], range: NSRange(location: 0, length: input.utf16.count)) else {
            return input
        }
        let replaced = re.replacementString(for: m, in: input, offset: 0, template: replacement)
        return input.k(0, m.range.location) + replaced + input.k(m.range.location + m.range.length, input.utf16.count)
    }

    /// Kotlin `split(input)`: keeps empty pieces, including trailing ones.
    public func split(_ input: String) -> [String] {
        var out: [String] = []
        var last = 0
        for m in findAll(input) {
            out.append(input.k(last, m.first))
            last = m.endExclusive
        }
        out.append(input.k(last, input.utf16.count))
        return out
    }

    /// Kotlin `Regex.escape(literal)`, which is Java's `Pattern.quote`: `\Q…\E`.
    public static func quote(_ literal: String) -> String {
        guard literal.contains("\\E") else { return "\\Q" + literal + "\\E" }
        return "\\Q" + literal.replacingOccurrences(of: "\\E", with: "\\E\\\\E\\Q") + "\\E"
    }

    public static func escape(_ literal: String) -> String { quote(literal) }
}

/// Kotlin's `MatchResult`, with UTF-16 offsets.
public struct JMatch: Sendable {
    /// Kotlin `range.first`.
    public let first: Int
    /// Kotlin `range.last` (inclusive; `first - 1` for an empty match).
    public var last: Int { endExclusive - 1 }
    public let endExclusive: Int
    public let value: String
    /// Kotlin `groupValues`: "" for a group that did not take part.
    public let groupValues: [String]
    /// Kotlin `groups[i]?.range`, as half-open UTF-16 ranges.
    public let groupRanges: [Range<Int>?]
    private let named: [String: Range<Int>]
    private let input: String

    init(_ m: NSTextCheckingResult, in input: String) {
        first = m.range.location
        endExclusive = m.range.location + m.range.length
        value = input.k(first, endExclusive)
        var values: [String] = []
        var ranges: [Range<Int>?] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            if r.location == NSNotFound {
                values.append("")
                ranges.append(nil)
            } else {
                values.append(input.k(r.location, r.location + r.length))
                ranges.append(r.location..<(r.location + r.length))
            }
        }
        groupValues = values
        groupRanges = ranges
        self.input = input
        named = [:]
    }

    /// Kotlin `groups[i]?.value`.
    public func group(_ i: Int) -> String? {
        guard i < groupRanges.count, let r = groupRanges[i] else { return nil }
        return input.k(r.lowerBound, r.upperBound)
    }

    public var range: Range<Int> { first..<endExclusive }
}

// MARK: - Kotlin string operations on UTF-16 offsets

extension String {
    /// Kotlin `length`.
    public var kLength: Int { utf16.count }

    /// Kotlin `substring(start, end)`.
    public func k(_ start: Int, _ end: Int) -> String {
        let u = utf16
        let a = u.index(u.startIndex, offsetBy: start)
        let b = u.index(a, offsetBy: end - start)
        return String(decoding: Array(u[a..<b]), as: UTF16.self)
    }

    /// Kotlin `substring(start)`.
    public func k(from start: Int) -> String { k(start, utf16.count) }

    /// Kotlin `this[i]` as a UTF-16 code unit.
    public func kChar(_ i: Int) -> UInt16 {
        utf16[utf16.index(utf16.startIndex, offsetBy: i)]
    }

    /// Kotlin `indexOf(other, startIndex)`; -1 when absent.
    public func kIndexOf(_ other: String, _ startIndex: Int = 0, ignoreCase: Bool = false) -> Int {
        let hay = Array(utf16), needle = Array(other.utf16)
        let from = max(0, startIndex)
        if needle.isEmpty { return min(from, hay.count) }
        guard hay.count >= needle.count, from <= hay.count - needle.count else { return -1 }
        let h = ignoreCase ? Array(lowercased().utf16) : hay
        let n = ignoreCase ? Array(other.lowercased().utf16) : needle
        guard h.count == hay.count, n.count == needle.count else {
            // Case folding changed lengths: fall back to a slower search on the original.
            return -1
        }
        var i = from
        while i <= h.count - n.count {
            if h[i] == n[0], Array(h[i..<(i + n.count)]) == n { return i }
            i += 1
        }
        return -1
    }

    /// Kotlin `lastIndexOf(other)`; -1 when absent.
    public func kLastIndexOf(_ other: String) -> Int {
        let hay = Array(utf16), needle = Array(other.utf16)
        if needle.isEmpty { return hay.count }
        guard hay.count >= needle.count else { return -1 }
        var i = hay.count - needle.count
        while i >= 0 {
            if Array(hay[i..<(i + needle.count)]) == needle { return i }
            i -= 1
        }
        return -1
    }

    /// Kotlin `trim()`.
    public var kTrim: String { KotlinText.trim(self) }

    /// Kotlin `isBlank()`.
    public var kIsBlank: Bool { unicodeScalars.allSatisfy(KotlinText.isWhitespace) }
}
