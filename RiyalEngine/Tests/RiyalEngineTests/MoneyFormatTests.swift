import Foundation
import Testing
@testable import RiyalEngine

/// Port of MoneyFormatTest.kt.
@Suite struct MoneyFormatTests {
    @Test func threeDecimalCurrenciesKeepThreePlaces() {
        #expect(Money.format(4500, "OMR") == "OMR 4.500")
        #expect(Money.format(395, "OMR") == "OMR 0.395")
        #expect(Money.format(1000, "BHD") == "BHD 1.000")
        #expect(Money.format(12345, "KWD") == "KWD 12.345")
    }

    @Test func twoDecimalCurrenciesKeepTwoPlaces() {
        #expect(Money.format(1499, "USD") == "USD 14.99")
        #expect(Money.format(3500, "SAR") == "SAR 35.00")
        #expect(Money.format(5, "AED") == "AED 0.05")
    }

    @Test func thousandsSeparators() {
        #expect(Money.format(1_234_567, "OMR") == "OMR 1,234.567")
        #expect(Money.format(100_000_000, "USD") == "USD 1,000,000.00")
    }

    @Test func formatAmountDropsTheCodeButNotTheDigits() {
        #expect(Money.formatAmount(4500, "OMR") == "4.500")
        #expect(Money.formatAmount(1499, "USD") == "14.99")
        #expect(Money.formatAmount(1_234_567, "OMR") == "1,234.567")
    }

    @Test func signedAmountsKeepTheirSignAndSpacing() {
        #expect(Money.formatSigned(4500, "OMR", expense: true) == "\u{2212} OMR 4.500")
        #expect(Money.formatSigned(4500, "OMR", expense: false) == "+ OMR 4.500")
    }

    @Test func zeroAndNegativeMinorUnitsFormatCleanly() {
        #expect(Money.format(0, "OMR") == "OMR 0.000")
        #expect(Money.format(0, "USD") == "USD 0.00")
        #expect(Money.format(-4500, "OMR") == "OMR -4.500")
    }

    @Test func currencyCodeCaseDoesNotChangeTheDecimals() {
        #expect(Money.decimalsFor("omr") == 3)
        #expect(Money.decimalsFor("usd") == 2)
    }

    @Test func concurrentFormattingNeverMixesResults() async {
        await withTaskGroup(of: Bool.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    (0..<2000).allSatisfy { i in
                        let n = Int64(worker * 2000 + i)
                        return Money.format(n, "OMR") == "OMR " + Self.dp(n, 3)
                            && Money.format(n, "USD") == "USD " + Self.dp(n, 2)
                    }
                }
            }
            for await ok in group { #expect(ok) }
        }
    }

    /// The test's own independent formatter, as in the Kotlin test.
    static func dp(_ minor: Int64, _ places: Int) -> String {
        let unit = Int64(places == 3 ? 1000 : 100)
        let whole = String(String(minor / unit).reversed())
        let chunks = stride(from: 0, to: whole.count, by: 3).map { start -> String in
            let s = whole.index(whole.startIndex, offsetBy: start)
            let e = whole.index(s, offsetBy: min(3, whole.count - start))
            return String(whole[s..<e])
        }
        let fraction = String(minor % unit)
        return String(chunks.joined(separator: ",").reversed()) + "."
            + String(repeating: "0", count: places - fraction.count) + fraction
    }

    @Test func toMinorRoundsHalfUp() {
        #expect(Money.toMinor(Decimal(string: "1.2345")!, "OMR") == 1235)
        #expect(Money.toMinor(Decimal(string: "1.2344")!, "OMR") == 1234)
        #expect(Money.toMinor(Decimal(string: "14.995")!, "USD") == 1500)
        #expect(Money.toMinor(Decimal(string: "12.5")!, "OMR") == 12500)
        #expect(Money.toMinor(Decimal(string: "-1.2345")!, "OMR") == -1235)
    }

    @Test func toMajorIsExact() {
        #expect(Money.toMajor(4500, "OMR") == Decimal(string: "4.5"))
        #expect(Money.toMajor(-1499, "USD") == Decimal(string: "-14.99"))
        #expect(Money.toMajor(Money.toMinor(Decimal(string: "1234.567")!, "OMR"), "OMR") == Decimal(string: "1234.567"))
    }
}
