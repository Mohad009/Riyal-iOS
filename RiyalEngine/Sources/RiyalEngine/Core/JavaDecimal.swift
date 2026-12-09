import Foundation

/// `java.math.BigDecimal` arithmetic where Foundation's `Decimal` would round differently,
/// so conversions give Android's exact figures.
enum JavaDecimal {
    /// Java's `MathContext.DECIMAL64`: 16 significant digits, rounded half-even.
    static let decimal64Digits = 16

    static func multiply(_ a: Decimal, _ b: Decimal) -> Decimal {
        round(a * b, significantDigits: decimal64Digits, mode: .bankers)
    }

    static func divide(_ a: Decimal, _ b: Decimal) -> Decimal {
        round(a / b, significantDigits: decimal64Digits, mode: .bankers)
    }

    /// `setScale(scale, mode)`.
    static func setScale(_ value: Decimal, _ scale: Int, _ mode: NSDecimalNumber.RoundingMode) -> Decimal {
        var input = value
        var out = Decimal()
        NSDecimalRound(&out, &input, scale, mode)
        return out
    }

    static func round(_ value: Decimal, significantDigits: Int, mode: NSDecimalNumber.RoundingMode) -> Decimal {
        if value.isZero || value.isNaN { return value }
        let digits = String(describing: value.significand.magnitude).filter(\.isNumber).count
        let integerDigits = digits + Int(value.exponent)
        return setScale(value, significantDigits - integerDigits, mode)
    }

    /// `toPlainString()`, without Java's trailing zeros (Decimal keeps no scale).
    static func plain(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }
}
