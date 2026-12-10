import Foundation

/// The arithmetic of Settings' exchange rates sheet (Android's `CurrencySheets.kt`): a rate
/// as the sheet writes it, and a rate the user typed, in the default currency, turned
/// into what the app stores (rials per unit).
public enum ExchangeRates {

    /// `rate.round(MathContext(4)).stripTrailingZeros().toPlainString()`: four significant
    /// digits, rounded half-up, no trailing zeros.
    public static func text(_ rate: Decimal) -> String {
        JavaDecimal.plain(JavaDecimal.round(rate, significantDigits: 4, mode: .plain))
    }

    /// What one unit of `code` is worth in `base`, written as the sheet shows it; nil for
    /// a currency the app does not know.
    public static func text(of code: String, in base: String) -> String? {
        Currencies.rate(from: code, to: base).map(text)
    }

    /// A rate typed as units of `base` per unit, as rials per unit (Android's
    /// `perBase.multiply(base.omrPerUnit, DECIMAL64)`). Nil for an unknown base.
    public static func omrPerUnit(perBase: Decimal, base: String) -> Decimal? {
        Currencies.of(base).map { JavaDecimal.multiply(perBase, $0.omrPerUnit) }
    }

    /// What the rate field holds, read as a rate: Arabic digits and grouping commas taken,
    /// nil unless it is above zero.
    public static func typed(_ text: String) -> Decimal? {
        guard let value = Numerals.decimal(text), value > 0 else { return nil }
        return value
    }
}
