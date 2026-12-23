import Testing
import Foundation
@testable import RiyalEngine

extension SharedState {
/// iOS only (M22): who the app asks "is this your bank?" about, and that a yes is all it
/// takes for the message that raised the question to become a record. Made-up messages.
@Suite(.serialized) final class NewSendersTests {

    let dir: URL
    let suite = "riyal-newsender-\(UUID().uuidString)"
    let prefs: Prefs
    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000
    var inbox: [InboxEntry] = []

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("riyal-newsender-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        prefs = Prefs(UserDefaults(suiteName: suite)!)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        Categories.setCustom([])
    }

    lazy var store = Store(file: dir.appendingPathComponent("riyal_store.json"), log: VerboseLog(), now: { [base] in base })

    let debit = "OMR 3.500 is debited from your a/c 0427XXXXXXXX1234 at Example Cafe on 28/08/2026 14:05:11. New Available Balance is OMR 96.500."
    let arabicDebit = "تم خصم OMR 4.100 من حسابك رقم 0427XXXXXXXX1234 بإستخدام بطاقة الخصم المباشر في EXAMPLE SHOP CITY US بتاريخ 20260828. رصيدك الحالي هو OMR 100.50."

    @discardableResult
    func add(_ body: String, from sender: String, at hours: Int64 = 0, route: InboxRoute = .shortcut) -> InboxEntry {
        let e = InboxEntry(sender: sender, body: body, atMillis: base + hours * hour, route: route,
                           capturedAtMillis: base + hours * hour)
        inbox.append(e)
        return e
    }

    func asked() -> [NewSender] {
        let parser = SmsParser(expenseKeywords: prefs.expenseKeywords, incomeKeywords: prefs.incomeKeywords)
        return NewSenders.unanswered(NewSenders.found(inbox, parser), store.accounts, prefs.excludedSenders,
                                     prefs.senderAllowlist)
    }

    func scan() {
        ScanEngine(prefs: prefs, store: store, log: VerboseLog(), now: { [base] in base + 1_000 * self.hour }) { since in
            Array(Inbox.messages(self.inbox).filter { $0.atMillis >= since }.reversed())
        }.run()
    }

    @Test func aMessageFromAnyoneUnknownThatMovesMoneyIsAskedAbout() {
        let e = add(debit, from: "ExamplePay")
        #expect(asked() == [NewSender(sender: "ExamplePay", message: e)])
    }

    @Test func soIsOneSentFromAnAddressOrAPhone() {
        add(arabicDebit, from: "someone@example.com", at: 0)
        add(debit, from: "+968 9000 0000", at: 1)
        #expect(asked().map(\.sender) == ["+968 9000 0000", "someone@example.com"])
    }

    @Test func aBankKnownByNameIsNot() {
        add(debit, from: "BankMuscat")
        #expect(asked().isEmpty)
    }

    @Test func aTestAPriceACodeAndAnOfferAreNot() {
        add("OMR test", from: "+968 9000 0000")
        add("Your order is ready. Total OMR 4.500.", from: "ExampleShop")
        add("Your OTP is 123456 for OMR 5.000 at Example Shop. Do not share it.", from: "ExampleCodes")
        add(debit, from: "AD-Example")
        add(debit, from: " ")
        #expect(asked().map(\.sender) == [])
    }

    @Test func aBackupsSendersAreNot() {
        add(debit, from: "ExamplePay", route: .androidBackup)
        #expect(asked().isEmpty)
    }

    @Test func oneSenderIsAskedAboutOnceWithItsNewestSuchMessage() {
        add(debit, from: "ExamplePay", at: 0)
        let newer = add(arabicDebit, from: "examplepay ", at: 2)
        add("Eid greetings from all of us, and OMR 5 off your next order.", from: "ExamplePay", at: 3)
        #expect(asked() == [NewSender(sender: "examplepay", message: newer)])
    }

    @Test func aNoStandsForGood() {
        add(debit, from: "ExamplePay")
        prefs.excludedSenders = ["ExamplePay"]
        add(debit, from: "ExamplePay", at: 5)
        #expect(asked().isEmpty)
    }

    @Test(arguments: ["ExamplePay", "someone@example.com", "+968 9000 0000"])
    func aYesMakesTheRecord(_ sender: String) throws {
        let e = add(arabicDebit, from: sender)
        scan()
        #expect(store.txns.isEmpty)
        prefs.senderAllowlist = [sender]
        #expect(asked().isEmpty)
        scan()
        let txn = try #require(store.txns.first)
        #expect(txn.id == CaptureNotice.messageId(e))
        #expect(txn.amountMinor == 4_100)
        #expect(txn.type == .EXPENSE)
        #expect(store.accounts.count == 1)
    }

    /// The demo's, which the screenshots and the UI tests ask about.
    @Test func theDemosNewSenderIsAskedAboutAndBecomesARecord() throws {
        let e = DemoData.newSender(now: base)
        inbox.append(e)
        #expect(asked() == [NewSender(sender: e.sender, message: e)])
        prefs.addSender(e.sender)
        scan()
        let txn = try #require(store.txns.first)
        #expect(txn.merchant == "EXAMPLE TRADING MUSCAT")
        #expect(txn.amountMinor == 6_400)
    }

    /// The scan drops, once, the senders an old Android version had added by itself. A yes
    /// given before the first scan (in the setup, as the first message arrives) looked the
    /// same to it, and went.
    @Test func aYesGivenBeforeTheFirstScanIsKept() {
        add(debit, from: "ExamplePay")
        prefs.addSender("ExamplePay")
        scan()
        #expect(prefs.senderAllowlist == ["ExamplePay"])
        #expect(store.txns.count == 1)
    }

    @Test func addingTakesBackANo() {
        prefs.excludedSenders = ["examplepay", "Other"]
        prefs.addSender(" ExamplePay ")
        #expect(prefs.excludedSenders == ["Other"])
        #expect(prefs.senderAllowlist == ["ExamplePay"])
    }
}
}
