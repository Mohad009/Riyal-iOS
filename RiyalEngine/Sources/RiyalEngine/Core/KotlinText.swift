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
