import Foundation

/// One currency the app knows how to name, flag and convert. Port of `CurrencyInfo`.
///
/// `omrPerUnit` is the whole of the exchange model: how many Omani rials one unit is
/// worth. Every conversion goes through the rial.
public struct CurrencyInfo: Hashable, Sendable {
    public let code: String
    /// ISO 3166 region whose flag stands for the currency ("EU" for the euro).
    public let region: String
    /// String key of its name (`cur_omr`), as on Android.
    public let nameKey: String
    public var omrPerUnit: Decimal
    /// A rate fixed by a central bank (the rial to the dollar at 0.3845 since 1986, and
    /// most of the Gulf): exact, and not the user's to edit.
    public let pegged: Bool
    /// Asset name of the currency's own sign, where it has one (`ic_cur_omr`).
    public let symbol: String?
    /// Width over height of `symbol`.
    public let symbolAspect: Double
    /// What stands in for the sign when there is no vector for it: "$", "KD".
    public let glyph: String
    /// Whether the sign follows the figure, as the Gulf signs do, or leads it ("$9.99").
    public let symbolAfter: Bool

    /// The region's flag as an emoji: two regional-indicator letters.
    public var flag: String {
        var out = String.UnicodeScalarView()
        for c in region.uppercased().unicodeScalars {
            if let s = Unicode.Scalar(0x1F1E6 + c.value - 0x41) { out.append(s) }
        }
        return String(out)
    }
}

/// The currencies the pickers offer, and what each is worth in rials. Port of
/// `core/Currencies.kt`.
///
/// Purchases from abroad arrive in a message that names no rial ("USD 9.99"). They are
/// converted into the account's own currency at these rates, and the original figure is
/// kept on the record.
public enum Currencies {

    /// The rial's own peg: one US dollar is 0.3845 rials.
    private static let usdPeg = Decimal(string: "0.3845")!

    private static func perDollar(_ unitsPerUsd: String) -> Decimal {
        JavaDecimal.divide(usdPeg, Decimal(string: unitsPerUsd)!)
    }

    private static func info(
        _ code: String, _ region: String, _ name: String, _ omr: Decimal, _ pegged: Bool,
        _ glyph: String, _ after: Bool, symbol: String? = nil, aspect: Double = 1
    ) -> CurrencyInfo {
        CurrencyInfo(code: code, region: region, nameKey: name, omrPerUnit: omr, pegged: pegged,
                     symbol: symbol, symbolAspect: aspect, glyph: glyph, symbolAfter: after)
    }

    /// Display order: the rial, then the Gulf and the dollar, then the currencies people
    /// in Oman most often send money home in or shop online with. Floating rates are
    /// reference values; each can be overridden in Settings.
    public static let builtIn: [CurrencyInfo] = [
        info("OMR", "OM", "cur_omr", 1, true, "ر.ع.", true, symbol: "ic_cur_omr", aspect: 1.7862),
        info("USD", "US", "cur_usd", usdPeg, true, "$", false),
        info("AED", "AE", "cur_aed", perDollar("3.6725"), true, "د.إ", true, symbol: "ic_cur_aed", aspect: 1.1494),
        info("SAR", "SA", "cur_sar", perDollar("3.75"), true, "ر.س", true, symbol: "ic_cur_sar", aspect: 0.8947),
        info("QAR", "QA", "cur_qar", perDollar("3.64"), true, "QR", true),
        info("BHD", "BH", "cur_bhd", perDollar("0.376"), true, "BD", true),
        info("JOD", "JO", "cur_jod", perDollar("0.709"), true, "JD", true),
        info("KWD", "KW", "cur_kwd", perDollar("0.3070"), false, "KD", true),
        info("EUR", "EU", "cur_eur", perDollar("0.8600"), false, "€", false, symbol: "ic_cur_eur", aspect: 0.75),
        info("GBP", "GB", "cur_gbp", perDollar("0.7450"), false, "£", false, symbol: "ic_cur_gbp", aspect: 0.6506),
        info("INR", "IN", "cur_inr", perDollar("88.00"), false, "₹", false, symbol: "ic_cur_inr", aspect: 0.68),
        info("PKR", "PK", "cur_pkr", perDollar("281.0"), false, "Rs", false),
        info("BDT", "BD", "cur_bdt", perDollar("122.0"), false, "৳", false),
        info("PHP", "PH", "cur_php", perDollar("58.00"), false, "₱", false),
        info("EGP", "EG", "cur_egp", perDollar("48.50"), false, "E£", false),
        info("LKR", "LK", "cur_lkr", perDollar("300.0"), false, "Rs", false),
        info("NPR", "NP", "cur_npr", perDollar("141.0"), false, "Rs", false),
        info("TRY", "TR", "cur_try", perDollar("41.50"), false, "₺", false, symbol: "ic_cur_try", aspect: 0.7478),
        info("CNY", "CN", "cur_cny", perDollar("7.150"), false, "¥", false, symbol: "ic_cur_yen", aspect: 0.7103),
    ]

