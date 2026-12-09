import Foundation
import Testing
@testable import RiyalEngine

/// StatsRangeTest.kt.
@Suite struct StatsRangeTests {

    let zone = TimeZone.current

    func millis(_ d: LocalDate) -> Int64 { d.atStartOfDay(zone) }

    func txn(_ date: LocalDate, _ amountMinor: Int64, _ type: TxnType, currency: String = "OMR",
             categoryId: String = "groceries", from: String? = "acc_a", to: String? = nil) -> Txn {
        Txn(id: "t-\(date)-\(amountMinor)-\(type)", atMillis: millis(date) + 3_600_000, amountMinor: amountMinor,
            currency: currency, type: type,
            fromAccountId: type == .INCOME ? nil : from,
            toAccountId: type == .EXPENSE ? nil : (to ?? "acc_a"),
            merchant: "Lulu", sender: "BankMuscat", body: "test", categoryId: categoryId,
            categorySource: "auto", confidence: 90)
    }

    var txns: [Txn] {
        [
            txn(LocalDate(2026, 5, 10), 5_000, .EXPENSE),
            txn(LocalDate(2026, 6, 1), 2_000, .EXPENSE),
            txn(LocalDate(2026, 6, 15), 1_000, .INCOME, categoryId: "salary"),
            txn(LocalDate(2026, 7, 2), 7_000, .EXPENSE),
            txn(LocalDate(2026, 6, 20), 9_000, .EXPENSE, currency: "AED"),
        ]
    }

    var june: (Int64, Int64) { (millis(LocalDate(2026, 6, 1)), millis(LocalDate(2026, 7, 1))) }

    @Test func totalsInOnlyCountsTheSliceAndTheCurrency() {
        let totals = Stats.totalsIn(txns, june.0, june.1, "OMR")
        #expect(totals.spent == 2_000)
        #expect(totals.received == 1_000)
        #expect(totals.otherCurrencyCount == 1)
        #expect(totals.net == -1_000)
    }

    @Test func breakdownInCoversOnlyExpensesInRange() {
        let slices = Stats.breakdownIn(txns, millis(LocalDate(2026, 5, 1)), millis(LocalDate(2026, 7, 1)), "OMR")
        #expect(slices.count == 1)
        #expect(slices[0].amountMinor == 7_000)
        #expect(slices[0].fraction == 1)
    }

    @Test func breakdownInCanSplitTheIncomeSideInstead() {
        let slices = Stats.breakdownIn(txns, june.0, june.1, "OMR", type: .INCOME)
        #expect(slices.count == 1)
        #expect(slices[0].categoryId == "salary")
        #expect(slices[0].amountMinor == 1_000)
    }

    @Test func avgSpentPerDayInDividesByElapsedDaysOfAPastSlice() {
        #expect(Stats.avgSpentPerDayIn(10_000, millis(LocalDate(2026, 6, 1)), millis(LocalDate(2026, 6, 11))) == 1_000)
    }

    @Test func aTransferIsNeitherSpendingNorIncome() {
        let withTransfer = txns + [txn(LocalDate(2026, 6, 10), 50_000, .TRANSFER, categoryId: "transfer", from: "acc_a", to: "acc_b")]
        let totals = Stats.totalsIn(withTransfer, june.0, june.1, "OMR")
        #expect(totals.spent == 2_000)
        #expect(totals.received == 1_000)
        #expect(Stats.transferTotalIn(withTransfer, june.0, june.1, "OMR") == 50_000)
        #expect(!Stats.breakdownIn(withTransfer, june.0, june.1, "OMR").contains { $0.categoryId == "transfer" })
    }

    @Test func anAccountFilterKeepsOnlyRecordsThatTouchIt() {
        let all = txns + [txn(LocalDate(2026, 6, 5), 4_000, .EXPENSE, from: "acc_b")]
        #expect(Stats.totalsIn(all, june.0, june.1, "OMR", accountId: "acc_a").spent == 2_000)
        #expect(Stats.totalsIn(all, june.0, june.1, "OMR", accountId: "acc_b").spent == 4_000)
        #expect(Stats.totalsIn(all, june.0, june.1, "OMR").spent == 6_000)
    }

    @Test func previousWindowIsTheSameLengthImmediatelyBefore() {
        let start = millis(LocalDate(2026, 6, 11)), end = millis(LocalDate(2026, 6, 21))
        let (prevStart, prevEnd) = Stats.previousWindow(start, end)
        #expect(prevEnd == start)
        #expect(prevEnd - prevStart == end - start)
    }

