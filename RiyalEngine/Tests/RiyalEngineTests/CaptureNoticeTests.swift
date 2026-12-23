import Testing
import Foundation
@testable import RiyalEngine

extension SharedState {
/// iOS only (M11): what the capture notification says about a message, after a whole pass
/// over a made-up inbox. Serialized with the other scanning suites: the store sets the
/// process-wide custom categories, and the rates are in the scan's fingerprint.
@Suite(.serialized) final class CaptureNoticeTests {

    let dir: URL
    let suite = "riyal-notice-\(UUID().uuidString)"
    let prefs: Prefs
    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000
    var inbox: [InboxEntry] = []

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("riyal-notice-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        prefs = Prefs(UserDefaults(suiteName: suite)!)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        Categories.setCustom([])
    }

    lazy var store = Store(file: dir.appendingPathComponent("riyal_store.json"), log: VerboseLog(), now: { [base] in base })

    func engine() -> ScanEngine {
        ScanEngine(prefs: prefs, store: store, log: VerboseLog(), now: { [base] in base + 1_000 * self.hour }) { since in
            Array(Inbox.messages(self.inbox).filter { $0.atMillis >= since }.reversed())
        }
    }

    @discardableResult
    func add(_ body: String, at hours: Int64, sender: String = "BankMuscat") -> InboxEntry {
        let e = InboxEntry(sender: sender, body: body, atMillis: base + hours * hour, route: .shortcut,
                           capturedAtMillis: base + hours * hour)
        inbox.append(e)
        return e
    }

    func debit(_ amount: String, balance: String, at place: String? = nil) -> String {
        "OMR \(amount) is debited from your a/c 0427XXXXXXXX1234" + (place.map { " at \($0)" } ?? "") +
            " on 28/08/2026 14:05:11. New Available Balance is OMR \(balance)."
    }

    func credit(_ amount: String, _ tail: String = "1234", balance: String) -> String {
        "OMR \(amount) is credited to your a/c 0427XXXXXXXX\(tail) on 28/08/2026 14:05:11. New Available Balance is OMR \(balance)."
    }

    /// Pay in, then two purchases: the account and its kinds of message are known.
    func history() {
        add(credit("500.000", balance: "600.000"), at: 0)
        add(debit("12.500", balance: "587.500"), at: 1)
        add(debit("7.500", balance: "580.000"), at: 2)
        engine().run()
    }

    @Test func aMessageIdIsItsRecordsId() {
        let e = add(debit("3.500", balance: "596.500"), at: 0)
        engine().run()
        #expect(store.txns.map(\.id) == [CaptureNotice.messageId(e)])
    }

    @Test func aShopWithARuleIsFiledAndSaysItsCategory() throws {
        history()
        _ = store.addRule(UserRule(pattern: "example cafe", categoryId: "food"))
        let e = add(debit("3.500", balance: "576.500", at: "Example Cafe"), at: 3)
        engine().run()
        let notice = try #require(CaptureNotice.of(e, in: store))
        guard case .filed(let txn) = notice else { Issue.record("\(notice)"); return }
        #expect(txn.amountMinor == 3_500)
        #expect(txn.categoryId == "food")
        #expect(txn.merchant?.lowercased().contains("example cafe") == true)
        #expect(notice.opens == .home)
    }

    @Test func anUnknownShopNeedsACategory() throws {
        history()
        // A name no keyword files ("Cafe" alone would go under Food).
        let e = add(debit("3.500", balance: "576.500", at: "Example Qx"), at: 3)
        engine().run()
        let notice = try #require(CaptureNotice.of(e, in: store))
        guard case .needsCategory(let txn) = notice else { Issue.record("\(notice)"); return }
        #expect(txn.amountMinor == 3_500)
        #expect(notice.opens == .needsCategory)
    }

    @Test func aRecordTheUserFiledSinceSaysSo() throws {
        history()
        let e = add(debit("3.500", balance: "576.500", at: "Example Qx"), at: 3)
        engine().run()
        store.setCategory(CaptureNotice.messageId(e), "food")
        guard case .filed = try #require(CaptureNotice.of(e, in: store)) else { Issue.record("not filed"); return }
    }

