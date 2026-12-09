import Foundation
import Testing
@testable import RiyalEngine

/// `TimeSlice` and `RecordFilter`, from Android's `Periods.kt` and `MainViewModel`.
/// Android has no tests for them; these are our own.
struct PeriodsTests {

    let muscat = TimeZone(identifier: "Asia/Muscat")!

    @Test func aMonthRunsFromItsFirstMidnightToTheNext() {
        let s = TimeSlice.ofMonth(YearMonth(2026, 2), muscat)
        #expect(s.firstDay == LocalDate(2026, 2, 1))
        #expect(s.lastDay == LocalDate(2026, 2, 28))
        #expect(s.lengthDays == 28)
        #expect(s.month == YearMonth(2026, 2))
        #expect(s.contains(LocalDate(2026, 2, 28).atStartOfDay(muscat) + 86_399_999))
        #expect(!s.contains(LocalDate(2026, 3, 1).atStartOfDay(muscat)))
        #expect(!s.contains(s.start - 1))
    }

    @Test func aMonthStepsByCalendarMonths() {
        let jan = TimeSlice.ofMonth(YearMonth(2026, 1), muscat)
        #expect(jan.shifted(back: false) == .ofMonth(YearMonth(2026, 2), muscat))
        #expect(jan.shifted(back: true) == .ofMonth(YearMonth(2025, 12), muscat))
        #expect(jan.shifted(back: false).shifted(back: false).lengthDays == 31)
    }

    @Test func aRangeOfDaysStepsByItsOwnLength() {
        let s = TimeSlice.ofDays(LocalDate(2026, 3, 10), LocalDate(2026, 3, 16), muscat)
        #expect(s.lengthDays == 7)
        #expect(s.month == nil)
        #expect(s.name == .days(LocalDate(2026, 3, 10), LocalDate(2026, 3, 16)))
        let next = s.shifted(back: false)
        #expect(next.firstDay == LocalDate(2026, 3, 17))
        #expect(next.lastDay == LocalDate(2026, 3, 23))
        let back = s.shifted(back: true)
        #expect(back.firstDay == LocalDate(2026, 3, 3))
        #expect(back.lastDay == LocalDate(2026, 3, 9))
    }

    @Test func aWholeMonthPickedAsDaysStillStepsByDays() {
        // Only a slice made as a month keeps to calendar months; days stay days.
        let s = TimeSlice.ofDays(LocalDate(2026, 1, 1), LocalDate(2026, 1, 31), muscat)
        #expect(s.shifted(back: false).lastDay == LocalDate(2026, 3, 3))
    }

    @Test func weekdaysFollowJavaTime() {
        #expect(LocalDate(1970, 1, 1).dayOfWeek == 4)   // Thursday
        #expect(LocalDate(2026, 12, 6).dayOfWeek == 7)  // Sunday
        #expect(LocalDate(2026, 12, 7).dayOfWeek == 1)  // Monday
        #expect(LocalDate(1969, 12, 28).dayOfWeek == 7) // before the epoch
    }

    @Test func thisWeekRunsSundayToSaturdayAndHoldsToday() {
        let w = TimeSlice.thisWeek(muscat)
        #expect(w.firstDay.dayOfWeek == 7)
        #expect(w.lastDay.dayOfWeek == 6)
        #expect(w.lengthDays == 7)
        #expect(w.contains(Prefs.nowMillis()))
    }

    @Test func thisMonthYearAndLastMonthsHoldNow() {
        let now = Prefs.nowMillis()
        let today = LocalDate.now(muscat)
        #expect(TimeSlice.thisMonth(muscat).contains(now))
        #expect(TimeSlice.thisMonth(muscat).month == today.yearMonth)
        let year = TimeSlice.thisYear(muscat)
        #expect(year.contains(now))
        #expect(year.firstDay == LocalDate(today.year, 1, 1))
        #expect(year.name == .year(today.year))
        let three = TimeSlice.lastMonths(3, muscat)
        #expect(three.contains(now))
        #expect(three.firstDay == today.yearMonth.minusMonths(2).atDay(1))
        #expect(three.endExclusive == TimeSlice.thisMonth(muscat).endExclusive)
    }

    @Test func allTimeStartsOnTheOldestRecordsDay() {
        let old = LocalDate(2024, 5, 9).atStartOfDay(muscat) + 15 * 3_600_000
        let t = Txn(id: "a", atMillis: old, amountMinor: 1_000, currency: "OMR", type: .EXPENSE,
                    fromAccountId: "acc_a", merchant: "Example Cafe", sender: "BankA", body: "b",
                    categoryId: "food", categorySource: "auto", confidence: 90)
        let s = TimeSlice.allTime([t], muscat)
        #expect(s.firstDay == LocalDate(2024, 5, 9))
        #expect(s.lastDay == LocalDate.now(muscat))
        #expect(s.name == .allTime)
        let empty = TimeSlice.allTime([], muscat)
        #expect(empty.firstDay == LocalDate.now(muscat))
        #expect(empty.lengthDays == 1)
    }

    func txn(_ id: String, category: String, from: String? = nil, to: String? = nil) -> Txn {
        Txn(id: id, atMillis: 1_800_000_000_000, amountMinor: 1_000, currency: "OMR",
            type: to != nil && from != nil ? .TRANSFER : (to != nil ? .INCOME : .EXPENSE),
            fromAccountId: from, toAccountId: to, merchant: nil, sender: "BankA", body: "b \(id)",
            categoryId: category, categorySource: "auto", confidence: 90)
    }

    @Test func anEmptyFilterAdmitsEverything() {
        let all = [txn("1", category: "food", from: "acc_a"), txn("2", category: "salary", to: "acc_b")]
        #expect(RecordFilter().apply(all) == all)
        #expect(RecordFilter().count == 0)
        #expect(RecordFilter().oneAccount == nil)
    }

    @Test func aFilterNarrowsByAccountOnEitherSideAndByCategory() {
        let a = txn("1", category: "food", from: "acc_a")
        let b = txn("2", category: "salary", to: "acc_b")
        let move = txn("3", category: "transfer", from: "acc_b", to: "acc_c")
        let all = [a, b, move]
        let onB = RecordFilter().togglingAccount("acc_b")
        #expect(onB.oneAccount == "acc_b")
        #expect(onB.apply(all) == [b, move])
        let foodOnB = onB.togglingCategory("food")
        #expect(foodOnB.count == 2)
        #expect(foodOnB.apply(all).isEmpty)
        #expect(foodOnB.togglingAccount("acc_b").apply(all) == [a])
        #expect(onB.togglingAccount("acc_a").oneAccount == nil)
    }

    @Test func aDeletedAccountLeavesTheFilter() {
        let f = RecordFilter(accounts: ["acc_a", "acc_gone"], categories: ["food"])
        let kept = f.keepingAccounts(["acc_a", "acc_b"])
        #expect(kept.accounts == ["acc_a"])
        #expect(kept.categories == ["food"])
    }
}
