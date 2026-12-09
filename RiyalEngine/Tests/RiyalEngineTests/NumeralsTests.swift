import Foundation
import Testing
@testable import RiyalEngine

/// Port of NumeralsTest.kt, plus the edges of Java's whitespace and BigDecimal rules.
@Suite struct NumeralsTests {
    @Test func arabicIndicDigitsBecomeLatin() {
        #expect(Numerals.latin("١٢٥٠٠") == "12500")
        #expect(Numerals.latin("۱۲۵۰۰") == "12500")
    }

    @Test func arabicSeparatorsBecomeLatin() {
        #expect(Numerals.latin("1٬234٫500") == "1,234.500")
    }

    @Test func anAmountTypedOnAnArabicKeyboardParses() {
        #expect(Numerals.decimal("١٢٫٥٠٠") == Decimal(string: "12.500"))
        #expect(Numerals.decimal("١٬٢٣٤٫٥٠٠") == Decimal(string: "1234.500"))
    }

    @Test func aLatinAmountStillParses() {
        #expect(Numerals.decimal(" 12.500 ") == Decimal(string: "12.500"))
        #expect(Numerals.decimal("1,234.500") == Decimal(string: "1234.500"))
    }

    @Test func wordsAreStillNotANumber() {
        #expect(Numerals.decimal("خمسة") == nil)
        #expect(Numerals.decimal("") == nil)
    }

    // Parity edges (not in the Kotlin test; they pin Java's behaviour).

    @Test func directionMarksAndZeroWidthSpacesBecomeSpacesAndCollapse() {
        #expect(Numerals.latin("12\u{200F}\u{200E}500") == "12 500")
        #expect(Numerals.latin("a \t\n b") == "a b")
    }

    @Test func aNoBreakSpaceStaysInsideButIsTrimmedAtTheEnds() {
        #expect(Numerals.latin("12\u{00A0}500") == "12\u{00A0}500")
        #expect(Numerals.latin("\u{00A0}12\u{00A0}") == "12")
    }

    @Test func bigDecimalGrammarIsStrict() {
        #expect(Numerals.decimal("12abc") == nil)
        #expect(Numerals.decimal("1.2.3") == nil)
        #expect(Numerals.decimal(".") == nil)
        #expect(Numerals.decimal("-") == nil)
        #expect(Numerals.decimal(".5") == Decimal(string: "0.5"))
        #expect(Numerals.decimal("5.") == Decimal(5))
        #expect(Numerals.decimal("-3") == Decimal(-3))
        #expect(Numerals.decimal("+3") == Decimal(3))
        #expect(Numerals.decimal("1e3") == Decimal(1000))
        #expect(Numerals.decimal("1e") == nil)
    }
}
