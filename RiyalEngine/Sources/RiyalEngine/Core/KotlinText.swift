/// Kotlin's and Java's text rules, where Swift's differ, so ported code reads text the
/// same way the Android engine does (plan §4, port traps).
enum KotlinText {
    /// Kotlin's `Char.isWhitespace()` (what `trim()` and `isBlank()` use): Java's
    /// `Character.isWhitespace` or `isSpaceChar` — Unicode space, line and paragraph
    /// separators, and the ASCII controls tab, newline, VT, FF, CR and FS…US.
    static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0D, 0x1C...0x1F: return true
        default:
            switch scalar.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }

    /// Java regex `\s` without `UNICODE_CHARACTER_CLASS`: ASCII only.
    static func isRegexSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D: return true
        default: return false
        }
    }

    /// Kotlin's `String.trim()`.
    static func trim(_ text: String) -> String {
        let scalars = text.unicodeScalars
        guard let first = scalars.firstIndex(where: { !isWhitespace($0) }) else { return "" }
        let last = scalars.lastIndex(where: { !isWhitespace($0) })!
        return String(scalars[first...last])
    }
}

// MARK: - Kotlin `Char` predicates on UTF-16 code units

extension KotlinText {
    private static func scalar(_ unit: UInt16) -> Unicode.Scalar? { Unicode.Scalar(unit) }

    /// Kotlin `Char.isDigit()`: Unicode decimal digits (Nd).
    static func isDigit(_ unit: UInt16) -> Bool {
        guard let s = scalar(unit) else { return false }
        return s.properties.generalCategory == .decimalNumber
    }

    /// Kotlin `Char.isLetter()`: Unicode letters (L*).
    static func isLetter(_ unit: UInt16) -> Bool {
        guard let s = scalar(unit) else { return false }
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }

    /// Kotlin `Char.isUpperCase()`: Java's Lu or Other_Uppercase, the Unicode Uppercase property.
    static func isUpperCase(_ unit: UInt16) -> Bool {
        scalar(unit)?.properties.isUppercase ?? false
    }

    /// Kotlin `Char.isLetterOrDigit()`.
    static func isLetterOrDigit(_ unit: UInt16) -> Bool { isLetter(unit) || isDigit(unit) }

    /// Kotlin `Char.isWhitespace()` for one code unit.
    static func isWhitespace(_ unit: UInt16) -> Bool {
        guard let s = scalar(unit) else { return false }
        return isWhitespace(s)
    }
}

// MARK: - Kotlin `String` operations by UTF-16 code unit

extension String {
    var units: [UInt16] { Array(utf16) }

    static func ofUnits<S: Sequence>(_ units: S) -> String where S.Element == UInt16 {
        String(decoding: Array(units), as: UTF16.self)
    }

    /// Kotlin `take(n)`.
    func kTake(_ n: Int) -> String { String.ofUnits(units.prefix(max(0, n))) }

    /// Kotlin `takeLast(n)`.
    func kTakeLast(_ n: Int) -> String { String.ofUnits(units.suffix(max(0, n))) }

    /// Kotlin `takeWhile { }`.
    func kTakeWhile(_ p: (UInt16) -> Bool) -> String { String.ofUnits(units.prefix(while: p)) }

    /// Kotlin `takeLastWhile { }`.
    func kTakeLastWhile(_ p: (UInt16) -> Bool) -> String {
        let u = units
        var i = u.count
        while i > 0, p(u[i - 1]) { i -= 1 }
        return String.ofUnits(u[i...])
    }

    /// Kotlin `trimEnd { }`.
    func kTrimEnd(_ p: (UInt16) -> Bool) -> String {
        let u = units
        var i = u.count
        while i > 0, p(u[i - 1]) { i -= 1 }
        return String.ofUnits(u[..<i])
    }

    /// Kotlin `trimStart { }`.
    func kTrimStart(_ p: (UInt16) -> Bool) -> String {
        String.ofUnits(units.drop(while: p))
    }

    /// Kotlin `trim { }`.
    func kTrim(_ p: (UInt16) -> Bool) -> String { kTrimStart(p).kTrimEnd(p) }

    /// Kotlin `trimEnd()` / `trimStart()` (whitespace).
    var kTrimEndWS: String { kTrimEnd(KotlinText.isWhitespace) }
    var kTrimStartWS: String { kTrimStart(KotlinText.isWhitespace) }

