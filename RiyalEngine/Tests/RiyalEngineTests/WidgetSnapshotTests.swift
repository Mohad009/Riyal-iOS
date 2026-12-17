import Foundation
import Testing
@testable import RiyalEngine

/// iOS only (M12): what the Home Screen widget is handed, and what it shows as time moves
/// on without the app writing again. Our own tests; Android has no widget.
@Suite struct WidgetSnapshotTests {

    let zone = TimeZone(identifier: "Asia/Muscat")!
    let day: Int64 = 24 * 60 * 60 * 1000

    func at(_ d: LocalDate, hour: Int64 = 12) -> Int64 { d.atStartOfDay(zone) + hour * 3_600_000 }

    func txn(_ d: LocalDate, _ amount: Int64, _ type: TxnType = .EXPENSE, currency: String = "OMR",
             category: String = "food") -> Txn {
        Txn(id: "w-\(d)-\(amount)-\(type)-\(currency)", atMillis: at(d), amountMinor: amount, currency: currency,
            type: type, fromAccountId: type == .INCOME ? nil : "acc_a", toAccountId: type == .EXPENSE ? nil : "acc_a",
            merchant: "Example Cafe", sender: "BankMuscat", body: "test", categoryId: category,
            categorySource: "auto", confidence: 90)
    }

    func plan(_ month: YearMonth, _ lines: [String: Int64], id: String = "bp_1") -> BudgetPlan {
        let (start, end) = month.bounds(zone)
        return BudgetPlan(id: id, label: "\(month)", startMillis: start, endExclusiveMillis: end, lines: lines)
    }

    let dec = YearMonth(2026, 12)
    var now: Int64 { at(LocalDate(2026, 12, 17)) }

    var txns: [Txn] {
        [
            txn(LocalDate(2026, 11, 30), 9_000),                     // last month
            txn(LocalDate(2026, 12, 1), 2_500),
            txn(LocalDate(2026, 12, 10), 1_500, category: "transport"),
            txn(LocalDate(2026, 12, 12), 50_000, .INCOME, category: "salary"), // money in, not spent
            txn(LocalDate(2026, 12, 14), 4_000, .TRANSFER),          // never spending
        ]
    }

    @Test func spentThisMonthIsHomesFigure() {
        let s = WidgetSnapshot.make(counted: txns, budgets: [], budgetsOn: true, defaultCurrency: "OMR",
                                    now: now, zone: zone)
        #expect(s.month == "2026-12")
        #expect(s.currency == "OMR")
        #expect(s.spentMinor == 4_000)
        let f = s.figures(at: now, zone: zone)
        #expect(f?.spentMinor == 4_000)
        #expect(f?.budget == nil)
    }

    @Test func mainCurrencyIsTheMostUsed() {
        let aed = [txn(LocalDate(2026, 12, 2), 1_000, currency: "AED"),
                   txn(LocalDate(2026, 12, 3), 2_000, currency: "AED"),
                   txn(LocalDate(2026, 12, 4), 700)]
        let s = WidgetSnapshot.make(counted: aed, budgets: [], budgetsOn: true, defaultCurrency: "OMR",
                                    now: now, zone: zone)
        #expect(s.currency == "AED")
        #expect(s.spentMinor == 3_000)
        let none = WidgetSnapshot.make(counted: [], budgets: [], budgetsOn: true, defaultCurrency: "USD",
                                       now: now, zone: zone)
        #expect(none.currency == "USD")
        #expect(none.spentMinor == 0)
    }

    @Test func budgetLeftCountsOnlyBudgetedCategories() {
        let s = WidgetSnapshot.make(counted: txns, budgets: [plan(dec, ["food": 10_000])], budgetsOn: true,
                                    defaultCurrency: "OMR", now: now, zone: zone)
        let b = s.figures(at: now, zone: zone)?.budget
        #expect(b?.capMinor == 10_000)
        #expect(b?.spentMinor == 2_500)
        #expect(b?.leftMinor == 7_500)
        #expect(b?.over == false)
        #expect(b?.fraction == 0.25)
        // 17 December at noon: the rest of today and 14 more days.
        #expect(b?.daysLeft == 15)
    }

    @Test func overBudgetShowsOver() {
        let s = WidgetSnapshot.make(counted: txns, budgets: [plan(dec, ["food": 2_000])], budgetsOn: true,
                                    defaultCurrency: "OMR", now: now, zone: zone)
        let b = s.figures(at: now, zone: zone)?.budget
        #expect(b?.over == true)
        #expect(b?.leftMinor == -500)
        #expect(b?.fraction == 1)
    }

    @Test func budgetsOffOrEmptyShowNoBudget() {
        let off = WidgetSnapshot.make(counted: txns, budgets: [plan(dec, ["food": 10_000])], budgetsOn: false,
                                      defaultCurrency: "OMR", now: now, zone: zone)
        #expect(off.budgets.isEmpty)
        #expect(off.figures(at: now, zone: zone)?.budget == nil)
        let empty = WidgetSnapshot.make(counted: txns, budgets: [plan(dec, [:])], budgetsOn: true,
                                        defaultCurrency: "OMR", now: now, zone: zone)
        #expect(empty.figures(at: now, zone: zone)?.budget == nil)
    }

