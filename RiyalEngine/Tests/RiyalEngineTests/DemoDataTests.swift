import Foundation
import Testing
@testable import RiyalEngine

/// The screenshots' made-up store: whole, in the past, and with this month filled in on
/// any day of it.
@Suite struct DemoDataTests {

    let zone = TimeZone(identifier: "Asia/Muscat")!

    func at(_ y: Int, _ m: Int, _ d: Int, hour: Int64 = 12) -> Int64 {
        LocalDate(y, m, d).atStartOfDay(zone) + hour * 3_600_000
    }

    @Test func everyRecordIsInThePastAndPointsAtADemoAccount() {
        let now = at(2026, 12, 17)
        let demo = DemoData.build(now: now, zone: zone)
        let ids = Set(demo.accounts.map(\.id))
        #expect(!demo.txns.isEmpty)
        for t in demo.txns {
            #expect(t.atMillis < now)
            #expect(t.accountId.map(ids.contains) == true)
            #expect(Categories.builtin.contains { $0.id == t.categoryId })
        }
        #expect(Set(demo.txns.map(\.id)).count == demo.txns.count)
        #expect(demo.txns == demo.txns.sorted { $0.atMillis > $1.atMillis })
    }

    @Test func thisMonthHasRecordsAnHourIntoIt() {
        for now in [at(2026, 12, 1, hour: 1), at(2026, 12, 1, hour: 9), at(2026, 12, 31, hour: 23)] {
            let demo = DemoData.build(now: now, zone: zone)
            let (start, _) = YearMonth.of(now, zone).bounds(zone)
            let thisMonth = demo.txns.filter { $0.atMillis >= start }
            #expect(thisMonth.count >= 20)
            #expect(demo.txns.allSatisfy { $0.atMillis < now })
        }
    }

    @Test func threeMonthsWithIncomeSpendingAndATransfer() {
        let now = at(2026, 12, 17)
        let demo = DemoData.build(now: now, zone: zone)
        let months = Set(demo.txns.map { YearMonth.of($0.atMillis, zone) })
        #expect(months == [YearMonth(2026, 10), YearMonth(2026, 11), YearMonth(2026, 12)])
        #expect(demo.txns.contains { $0.isIncome })
        #expect(demo.txns.contains { $0.isTransfer && $0.toAccountId == DemoData.SAVINGS_ACCOUNT })
        #expect(demo.budget.startMillis == YearMonth(2026, 12).bounds(zone).0)
        #expect(demo.subscription.renewsMillis > now)
    }

    @Test func somethingForReviewAndNeedsACategory() {
        let now = at(2026, 12, 17)
        let demo = DemoData.build(now: now, zone: zone)
        #expect(demo.reviews.count == 2)
        #expect(demo.reviews.allSatisfy { $0.state == ReviewItem.STATE_PENDING && $0.atMillis < now })
        #expect(demo.reviews.contains { $0.directionOnly } && demo.reviews.contains { !$0.directionOnly })
        let groups = Stats.unfiledByMerchant(demo.txns, DemoData.CURRENCY)
        #expect(Set(groups.map(\.merchant)) == ["Sample Trading", "Example General Trading and Contracting Company"])
    }

    @Test func aLongHistoryForTiming() {
        let now = at(2026, 12, 17)
        let demo = DemoData.build(now: now, zone: zone, months: 120)
        let months = Set(demo.txns.map { YearMonth.of($0.atMillis, zone) })
        #expect(months.count == 120)
        #expect(demo.txns.count > 2_500)
        #expect(Set(demo.txns.map(\.id)).count == demo.txns.count)
        #expect(demo.txns.allSatisfy { $0.atMillis < now })
    }
}
