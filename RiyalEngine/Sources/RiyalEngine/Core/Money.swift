import Foundation

/// Money is stored as integer minor units (baisa for OMR) to avoid floating point drift.
/// OMR and its Gulf siblings use 3 decimal places; most other currencies use 2.
///
/// Port of `core/Money.kt`. Formatting is done with integer arithmetic, which gives
/// exactly what Android's `DecimalFormat("#,##0.000", Locale.US)` gives, with no shared
/// formatter to lock.
public enum Money {

    private static let threeDecimals: Set<String> = ["OMR", "BHD", "KWD", "JOD", "TND", "IQD", "LYD"]

    public static func decimalsFor(_ currency: String) -> Int {
        threeDecimals.contains(currency.uppercased()) ? 3 : 2
    }

    /// Kotlin: `value.setScale(decimals, HALF_UP).unscaledValue().toLong()`.
    public static func toMinor(_ value: Decimal, _ currency: String) -> Int64 {
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, decimalsFor(currency), .plain)
        let scaled = rounded * pow10(decimalsFor(currency))
        return NSDecimalNumber(decimal: scaled).int64Value
    }

    public static func toMajor(_ minor: Int64, _ currency: String) -> Decimal {
        Decimal(
            sign: minor < 0 ? .minus : .plus,
            exponent: -decimalsFor(currency),
            significand: Decimal(minor.magnitude)
        )
    }

    /// `toMajor(...).toPlainString()` as Java writes it, scale kept: "12.500", "0.005".
    /// Swift's `Decimal` forgets trailing zeros, so the text is built from the digits.
    public static func toMajorPlain(_ minor: Int64, _ currency: String) -> String {
        let decimals = decimalsFor(currency)
        var digits = String(minor.magnitude)
        if decimals > 0 {
            if digits.count <= decimals { digits = String(repeating: "0", count: decimals - digits.count + 1) + digits }
            digits.insert(".", at: digits.index(digits.endIndex, offsetBy: -decimals))
        }
        return (minor < 0 ? "-" : "") + digits
    }

    /// "OMR 12.500".
    public static func format(_ minor: Int64, _ currency: String) -> String {
        "\(currency) \(formatAmount(minor, currency))"
    }

    /// Just the number: "269.907". For lines that have already said which currency they
    /// are in, where repeating the code on every figure is noise.
    public static func formatAmount(_ minor: Int64, _ currency: String) -> String {
        let decimals = decimalsFor(currency)
        let unit = UInt64(pow10Int(decimals))
        let magnitude = minor.magnitude
        let whole = String(magnitude / unit)
        let fraction = String(magnitude % unit)
        let padded = String(repeating: "0", count: decimals - fraction.count) + fraction
        return (minor < 0 ? "-" : "") + grouped(whole) + "." + padded
    }

    /// "− OMR 4.500" / "+ OMR 12.000" style, for transaction rows.
    public static func formatSigned(_ minor: Int64, _ currency: String, expense: Bool) -> String {
        (expense ? "\u{2212} " : "+ ") + format(minor, currency)
    }

    private static func grouped(_ digits: String) -> String {
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return out
    }

    private static func pow10Int(_ n: Int) -> Int64 {
        (0..<n).reduce(1) { acc, _ in acc * 10 }
    }

    private static func pow10(_ n: Int) -> Decimal {
        Decimal(sign: .plus, exponent: n, significand: 1)
    }
}