    private static let byCode: [String: CurrencyInfo] =
        Dictionary(uniqueKeysWithValues: builtIn.map { ($0.code, $0) })

    private final class Overrides: @unchecked Sendable {
        let lock = NSLock()
        var rates: [String: Decimal] = [:]
    }

    private static let overrides = Overrides()

    private static var currentOverrides: [String: Decimal] {
        overrides.lock.lock()
        defer { overrides.lock.unlock() }
        return overrides.rates
    }

    /// User-set rates for floating currencies, OMR per unit. Pegged ones are never overridden.
    public static func setOverrides(_ rates: [String: Decimal]) {
        let kept = rates.filter { code, rate in rate > 0 && byCode[code]?.pegged == false }
        overrides.lock.lock()
        overrides.rates = kept
        overrides.lock.unlock()
    }

    public static var all: [CurrencyInfo] {
        let o = currentOverrides
        return builtIn.map { c in
            guard let rate = o[c.code] else { return c }
            var copy = c
            copy.omrPerUnit = rate
            return copy
        }
    }

    public static func of(_ code: String) -> CurrencyInfo? {
        guard var c = byCode[code.uppercased()] else { return nil }
        if let rate = currentOverrides[c.code] { c.omrPerUnit = rate }
        return c
    }

    /// The flag for a code, or "" for one the app does not know.
    public static func flagOf(_ code: String) -> String { of(code)?.flag ?? "" }

    public static func isOverridden(_ code: String) -> Bool {
        currentOverrides[code.uppercased()] != nil
    }

    /// The rates in force, as one stable string: part of what a scan's records depend on.
    public static func fingerprint() -> String {
        currentOverrides.sorted { $0.key < $1.key }
            .map { "\($0.key)=\(JavaDecimal.plain($0.value))" }
            .joined(separator: ",")
    }

    /// `minor` units of `from` in `to`, rounded half-up to `to`'s own minor unit. Nil when
    /// either currency is unknown: never an invented rate.
    public static func convert(_ minor: Int64, from: String, to: String) -> Int64? {
        if from.caseInsensitiveCompare(to) == .orderedSame { return minor }
        guard let a = of(from), let b = of(to) else { return nil }
        let major = Money.toMajor(minor, a.code)
        let inOmr = JavaDecimal.multiply(major, a.omrPerUnit)
        let inTarget = JavaDecimal.divide(inOmr, b.omrPerUnit)
        return Money.toMinor(JavaDecimal.setScale(inTarget, Money.decimalsFor(b.code), .plain), b.code)
    }

    /// How many units of `to` one unit of `from` buys.
    public static func rate(from: String, to: String) -> Decimal? {
        guard let a = of(from), let b = of(to) else { return nil }
        return JavaDecimal.divide(a.omrPerUnit, b.omrPerUnit)
    }

    /// "CODE=rate" lines, the shape the overrides are stored in.
    public static func encode(_ rates: [String: Decimal]) -> Set<String> {
        Set(rates.map { "\($0.key)=\(JavaDecimal.plain($0.value))" })
    }

    public static func decode(_ lines: Set<String>) -> [String: Decimal] {
        var out: [String: Decimal] = [:]
        for line in lines {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let code = KotlinText.trim(String(line[..<eq])).uppercased()
            guard let rate = Numerals.parseBigDecimal(KotlinText.trim(String(line[line.index(after: eq)...]))) else { continue }
            if !code.isEmpty, rate > 0 { out[code] = rate }
        }
        return out
    }
}
