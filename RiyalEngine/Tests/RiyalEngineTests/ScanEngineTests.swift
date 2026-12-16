import Testing
import Foundation
@testable import RiyalEngine

extension SharedState {
/// Android has no ScanEngine tests (it needs a phone's inbox); these are our own, a whole
/// pass over a made-up inbox: the gates, accounts found from balances, records routed to
/// them, an incremental pass that neither loses nor doubles, and the user's answers.
/// Serialized: the store sets the process-wide custom categories, as on Android.
@Suite(.serialized) final class ScanEngineTests {

    let dir: URL
    let suite = "riyal-scan-\(UUID().uuidString)"
    let prefs: Prefs
    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000
    var inbox: [RawSms] = []
    /// What each pass asked the inbox for.
    var asked: [Int64] = []

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("riyal-scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        prefs = Prefs(UserDefaults(suiteName: suite)!)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        Categories.setCustom([])
    }

    lazy var store = Store(file: dir.appendingPathComponent("riyal_store.json"), log: VerboseLog(), now: { [base] in base })

    func engine(build: String = "0") -> ScanEngine {
        ScanEngine(prefs: prefs, store: store, log: VerboseLog(), appBuild: build,
                   now: { [base] in base + 1_000 * self.hour }) { since in
            self.asked.append(since)
            return self.inbox.filter { $0.atMillis >= since }.kSortedBy { -$0.atMillis }
        }
    }

    func add(_ sender: String, _ body: String, at hours: Int64) {
        inbox.append(RawSms(id: Int64(inbox.count + 1), sender: sender, body: body, atMillis: base + hours * hour))
    }

    func debit(_ amount: String, _ tail: String, balance: String) -> String {
        "OMR \(amount) is debited from your a/c 0427XXXXXXXX\(tail) on 28/08/2026 14:05:11. New Available Balance is OMR \(balance)."
    }

    func credit(_ amount: String, _ tail: String, balance: String) -> String {
        "OMR \(amount) is credited to your a/c 0427XXXXXXXX\(tail) on 28/08/2026 14:05:11. New Available Balance is OMR \(balance)."
    }

    /// A month of one account: pay in, then three purchases, each balance following on.
    func aMonth() {
        add("BankMuscat", credit("500.000", "1234", balance: "600.000"), at: 0)
        add("BankMuscat", debit("12.500", "1234", balance: "587.500"), at: 1)
        add("BankMuscat", debit("7.500", "1234", balance: "580.000"), at: 2)
        add("BankMuscat", debit("30.000", "1234", balance: "550.000"), at: 3)
    }

    @Test func theFirstPassFindsTheAccountAndRoutesEveryRecordToIt() throws {
        aMonth()
        let summary = engine().run()
        #expect(summary.scanned == 4)
        #expect(summary.parsed == 4)
        #expect(summary.review == 0)
        let account = try #require(store.accounts.first)
        #expect(store.accounts.count == 1)
        #expect(account.last4 == "1234")
        #expect(store.txns.allSatisfy { $0.fromAccountId == account.id || $0.toAccountId == account.id })
        #expect(store.txns.filter(\.isIncome).map(\.amountMinor) == [500_000])
        #expect(store.txns.filter(\.isExpense).map(\.amountMinor).sorted() == [7_500, 12_500, 30_000])
        // Every id is the message hash, so a rescan and an Android backup agree on it.
        #expect(Set(store.txns.map(\.id)) == Set(inbox.map(ScanEngine.hashOf)))
        #expect(prefs.scanHighWaterMillis == base + 3 * hour)
        #expect(prefs.scanFingerprint == engine().fingerprintOf())
    }