    @Test func theMonthsOwnPlanWinsOverOneThatOverlaps() {
        let (start, _) = dec.bounds(zone)
        let wide = BudgetPlan(id: "bp_wide", label: "wide", startMillis: start - 10 * day,
                              endExclusiveMillis: start + 40 * day, lines: ["food": 99_000])
        let s = WidgetSnapshot.make(counted: txns, budgets: [wide, plan(dec, ["food": 10_000])], budgetsOn: true,
                                    defaultCurrency: "OMR", now: now, zone: zone)
        #expect(s.figures(at: now, zone: zone)?.budget?.capMinor == 10_000)
        let onlyWide = WidgetSnapshot.make(counted: txns, budgets: [wide], budgetsOn: true,
                                           defaultCurrency: "OMR", now: now, zone: zone)
        #expect(onlyWide.figures(at: now, zone: zone)?.budget?.capMinor == 99_000)
    }

    @Test func oldAndFarBudgetsAreLeftOut() {
        let s = WidgetSnapshot.make(
            counted: txns,
            budgets: [plan(YearMonth(2026, 11), ["food": 1], id: "bp_nov"), plan(dec, ["food": 2], id: "bp_dec"),
                      plan(YearMonth(2027, 2), ["food": 3], id: "bp_feb"), plan(YearMonth(2027, 3), ["food": 4], id: "bp_mar")],
            budgetsOn: true, defaultCurrency: "OMR", now: now, zone: zone)
        #expect(s.budgets.map(\.capMinor) == [2, 3])
    }

    @Test func aNewMonthStartsAtNothingSpentWithItsOwnBudget() {
        let s = WidgetSnapshot.make(counted: txns,
                                    budgets: [plan(dec, ["food": 10_000], id: "bp_dec"),
                                              plan(YearMonth(2027, 1), ["food": 8_000], id: "bp_jan")],
                                    budgetsOn: true, defaultCurrency: "OMR", now: now, zone: zone)
        let jan2 = at(LocalDate(2027, 1, 2), hour: 9)
        let f = s.figures(at: jan2, zone: zone)
        #expect(f?.spentMinor == 0)
        #expect(f?.budget?.capMinor == 8_000)
        #expect(f?.budget?.spentMinor == 0)
        #expect(f?.budget?.daysLeft == 30)
        // A month with no plan made ahead shows none.
        #expect(s.figures(at: at(LocalDate(2027, 2, 2)), zone: zone)?.budget == nil)
    }

    @Test func daysLeftCountDownToTheLastDay() {
        let s = WidgetSnapshot.make(counted: txns, budgets: [plan(dec, ["food": 10_000])], budgetsOn: true,
                                    defaultCurrency: "OMR", now: now, zone: zone)
        #expect(s.figures(at: at(LocalDate(2026, 12, 31), hour: 23), zone: zone)?.budget?.daysLeft == 1)
        #expect(s.figures(at: LocalDate(2026, 12, 31).atStartOfDay(zone), zone: zone)?.budget?.daysLeft == 1)
        #expect(s.figures(at: LocalDate(2026, 12, 30).atStartOfDay(zone), zone: zone)?.budget?.daysLeft == 2)
    }

    @Test func aClockGoneBackShowsNothing() {
        let s = WidgetSnapshot.make(counted: txns, budgets: [], budgetsOn: true, defaultCurrency: "OMR",
                                    now: now, zone: zone)
        #expect(s.figures(at: at(LocalDate(2026, 11, 20)), zone: zone) == nil)
    }

    @Test func changesAreEachMidnightUpToNextMonth() {
        let c = WidgetSnapshot.changes(after: now, zone: zone)
        #expect(c.first == LocalDate(2026, 12, 18).atStartOfDay(zone))
        #expect(c.last == LocalDate(2027, 1, 1).atStartOfDay(zone))
        #expect(c.count == 15)
        #expect(WidgetSnapshot.changes(after: now, limit: 3, zone: zone).count == 3)
        let lastDay = WidgetSnapshot.changes(after: at(LocalDate(2026, 12, 31)), zone: zone)
        #expect(lastDay == [LocalDate(2027, 1, 1).atStartOfDay(zone)])
    }

    @Test func theFileRoundTripsAndRefusesWhatItDoesntKnow() throws {
        let s = WidgetSnapshot.make(counted: txns, budgets: [plan(dec, ["food": 10_000])], budgetsOn: true,
                                    defaultCurrency: "OMR", now: now, zone: zone)
        #expect(WidgetSnapshot.decode(s.encoded()) == s)
        #expect(s.encoded() == s.encoded())
        #expect(WidgetSnapshot.decode(nil) == nil)
        #expect(WidgetSnapshot.decode(Data("{\"version\":1".utf8)) == nil)
        var later = s
        later.version = WidgetSnapshot.VERSION + 1
        #expect(WidgetSnapshot.decode(later.encoded()) == nil)
    }
}
