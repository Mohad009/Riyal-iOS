import Testing
@testable import RiyalEngine

/// "Read wrong? Show Riyal": the record's message offered as amounts and names to pick, and
/// only what the user moved saved for its kind. Android has no tests for `ReadingChoices`;
/// these are our own, with made-up messages.
@Suite struct ReadingChoicesTests {

    /// A card that calls its balance a limit, which the reader does not take for one.
    let limit = "Purchase of OMR 5.000 at EXAMPLE CAFE. Available limit OMR 95.000"
    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")

    @Test func itStartsFromHowTheReaderTookIt() {
        let choices = ReadingChoices(limit, defaultCurrency: "OMR")
        #expect(choices.amounts.map(\.minor) == [5_000, 95_000])
        #expect(choices.worthAsking)
        let start = choices.start(5_000, "OMR", "example cafe")
        #expect(start.amount == 0)
        // "limit" is not a balance word, so the reader saw none.
        #expect(start.balance == TemplateFields.NO_BALANCE)
        #expect(start.shop == nil || start.shop?.caseInsensitiveCompare("example cafe") == .orderedSame)
        #expect(!start.noShop)
    }

    @Test func nothingMovedSavesNothing() {
        let choices = ReadingChoices(limit, defaultCurrency: "OMR")
        let start = choices.start(5_000, "OMR", nil)
        #expect(choices.fields(start, start) == nil)
        // A message the reader found no amount in keeps the one picked, moved or not.
        #expect(choices.fields(start, start, amountNeeded: true)?.amount == 0)
    }

    @Test func aBalanceShownIsReadInTheNextMessageOfTheKind() throws {
        let choices = ReadingChoices(limit, defaultCurrency: "OMR")
        let start = choices.start(5_000, "OMR", nil)
        var pick = start
        pick.balance = 1
        let fields = try #require(choices.fields(start, pick))
        #expect(fields.amount == nil)
        #expect(fields.balance == 1)
        let next = try #require(parser.parse("Purchase of OMR 7.250 at EXAMPLE SHOP. Available limit OMR 87.750", fields).parsed)
        #expect(next.amountMinor == 7_250)
        #expect(next.balanceMinor == 87_750)
    }

    @Test func anAmountCannotBeItsOwnBalance() {
        let pick = ReadingPick(amount: 0, balance: 1).choosingAmount(1)
        #expect(pick.amount == 1)
        #expect(pick.balance == TemplateFields.NO_BALANCE)
        #expect(ReadingPick(amount: 0, balance: 2).choosingAmount(1).balance == 2)
    }

    @Test func noShopIsSavedOnlyWhenItIsNew() throws {
        let choices = ReadingChoices(limit, defaultCurrency: "OMR")
        let start = choices.start(5_000, "OMR", nil)
        var pick = start
        pick.noShop = true
        #expect(try #require(choices.fields(start, pick)).noShop)
    }

    @Test func aShopPickedIsPlacedByTheWordsAroundIt() throws {
        let body = "عزيزي المستخدم، تم استخدام بطاقتك رقم XX1234 لدفع مبلغ 4.500 OMR إلى EXAMPLE CAFE AND TRADIN بتاريخ 03/02/2026."
        let choices = ReadingChoices(body, defaultCurrency: "OMR")
        #expect(choices.shops.contains("EXAMPLE CAFE AND TRADIN"))
        let start = choices.start(4_500, "OMR", nil)
        var pick = start
        pick.shop = "EXAMPLE CAFE AND TRADIN"
        let fields = try #require(choices.fields(start, pick))
        #expect(fields.shopAfter == "إلى")
        #expect(fields.shopUntil == "بتاريخ")
    }
}
