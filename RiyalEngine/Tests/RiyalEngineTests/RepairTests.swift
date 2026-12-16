import Testing
import Foundation
@testable import RiyalEngine

/// RepairTest.kt: what a repair would change, counted against what is here. Made-up records.
@Suite struct RepairTests {

    func txn(_ id: String, amount: Int64 = 1_000, type: TxnType = .EXPENSE, account: String? = "acc_a",
             category: String = "food") -> Txn {
        Txn(id: id, atMillis: 1_800_000_000_000, amountMinor: amount, currency: "OMR", type: type,
            fromAccountId: account, merchant: "Example Cafe", sender: "ExampleBank", body: "",
            categoryId: category, categorySource: "auto", confidence: 90)
    }

    func account(_ id: String, _ name: String) -> Account {
        Account(id: id, name: name, bankName: "Example Bank", last4: nil, currency: "OMR",
                openingBalanceMinor: 0, openingAtMillis: 0, senderIds: ["ExampleBank"])
    }

    @Test func theSameReadingAgainChangesNothing() {
        let records = [txn("a"), txn("b")]
        let accounts = [account("acc_a", "Main")]
        let changes = Repair.compare(records, records, accountsBefore: accounts, accountsAfter: accounts,
                                     reversedBefore: ["a"], reversedAfter: ["a"])
        #expect(changes.none)
    }

    @Test func recordsAddedRemovedAndReadDifferentlyAreCountedApart() {
        let before = [txn("kept"), txn("gone"), txn("kind", type: .EXPENSE), txn("amount"), txn("routed")]
        let after = [
            txn("kept"),
            txn("kind", type: .INCOME),
            txn("amount", amount: 2_000),
            txn("routed", account: "acc_b"),
            txn("new"),
        ]
        let changes = Repair.compare(before, after, accountsBefore: [], accountsAfter: [],
                                     reversedBefore: [], reversedAfter: [])
        #expect(changes.added == 1)
        #expect(changes.removed == 1)
        #expect(changes.changed == 3)
        #expect(!changes.none)
    }

    @Test func accountsFoundAndGoneAreNamedAndNewlyReversedPaymentsCounted() {
        let before = [account("acc_a", "Main"), account("acc_ghost", "Ghost")]
        let after = [account("acc_a", "Main"), account("acc_card", "Card")]
        let changes = Repair.compare([], [], accountsBefore: before, accountsAfter: after,
                                     reversedBefore: ["p1"], reversedAfter: ["p1", "p2", "p3"])
        #expect(changes.accountsAdded == ["Card"])
        #expect(changes.accountsRemoved == ["Ghost"])
        #expect(changes.reversed == 2)
    }
}

extension SharedState {
/// Android has no test of a whole repair (it needs a phone's inbox); these are our own: the
/// seed, a full read into the copy, the accounts adopted, the comparison and the copy put
/// in place, over a made-up inbox. Serialized: stores and scans share process-wide state.
@Suite(.serialized) final class RepairRunTests {

    let dir: URL
    let suite = "riyal-repair-\(UUID().uuidString)"
    let prefs: Prefs
    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000
    var inbox: [RawSms] = []

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("riyal-repair-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        prefs = Prefs(UserDefaults(suiteName: suite)!)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        Categories.setCustom([])
    }

    lazy var store = open("riyal_store.json")

    func open(_ name: String) -> Store {
        Store(file: dir.appendingPathComponent(name), log: VerboseLog(), now: { [base] in base })
    }

    func engine(_ into: Store) -> ScanEngine {
        ScanEngine(prefs: prefs, store: into, log: VerboseLog(), now: { [base, hour] in base + 1_000 * hour }) { since in
            self.inbox.filter { $0.atMillis >= since }.kSortedBy { -$0.atMillis }
        }
    }

    func add(_ body: String, at hours: Int64) {
        inbox.append(RawSms(id: Int64(inbox.count + 1), sender: "BankMuscat", body: body, atMillis: base + hours * hour))
    }

    func debit(_ amount: String, balance: String) -> String {
        "OMR \(amount) is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 14:05:11. New Available Balance is OMR \(balance)."
    }

    func credit(_ amount: String, balance: String) -> String {
        "OMR \(amount) is credited to your a/c 0427XXXXXXXX1234 on 28/08/2026 14:05:11. New Available Balance is OMR \(balance)."
    }

    func aMonth() {
        add(credit("500.000", balance: "600.000"), at: 0)
        add(debit("12.500", balance: "587.500"), at: 1)
        add(debit("7.500", balance: "580.000"), at: 2)
    }

    /// What `AppModel` does: seed a copy, read everything into it without committing,
    /// adopt the accounts, compare.
    func check() -> (copy: Store, engine: ScanEngine, changes: RepairChanges, writes: Int64) {
        let writes = store.writes
        let accounts = store.accounts
        let seed = store.repairSeed()
        try? Data(seed.utf8).write(to: dir.appendingPathComponent(Repair.FILE_NAME))
        let copy = open(Repair.FILE_NAME)
        let engine = engine(copy)
        engine.run(full: true, commit: false)
        copy.adoptAccounts(accounts, deletedIds: Set(store.binAccounts.map(\.account.id)))
        let changes = Repair.compare(store.txns, copy.txns, accountsBefore: accounts, accountsAfter: copy.accounts,
                                     reversedBefore: Set(store.reversed.keys), reversedAfter: Set(copy.reversed.keys))
        return (copy, engine, changes, writes)
    }

