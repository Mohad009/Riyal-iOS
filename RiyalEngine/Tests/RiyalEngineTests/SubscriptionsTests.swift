import Foundation
import Testing
@testable import RiyalEngine

/// iOS only (M13): when each subscription renews, how a charge moves it on, the reminders
/// to set, and the steady charges offered as subscriptions. Our own tests; Android has no
/// subscriptions. Made-up data.
@Suite struct SubscriptionsTests {

    let zone = TimeZone(identifier: "Asia/Muscat")!

    func at(_ d: LocalDate, hour: Int64 = 12) -> Int64 { d.atStartOfDay(zone) + hour * 3_600_000 }

    var now: Int64 { at(LocalDate(2026, 12, 17)) }

    func charge(_ d: LocalDate, _ amount: Int64 = 4_500, merchant: String = "Example Stream", currency: String = "OMR",
                _ type: TxnType = .EXPENSE) -> Txn {
        Txn(id: "s-\(d)-\(amount)-\(merchant)-\(currency)", atMillis: at(d), amountMinor: amount, currency: currency,
            type: type, fromAccountId: type == .INCOME ? nil : "acc_a", toAccountId: type == .INCOME ? "acc_a" : nil,
            merchant: merchant, sender: "BankMuscat", body: "test", categoryId: "entertainment",
            categorySource: "auto", confidence: 90)
    }

    func sub(_ every: Subscription.Every = .MONTH, renews: LocalDate, remind: Int = 3, trial: LocalDate? = nil,
             merchant: String? = "Example Stream", id: String = "sub_a", name: String = "Example Stream") -> Subscription {
        Subscription(id: id, name: name, amountMinor: 4_500, currency: "OMR", every: every,
                     renewsMillis: renews.atStartOfDay(zone), remindDays: remind,
                     trialEndsMillis: trial?.atStartOfDay(zone), merchant: merchant)
    }

    // ── the steps ──

    @Test func aMonthKeepsItsDayAndAShortMonthTakesItsLast() {
        let jan31 = LocalDate(2027, 1, 31)
        #expect(Subscription.Every.MONTH.after(jan31, 1) == LocalDate(2027, 2, 28))
        #expect(Subscription.Every.MONTH.after(jan31, 2) == LocalDate(2027, 3, 31))
        #expect(Subscription.Every.MONTH.after(LocalDate(2028, 1, 31), 1) == LocalDate(2028, 2, 29))
        #expect(Subscription.Every.QUARTER.after(LocalDate(2026, 11, 30), 1) == LocalDate(2027, 2, 28))
        #expect(Subscription.Every.YEAR.after(LocalDate(2028, 2, 29), 1) == LocalDate(2029, 2, 28))
        #expect(Subscription.Every.WEEK.after(LocalDate(2026, 12, 28), 1) == LocalDate(2027, 1, 4))
        #expect(Subscription.Every.FORTNIGHT.after(LocalDate(2026, 12, 28), 2) == LocalDate(2027, 1, 25))
    }

    @Test func gapsFoundBetweenChargesNameTheirStep() {
        #expect(Subscription.Every.of(days: 7) == .WEEK)
        #expect(Subscription.Every.of(days: 14) == .FORTNIGHT)
        #expect(Subscription.Every.of(days: 30) == .MONTH)
        #expect(Subscription.Every.of(days: 91) == .QUARTER)
        #expect(Subscription.Every.of(days: 365) == .YEAR)
        #expect(Subscription.Every.of(days: 50) == nil)
    }

    // ── the next renewal ──

    @Test func aRenewalStillToComeIsTheNextOne() {
        let s = sub(renews: LocalDate(2026, 12, 22))
        #expect(Subscriptions.nextRenewal(s, [], now: now, zone: zone) == LocalDate(2026, 12, 22))
    }