    @Test func aMessageWithNoDirectionWaitsInReview() throws {
        history()
        let e = add("A charge of OMR 4.000 on a/c 0427XXXXXXXX1234 on 28/08/2026. Ref 0000.", at: 3)
        engine().run()
        let notice = try #require(CaptureNotice.of(e, in: store))
        guard case .review(let item) = notice else { Issue.record("\(notice)"); return }
        #expect(item.id == CaptureNotice.messageId(e))
        #expect(notice.opens == .review)
    }

    @Test func aDismissedKindSaysNothing() {
        history()
        let e = add("A charge of OMR 4.000 on a/c 0427XXXXXXXX1234 on 28/08/2026. Ref 0000.", at: 3)
        engine().run()
        let id = CaptureNotice.messageId(e)
        let item = store.reviews.first { $0.id == id }!
        var dismissed = item
        dismissed.state = ReviewItem.STATE_DISMISSED
        #expect(CaptureNotice.of(id, txns: store.txns, reviews: [dismissed], transfers: [], reversed: [:],
                                 archived: [], deferred: []) == nil)
    }

    @Test func aMessageTheScanLeftAloneSaysNothing() {
        history()
        let advert = add("Win a car! Visit any branch to enter the draw.", at: 3)
        let person = add("See you at 5", at: 4, sender: "+96890000000")
        engine().run()
        #expect(CaptureNotice.of(advert, in: store) == nil)
        #expect(CaptureNotice.of(person, in: store) == nil)
    }

    /// M21: the list of captured messages says beside each one what became of it.
    func outcome(_ e: InboxEntry, ignored: Set<String> = [], added: Set<String> = []) -> CaptureOutcome {
        CaptureOutcome.of(e, notice: CaptureNotice.of(e, in: store), accounts: store.accounts, ignored: ignored,
                          added: added, readUpTo: prefs.scanHighWaterMillis)
    }

    @Test func theListSaysWhatBecameOfEachMessage() {
        history()
        let paid = add(debit("3.500", balance: "576.500", at: "Example Qx"), at: 3)
        let advert = add("Win a car! Visit any branch to enter the draw.", at: 4)
        engine().run()
        guard case .read(.needsCategory) = outcome(paid) else { Issue.record("\(outcome(paid))"); return }
        #expect(outcome(advert) == .nothing)
        // Newer than the newest message a scan has read.
        #expect(outcome(add(debit("1.000", balance: "575.500"), at: 5)) == .waiting)
    }

    @Test func theListSaysWhenASenderIsNotRead() {
        history()
        let friend = add("See you at 5", at: 3, sender: "+96890000000")
        let shop = add("Your order is ready", at: 3, sender: "ExampleShop")
        let offers = add("Win a car!", at: 3, sender: "AD-Example")
        let nobody = add(debit("1.000", balance: "579.000"), at: 3, sender: "")
        engine().run()
        #expect(outcome(friend) == .notRead(.PHONE))
        #expect(outcome(shop) == .notRead(.LEFT_OUT))
        #expect(outcome(offers) == .notRead(.ADVERT))
        #expect(outcome(shop, ignored: ["ExampleShop"]) == .notRead(.IGNORED))
        #expect(outcome(nobody) == .noSender)
        // Added since: read, and an ordinary message makes nothing.
        #expect(outcome(shop, added: ["ExampleShop"]) != .notRead(.LEFT_OUT))
    }

    @Test func aMessageNotReadYetSaysNothing() {
        history()
        let e = add(debit("3.500", balance: "576.500"), at: 3)
        #expect(CaptureNotice.of(e, in: store) == nil)
    }

    @Test func aPairBetweenTwoAccountsWaitsForAYesUntilAnswered() throws {
        add(credit("500.000", balance: "600.000"), at: 0)
        add(credit("900.000", "5678", balance: "1,000.000"), at: 0)
        engine().run()
        let out = add(debit("100.000", balance: "500.000"), at: 10)
        add(credit("100.000", "5678", balance: "1,100.000"), at: 10)
        engine().run()
        let notice = try #require(CaptureNotice.of(out, in: store))
        if store.transfers.first?.state == TransferProposal.STATE_PENDING {
            guard case .pairToConfirm = notice else { Issue.record("\(notice)"); return }
            #expect(notice.opens == .review)
        } else {
            guard case .transfer = notice else { Issue.record("\(notice)"); return }
        }
    }

    @Test func aTransferRecordSaysItMovedBetweenAccounts() throws {
        let txn = Txn(id: "a", atMillis: base, amountMinor: 1_000, currency: "OMR", type: .TRANSFER,
                      merchant: nil, sender: "BankMuscat", body: "", categoryId: Categories.TRANSFER_ID,
                      categorySource: "auto", confidence: 100, legIds: ["out", "in"])
        let notice = CaptureNotice.of("in", txns: [txn], reviews: [], transfers: [], reversed: [:], archived: [], deferred: [])
        #expect(notice == .transfer(txn))
        #expect(notice?.opens == .home)
    }

    @Test func moneyBackSaysWhereItCameFrom() {
        let paid = Txn(id: "pay", atMillis: base, amountMinor: 3_500, currency: "OMR", type: .EXPENSE,
                       merchant: "Example Cafe", sender: "BankMuscat", body: "", categoryId: "food",
                       categorySource: "auto", confidence: 100)
        let back = Reversal("back", "BankMuscat", base + hour, 3_500, "OMR")
        let notice = CaptureNotice.of("back", txns: [paid], reviews: [], transfers: [], reversed: ["pay": back],
                                      archived: [], deferred: [])
        #expect(notice == .moneyBack(amountMinor: 3_500, currency: "OMR", merchant: "Example Cafe"))
        // Written as money in of its own: that record is the one that came back.
        let record = Txn(id: "in", atMillis: base + hour, amountMinor: 3_500, currency: "OMR", type: .INCOME,
                         merchant: "Example Cafe", sender: "BankMuscat", body: "", categoryId: "income",
                         categorySource: "auto", confidence: 100)
        let written = Reversal("in", "BankMuscat", base + hour, 3_500, "OMR", recordId: "in")
        #expect(CaptureNotice.of("in", txns: [paid, record], reviews: [], transfers: [], reversed: ["pay": written],
                                 archived: [], deferred: [])
            == .moneyBack(amountMinor: 3_500, currency: "OMR", merchant: "Example Cafe"))
    }

    @Test func anArchivedRecordSaysNothing() {
        let txn = Txn(id: "a", atMillis: base, amountMinor: 1_000, currency: "OMR", type: .EXPENSE,
                      merchant: nil, sender: "BankMuscat", body: "", categoryId: "food",
                      categorySource: "auto", confidence: 100)
        #expect(CaptureNotice.of("a", txns: [txn], reviews: [], transfers: [], reversed: [:], archived: ["a"],
                                 deferred: []) == nil)
    }

    @Test func amountsAreWrittenAsPlainText() {
        let lri = MoneyWriting.LRI, pdi = MoneyWriting.PDI
        #expect(CaptureNotice.plainAmount(3_500, "OMR", arabic: false) == "\(lri)OMR 3.500\(pdi)")
        #expect(CaptureNotice.plainAmount(3_500, "OMR", arabic: true) == "\(lri)3.500\(pdi) ر.ع.")
        #expect(CaptureNotice.plainAmount(-1_234_500, "OMR", arabic: false) == "\(lri)OMR 1,234.500\(pdi)")
        // A sign that is no word stays as the code, in either language.
        #expect(CaptureNotice.plainAmount(999, "USD", arabic: true) == "\(lri)USD 9.99\(pdi)")
    }

    @Test func aNewMessageAfterAPassIsReadOnlyFromTheMark() {
        history()
        add(debit("3.500", balance: "576.500"), at: 3)
        let plan = engine().plan()
        #expect(!plan.readEverything)
        #expect(plan.reason == .ONLY_WHAT_IS_NEW)
        prefs.scanHistoryAddedAt = base
        #expect(engine().plan().readEverything)
    }

    @Test func nothingReadYetPlansToReadEverything() {
        #expect(engine().plan().readEverything)
    }
}
}
