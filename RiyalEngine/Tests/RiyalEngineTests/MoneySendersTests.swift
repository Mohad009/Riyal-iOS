import Testing
@testable import RiyalEngine

/// MoneySendersTest.kt: a sender the gate leaves out, judged by what it sends. Made-up.
@Suite struct MoneySendersTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")
    let hour: Int64 = 3_600_000
    let base: Int64 = 1_800_000_000_000

    func seen(_ i: Int, _ body: String) -> MoneySenders.Seen {
        MoneySenders.seen("m\(i)", base + Int64(i) * hour, body, parser)
    }

    func walletPayment(_ i: Int, _ amount: String, _ balance: String) -> MoneySenders.Seen {
        seen(i, "Your Example Pay card was used to pay OMR \(amount) to EXAMPLE CAFE on 0\(i)/02/2026. " +
            "Available balance OMR \(balance).")
    }

    @Test func aWalletWhoseBalanceMovesByEachPaymentLooksLikeMoney() {
        let e = MoneySenders.evidence("ExamplePay", [walletPayment(1, "4.500", "20.000"), walletPayment(2, "2.000", "18.000"),
                                                     walletPayment(3, "3.250", "14.750")], nil)
        #expect(e.messages == 3)
        #expect(e.withBalance == 3)
        #expect(e.proofs == 2)
        #expect(e.looksLikeMoney)
    }

    @Test func advertsAndBillsQuoteAmountsButNoBalanceThatMoves() {
        let e = MoneySenders.evidence("ExampleTel", [
            seen(1, "Win cash prizes up to OMR 60,000! Recharge now and enter the draw."),
            seen(2, "Your bill of OMR 12.500 is due on 05/03/2026. Pay now to avoid suspension."),
            seen(3, "Get 10GB for only OMR 3.000 this weekend. Dial *123#"),
            seen(4, "Your bill of OMR 11.900 is due on 05/04/2026. Pay now to avoid suspension."),
            seen(5, "Thank you for your payment of OMR 12.500."),
        ], nil)
        #expect(e.proofs == 0)
        #expect(!e.looksLikeMoney)
    }

    @Test func messagesWithoutAnAmountAreCountedButNotParsed() {
        #expect(seen(1, "Your one-time code is 4821. Do not share it.").amountMinor == nil)
        #expect(!MoneySenders.mightBeMoney("Your one-time code is 4821."))
        #expect(MoneySenders.mightBeMoney("Paid OMR 4.500 at EXAMPLE CAFE"))
    }

    @Test func aLaterScanGoesOnFromWhereTheLastOneLeftTheBalance() {
        let first = MoneySenders.evidence("ExamplePay", [walletPayment(1, "4.500", "20.000")], nil)
        #expect(first.proofs == 0)
        #expect(!first.looksLikeMoney)
        let later = MoneySenders.evidence("ExamplePay", [walletPayment(1, "4.500", "20.000"), walletPayment(2, "2.000", "18.000"),
                                                         walletPayment(3, "3.250", "14.750")], first)
        #expect(later.messages == 3)
        #expect(later.proofs == 2)
        #expect(later.looksLikeMoney)
    }

    @Test func quotingABalanceOftenEnoughIsReasonToAskToo() {
        let e = MoneySenders.evidence("ExamplePay", [walletPayment(1, "4.500", "20.000"), walletPayment(2, "2.000", "17.500"),
                                                     walletPayment(3, "3.250", "13.000")], nil)
        #expect(e.proofs == 0)
        #expect(e.looksLikeMoney)
    }
}