    @Test func deltaPctRefusesToInventAPercentageFromNothing() {
        #expect(Stats.deltaPct(500, 0) == nil)
        #expect(abs(Stats.deltaPct(200, 100)! - 1) < 0.001)
        #expect(abs(Stats.deltaPct(50, 100)! + 0.5) < 0.001)
    }

    @Test func spreadDescribesThePeriodBeyondItsTotal() {
        let start = millis(LocalDate(2026, 7, 1)), end = millis(LocalDate(2026, 8, 1))
        let data = [
            txn(LocalDate(2026, 7, 2), 1_000, .EXPENSE),
            txn(LocalDate(2026, 7, 2), 3_000, .EXPENSE, categoryId: "food"),
            txn(LocalDate(2026, 7, 9), 2_000, .EXPENSE),
            txn(LocalDate(2026, 7, 20), 90_000, .INCOME, categoryId: "salary"),
            txn(LocalDate(2026, 7, 21), 50_000, .TRANSFER, to: "acc_b"),
        ]
        let s = Stats.spread(data, start, end, "OMR", zone: zone)
        #expect(s.payments == 3)
        #expect(s.deposits == 1)
        #expect(s.medianMinor == 2_000)
        #expect(s.averageMinor == 2_000)
        #expect(s.activeDays == 2)
        #expect(s.periodDays == 31)
        #expect(s.busiestDayMillis == millis(LocalDate(2026, 7, 2)))
        #expect(s.busiestDayMinor == 4_000)
        #expect(abs(s.savedFraction(90_000, 6_000)! - 0.933) < 0.001)
    }

    @Test func spreadStaysSilentRatherThanDividingByNothing() {
        let s = Stats.spread([], millis(LocalDate(2026, 7, 1)), millis(LocalDate(2026, 8, 1)), "OMR", zone: zone)
        #expect(s.payments == 0)
        #expect(s.medianMinor == 0)
        #expect(s.averageMinor == 0)
        #expect(s.busiestDayMillis == nil)
        #expect(s.savedFraction(0, 0) == nil)
    }

    @Test func biggestMoversRanksByAbsoluteChangeAgainstThePeriodBefore() {
        let data = [
            txn(LocalDate(2026, 6, 5), 10_000, .EXPENSE, categoryId: "food"),
            txn(LocalDate(2026, 6, 6), 3_000, .EXPENSE, categoryId: "transport"),
            txn(LocalDate(2026, 7, 5), 1_000, .EXPENSE, categoryId: "food"),
            txn(LocalDate(2026, 7, 6), 9_000, .EXPENSE, categoryId: "transport"),
        ]
        let movers = Stats.biggestMovers(data, millis(LocalDate(2026, 7, 1)), millis(LocalDate(2026, 8, 1)), "OMR")
        #expect(movers[0].categoryId == "food")
        #expect(movers[0].deltaMinor == -9_000)
        #expect(movers[1].categoryId == "transport")
        #expect(movers[1].deltaMinor == 6_000)
    }

    @Test func localDateMatchesJavaTime() {
        #expect(LocalDate(1970, 1, 1).epochDay == 0)
        #expect(LocalDate(2026, 12, 9).epochDay == 20_796)
        #expect(LocalDate.ofEpochDay(20_796) == LocalDate(2026, 12, 9))
        #expect(LocalDate(2024, 2, 28).plusDays(1) == LocalDate(2024, 2, 29))
        #expect(YearMonth(2026, 1).minusMonths(1) == YearMonth(2025, 12))
        #expect(YearMonth(2026, 11).plusMonths(14) == YearMonth(2028, 1))
        let utc = TimeZone(identifier: "UTC")!
        #expect(LocalDate(2026, 12, 9).atStartOfDay(utc) == 20_796 * 86_400_000)
        #expect(LocalDate.of(20_796 * 86_400_000 + 1, utc) == LocalDate(2026, 12, 9))
    }
}

/// RecordSearchTest.kt: what a row says, or its amount, finds it.
@Suite struct RecordSearchTests {

    func txn(_ id: String, _ amount: Int64, _ merchant: String?, category: String = "food", sender: String = "BankSMS",
             account: String = "acc_a", original: (Int64, String)? = nil) -> Txn {
        Txn(id: id, atMillis: 1_800_000_000_000, amountMinor: amount, currency: "OMR", type: .EXPENSE,
            fromAccountId: account, merchant: merchant, sender: sender, body: "b \(id)", categoryId: category,
            categorySource: "user", confidence: 90, originalAmountMinor: original?.0, originalCurrency: original?.1)
    }