    @Test func aSecondPassReadsOnlyWhatIsNewAndCountsNothingTwice() {
        aMonth()
        engine().run()
        add("BankMuscat", debit("5.000", "1234", balance: "545.000"), at: 4)
        let summary = engine().run()
        // From before the newest message the first pass saw, not from the start.
        #expect(asked == [0, base + 3 * hour - Prefs.SCAN_OVERLAP_MILLIS])
        #expect(summary.scanned == 5)
        #expect(store.txns.count == 5)
        #expect(Set(store.txns.map(\.id)).count == 5)
        #expect(store.accounts.count == 1)
        // And again with nothing new: nothing changes.
        engine().run()
        #expect(store.txns.count == 5)
    }

    @Test func theFirstPassAfterAnUpdateReadsEverything() {
        aMonth()
        engine(build: "14").run()
        engine(build: "14").run()
        #expect(asked.last != 0)
        // A new build may read messages differently: what was read the old way is read again.
        engine(build: "15").run()
        #expect(asked.last == 0)
        #expect(prefs.scanFingerprint == engine(build: "15").fingerprintOf())
    }

    @Test func anIncrementalPassKeepsWhatFellOutsideItsWindow() {
        // Three days apart: only the newest falls inside the next pass's overlap.
        add("BankMuscat", credit("500.000", "1234", balance: "600.000"), at: 0)
        add("BankMuscat", debit("12.500", "1234", balance: "587.500"), at: 72)
        add("BankMuscat", debit("7.500", "1234", balance: "580.000"), at: 144)
        add("BankMuscat", debit("30.000", "1234", balance: "550.000"), at: 216)
        engine().run()
        add("BankMuscat", debit("5.000", "1234", balance: "545.000"), at: 240)
        let summary = engine().run()
        #expect(summary.scanned == 2)
        #expect(store.txns.count == 5)
        #expect(store.accounts.count == 1)
        #expect(store.txns.allSatisfy { $0.fromAccountId != nil || $0.toAccountId != nil })
    }

    @Test func onlyAFullPassNoticesAMessageGoneFromTheInbox() {
        aMonth()
        engine().run()
        inbox.removeLast()
        engine().run()
        #expect(store.txns.count == 4, "an incremental pass is the truth only about what it read")
        engine().run(full: true)
        #expect(store.txns.count == 3)
    }

    func entry(_ m: RawSms) -> InboxEntry {
        InboxEntry(sender: m.sender, body: m.body, atMillis: m.atMillis, route: .paste, capturedAtMillis: base + 999 * hour)
    }

    @Test func historyPutInBehindTheMarkIsReadOnTheNextPass() {
        // iOS only. A pasted or imported message is dated long before the mark; without the
        // note the next pass reads only what is new and never sees it.
        aMonth()
        engine().run()
        add("BankMuscat", credit("100.000", "1234", balance: "100.000"), at: -200)
        engine().run()
        #expect(store.txns.count == 4, "the usual window stops short of it")

        ScanWindow.noteAdded([entry(inbox.last!)], prefs: prefs, now: base + 999 * hour)
        let summary = engine().run()
        #expect(asked.last == 0)
        #expect(summary.scanned == 5)
        #expect(store.txns.count == 5)
        #expect(store.accounts.count == 1)
        #expect(prefs.scanHistoryAddedAt == 0)
        // And then back to reading only what is new.
        engine().run()
        #expect(asked.last == base + 3 * hour - Prefs.SCAN_OVERLAP_MILLIS)
    }

    @Test func historyPutInWhileAPassRunsWaitsForTheNextOne() {
        aMonth()
        engine().run()
        // Noted after this pass began (its clock reads base + 1000 h): it may have been missed.
        prefs.scanHistoryAddedAt = base + 1_001 * hour
        engine().run()
        #expect(prefs.scanHistoryAddedAt == base + 1_001 * hour)
    }

