import Foundation
import Testing
@testable import RiyalEngine

extension SharedState {
/// Port of CurrenciesTest.kt. Serialized: the overrides are shared state.
@Suite(.serialized) struct CurrenciesTests {
    init() { Currencies.setOverrides([:]) }

    @Test func aSteamGameInDollarsIsCountedInRialsAtThePeg() {
        // 9.99 x 0.3845 = 3.841155, rounded to the baisa.
        #expect(Currencies.convert(999, from: "USD", to: "OMR") == 3_841)
    }

    @Test func theGulfCurrenciesConvertThroughTheirOwnDollarPegs() {
        // 100 SAR = 100 x 0.3845 / 3.75 = 10.2533 OMR
        #expect(Currencies.convert(10_000, from: "SAR", to: "OMR") == 10_253)
        // 36.73 AED = 36.73 x 0.3845 / 3.6725 = 3.8455 OMR
        #expect(Currencies.convert(3_673, from: "AED", to: "OMR") == 3_846)
    }

    @Test func rialsGoTheOtherWayTooInTheTargetsOwnMinorUnit() {
        // 1 OMR = 2.6008 USD, two decimals.
        #expect(Currencies.convert(1_000, from: "OMR", to: "USD") == 260)
    }

    @Test func theSameCurrencyIsNotConvertedAtAll() {
        #expect(Currencies.convert(12_345, from: "OMR", to: "OMR") == 12_345)
        #expect(Currencies.convert(12_345, from: "omr", to: "OMR") == 12_345)
    }

    @Test func aCurrencyTheAppDoesNotKnowIsLeftAloneRatherThanGuessed() {
        #expect(Currencies.convert(1_000, from: "XYZ", to: "OMR") == nil)
    }

    @Test func aCorrectedRateIsUsedForAFloatingCurrency() {
        Currencies.setOverrides(["EUR": Decimal(string: "0.5")!])
        defer { Currencies.setOverrides([:]) }
        #expect(Currencies.convert(1_000, from: "EUR", to: "OMR") == 5_000)
        #expect(Currencies.isOverridden("EUR"))
        #expect(Currencies.fingerprint() == "EUR=0.5")
    }

    @Test func aPeggedRateCannotBeOverridden() {
        Currencies.setOverrides(["USD": 1])
        defer { Currencies.setOverrides([:]) }
        #expect(!Currencies.isOverridden("USD"))
        #expect(Currencies.convert(999, from: "USD", to: "OMR") == 3_841)
    }

    @Test func overridesSurviveBeingStoredAndReadBack() {
        let rates = ["EUR": Decimal(string: "0.4471")!, "GBP": Decimal(string: "0.512")!]
        #expect(Currencies.decode(Currencies.encode(rates)) == rates)
    }

    @Test func badLinesAreSkippedWhenReadBack() {
        #expect(Currencies.decode(["EUR", "=0.4", "GBP=abc", "INR=-1", " try = 0.01 "]) == ["TRY": Decimal(string: "0.01")!])
    }

    @Test func theRialCarriesItsFlagAndItsNewSign() {
        let omr = Currencies.of("OMR")!
        #expect(omr.flag == "🇴🇲")
        #expect(omr.symbol != nil)
        #expect(omr.symbolAfter)
    }

    // ExchangeRates (Settings' rates sheet; Android has no tests for it).

    @Test func aRateIsWrittenToFourFiguresRoundedHalfUpWithoutTrailingZeros() {
        #expect(ExchangeRates.text(Decimal(string: "0.1025333333333333")!) == "0.1025")
        #expect(ExchangeRates.text(Decimal(string: "0.00012345")!) == "0.0001235")
        #expect(ExchangeRates.text(Decimal(string: "1.50")!) == "1.5")
        #expect(ExchangeRates.text(1000) == "1000")
    }

    @Test func eachCurrencyIsWrittenInTheDefaultOne() {
        #expect(ExchangeRates.text(of: "USD", in: "OMR") == "0.3845")
        // 1 / 0.3845 = 2.60078...
        #expect(ExchangeRates.text(of: "OMR", in: "USD") == "2.601")
        #expect(ExchangeRates.text(of: "XXX", in: "OMR") == nil)
    }

    @Test func aRateTypedInTheDefaultCurrencyIsStoredInRials() {
        #expect(ExchangeRates.omrPerUnit(perBase: Decimal(string: "0.45")!, base: "OMR") == Decimal(string: "0.45"))
        // A euro at 1.16 dollars is 1.16 x 0.3845 rials.
        #expect(ExchangeRates.omrPerUnit(perBase: Decimal(string: "1.16")!, base: "USD") == Decimal(string: "0.44602"))
        #expect(ExchangeRates.omrPerUnit(perBase: 1, base: "XXX") == nil)
    }

    @Test func onlyARateAboveZeroIsTaken() {
        #expect(ExchangeRates.typed("1,234.5") == Decimal(string: "1234.5"))
        #expect(ExchangeRates.typed("١٢") == 12)
        #expect(ExchangeRates.typed("0") == nil)
        #expect(ExchangeRates.typed("-2") == nil)
        #expect(ExchangeRates.typed("abc") == nil)
    }

    @Test func aSavedRateIsWhatTheSheetThenShows() {
        Currencies.setOverrides(["EUR": ExchangeRates.omrPerUnit(perBase: Decimal(string: "1.2")!, base: "USD")!])
        defer { Currencies.setOverrides([:]) }
        #expect(Currencies.isOverridden("EUR"))
        #expect(ExchangeRates.text(of: "EUR", in: "USD") == "1.2")
    }

    @Test func derivedRatesKeepJavasSixteenDigits() {
        // 0.3845 / 3.75 in DECIMAL64.
        #expect(Currencies.of("SAR")!.omrPerUnit == Decimal(string: "0.1025333333333333"))
        #expect(Currencies.of("EUR")!.flag == "🇪🇺")
    }
}
}