    var all: [Txn] {
        [
            txn("1", 2_500, "Example Cafe"),
            txn("2", 12_500, "Sample Market", category: "groceries", account: "acc_b"),
            txn("3", 1_234_500, nil, category: "shopping", sender: "OtherBank"),
            txn("4", 3_850, "Example Store", category: "shopping", original: (999, "USD")),
        ]
    }

    let accounts = [
        Account(id: "acc_a", name: "", bankName: "Gulf Test Bank", last4: "0019", currency: "OMR",
                openingBalanceMinor: 0, openingAtMillis: 0),
        Account(id: "acc_b", name: "Savings", bankName: "Gulf Test Bank", last4: "0042", currency: "OMR",
                openingBalanceMinor: 0, openingAtMillis: 0),
    ]

    func ids(_ query: String, _ groups: [PlaceGroup] = []) -> [String] {
        Stats.search(all, query, accounts: accounts, groups: groups).map(\.id)
    }

    @Test func aBlankSearchFindsEveryRecord() { #expect(ids("  ") == ["1", "2", "3", "4"]) }

    @Test func thePlaceIsFoundWhateverItsCase() {
        #expect(ids("example") == ["1", "4"])
        #expect(ids("MARKET") == ["2"])
    }

    @Test func aMergedPlaceIsFoundByTheNameItGoesBy() {
        let group = PlaceGroup(id: "merged:x", name: "Corner Spot", members: [UserRule.patternOf("Example Cafe")])
        #expect(ids("corner", [group]) == ["1"])
    }

    @Test func theCategoryTheAccountAndTheSenderFindRecords() {
        #expect(ids("Groceries") == ["2"])
        #expect(ids("savings") == ["2"])
        #expect(ids("0019") == ["1", "3", "4"])
        #expect(ids("otherbank") == ["3"])
    }

    @Test func anAmountIsFoundAsWrittenWithoutItsGrouping() {
        #expect(ids("12.5") == ["2"])
        #expect(ids("1,234.5") == ["3"])
        #expect(ids("1234") == ["3"])
    }

    @Test func whatAShopAbroadChargedFindsItsRecord() { #expect(ids("9.99") == ["4"]) }

    @Test func arabicDigitsFindTheSameAmount() { #expect(ids("١٢٫٥") == ["2"]) }

    @Test func spacesAroundAndBetweenWordsDoNotMatter() { #expect(ids("  example   cafe ") == ["1"]) }

    @Test func aCategoryIsFoundByItsEnglishNameToo() { #expect(ids("groceries") == ["2"]) }

    @Test func theIndexAnswersWhatASearchOverTheRecordsWould() {
        let index = Stats.RecordIndex(all, accounts: accounts)
        #expect(index.find("12.5").map(\.id) == ids("12.5"))
        #expect(index.find("") == all)
    }

    @Test func plainMajorKeepsItsScale() {
        #expect(Money.toMajorPlain(12_500, "OMR") == "12.500")
        #expect(Money.toMajorPlain(5, "OMR") == "0.005")
        #expect(Money.toMajorPlain(-1_234_500, "OMR") == "-1234.500")
        #expect(Money.toMajorPlain(999, "USD") == "9.99")
    }
}

/// PlacesTest.kt: a period's spending, by where it went.
@Suite struct PlacesTests {

    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000
    var end: Int64 { base + 24 * hour }

    func txn(_ id: String, _ amount: Int64, _ merchant: String?, category: String = "food", type: TxnType = .EXPENSE,
             at: Int64? = nil, currency: String = "OMR", account: String = "acc_a") -> Txn {
        Txn(id: id, atMillis: at ?? base + hour, amountMinor: amount, currency: currency, type: type,
            fromAccountId: type == .INCOME ? nil : account, toAccountId: type == .INCOME ? account : nil,
            merchant: merchant, sender: "Bank", body: "b \(id)", categoryId: category, categorySource: "user", confidence: 90)
    }

    func places(_ txns: Txn..., accountId: String? = nil) -> Stats.Places {
        Stats.placesIn(txns, base, end, "OMR", accountId: accountId)
    }

    @Test func onePlaceIsOneRowBiggestFirst() {
        let rows = places(txn("1", 2_000, "Example Cafe"), txn("2", 3_000, "Example Cafe"), txn("3", 9_000, "Sample Market")).places
        #expect(rows.map(\.name) == ["Sample Market", "Example Cafe"])
        #expect(rows[1].amountMinor == 5_000)
        #expect(rows[1].count == 2)
    }

    @Test func spellingsOfOnePlaceFoldTogether() {
        let rows = places(txn("1", 2_000, "EXAMPLE CAFE"), txn("2", 3_000, "Example Cafe"), txn("3", 1_000, "Example Cafe")).places
        #expect(rows.count == 1)
        #expect(rows.first?.name == "Example Cafe")
    }

    @Test func onlySpendingIsListed() {
        let rows = places(txn("1", 2_000, "Example Cafe"), txn("2", 8_000, "Example Employer", type: .INCOME),
                          txn("3", 8_000, "Sample Move", type: .TRANSFER)).places
        #expect(rows.map(\.name) == ["Example Cafe"])
    }

    @Test func thePeriodTheCurrencyAndTheAccountAllApply() {
        let result = places(
            txn("in", 2_000, "Example Cafe"),
            txn("before", 2_000, "Early Shop", at: base - hour),
            txn("foreign", 2_000, "Abroad Shop", currency: "USD"),
            txn("elsewhere", 2_000, "Other Bank Shop", account: "acc_b"),
            accountId: "acc_a")
        #expect(result.places.map(\.name) == ["Example Cafe"])
    }

    @Test func theListAndTheUnnamedComeToThePeriodsSpending() {
        let records = [txn("1", 2_000, "Example Cafe"), txn("2", 3_000, nil), txn("3", 4_000, "  ")]
        let result = Stats.placesIn(records, base, end, "OMR")
        #expect(result.unnamedCount == 2)
        #expect(result.unnamedMinor == 7_000)
        #expect(Stats.totalsIn(records, base, end, "OMR").spent ==
            result.places.reduce(0) { $0 + $1.amountMinor } + result.unnamedMinor)
    }

    @Test func aPlaceTakesTheCategoryMostOfItsMoneyWentUnder() {
        let place = places(txn("1", 1_000, "Example Cafe", category: "food"), txn("2", 1_000, "Example Cafe", category: "food"),
                           txn("3", 5_000, "Example Cafe", category: "shopping")).places
        #expect(place.count == 1 && place[0].categoryId == "shopping")
    }

    @Test func searchFindsAPlaceByAnyPartOfItsName() {
        let place = places(txn("1", 2_000, "Example Cafe")).places[0]
        #expect(place.matches("cafe"))
        #expect(place.matches("  EXAMPLE  "))
        #expect(place.matches(""))
        #expect(!place.matches("market"))
    }

    @Test func searchFindsAMaskedNameByEitherReadableEnd() {
        let place = places(txn("1", 2_000, "TESTXXXXXXXXNAME")).places[0]
        #expect(place.matches("test"))
        #expect(place.matches("name"))
    }

    let oil = PlaceGroup(id: PlaceGroup.ID_PREFIX + "1", name: "Example Oil",
                         members: ["example oil - north", "example oil - south"])

    @Test func mergedPlacesAreOneRowUnderTheNameGiven() {
        let rows = Stats.placesIn([txn("1", 2_000, "EXAMPLE OIL - NORTH"), txn("2", 3_000, "Example Oil - South"),
                                   txn("3", 4_000, "Sample Market")], base, end, "OMR", groups: [oil]).places
        #expect(rows.map(\.name) == ["Example Oil", "Sample Market"])
        let merged = rows[0]
        #expect(merged.merged)
        #expect(merged.amountMinor == 5_000)
        #expect(merged.count == 2)
        #expect(merged.mergedFrom == ["EXAMPLE OIL - NORTH", "Example Oil - South"])
    }

    @Test func aMergedPlaceIsFoundByAnyOfItsNames() {
        let merged = Stats.placesIn([txn("1", 2_000, "Example Oil - North"), txn("2", 3_000, "Example Oil - South")],
                                    base, end, "OMR", groups: [oil]).places
        #expect(merged.count == 1)
        #expect(merged[0].matches("example oil"))
        #expect(merged[0].matches("south"))
        #expect(!merged[0].matches("market"))
    }

    @Test func aMergedPlacesRecordsAreEveryNames() {
        let records = [txn("1", 2_000, "Example Oil - North"), txn("2", 3_000, "Example Oil - South"), txn("3", 4_000, "Sample Market")]
        #expect(Set(Stats.recordsAt(records, oil.id, base, end, "OMR", groups: [oil]).map(\.id)) == ["1", "2"])
        #expect(Stats.recordsAt(records, "example oil - north", base, end, "OMR", groups: [oil]).isEmpty)
    }

    @Test func mergedNamesAreShownAsTheRecordsHaveThem() {
        let names = Stats.placeNames([txn("1", 2_000, "Example Oil - North")], ["example oil - north", "example oil - gone"])
        #expect(names["example oil - north"] == "Example Oil - North")
        #expect(names["example oil - gone"] == "example oil - gone")
    }

    @Test func aMergeIsOfferedTheNameItsPlacesBeginWith() {
        #expect(Stats.suggestedName(["Example Oil - North", "EXAMPLE OIL-South"]) == "Example Oil")
        #expect(Stats.suggestedName(["Sample Mart", "Sample Mart City"]) == "Sample Mart")
        #expect(Stats.suggestedName(["Example Cafe", "Sample Market"]) == "Example Cafe")
        #expect(Stats.suggestedName(["Example Cafe"]) == "Example Cafe")
    }

    @Test func aPlacesRecordsAreTheOnesItsRowAddedUp() throws {
        let records = [txn("1", 2_000, "EXAMPLE CAFE"), txn("2", 3_000, "Example Cafe"), txn("3", 9_000, "Sample Market"),
                       txn("4", 1_000, "Example Cafe", type: .INCOME)]
        let place = try #require(Stats.placesIn(records, base, end, "OMR").places.first { $0.name.lowercased().hasSuffix("cafe") })
        let behind = Stats.recordsAt(records, place.key, base, end, "OMR")
        #expect(Set(behind.map(\.id)) == ["1", "2"])
        #expect(place.amountMinor == behind.reduce(0) { $0 + $1.amountMinor })
    }
}

/// BudgetTest.kt.
@Suite struct BudgetTests {

    let day: Int64 = 24 * 3_600_000
    let start: Int64 = 1_800_000_000_000
    var end: Int64 { start + 30 * day }
    var plan: BudgetPlan {
        BudgetPlan(id: "bp_1", label: "This month", startMillis: start, endExclusiveMillis: end,
                   lines: ["food": 100_000, "transport": 50_000])
    }

    func txn(_ id: String, _ amount: Int64, _ at: Int64, _ categoryId: String, type: TxnType = .EXPENSE) -> Txn {
        Txn(id: id, atMillis: at, amountMinor: amount, currency: "OMR", type: type,
            fromAccountId: type == .EXPENSE ? "acc_a" : nil, toAccountId: type == .EXPENSE ? nil : "acc_a",
            merchant: nil, sender: "BankMuscat", body: "t", categoryId: categoryId, categorySource: "auto", confidence: 100)
    }

    @Test func progressSumsEachCappedCategoryAndFlagsTheOnesOver() throws {
        let p = Stats.budgetProgress(plan, [txn("a", 60_000, start + day, "food"), txn("b", 52_000, start + 2 * day, "transport")],
                                     "OMR", now: start + 15 * day)
        #expect(p.totalSpentMinor == 112_000)
        #expect(p.totalCapMinor == 150_000)
        let transport = try #require(p.lines.first { $0.categoryId == "transport" })
        #expect(transport.over)
        #expect(transport.remainingMinor == -2_000)
        #expect(p.lines.first { $0.categoryId == "food" }?.over == false)
    }

    @Test func spendingOutsideACappedCategoryIsReportedNotHidden() {
        let p = Stats.budgetProgress(plan, [txn("a", 60_000, start + day, "food"), txn("b", 25_000, start + day, "shopping")],
                                     "OMR", now: start + 15 * day)
        #expect(p.totalSpentMinor == 60_000)
        #expect(p.unbudgetedMinor == 25_000)
    }

    @Test func paceComparesMoneySpentAgainstCalendarElapsed() {
        let txns = [txn("a", 120_000, start + day, "food")]
        let early = Stats.budgetProgress(plan, txns, "OMR", now: start + 6 * day)
        #expect(abs(early.elapsedFraction - 0.2) < 0.01)
        #expect(early.aheadOfPace)
        let late = Stats.budgetProgress(plan, txns, "OMR", now: end)
        #expect(abs(late.elapsedFraction - 1) < 0.01)
        #expect(!late.aheadOfPace)
    }

    @Test func transfersNeverCountTowardsABudget() {
        let p = Stats.budgetProgress(plan, [txn("a", 60_000, start + day, "food"),
                                            txn("t", 500_000, start + day, "food", type: .TRANSFER)], "OMR", now: start + 15 * day)
        #expect(p.totalSpentMinor == 60_000)
        #expect(p.unbudgetedMinor == 0)
    }

    @Test func recordsOutsideThePlansPeriodAreNotCounted() {
        let p = Stats.budgetProgress(plan, [txn("before", 90_000, start - day, "food"), txn("inside", 10_000, start + day, "food"),
                                            txn("after", 90_000, end + day, "food")], "OMR", now: start + 15 * day)
        #expect(p.totalSpentMinor == 10_000)
    }

    @Test func overlapsAndCoversDescribeThePlansOwnWindow() {
        #expect(plan.covers(start))
        #expect(!plan.covers(end))
        #expect(plan.overlaps(start - day, start + day))
        #expect(!plan.overlaps(end, end + day))
    }

    @Test func theSummaryShowsWhatIsClosestToItsCapNotTheBiggestCap() {
        let lines = [
            Stats.BudgetLineProgress("food", spentMinor: 10_000, capMinor: 500_000),
            Stats.BudgetLineProgress("transport", spentMinor: 5_000, capMinor: 300_000),
            Stats.BudgetLineProgress("coffee", spentMinor: 12_000, capMinor: 10_000),
            Stats.BudgetLineProgress("fuel", spentMinor: 40_000, capMinor: 50_000),
        ]
        let shown = Stats.mostAtRisk(lines, 2)
        #expect(shown.map(\.categoryId) == ["coffee", "fuel"])
        #expect(shown[0].over)
    }

    @Test func aCaplessLineNeverOutranksOneThatIsActuallySpending() {
        let lines = [Stats.BudgetLineProgress("broken", spentMinor: 90_000, capMinor: 0),
                     Stats.BudgetLineProgress("food", spentMinor: 5_000, capMinor: 100_000)]
        #expect(Stats.mostAtRisk(lines, 1).map(\.categoryId) == ["food"])
    }
}

/// UnfiledTest.kt: the backlog, grouped so one choice files many records.
@Suite struct UnfiledTests {

    func txn(_ id: String, _ amount: Int64, _ merchant: String?, category: String = "other", source: String = "auto",
             type: TxnType = .EXPENSE, currency: String = "OMR", at: Int64 = 1_800_000_000_000) -> Txn {
        Txn(id: id, atMillis: at, amountMinor: amount, currency: currency, type: type,
            fromAccountId: type == .INCOME ? nil : "acc_a", toAccountId: type == .INCOME ? "acc_a" : nil,
            merchant: merchant, sender: "Meethaq", body: "b \(merchant ?? "null")", categoryId: category,
            categorySource: source, confidence: 90)
    }

    @Test func recordsOfOneMerchantBecomeOneDecision() {
        let groups = Stats.unfiledByMerchant([txn("1", 10_000, "Al Fatah"), txn("2", 4_000, "Al Fatah"),
                                              txn("3", 2_000, "Turkish Days")], "OMR")
        #expect(groups.count == 2)
        #expect(groups[0].merchant == "Al Fatah")
        #expect(groups[0].count == 2)
        #expect(groups[0].amountMinor == 14_000)
        #expect(groups[0].txnIds == ["1", "2"])
    }

    @Test func theBiggestMoneyComesFirstNotTheNewest() {
        let groups = Stats.unfiledByMerchant([txn("1", 500, "Small Shop"), txn("2", 90_000, "Big Shop"),
                                              txn("3", 4_000, "Middling")], "OMR")
        #expect(groups.map(\.merchant) == ["Big Shop", "Middling", "Small Shop"])
    }

    @Test func aCategoryTheUserChoseIsNeverAskedAboutAgain() {
        let groups = Stats.unfiledByMerchant([txn("1", 10_000, "Al Fatah"), txn("2", 10_000, "Turkish Days", source: "user"),
                                              txn("3", 10_000, "Lulu", category: "groceries")], "OMR")
        #expect(groups.map(\.merchant) == ["Al Fatah"])
    }

    @Test func oneNameOnBothSidesOfTheLedgerIsTwoDecisions() {
        let groups = Stats.unfiledByMerchant([txn("1", 20_000, "MBI"),
                                              txn("2", 30_000, "MBI", category: "income", type: .INCOME)], "OMR")
        #expect(groups.count == 2)
        #expect(groups[0].type == .INCOME)
        #expect(groups[1].type == .EXPENSE)
    }

    @Test func aMerchantIsOneMerchantHoweverTheBankCapitalisedIt() {
        let groups = Stats.unfiledByMerchant([txn("1", 1_000, "Al Fatah"), txn("2", 1_000, "AL FATAH")], "OMR")
        #expect(groups.count == 1)
        #expect(groups[0].count == 2)
        #expect(groups[0].merchant == "Al Fatah")
    }

    @Test func recordsNamingNobodyAreLeftOutAndTransfersNeverAppear() {
        let all = [txn("1", 1_000, nil), txn("2", 1_000, "Al Fatah"),
                   txn("3", 50_000, "MBI", category: "transfer", type: .TRANSFER)]
        #expect(Stats.unfiledByMerchant(all, "OMR").map(\.merchant) == ["Al Fatah"])
        #expect(Set(Stats.unfiled(all).map(\.id)) == ["1", "2"])
    }

    @Test func anArchivedRecordIsOutOfTheWay() {
        let all = [txn("1", 1_000, "Al Fatah"), txn("2", 9_000, "Turkish Days")]
        #expect(Stats.unfiledByMerchant(all, "OMR", archived: ["2"]).map(\.merchant) == ["Al Fatah"])
    }

    @Test func anotherCurrencyIsNotFoldedIntoTheTotal() {
        let groups = Stats.unfiledByMerchant([txn("1", 1_000, "Al Fatah"), txn("2", 9_000, "Al Fatah", currency: "AED")], "OMR")
        #expect(groups.count == 1 && groups[0].count == 1 && groups[0].amountMinor == 1_000)
    }

    @Test func twoSpellingsOfOneShopAreOneDecision() {
        let groups = Stats.unfiledByMerchant([txn("1", 25_000, "ALIS SALIM"), txn("2", 25_000, "ALIS SALIM in"),
                                              txn("3", 10_000, "alis salim")], "OMR")
        #expect(groups.count == 1)
        #expect(groups[0].count == 3)
        #expect(groups[0].amountMinor == 60_000)
        #expect(groups[0].merchant == "ALIS SALIM")
        #expect(groups[0].txnIds == ["1", "2", "3"])
    }

    @Test func aConnectorInsideTheNameDoesNotMergeTwoShops() {
        #expect(Stats.unfiledByMerchant([txn("1", 1_000, "Made in Oman"), txn("2", 1_000, "Made")], "OMR").count == 2)
    }

    @Test func aNameThatIsNothingButConnectorsStillKeysToSomething() {
        #expect(!UserRule.patternOf("in").kIsBlank)
        #expect(!UserRule.patternOf("  to  ").kIsBlank)
    }

    @Test func aRecordLeftUnderOtherIsOutOfTheBacklogNotAnswered() {
        let all = [txn("1", 10_000, "Al Fatah"), txn("2", 9_000, "Turkish Days")]
        #expect(Stats.unfiledByMerchant(all, "OMR", deferred: ["1"]).map(\.merchant) == ["Turkish Days"])
        #expect(Stats.unfiled(all, deferred: ["1"]).map(\.id) == ["2"])
        #expect(Stats.unfiled(all).count == 2)
    }

    @Test func aGroupCarriesItsRecordsNewestFirst() {
        let groups = Stats.unfiledByMerchant([txn("old", 1_000, "Al Fatah", at: 1_000), txn("new", 2_000, "Al Fatah", at: 3_000),
                                              txn("mid", 3_000, "Al Fatah", at: 2_000)], "OMR")
        #expect(groups.count == 1)
        #expect(groups[0].txnIds == ["new", "mid", "old"])
        #expect(groups[0].count == 3)
    }
}

/// CategoryRankTest.kt: what orders the chips in a category picker.
@Suite struct CategoryRankTests {

    func txn(_ n: Int, _ categoryId: String, source: String = "user", type: TxnType = .EXPENSE) -> Txn {
        Txn(id: "t\(n)", atMillis: 0, amountMinor: 1000, currency: "OMR", type: type,
            fromAccountId: type == .INCOME ? nil : "a1", toAccountId: type == .EXPENSE ? nil : "a2",
            merchant: "m", sender: "BANK", body: "b", categoryId: categoryId, categorySource: source, confidence: 90)
    }

    @Test func onlyTheUsersOwnAnswersAreCounted() {
        let use = Stats.categoryUse([txn(0, "food"), txn(1, "food"), txn(2, "travel", source: "auto"),
                                     txn(3, "travel", source: "auto"), txn(4, "travel", source: "auto"), txn(5, "health")])
        #expect(use == ["food": 2, "health": 1])
    }

    @Test func aTransferNeverVotes() {
        #expect(Stats.categoryUse([txn(0, Categories.TRANSFER_ID, type: .TRANSFER), txn(1, "food")]) == ["food": 1])
    }

    @Test func mostUsedFirst() {
        let ranked = Stats.rankCategories(Categories.forType(.EXPENSE), ["charity": 9, "cash": 4])
        #expect(ranked[0].id == "charity")
        #expect(ranked[1].id == "cash")
    }

    @Test func noHistoryAtAllLeavesTheDeclaredOrderAlone() {
        let cats = Categories.forType(.EXPENSE)
        #expect(Stats.rankCategories(cats, [:]).map(\.id) == cats.map(\.id))
    }

    @Test func categoriesWithNoHistoryKeepTheirDeclaredOrderBehindTheRankedOnes() {
        let cats = Categories.forType(.EXPENSE)
        let ranked = Stats.rankCategories(cats, ["charity": 3])
        #expect(ranked.dropFirst().map(\.id) == cats.map(\.id).filter { $0 != "charity" })
    }

    @Test func rankingNeverInventsOrDropsACategory() {
        for type in [TxnType.EXPENSE, .INCOME] {
            let cats = Categories.forType(type)
            let ranked = Stats.rankCategories(cats, ["food": 5, "salary": 2])
            #expect(Set(cats) == Set(ranked))
            #expect(cats.count == ranked.count)
        }
    }
}

/// ArchivedTest.kt, translated.
@Suite struct ArchivedTests {

    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000

    func txn(_ id: String, _ amount: Int64, type: TxnType = .EXPENSE, at: Int64? = nil) -> Txn {
        Txn(id: id, atMillis: at ?? base + hour, amountMinor: amount, currency: "OMR", type: type,
            fromAccountId: type == .INCOME ? nil : "acc_a", toAccountId: type == .INCOME ? "acc_a" : nil,
            merchant: "Example Cafe", sender: "Bank", body: "b \(id)", categoryId: "food", categorySource: "user", confidence: 90)
    }

    @Test func anArchivedRecordLeavesTheRecordsThatCount() {
        #expect(Stats.counted([txn("kept", 10_000), txn("gone", 4_000)], ["gone"]).map(\.id) == ["kept"])
    }

    @Test func nothingArchivedHandsBackTheSameList() {
        let records = [txn("kept", 10_000)]
        #expect(Stats.counted(records, []) == records)
    }

    @Test func anArchivedRecordIsInNoTotal() {
        let records = [txn("spent", 10_000), txn("gone", 4_000), txn("paid", 50_000, type: .INCOME), txn("gone in", 1_000, type: .INCOME)]
        let totals = Stats.totalsIn(Stats.counted(records, ["gone", "gone in"]), base, base + 2 * hour, "OMR")
        #expect(totals.spent == 10_000)
        #expect(totals.received == 50_000)
    }

    @Test func anArchivedRecordIsInNoBreakdown() {
        let slices = Stats.breakdownIn(Stats.counted([txn("spent", 10_000), txn("gone", 4_000)], ["gone"]), base, base + 2 * hour, "OMR")
        #expect(slices.count == 1 && slices[0].amountMinor == 10_000)
    }

    var account: Account {
        Account(id: "acc_a", name: "Main", bankName: "Example Bank", last4: "1234", currency: "OMR",
                openingBalanceMinor: 100_000, openingAtMillis: base)
    }

    @Test func anArchivedRecordStopsMovingTheBalance() {
        let records = [txn("spent", 10_000), txn("gone", 4_000)]
        #expect(AccountDiscovery.balanceOf(account, records) == 86_000)
        #expect(AccountDiscovery.balanceOf(account, Stats.counted(records, ["gone"])) == 90_000)
    }

    @Test func theBanksOwnOpeningFigureIsNotRecountedForARecordBeforeIt() {
        let older = txn("older", 4_000, at: base - hour)
        #expect(AccountDiscovery.balanceOf(account, Stats.counted([older], ["older"])) == 100_000)
    }
}
