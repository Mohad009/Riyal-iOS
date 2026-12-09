import Foundation
import Testing
@testable import RiyalEngine

/// GoalsTest.kt: how far a goal is, and how long the rest takes. Made-up figures.
@Suite struct GoalsTests {

    let zone = TimeZone(identifier: "UTC")!
    var now: Int64 { at(2026, 12, 8) }

    func at(_ y: Int, _ m: Int, _ d: Int) -> Int64 { LocalDate(y, m, d).atStartOfDay(zone) + 10 * 3_600_000 }

    final class Counter: @unchecked Sendable { var n = 0 }
    let counter = Counter()

    func txn(_ y: Int, _ m: Int, _ d: Int, _ amount: Int64, _ type: TxnType, category: String = "other",
             currency: String = "OMR") -> Txn {
        defer { counter.n += 1 }
        return Txn(id: "t\(counter.n)", atMillis: at(y, m, d), amountMinor: amount, currency: currency, type: type,
                   merchant: "Example Cafe", sender: "ExampleBank", body: "", categoryId: category,
                   categorySource: "auto", confidence: 90)
    }

    /// A salary of OMR 1,000.000 on the 1st and OMR 700.000 spent on the 10th: 300 saved a month.
    func month(_ y: Int, _ m: Int) -> [Txn] {
        [txn(y, m, 1, 1_000_000, .INCOME, category: Goals.SALARY), txn(y, m, 10, 700_000, .EXPENSE)]
    }

    var history: [Txn] {
        month(2026, 9) + month(2026, 10) + month(2026, 11) + [
            txn(2026, 12, 1, 1_000_000, .INCOME, category: Goals.SALARY),
            txn(2026, 12, 5, 200_000, .EXPENSE),
        ]
    }

    func goal(_ target: Int64, start: Int64 = 0, since: Int64? = nil) -> Goal {
        Goal(id: "goal_1", name: "A car", targetMinor: target, currency: "OMR", startMinor: start,
             sinceMillis: since ?? at(2026, 12, 1))
    }

    @Test func whatIsSavedIsTheStartAndWhatCameInAndStayedSince() {
        let e = Goals.estimate(goal(2_000_000, start: 500_000), history, now: now, zone: zone)
        #expect(e.savedMinor == 1_300_000)
        #expect(abs(e.fraction - 0.65) < 0.0001)
        #expect(!e.reached)
    }

    @Test func theRestTakesAsLongAsTheLastFullMonthsSay() {
        let e = Goals.estimate(goal(2_000_000, start: 500_000), history, now: now, zone: zone)
        #expect(e.monthlyMinor == 300_000)
        #expect(e.monthsLeft == 3)
        #expect(e.daysLeft == 72)
        #expect(e.salariesLeft == 3)
    }

    @Test func aMonthTheRecordsBeginPartwayIntoIsLeftOutOfTheRate() {
        let records = [txn(2026, 9, 20, 900_000, .EXPENSE)] + month(2026, 10) + month(2026, 11)
        #expect(Goals.fullMonths(records, "OMR", now, zone) == [YearMonth(2026, 11), YearMonth(2026, 10)])
        #expect(Goals.estimate(goal(2_000_000), records, now: now, zone: zone).monthlyMinor == 300_000)
    }

    @Test func withoutAFullMonthThereIsNoRateToGoBy() {
        let e = Goals.estimate(goal(2_000_000), [txn(2026, 12, 1, 1_000_000, .INCOME)], now: now, zone: zone)
        #expect(e.monthlyMinor == nil)
        #expect(e.daysLeft == nil)
    }

    @Test func spendingMoreThanComesInNeverGetsThere() {
        let records = [
            txn(2026, 10, 1, 500_000, .INCOME), txn(2026, 10, 9, 600_000, .EXPENSE),
            txn(2026, 11, 1, 500_000, .INCOME), txn(2026, 11, 9, 550_000, .EXPENSE),
        ]
        let e = Goals.estimate(goal(2_000_000), records, now: now, zone: zone)
        #expect((e.monthlyMinor ?? 0) < 0)
        #expect(e.daysLeft == nil)
        #expect(e.monthsLeft == nil)
    }

    @Test func aGoalIsReachedOnceWhatIsSavedComesToIt() {
        let e = Goals.estimate(goal(1_000_000, start: 1_000_000), history, now: now, zone: zone)
        #expect(e.reached)
        #expect(e.fraction == 1)
        #expect(e.daysLeft == nil)
    }

    @Test func aGoalCloseByIsCountedInDaysAndPayDaysOnlyWhereSalariesAreRecorded() {
        let noSalary = history.map { t -> Txn in
            var t = t
            if t.categoryId == Goals.SALARY { t.categoryId = "business" }
            return t
        }
        let e = Goals.estimate(goal(1_400_000, start: 500_000), noSalary, now: now, zone: zone)
        #expect(e.daysLeft == 11)
        #expect(e.monthsLeft == 1)
        #expect(e.salariesLeft == nil)
    }

    @Test func transfersAndOtherCurrenciesAreNeitherSavedNorSpent() {
        let extra = history + [
            txn(2026, 11, 15, 5_000_000, .TRANSFER),
            txn(2026, 12, 3, 5_000_000, .TRANSFER),
            txn(2026, 11, 20, 9_000_000, .EXPENSE, currency: "USD"),
        ]
        let e = Goals.estimate(goal(2_000_000, start: 500_000), extra, now: now, zone: zone)
        #expect(e.savedMinor == 1_300_000)
        #expect(e.monthlyMinor == 300_000)
    }

    @Test func tooSlowToNameADateIsSaidSo() {
        let records = [txn(2026, 10, 1, 1_000, .INCOME), txn(2026, 11, 1, 1_000, .INCOME)]
        let e = Goals.estimate(goal(9_000_000), records, now: now, zone: zone)
        #expect((e.monthlyMinor ?? 0) > 0)
        #expect(e.daysLeft == nil)
    }
}