    @Test func aRepairOfAStoreReadByThisVersionFindsNothing() {
        aMonth()
        engine(store).run()
        let (copy, _, changes, _) = check()
        #expect(changes.none)
        copy.deleteFile()
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(Repair.FILE_NAME).path))
    }

    @Test func readingIntoTheCopyLeavesTheStoreAndThePreferencesAlone() {
        aMonth()
        engine(store).run()
        let mark = prefs.scanHighWaterMillis
        let fingerprint = prefs.scanFingerprint
        add(debit("5.000", balance: "575.000"), at: 3)
        let (copy, engine, changes, writes) = check()
        #expect(changes.added == 1)
        #expect(store.txns.count == 3)
        #expect(copy.txns.count == 4)
        #expect(store.writes == writes)
        #expect(prefs.scanHighWaterMillis == mark)
        #expect(prefs.scanFingerprint == fingerprint)
        #expect(engine.readUpTo == base + 3 * hour)
    }

    @Test func theSeedKeepsWhatTheUserMadeAndDropsWhatTheInboxWasReadInto() throws {
        aMonth()
        engine(store).run()
        store.addManual(Txn(id: "manual_1", atMillis: base, amountMinor: 2_000, currency: "OMR", type: .EXPENSE,
                            merchant: "Example Shop", sender: "", body: "", categoryId: "food",
                            categorySource: "user", confidence: 100, manual: true))
        let cash = store.addAccount(Account(id: "", name: "Cash", bankName: "", last4: nil, currency: "OMR",
                                            openingBalanceMinor: 0, openingAtMillis: 0))
        let seed = try JSONObject(store.repairSeed())
        let txns = try #require(seed.optJSONArray("txns"))
        #expect(txns.length == 1)
        let accounts = Store.list(seed, "accounts") { try Store.accountFromJson($0) }
        // The bank's account is found again by the reading; the one made by hand is not.
        #expect(accounts.map(\.id) == [cash])
        for key in ["transfers", "templates", "moneySenders", "reversals", "summary", "senders"] {
            #expect(seed.opt(key) == nil, "\(key)")
        }
    }

    @Test func whatTheUserDidToAnAccountAndARecordSurvivesTheRepair() throws {
        aMonth()
        engine(store).run()
        var account = try #require(store.accounts.first)
        account.name = "Salary"
        account.color = 7
        store.updateAccount(account)
        let record = try #require(store.txns.first { $0.isExpense })
        store.setCategory(record.id, "transport")
        store.archiveTxn(record, true)
        let (copy, engine, changes, writes) = check()
        #expect(changes.none)
        let found = try #require(copy.accounts.first)
        #expect(found.id == account.id)
        #expect(found.name == "Salary")
        #expect(found.color == 7)
        #expect(copy.txns.first { $0.id == record.id }?.categoryId == "transport")
        #expect(copy.archivedIds.contains(record.id))

        // Accepted: the copy takes the store's place.
        #expect(store.writes == writes)
        #expect(store.replaceWith(copy.exportJson()))
        #expect(store.writes == writes + 1)
        #expect(store.txns.map(\.id) == copy.txns.map(\.id))
        #expect(engine.fingerprint() == self.engine(store).fingerprint())
    }

    @Test func anAccountTheUserDeletedStaysDeleted() throws {
        aMonth()
        engine(store).run()
        let account = try #require(store.accounts.first)
        store.deleteAccount(account.id)
        #expect(store.accounts.isEmpty)
        let (copy, _, changes, _) = check()
        #expect(copy.accounts.isEmpty)
        #expect(copy.txns.allSatisfy { $0.fromAccountId == nil && $0.toAccountId == nil })
        #expect(changes.accountsAdded.isEmpty)
    }

    @Test func digitsMergedIntoAnAccountAreMergedAgain() throws {
        aMonth()
        add(credit("200.000", balance: "900.000").replacingOccurrences(of: "1234", with: "5678"), at: 0)
        add(debit("50.000", balance: "850.000").replacingOccurrences(of: "1234", with: "5678"), at: 1)
        engine(store).run()
        #expect(store.accounts.count == 2)
        let main = try #require(store.accounts.first { $0.last4 == "1234" })
        let other = try #require(store.accounts.first { $0.last4 == "5678" })
        store.mergeAccount(other.id, into: main.id)
        #expect(store.accounts.count == 1)
        let (copy, _, changes, _) = check()
        #expect(copy.accounts.map(\.id) == [main.id])
        #expect(copy.accounts.first?.aliases == ["5678"])
        #expect(changes.accountsAdded.isEmpty)
        #expect(changes.accountsRemoved.isEmpty)
    }
}
}