    @Test func onlyMessagesBehindTheWindowNeedAFullPass() {
        // Nothing read yet: the first pass reads everything anyway.
        ScanWindow.noteAdded([entry(RawSms(id: 0, sender: "B", body: "x", atMillis: base))], prefs: prefs, now: base)
        #expect(prefs.scanHistoryAddedAt == 0)
        aMonth()
        engine().run()
        // Inside the overlap: the usual pass reaches it.
        ScanWindow.noteAdded([entry(RawSms(id: 0, sender: "B", body: "x", atMillis: base + 2 * hour))], prefs: prefs, now: base)
        #expect(prefs.scanHistoryAddedAt == 0)
        ScanWindow.noteAdded([entry(RawSms(id: 0, sender: "B", body: "x", atMillis: base - 100 * hour))], prefs: prefs, now: base)
        #expect(prefs.scanHistoryAddedAt == base)
    }

    @Test func theGatesLeaveOutPeopleAdvertsAndSendersThatAreNoBank() {
        aMonth()
        add("+96890000000", debit("1.000", "1234", balance: "549.000"), at: 4)
        add("AD-Example", debit("2.000", "1234", balance: "548.000"), at: 5)
        add("Example Shop", debit("3.000", "1234", balance: "547.000"), at: 6)
        let summary = engine().run()
        #expect(summary.scanned == 7)
        #expect(summary.skipped == 3)
        #expect(store.txns.count == 4)
        #expect(store.txns.allSatisfy { $0.sender == "BankMuscat" })
    }

    @Test func aSenderTheUserExcludedIsNeverRead() {
        aMonth()
        prefs.excludedSenders = ["bankmuscat"]
        let summary = engine().run()
        #expect(summary.skipped == 4)
        #expect(store.txns.isEmpty)
    }

    @Test func aKindTheUserSaidIsNothingIsSkippedEverywhere() {
        aMonth()
        engine().run()
        let key = Skeleton.of("BankMuscat", inbox[1].body)
        store.setLabel(key, .NONE)
        // A taught answer changes the fingerprint, so the next pass reads everything again.
        engine().run()
        #expect(asked.last == 0)
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.isIncome == true)
    }

    @Test func aKindTaughtAsTransferIsRecordedAsOne() {
        aMonth()
        store.setLabel(Skeleton.of("BankMuscat", inbox[3].body), .TRANSFER)
        engine().run()
        let transfers = store.txns.filter { $0.type == .TRANSFER }
        #expect(transfers.count == 3)
        #expect(transfers.allSatisfy { $0.categoryId == Categories.TRANSFER_ID && $0.fromAccountId != nil })
    }

    @Test func aMoveBetweenTwoOfTheUsersAccountsIsNominatedAsATransfer() {
        aMonth()
        add("BankMuscat", credit("200.000", "5678", balance: "900.000"), at: 0)
        add("BankMuscat", debit("50.000", "5678", balance: "850.000"), at: 1)
        add("BankMuscat", debit("100.000", "1234", balance: "450.000"), at: 10)
        add("BankMuscat", credit("100.000", "5678", balance: "950.000"), at: 10)
        let summary = engine().run()
        #expect(Set(store.accounts.compactMap(\.last4)) == ["1234", "5678"])
        #expect(summary.transfers == 1)
        let pair = store.transfers.first
        #expect(pair?.amountMinor == 100_000)
    }

    @Test func aMessageWithNoDirectionGoesToReview() {
        aMonth()
        add("BankMuscat", "A charge of OMR 4.000 on a/c 0427XXXXXXXX1234 on 28/08/2026. Ref 0000.", at: 4)
        let summary = engine().run()
        #expect(summary.review == 1)
        #expect(store.reviews.count == 1)
        #expect(store.txns.count == 4)
    }

    @Test func progressIsReportedThroughEveryPhase() {
        aMonth()
        var phases: [String] = []
        engine().run { p in if phases.last != p.phase { phases.append(p.phase) } }
        #expect(phases == ["scan_phase_reading", "scan_phase_accounts", "scan_phase_building",
                           "scan_phase_transfers", "scan_phase_saving"])
    }
}
}
