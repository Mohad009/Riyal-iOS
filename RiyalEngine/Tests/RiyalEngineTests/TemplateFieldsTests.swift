import Testing
@testable import RiyalEngine

/// TemplateFieldsTest.kt: where a kind of message keeps its facts, shown by the user or
/// worked out from its balances. Made-up messages and figures.
@Suite struct TemplateFieldsTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")

    func parsed(_ r: SmsParser.Result) throws -> SmsParser.Parsed {
        try #require(r.parsed, "expected Parsed, got \(r)")
    }

    /// A card that calls its balance a limit, which the reader does not take for one.
    func limit(_ amount: String, _ left: String) -> String {
        "Purchase of OMR \(amount) at EXAMPLE CAFE. Available limit OMR \(left)"
    }

    @Test func theBalanceAKindKeepsWhereTheRulesDoNotLook() throws {
        let plain = try parsed(parser.parse(limit("5.000", "95.000")))
        #expect(plain.amountMinor == 5_000)
        #expect(plain.balanceMinor == nil)

        let placed = try parsed(parser.parse(limit("5.000", "95.000"), TemplateFields(balance: 1)))
        #expect(placed.amountMinor == 5_000)
        #expect(placed.balanceMinor == 95_000)
    }

    @Test func anAmountTheRulesTookForABalance() throws {
        let body = "Your balance changed: OMR 5.000 spent. Balance OMR 95.000"
        #expect(parser.parse(body).skipped != nil)

        let fields = TemplateFields(amount: 0, balance: 1)
        let asked = try #require(parser.parse(body, fields).needsReview)
        #expect(asked.amountMinor == 5_000)
        let read = try #require(parser.parseAs(body, .EXPENSE, fields))
        #expect(read.amountMinor == 5_000)
        #expect(read.balanceMinor == 95_000)
    }

    @Test func noBalanceWhereTheKindQuotesNone() throws {
        let body = "Paid OMR 5.000 to EXAMPLE CAFE. Bal reward points OMR 1.000"
        #expect(try parsed(parser.parse(body)).balanceMinor != nil)
        #expect(try parsed(parser.parse(body, TemplateFields(balance: TemplateFields.NO_BALANCE))).balanceMinor == nil)
    }

    @Test func theAmountsAreOfferedInTheOrderTheMessageQuotesThem() {
        let choices = parser.amountChoices(limit("5.000", "95.000"))
        #expect(choices.map(\.minor) == [5_000, 95_000])
        #expect(choices.map(\.currency) == ["OMR", "OMR"])
    }

    @Test func aShopShownOnceIsReadTheSameWayInTheNextMessageOfTheKind() throws {
        func alert(_ shop: String, _ amount: String) -> String {
            "عزيزي المستخدم، تم استخدام بطاقتك رقم XX1234 لدفع مبلغ \(amount) OMR إلى \(shop) بتاريخ 03/02/2026."
        }
        let first = alert("EXAMPLE CAFE AND TRADIN", "4.500")
        #expect(parser.shopChoices(first).contains("EXAMPLE CAFE AND TRADIN"))
        let fields = try #require(parser.placeShop(first, "EXAMPLE CAFE AND TRADIN", TemplateFields()))
        #expect(fields.shopAfter == "إلى")
        #expect(fields.shopUntil == "بتاريخ")

        let next = try parsed(parser.parse(alert("EXAMPLE GROCERY", "2.250"), fields))
        #expect(next.merchant == "EXAMPLE GROCERY")
    }

    @Test func aShopNamedWithNoWordInFrontInEnglish() throws {
        func alert(_ shop: String, _ amount: String) -> String { "Your card was used for OMR \(amount) \(shop) on 03/02/2026" }
        let first = alert("EXAMPLE STORE", "5.000")
        #expect(parser.shopChoices(first).contains("EXAMPLE STORE"))
        let fields = try #require(parser.placeShop(first, "EXAMPLE STORE", TemplateFields()))
        let next = try #require(parser.parseAs(alert("EXAMPLE SHOP", "7.250"), .EXPENSE, fields))
        #expect(next.merchant == "EXAMPLE SHOP")
        #expect(next.amountMinor == 7_250)
    }

    @Test func nobodyNamedWhenTheUserSaysSo() throws {
        let body = "Paid OMR 5.000 to EXAMPLE CAFE"
        #expect(try parsed(parser.parse(body)).merchant == "EXAMPLE CAFE")
        #expect(try parsed(parser.parse(body, TemplateFields(noShop: true))).merchant == nil)
    }

    let key = "examplecard|purchase of ¤ at @ available limit ¤"

    func sample(_ at: Int64, _ body: String) throws -> FieldInference.Sample {
        let amounts = parser.amountChoices(body)
        let read = try parsed(parser.parse(body))
        let amountAt = FieldInference.indexOf(amounts, read.amountMinor, read.currency)
        return FieldInference.Sample(
            key: key, atMillis: at, amounts: amounts, readAmount: amountAt,
            readBalance: FieldInference.indexOf(amounts, read.balanceMinor, read.balanceCurrency, not: amountAt))
    }

    @Test func theBalancesShowWhichAmountMovedAndWhichIsTheBalanceAfterIt() throws {
        let samples = [
            try sample(1, limit("5.000", "95.000")),
            try sample(2, limit("2.000", "93.000")),
            try sample(3, limit("3.000", "90.000")),
        ]
        let fields = try #require(FieldInference.infer(samples)[key])
        #expect(fields.amount == 0)
        #expect(fields.balance == 1)
    }

    @Test func nothingIsLearnedWhereTheReaderAlreadyReadsItSo() throws {
        func bal(_ amount: String, _ left: String) -> String { "Purchase of OMR \(amount) at EXAMPLE CAFE. Avl Bal OMR \(left)" }
        let samples = [try sample(1, bal("5.000", "95.000")), try sample(2, bal("2.000", "93.000")), try sample(3, bal("3.000", "90.000"))]
        #expect(FieldInference.infer(samples).isEmpty)
    }

    @Test func oneCoincidenceTeachesNothing() throws {
        let samples = [
            try sample(1, limit("5.000", "95.000")),
            try sample(2, limit("2.000", "93.000")),
            // A fee nobody texted about came between: the chain breaks here.
            try sample(3, limit("3.000", "89.500")),
        ]
        #expect(FieldInference.infer(samples).isEmpty)
    }
}