    /// Kotlin `any { }` / `all { }` over code units.
    func kAny(_ p: (UInt16) -> Bool) -> Bool { utf16.contains(where: p) }
    func kAll(_ p: (UInt16) -> Bool) -> Bool { utf16.allSatisfy(p) }

    /// Kotlin `other in this`: a plain code-unit search (Swift's `contains` compares
    /// characters, which treats canonically equivalent text as equal).
    func kContains(_ other: String) -> Bool { kIndexOf(other) >= 0 }

    /// Kotlin `startsWith` / `endsWith` / `removePrefix`, by code unit.
    func kStartsWith(_ prefix: String) -> Bool { units.starts(with: prefix.utf16) }
    func kEndsWith(_ suffix: String) -> Bool { units.reversed().starts(with: suffix.utf16.reversed()) }
    func kRemovePrefix(_ prefix: String) -> String {
        kStartsWith(prefix) ? String.ofUnits(units.dropFirst(prefix.utf16.count)) : self
    }

    /// Kotlin `substringBefore(delimiter)` / `substringAfter(delimiter, missing)`.
    func kSubstringBefore(_ delimiter: String) -> String {
        let i = kIndexOf(delimiter)
        return i < 0 ? self : k(0, i)
    }

    func kSubstringAfter(_ delimiter: String, _ missing: String? = nil) -> String {
        let i = kIndexOf(delimiter)
        return i < 0 ? (missing ?? self) : k(from: i + delimiter.kLength)
    }

    /// Kotlin `replace(oldChar, newChar)` on one code unit each.
    func kReplace(_ old: UInt16, _ new: UInt16) -> String {
        String.ofUnits(units.map { $0 == old ? new : $0 })
    }
}

extension String {
    /// Kotlin `String.compareTo`: lexicographic by UTF-16 unit.
    func kCompare(_ other: String) -> Int {
        var a = utf16.makeIterator(), b = other.utf16.makeIterator()
        while true {
            switch (a.next(), b.next()) {
            case (nil, nil): return 0
            case (nil, _): return -1
            case (_, nil): return 1
            case let (x?, y?): if x != y { return Int(x) - Int(y) }
            }
        }
    }

    /// Java `String.hashCode()`: s[0]*31^(n-1) + … + s[n-1], wrapping in 32 bits.
    var kHashCode: Int32 {
        var h: Int32 = 0
        for u in utf16 { h = h &* 31 &+ Int32(u) }
        return h
    }
}

extension Sequence where Element: Hashable {
    /// Kotlin `distinct()`: the first of each, in order.
    func kDistinct() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

extension Sequence {
    /// Kotlin `sortedWith`: stable, so equal elements keep their order.
    func kSortedWith(_ less: (Element, Element) -> Bool) -> [Element] {
        enumerated()
            .sorted { a, b in less(a.element, b.element) || (!less(b.element, a.element) && a.offset < b.offset) }
            .map(\.element)
    }

    /// Kotlin `sortedBy { }`: stable.
    func kSortedBy<K: Comparable>(_ key: (Element) -> K) -> [Element] {
        enumerated()
            .sorted { a, b in
                let ka = key(a.element), kb = key(b.element)
                return ka != kb ? ka < kb : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Kotlin `distinctBy { }`: the first of each.
    func kDistinctBy<K: Hashable>(_ key: (Element) -> K) -> [Element] {
        var seen = Set<K>()
        return filter { seen.insert(key($0)).inserted }
    }

    /// Kotlin `minByOrNull { }`: the first of the smallest.
    func kMinBy<K: Comparable>(_ key: (Element) -> K) -> Element? {
        var best: (Element, K)?
        for e in self {
            let k = key(e)
            if best == nil || k < best!.1 { best = (e, k) }
        }
        return best?.0
    }

    /// Kotlin `groupingBy { }.eachCount()`: counts in the order their keys first appear.
    func kEachCount<K: Hashable>(_ key: (Element) -> K) -> [(K, Int)] {
        var order: [K] = []
        var counts: [K: Int] = [:]
        for e in self {
            let k = key(e)
            if counts[k] == nil { order.append(k) }
            counts[k, default: 0] += 1
        }
        return order.map { ($0, counts[$0]!) }
    }

    /// Kotlin `maxByOrNull { }`: the first of the largest.
    func kMaxBy<K: Comparable>(_ key: (Element) -> K) -> Element? {
        var best: (Element, K)?
        for e in self {
            let k = key(e)
            if best == nil || k > best!.1 { best = (e, k) }
        }
        return best?.0
    }
}