    @Test func onItsDayARenewalIsStillNextAndTheDayAfterTheOneAfterIs() {
        let s = sub(renews: LocalDate(2026, 12, 17))
        #expect(Subscriptions.nextRenewal(s, [], now: now, zone: zone) == LocalDate(2026, 12, 17))
        #expect(Subscriptions.nextRenewal(s, [], now: at(LocalDate(2026, 12, 18), hour: 0), zone: zone)
                == LocalDate(2027, 1, 17))
    }

    @Test func aDateLongGoneRollsOnToTheNextFromItsDay() {
        let weekly = sub(.WEEK, renews: LocalDate(2024, 1, 3)) // a Wednesday
        #expect(Subscriptions.nextRenewal(weekly, [], now: now, zone: zone) == LocalDate(2026, 12, 23))
        let monthly = sub(renews: LocalDate(2025, 3, 31))
        #expect(Subscriptions.nextRenewal(monthly, [], now: now, zone: zone) == LocalDate(2026, 12, 31))
        let yearly = sub(.YEAR, renews: LocalDate(2020, 6, 1))
        #expect(Subscriptions.nextRenewal(yearly, [], now: now, zone: zone) == LocalDate(2027, 6, 1))
    }

    @Test func aChargeAtItsShopMovesTheNextRenewalOn() {
        let s = sub(renews: LocalDate(2026, 12, 20))
        // Charged three days early: that was this renewal.
        let txns = [charge(LocalDate(2026, 12, 17))]
        #expect(Subscriptions.nextRenewal(s, txns, now: now, zone: zone) == LocalDate(2027, 1, 17))
    }

    @Test func aChargeLongBeforeTheRenewalOrElsewhereMovesNothing() {
        let s = sub(renews: LocalDate(2026, 12, 28))
        let txns = [
            charge(LocalDate(2026, 11, 28)),                       // the renewal before
            charge(LocalDate(2026, 12, 16), merchant: "Other Shop"),
            charge(LocalDate(2026, 12, 16), currency: "AED"),
            charge(LocalDate(2026, 12, 16), 4_500, .INCOME),
        ]
        #expect(Subscriptions.nextRenewal(s, txns, now: now, zone: zone) == LocalDate(2026, 12, 28))
    }

    @Test func theShopMatchesWhateverItsCaseAndSpaces() {
        let s = sub(renews: LocalDate(2026, 12, 18))
        let txns = [charge(LocalDate(2026, 12, 16), merchant: "  EXAMPLE stream ")]
        #expect(Subscriptions.nextRenewal(s, txns, now: now, zone: zone) == LocalDate(2027, 1, 16))
    }

    @Test func oneWithoutAShopFollowsItsDatesAlone() {
        let s = sub(renews: LocalDate(2026, 12, 10), merchant: nil)
        #expect(Subscriptions.charges(s, [charge(LocalDate(2026, 12, 10))]).isEmpty)
        #expect(Subscriptions.nextRenewal(s, [charge(LocalDate(2026, 12, 10))], now: now, zone: zone)
                == LocalDate(2027, 1, 10))
    }

    @Test func theListPutsWhatComesFirstFirstWithATrialsEnd() {
        let subs = [
            sub(renews: LocalDate(2027, 1, 5), id: "sub_late", name: "Late"),
            sub(renews: LocalDate(2027, 1, 9), trial: LocalDate(2026, 12, 19), id: "sub_trial", name: "Trial"),
            sub(renews: LocalDate(2026, 12, 25), id: "sub_soon", name: "Soon"),
        ]
        let list = Subscriptions.upcoming(subs, [], now: now, zone: zone)
        #expect(list.map(\.subscription.id) == ["sub_trial", "sub_soon", "sub_late"])
        #expect(list[0].trialEnd == LocalDate(2026, 12, 19))
        #expect(list[0].daysLeft == 2)
        #expect(list[1].trialEnd == nil)
        #expect(list[1].daysLeft == 8)
    }

    @Test func whileATrialRunsItsEndIsTheDayCountedEvenWithARenewalBefore() {
        let s = sub(renews: LocalDate(2026, 12, 20), trial: LocalDate(2027, 1, 2))
        let u = Subscriptions.upcoming([s], [], now: now, zone: zone)[0]
        #expect(u.trialEnd == LocalDate(2027, 1, 2))
        #expect(u.daysLeft == 16)
    }

    @Test func aTrialThatHasEndedIsNoLongerOne() {
        let s = sub(renews: LocalDate(2027, 1, 9), trial: LocalDate(2026, 12, 16))
        #expect(Subscriptions.trialEnd(s, now: now, zone: zone) == nil)
        #expect(Subscriptions.trialEnd(s, now: at(LocalDate(2026, 12, 16), hour: 23), zone: zone)
                == LocalDate(2026, 12, 16))
    }

    // ── reminders ──

    @Test func remindersComeTheChosenDaysBeforeEachOfTheNextRenewalsAtNine() {
        let s = sub(renews: LocalDate(2026, 12, 25), remind: 3)
        let r = Subscriptions.reminders([s], [], now: now, zone: zone)
        #expect(r.map(\.due) == [LocalDate(2026, 12, 25), LocalDate(2027, 1, 25), LocalDate(2027, 2, 25)])
        #expect(r[0].fireAtMillis == LocalDate(2026, 12, 22).atStartOfDay(zone) + 9 * 3_600_000)
        #expect(r[0].id == "sub.sub_a.2026-12-25")
        #expect(r.allSatisfy { $0.kind == .renews && $0.daysBefore == 3 && $0.amountMinor == 4_500 })
    }

    @Test func aReminderWhoseTimeHasGoneIsLeftOut() {
        // Renews in two days with a week's notice: too late for this one.
        let s = sub(renews: LocalDate(2026, 12, 19), remind: 7)
        let r = Subscriptions.reminders([s], [], now: now, zone: zone)
        #expect(r.map(\.due) == [LocalDate(2027, 1, 19), LocalDate(2027, 2, 19)])
        // The day before at nine, already past at noon on that day.
        let tomorrow = sub(renews: LocalDate(2026, 12, 18), remind: 1)
        #expect(Subscriptions.reminders([tomorrow], [], now: now, zone: zone).first?.due == LocalDate(2027, 1, 18))
    }

    @Test func noReminderWhenNoneIsChosen() {
        #expect(Subscriptions.reminders([sub(renews: LocalDate(2026, 12, 25), remind: 0)], [], now: now, zone: zone)
                .isEmpty)
    }

    @Test func aTrialIsRemindedOfBeforeItEndsAndRenewalsBeforeThatAreNot() {
        let s = sub(renews: LocalDate(2026, 12, 21), remind: 1, trial: LocalDate(2027, 1, 21))
        let r = Subscriptions.reminders([s], [], now: now, zone: zone)
        #expect(r.first?.kind == .trialEnds)
        #expect(r.first?.due == LocalDate(2027, 1, 21))
        #expect(r.first?.id == "sub.sub_a.trial.2027-01-21")
        // Of the next three renewals (21 Dec, 21 Jan, 21 Feb) only the one after the trial.
        #expect(r.filter { $0.kind == .renews }.map(\.due) == [LocalDate(2027, 2, 21)])
    }

    @Test func remindersFollowTheChargeThatMovedTheRenewal() {
        let s = sub(renews: LocalDate(2026, 12, 20))
        let r = Subscriptions.reminders([s], [charge(LocalDate(2026, 12, 17))], now: now, zone: zone)
        #expect(r.first?.due == LocalDate(2027, 1, 17))
    }

    @Test func atMostSixtyRemindersSoonestFirst() {
        let subs = (0..<30).map { sub(.WEEK, renews: LocalDate(2026, 12, 25), id: "sub_\($0)") }
        let r = Subscriptions.reminders(subs, [], now: now, zone: zone)
        #expect(r.count == Subscriptions.MAX_REMINDERS)
        #expect(r == r.sorted { $0.fireAtMillis < $1.fireAtMillis || ($0.fireAtMillis == $1.fireAtMillis && $0.id < $1.id) })
        #expect(r.last?.due == LocalDate(2027, 1, 1))
    }

    // ── found in the records ──

    var monthly: [Txn] {
        [charge(LocalDate(2026, 9, 3)), charge(LocalDate(2026, 10, 3)), charge(LocalDate(2026, 11, 3)),
         charge(LocalDate(2026, 12, 3))]
    }

    @Test func steadyChargesAreOfferedWithTheirStepAndCurrency() {
        let yearlyAed = [charge(LocalDate(2023, 12, 10), 12_000, merchant: "Cloud Box", currency: "AED"),
                         charge(LocalDate(2024, 12, 10), 12_000, merchant: "Cloud Box", currency: "AED"),
                         charge(LocalDate(2025, 12, 10), 12_000, merchant: "Cloud Box", currency: "AED")]
        let found = Subscriptions.found(monthly + yearlyAed, [], notSubscriptions: [], now: now)
        #expect(found.map(\.key) == ["cloud box", "example stream"])
        #expect(found[0].currency == "AED")
        #expect(found[0].every == .YEAR)
        #expect(found[1].every == .MONTH)
        #expect(found[1].recurring.occurrences == 4)
    }

    @Test func aShopFollowedOrTurnedDownIsNotOfferedAgain() {
        #expect(Subscriptions.found(monthly, [sub(renews: LocalDate(2027, 1, 3), merchant: "EXAMPLE STREAM")],
                                    notSubscriptions: [], now: now).isEmpty)
        #expect(Subscriptions.found(monthly, [], notSubscriptions: ["example stream"], now: now).isEmpty)
        #expect(Subscriptions.found(monthly, [sub(renews: LocalDate(2027, 1, 3), merchant: nil)],
                                    notSubscriptions: [], now: now).count == 1)
    }

    @Test func aYesMakesOneRenewingAStepAfterItsLastCharge() throws {
        let f = try #require(Subscriptions.found(monthly, [], notSubscriptions: [], now: now).first)
        let s = Subscriptions.from(f, id: "sub_new", zone: zone)
        #expect(s.name == "Example Stream")
        #expect(s.merchant == "Example Stream")
        #expect(s.amountMinor == 4_500)
        #expect(s.every == .MONTH)
        #expect(s.categoryId == "entertainment")
        #expect(s.remindDays == Subscriptions.DEFAULT_REMIND)
        #expect(LocalDate.of(s.renewsMillis, zone) == LocalDate(2027, 1, 3))
        // Its last charge is a step behind, so it doesn't move the renewal on by itself.
        #expect(Subscriptions.nextRenewal(s, monthly, now: now, zone: zone) == LocalDate(2027, 1, 3))
    }
}
