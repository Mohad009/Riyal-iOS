import Testing
@testable import RiyalEngine

/// Amounts as `MoneyText` writes them (Android's `appendAmount`, `withCurrencySigns`): the
/// figure isolated left to right, a following sign outside the isolate, a leading one in.
@Suite struct MoneyWritingTests {

    let L = MoneyWriting.LRI, P = MoneyWriting.PDI, N = MoneyWriting.NARROW_SPACE, M = MoneyWriting.MINUS

    @Test func theRialSignFollowsTheFigureOutsideItsIsolate() {
        #expect(MoneyWriting.amount(-12_500, "OMR", sign: .OUT) == [.text(L + M + "12.500" + P + N), .sign("OMR")])
        #expect(MoneyWriting.amount(12_500, "OMR", sign: .IN) == [.text(L + "+12.500" + P + N), .sign("OMR")])
    }

    @Test func aBalanceShowsASignOnlyBelowZero() {
        #expect(MoneyWriting.amount(12_500, "OMR") == [.text(L + "12.500" + P + N), .sign("OMR")])
        #expect(MoneyWriting.amount(-12_500, "OMR") == [.text(L + M + "12.500" + P + N), .sign("OMR")])
        #expect(MoneyWriting.amount(-12_500, "OMR", sign: .NONE) == [.text(L + "12.500" + P + N), .sign("OMR")])
    }

    @Test func aLeadingSignIsPartOfTheFigure() {
        // Drawn (the euro), written (the dollar), and written in letters, which takes a space.
        #expect(MoneyWriting.amount(-500, "EUR") == [.text(L + M), .sign("EUR"), .text("5.00" + P)])
        #expect(MoneyWriting.amount(999, "USD") == [.text(L + "$9.99" + P)])
        let rupees = Money.formatAmount(120_000, "PKR")
        #expect(MoneyWriting.amount(120_000, "PKR") == [.text(L + "Rs " + rupees + P)])
    }

    @Test func aFollowingSignWithNoDrawingIsWritten() {
        #expect(MoneyWriting.amount(100, "QAR") == [.text(L + "1.00" + P + N + "QR")])
    }

    @Test func anUnknownCurrencyKeepsItsCodeInsideTheIsolate() {
        let figure = Money.formatAmount(1_000, "XYZ")
        #expect(MoneyWriting.amount(1_000, "XYZ") == [.text(L + "XYZ " + figure + P)])
    }

    @Test func aScreenReaderHearsTheFigureAndTheCode() {
        #expect(MoneyWriting.spoken(-12_500, "OMR", sign: .OUT) == M + "12.500 OMR")
    }

    @Test func amountsInASentenceBecomeFiguresWithSigns() {
        #expect(MoneyWriting.sentence("Over by OMR 4.500 this month")
            == [.text("Over by " + L + "4.500" + P + N), .sign("OMR"), .text(" this month")])
        // Already isolated and signed, as Money.format and a sign make it.
        #expect(MoneyWriting.sentence("Spent " + L + M + "OMR 1,204.500" + P + ".")
            == [.text("Spent " + L + M + "1,204.500" + P + N), .sign("OMR"), .text(".")])
        #expect(MoneyWriting.sentence("OMR 1.000 and EUR 2.00")
            == [.text(L + "1.000" + P + N), .sign("OMR"), .text(" and " + L), .sign("EUR"), .text("2.00" + P)])
    }

    /// iOS puts "OMR 270.000" into an Arabic sentence inside an isolate that reads left to
    /// right for want of a letter: the amount turns itself, so its sign stays left of it.
    @Test func inArabicAnAmountInASentenceSaysItsOwnDirection() {
        let F = "\u{2068}", R = MoneyWriting.RLI
        #expect(MoneyWriting.sentence("من " + F + "OMR 270.000" + P, rightToLeft: true)
            == [.text("من " + F + R + L + "270.000" + P + N), .sign("OMR"), .text(P + P)])
        // A sign in front of its figure is part of it, either way round.
        #expect(MoneyWriting.sentence("من USD 9.99", rightToLeft: true) == [.text("من " + L + "$9.99" + P)])
    }

    @Test func halfAnIsolateIsLeftInTheText() {
        // Only the opening mark was matched: it stays where it was, and the amount brings
        // its own pair.
        #expect(MoneyWriting.sentence("a " + L + "OMR 1.000 b")
            == [.text("a " + L + L + "1.000" + P + N), .sign("OMR"), .text(" b")])
    }

    @Test func codesThatAreNoCurrencyAreLeftAlone() {
        #expect(MoneyWriting.sentence("ABC 5 and nothing else") == [.text("ABC 5 and nothing else")])
        #expect(MoneyWriting.sentence("") == [])
    }

    @Test func everyDrawnSignHasItsPath() {
        for info in Currencies.builtIn {
            guard let symbol = info.symbol else { continue }
            #expect(SignPaths.all[symbol] != nil, "\(info.code): \(symbol)")
        }
    }
}
