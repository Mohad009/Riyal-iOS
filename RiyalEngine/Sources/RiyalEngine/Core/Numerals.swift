import Foundation

/// Port of `core/Numerals.kt`: Arabic-Indic digits and separators to Latin ones.
public enum Numerals {

    public static func latin(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669: // Arabic-Indic digits ٠-٩
                out.append(Unicode.Scalar(scalar.value - 0x0660 + 0x30)!)
            case 0x06F0...0x06F9: // Eastern Arabic-Indic digits ۰-۹
                out.append(Unicode.Scalar(scalar.value - 0x06F0 + 0x30)!)
            case 0x066B: out.append(".") // Arabic decimal separator ٫
            case 0x066C: out.append(",") // Arabic thousands separator ٬
            // Android maps exactly these: a space, zero-width space, LRM and RLM. (Its
            // source lists the plain space three times, so a no-break space is *not*
            // mapped; kept that way for parity. See CLAUDE.md, Android quirks.)
            case 0x20, 0x200B, 0x200E, 0x200F: out.append(" ")
            default: out.append(scalar)
            }
        }
        // Kotlin: replace(Regex("\\s+"), " ").trim() — `\s` is ASCII, trim is Unicode.
        var collapsed = String.UnicodeScalarView()
        var inRun = false
        for scalar in out {
            if KotlinText.isRegexSpace(scalar) {
                if !inRun { collapsed.append(" ") }
                inRun = true
            } else {
                collapsed.append(scalar)
                inRun = false
            }
        }
        return KotlinText.trim(String(collapsed))
    }

    /// Kotlin: `latin(text).replace(",", "").toBigDecimalOrNull()`.
    public static func decimal(_ text: String) -> Decimal? {
        parseBigDecimal(latin(text).replacingOccurrences(of: ",", with: ""))
    }

    /// Java's `BigDecimal(String)` grammar, strictly: optional sign, digits with at most
    /// one point (at least one digit), optional exponent. Anything else is nil, where
    /// Foundation's `Decimal(string:)` would read a leading number out of "12abc".
    static func parseBigDecimal(_ s: String) -> Decimal? {
        let scalars = Array(s.unicodeScalars)
        var i = 0
        func isDigit(_ c: Unicode.Scalar) -> Bool { c.value >= 0x30 && c.value <= 0x39 }
        if i < scalars.count, scalars[i] == "+" || scalars[i] == "-" { i += 1 }
        var digits = 0, points = 0
        while i < scalars.count, isDigit(scalars[i]) || scalars[i] == "." {
            if scalars[i] == "." { points += 1 } else { digits += 1 }
            i += 1
        }
        guard digits > 0, points <= 1 else { return nil }
        if i < scalars.count, scalars[i] == "e" || scalars[i] == "E" {
            i += 1
            if i < scalars.count, scalars[i] == "+" || scalars[i] == "-" { i += 1 }
            var expDigits = 0
            while i < scalars.count, isDigit(scalars[i]) { expDigits += 1; i += 1 }
            guard expDigits > 0 else { return nil }
        }
        guard i == scalars.count else { return nil }
        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }
}
