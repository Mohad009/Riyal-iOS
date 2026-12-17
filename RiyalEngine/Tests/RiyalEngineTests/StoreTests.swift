import Testing
import Foundation
@testable import RiyalEngine

extension SharedState {
/// The store has no Android unit tests (it needs an Android `Context` there); these are our
/// own, on what must hold for a rescan, an Android backup and the user's word. Made-up data.
/// Serialized: the store sets the process-wide custom categories, as on Android.
@Suite(.serialized) final class StoreTests {

    let dir: URL
    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("riyal-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
        Categories.setCustom([])
    }

    var file: URL { dir.appendingPathComponent("riyal_store.json") }

    func open(autoConfirm: Bool = true) -> Store {
        Store(file: file, autoConfirmTransfers: autoConfirm, log: VerboseLog(), now: { [base] in base + 1_000 })
    }

    func txn(_ id: String, _ amount: Int64, at: Int64 = 0, _ type: TxnType = .EXPENSE, from: String? = "acc_a",
             to: String? = nil, merchant: String? = "Example Cafe", category: String = "food", manual: Bool = false) -> Txn {
        Txn(id: id, atMillis: base + at * hour, amountMinor: amount, currency: "OMR", type: type,
            fromAccountId: type == .INCOME ? nil : from, toAccountId: type == .INCOME ? (to ?? "acc_a") : to,
            merchant: merchant, sender: "BankMuscat", body: "made-up message \(id)", categoryId: category,
            categorySource: "auto", confidence: 90, manual: manual)
    }

    @Test func severalAddedAtOnceAreAsAddedOneByOne() {
        let records = [txn("m1", 1_000, at: 2), txn("m2", 2_000, at: 5), txn("m3", 3_000, at: 2)]
        let one = open()
        for t in records { one.addManual(t) }
        let ids = one.txns.map(\.id)
        try? FileManager.default.removeItem(at: file)
        let all = open()
        all.addManual(records)
        #expect(all.txns.map(\.id) == ids)
        #expect(ids == ["m2", "m1", "m3"])
        #expect(open().txns.map(\.id) == ids)
    }

    @Test func reviewsAddedWithoutAScanAreKeptOnceNewestFirst() {
        let store = open()
        let older = ReviewItem(id: "r1", atMillis: base, sender: "Bank", body: "a", reason: ReviewReason.NO_AMOUNT)
        let newer = ReviewItem(id: "r2", atMillis: base + 1_000, sender: "Bank", body: "b", reason: ReviewReason.NO_AMOUNT)
        store.addReviews([older, newer])
        store.addReviews([older])
        #expect(store.reviews.map(\.id) == ["r2", "r1"])
        #expect(open().reviews.map(\.id) == ["r2", "r1"])
    }

    func summary(_ scanned: Int = 1) -> ScanSummary {
        ScanSummary(at: base, tookMs: 5, scanned: scanned, matched: scanned, parsed: scanned, review: 0, skipped: 0)
    }

    func scan(_ store: Store, _ txns: [Txn], proposals: [TransferProposal] = [], reviews: [ReviewItem] = [],
              examined: Set<String>? = nil) {
        store.applyScan(txns, proposals: proposals, newReviews: reviews, seenSenders: ["BankMuscat"],
                        summary: summary(txns.count), examinedIds: examined)
    }

    func proposal(_ out: String, _ inId: String, _ amount: Int64 = 50_000) -> TransferProposal {
        TransferProposal(id: TransferProposal.idFor(out, inId), outTxnId: out, inTxnId: inId, fromAccountId: "acc_a",
                         toAccountId: "acc_b", amountMinor: amount, currency: "OMR", atMillis: base)
    }

    func account(_ id: String, _ last4: String?, opening: Int64 = 100_000, at: Int64 = 0, needsBalance: Bool = false) -> Account {
        Account(id: id, name: "", bankName: "Bank Muscat", last4: last4, currency: "OMR", openingBalanceMinor: opening,
                openingAtMillis: base + at * hour, senderIds: ["BankMuscat"], needsBalance: needsBalance)
    }

    // ── the file ──

    @Test func aStoreWithNoFileStartsEmptyAndWritesNothingUntilItChanges() {
        let store = open()
        #expect(store.txns.isEmpty && store.accounts.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        scan(store, [txn("t1", 4_500)])
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func everythingTheUserSaidComesBackWhenTheStoreIsOpenedAgain() throws {
        let store = open()
        store.replaceAccounts([account("acc_a", "0019"), account("acc_b", "0022")])
        scan(store, [txn("t1", 4_500, at: 1), txn("t2", 1_000, at: 2), txn("t3", 2_000, at: 3, .INCOME)],
             reviews: [ReviewItem(id: "r1", atMillis: base, sender: "NBO", body: "made-up notice", reason: "no_amount")])
        store.setCategory("t1", "shopping")
        store.setLabel("k1", .OUT, accountId: "acc_a")
        store.setFields("k1", TemplateFields(amount: 1, balance: 2, taught: true, atMillis: 7))
        store.archiveTxn(store.txns.first { $0.id == "t2" }!, true)
        store.addRule(UserRule(pattern: "zeta trading", categoryId: "shopping"))
        store.saveGoal(Goal(id: "goal_a", name: "A trip", targetMinor: 800_000, currency: "OMR"))
        store.addBudget(BudgetPlan(id: "bp_1", label: "May", startMillis: 1, endExclusiveMillis: 2, lines: ["food": 1_000]))

        let again = open()
        #expect(again.txns.map(\.id) == ["t3", "t2", "t1"])
        #expect(again.txns.first { $0.id == "t1" }?.categoryId == "shopping")
        #expect(again.txns.first { $0.id == "t1" }?.categorySource == "user")
        #expect(again.accounts.map(\.id) == ["acc_a", "acc_b"])
        #expect(again.reviews.map(\.id) == ["r1"])
        #expect(again.labels["k1"] == TemplateLabel(.OUT, base + 1_000, accountId: "acc_a"))
        #expect(again.fields["k1"] == TemplateFields(amount: 1, balance: 2, taught: true, atMillis: 7))
        #expect(again.archivedIds == ["t2"])
        #expect(again.countedTxns.map(\.id) == ["t3", "t1"])
        #expect(again.rules == [UserRule(pattern: "zeta trading", categoryId: "shopping")])
        #expect(again.goals.map(\.id) == ["goal_a"])
        #expect(again.budgets.first?.lines == ["food": 1_000])
        #expect(again.lastSummary == summary(3))
        #expect(again.senders == ["BankMuscat"])
    }

    @Test func subscriptionsAndTheShopsTurnedDownComeBackAndAreNotWrittenUntilThereAreAny() throws {
        let store = open()
        scan(store, [txn("t1", 4_500)])
        let plain = try JSONObject(String(contentsOf: file, encoding: .utf8))
        #expect(!plain.has("subscriptions") && !plain.has("notSubscriptions"))

        store.saveSubscription(Subscription(id: "sub_a", name: "Example Stream", amountMinor: 4_500, currency: "OMR",
                                            every: .MONTH, renewsMillis: base, remindDays: 7, trialEndsMillis: base + 5,
                                            merchant: "Example Stream", categoryId: "entertainment"))
        store.saveSubscription(Subscription(id: "sub_b", name: "Gym", amountMinor: 20_000, currency: "OMR",
                                            every: .YEAR, renewsMillis: base, remindDays: 0))
        store.setNotSubscription("  Zeta Trading ")
        store.setNotSubscription("Example Cafe")
        store.setNotSubscription("example cafe", false)

        let again = open()
        #expect(again.subscriptions.map(\.id) == ["sub_a", "sub_b"])
        let a = try #require(again.subscriptions.first)
        #expect(a == store.subscriptions[0])
        #expect(a.trialEndsMillis == base + 5 && a.remindDays == 7 && a.every == .MONTH)
        let b = again.subscriptions[1]
        #expect(b.merchant == nil && b.categoryId == nil && b.trialEndsMillis == nil && b.remindDays == 0)
        #expect(again.notSubscriptions == ["zeta trading"])

        // Following a shop takes back "not a subscription" for it; changed and deleted in place.
        again.setNotSubscription("Example Stream")
        var changed = a
        changed.amountMinor = 5_000
        again.saveSubscription(changed)
        #expect(again.notSubscriptions == ["zeta trading"])
        again.deleteSubscription("sub_b")
        #expect(open().subscriptions.map(\.amountMinor) == [5_000])
    }

    @Test func aRepairKeepsTheSubscriptions() throws {
        let store = open()
        store.saveSubscription(Subscription(id: "sub_a", name: "Example Stream", amountMinor: 4_500, currency: "OMR",
                                            every: .MONTH, renewsMillis: base))
        store.setNotSubscription("Zeta Trading")
        let seed = try JSONObject(store.repairSeed())
        #expect(try seed.getJSONArray("subscriptions").length == 1)
        #expect(try seed.getJSONArray("notSubscriptions").length == 1)
    }

    @Test func anAndroidFileReadsWithItsOptionalFieldsMissingAndABadRowSkipped() throws {
        let android = """
            {"v":2,
             "txns":[{"id":"t1","at":\(base),"amt":4500,"cur":"OMR","type":"EXPENSE","from":"acc_1","to":null,
                      "mer":"Example Cafe","sen":"BankMuscat","body":"made-up","cat":"food","src":"auto","conf":80,"man":false},
                     {"id":"t2","at":\(base + 1),"amt":"not a number"},
                     {"id":"t3","at":\(base + 2),"amt":12000,"cur":"OMR","type":"EXPENSE","from":"acc_1","to":null,
                      "mer":null,"sen":"BankMuscat","body":"made-up abroad","cat":"travel","src":"user","conf":70,
                      "man":false,"oamt":31000,"ocur":"USD"}],
             "accounts":[{"id":"acc_1","name":"Account ···0019","bank":"Bank Muscat","last4":"0019","cur":"OMR",
                          "open":100000,"openAt":\(base - 1),"senders":["BankMuscat"],"color":-16777216,
                          "archived":false,"needsBal":false},
                         {"id":"acc_2","name":"Main","bank":"NBO","last4":null,"cur":"OMR","open":0,"openAt":0},
                         {"id":"acc_3","name":"Savings","bank":"NBO","last4":"1111","cur":"OMR","open":0,"openAt":0,
                          "kind":"SAVINGS","alias":["2222"]}],
             "categories":[{"id":"u_k","name":"Kids","income":false,"color":5}],
             "skeleton":3,
             "labels":{"bankmuscat|k":{"k":"OUT","at":5},"bad":{"k":"SIDEWAYS","at":6}},
             "summary":{"at":\(base),"took":12,"scanned":3,"matched":3,"parsed":2,"review":0,"skipped":1}}
            """
        try Data(android.utf8).write(to: file)
        let store = open()
        #expect(store.txns.map(\.id) == ["t3", "t1"])
        let abroad = try #require(store.txns.first)
        #expect(abroad.originalAmountMinor == 31_000 && abroad.originalCurrency == "USD" && abroad.merchant == nil)
        #expect(store.accounts.map(\.name) == ["", "", "Savings"])
        #expect(store.accounts[0].color == -16_777_216)
        #expect(store.accounts[2].kind == .SAVINGS && store.accounts[2].aliases == ["2222"])
        #expect(store.accounts[1].last4 == nil)
        #expect(store.categories.map(\.icon) == [""])
        #expect(Categories.byId("u_k").name == "Kids")
        #expect(store.labels.keys.sorted() == ["bankmuscat|k"])
        #expect(store.lastSummary?.transfers == 0)
        #expect(store.balances["acc_1"] == 83_500) // 100.000 opening, less 4.500 and 12.000
    }

    @Test func aFileFromAnotherSchemaIsDiscarded() throws {
        try Data(#"{"v":1,"txns":[]}"#.utf8).write(to: file)
        let store = open()
        #expect(store.txns.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func whatIsWrittenReadsInTheShapeAndroidWrites() throws {
        let store = open()
        scan(store, [txn("t1", 4_500)])
        let root = try JSONObject(String(contentsOf: file, encoding: .utf8))
        #expect(try root.getInt("v") == 2)
        #expect(try root.getInt("skeleton") == Skeleton.VERSION)
        let row = try root.getJSONArray("txns").getJSONObject(0)
        #expect(row.keys == ["id", "at", "amt", "cur", "type", "from", "to", "mer", "sen", "body", "cat", "src", "conf", "man"])
        #expect(row.isNull("to") && row.has("to"))
        #expect(try root.getJSONObject("summary").getLong("took") == 5)
    }

    // ── rescans ──

    @Test func theUsersCategorySurvivesARescan() {
        let store = open()
        scan(store, [txn("t1", 4_500)])
        store.setCategory("t1", "shopping")
        scan(store, [txn("t1", 4_500)])
        #expect(store.txns.map(\.categoryId) == ["shopping"])
    }

    @Test func aShortScanLeavesWhatItDidNotReadAndAFullOneIsTheTruth() {
        let store = open()
        scan(store, [txn("t1", 1_000, at: 1), txn("t2", 2_000, at: 2)])
        scan(store, [txn("t3", 3_000, at: 3)], examined: ["t3"])
        #expect(Set(store.txns.map(\.id)) == ["t1", "t2", "t3"])
        scan(store, [txn("t3", 3_000, at: 3)])
        #expect(store.txns.map(\.id) == ["t3"])
    }

    @Test func aRecordMadeByHandFromReviewGivesWayToTheParsedOneAndKeepsItsCategory() {
        let store = open()
        let review = ReviewItem(id: "t9", atMillis: base, sender: "BankMuscat", body: "made-up unreadable", reason: "no_amount")
        scan(store, [], reviews: [review])
        store.resolveReview("t9", txn("man-t9", 2_000, category: "health", manual: true))
        #expect(store.txns.map(\.id) == ["man-t9"])
        scan(store, [txn("t9", 2_000, category: "food")])
        #expect(store.txns.map(\.id) == ["t9"])
        #expect(store.txns.first?.categoryId == "health")
    }

    @Test func setAsideRecordsComeBackOnTheNextScan() {
        let store = open()
        scan(store, [txn("t1", 1_000)])
        #expect(store.deferCategory(["t1"]) == 1)
        #expect(store.deferCategory(["t1"]) == 0)
        scan(store, [txn("t1", 1_000)])
        #expect(store.deferredIds.isEmpty)
    }

    // ── transfers ──

    @Test func aMatchedPairIsOneTransferUntilTheUserSaysOtherwise() {
        let store = open()
        let out = txn("o1", 50_000, from: "acc_a")
        let inc = txn("i1", 50_000, .INCOME, to: "acc_b")
        scan(store, [out, inc], proposals: [proposal("o1", "i1")])
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.type == .TRANSFER)
        #expect(store.txns.first?.legIds == ["o1", "i1"])
        store.splitTransfer(store.txns[0])
        #expect(Set(store.txns.map(\.id)) == ["o1", "i1"])
        // The answer holds across a rescan that nominates the pair again.
        scan(store, [out, inc], proposals: [proposal("o1", "i1")])
        #expect(store.txns.count == 2)
        #expect(store.transfers.first?.state == TransferProposal.STATE_REJECTED)
    }

    @Test func autoConfirmOnlyMovesPairsTheUserNeverAnswered() {
        let store = open(autoConfirm: false)
        scan(store, [txn("o1", 50_000), txn("i1", 50_000, .INCOME, to: "acc_b"),
                     txn("o2", 7_000, at: 1), txn("i2", 7_000, at: 1, .INCOME, to: "acc_b")],
             proposals: [proposal("o1", "i1"), proposal("o2", "i2", 7_000)])
        #expect(store.transfers.allSatisfy { $0.state == TransferProposal.STATE_PENDING })
        store.rejectTransfer(proposal("o2", "i2"))
        store.setAutoConfirmTransfers(true)
        #expect(store.transfers.first { $0.outTxnId == "o1" }?.state == TransferProposal.STATE_ACCEPTED)
        #expect(store.transfers.first { $0.outTxnId == "o2" }?.state == TransferProposal.STATE_REJECTED)
        store.setAutoConfirmTransfers(false)
        #expect(store.transfers.first { $0.outTxnId == "o1" }?.state == TransferProposal.STATE_PENDING)
    }

    @Test func aTransferMarkedByHandIsKeptAcrossRescans() {
        let store = open()
        scan(store, [txn("o1", 9_000)])
        store.markAsTransfer(store.txns[0], from: "acc_a", to: "acc_b")
        scan(store, [txn("o1", 9_000)])
        #expect(store.txns.first?.type == .TRANSFER)
        #expect(store.txns.first?.toAccountId == "acc_b")
        store.splitTransfer(store.txns[0])
        #expect(store.txns.first?.type == .EXPENSE)
    }

    // ── accounts ──

    @Test func aDeletedAccountLeavesItsRecordsAndComesBackWithThem() throws {
        let store = open()
        store.replaceAccounts([account("acc_a", "0019")])
        scan(store, [txn("t1", 1_000), txn("t2", 2_000, .INCOME, to: "acc_a")])
        store.setLabel("k", .OUT, accountId: "acc_a")
        store.deleteAccount("acc_a")
        #expect(store.accounts.isEmpty)
        #expect(store.txns.allSatisfy { $0.fromAccountId == nil && $0.toAccountId == nil })
        #expect(store.labels["k"]?.accountId == nil)
        let entry = try #require(store.binAccounts.first)
        store.restoreAccount(entry)
        #expect(store.accounts.map(\.id) == ["acc_a"])
        #expect(store.txns.first { $0.id == "t1" }?.fromAccountId == "acc_a")
        #expect(store.txns.first { $0.id == "t2" }?.toAccountId == "acc_a")
        // The bin round-trips through the file.
        store.deleteAccount("acc_a")
        #expect(Set(open().binAccounts.first?.links.map { "\($0.txnId)|\($0.from)" } ?? []) == ["t1|true", "t2|false"])
    }

    @Test func aMergedAccountKeepsTheDigitsAndTheBalanceQuotedLast() {
        let store = open()
        store.replaceAccounts([account("acc_a", "0019", opening: 100_000, at: 0),
                               account("acc_b", "0350", opening: 70_000, at: 5)])
        scan(store, [txn("t1", 1_000, at: 6, from: "acc_b")])
        store.mergeAccount("acc_b", into: "acc_a")
        let merged = store.accounts.first!
        #expect(store.accounts.count == 1)
        #expect(merged.aliases == ["0350"])
        #expect(merged.openingBalanceMinor == 70_000 && merged.openingAtMillis == base + 5 * hour)
        #expect(store.txns.first?.fromAccountId == "acc_a")
        #expect(store.balances["acc_a"] == 69_000)
        store.renumberAccount("acc_a", "0350")
        #expect(store.accounts.first?.last4 == "0350")
        #expect(store.accounts.first?.aliases == ["0019"])
    }

    @Test func anArchivedRecordMovesNoBalance() {
        let store = open()
        store.replaceAccounts([account("acc_a", "0019", opening: 100_000)])
        scan(store, [txn("t1", 10_000, at: 1), txn("t2", 4_000, at: 2)])
        #expect(store.balances["acc_a"] == 86_000)
        store.archiveTxn(store.txns.first { $0.id == "t2" }!, true)
        #expect(store.balances["acc_a"] == 90_000)
    }

    // ── the user's word ──

    @Test func aRemovedRecordStaysGoneAcrossRescansUntilBroughtBack() throws {
        let store = open()
        scan(store, [txn("t1", 1_000)])
        store.ignoreTxn(store.txns[0])
        scan(store, [txn("t1", 1_000)])
        #expect(store.txns.isEmpty)
        let entry = try #require(store.bin.first)
        store.restoreRecord(entry)
        #expect(store.txns.map(\.id) == ["t1"])
        scan(store, [txn("t1", 1_000)])
        #expect(store.txns.map(\.id) == ["t1"])
    }

    @Test func aRuleFilesWhatItMatchesAndForgettingItUndoesThat() {
        let store = open()
        scan(store, [txn("t1", 1_000, merchant: "Zeta Trading", category: "other")])
        #expect(store.addRule(UserRule(pattern: "zeta trading", categoryId: "shopping")) == 1)
        #expect(store.txns.first?.categoryId == "shopping")
        #expect(store.removeRule("zeta trading") == 1)
        #expect(store.txns.first?.categoryId == Categories.DEFAULT_EXPENSE)
        // A name asked about every time never gets a rule.
        store.setAskEachTime("Zeta Trading", true)
        #expect(store.addRule(UserRule(pattern: "zeta trading", categoryId: "shopping")) == 0)
        #expect(store.rules.isEmpty)
    }

    @Test func dismissingAKindMutesItsLikesAndRestoringBringsThemAllBack() {
        let store = open()
        let a = ReviewItem(id: "r1", atMillis: base, sender: "NBO", body: "Your code is 1234", reason: "no_amount")
        let b = ReviewItem(id: "r2", atMillis: base + 1, sender: "NBO", body: "Your code is 9876", reason: "no_amount")
        scan(store, [], reviews: [a, b])
        #expect(store.dismissReview(a, smart: true) == 1)
        #expect(store.muted.count == 1)
        #expect(store.reviews.allSatisfy { $0.state == ReviewItem.STATE_DISMISSED })
        // A rescan keeps the answer.
        scan(store, [], reviews: [a, b])
        #expect(store.reviews.allSatisfy { $0.state == ReviewItem.STATE_DISMISSED })
        #expect(store.restoreReview(a) == 1)
        #expect(store.muted.isEmpty)
    }

    @Test func aDeletedCategoryLeavesNothingPointingAtIt() {
        let store = open()
        let id = store.addCategory("Kids", income: false, color: 3, icon: "")
        scan(store, [txn("t1", 1_000)])
        store.setCategory("t1", id)
        store.addBudget(BudgetPlan(id: "", label: "May", startMillis: 1, endExclusiveMillis: 2, lines: [id: 500, "food": 100]))
        store.deleteCategory(id)
        #expect(store.txns.first?.categoryId == Categories.DEFAULT_EXPENSE)
        #expect(store.budgets.first?.lines == ["food": 100])
        #expect(store.budgets.first?.id.hasPrefix(BudgetPlan.ID_PREFIX) == true)
        #expect(store.categories.isEmpty)
    }

    // ── backups ──

    @Test func aBackupsRecordsReplaceTheseAndItsSettingsComeBack() throws {
        let theirs = open()
        theirs.replaceAccounts([account("acc_x", "0045")])
        scan(theirs, [txn("x1", 3_000)])
        let settings = JSONObject().put(Backup.IGNORED_SENDERS, JSONArray(strings: ["Telco"]))
        let backup = try Backup.write(theirs.fileJson(), settings, Set(Backup.Part.allCases), includeMessages: true)
        try FileManager.default.removeItem(at: file)

        let store = open()
        scan(store, [txn("m1", 1_000)])
        let after = try #require(store.importFrom(backup, Set(Backup.Part.allCases), JSONObject()))
        #expect(store.txns.map(\.id) == ["x1"])
        #expect(store.accounts.map(\.id) == ["acc_x"])
        #expect(try after.getJSONArray(Backup.IGNORED_SENDERS).getString(0) == "Telco")
        #expect(open().txns.map(\.id) == ["x1"])
        #expect(store.importFrom(#"{"v":1}"#, [.RECORDS], JSONObject()) == nil)
        #expect(store.importFrom("not json", [.RECORDS], JSONObject()) == nil)
    }

    @Test func wipingLeavesNothing() {
        let store = open()
        scan(store, [txn("t1", 1_000)])
        store.wipe()
        #expect(store.txns.isEmpty)
        #expect(open().txns.isEmpty)
    }

    @Test func everyChangeIsAnnounced() {
        let store = open()
        final class Count: @unchecked Sendable { var n = 0 }
        let count = Count()
        store.onChange = { count.n += 1 }
        scan(store, [txn("t1", 1_000)])
        store.setCategory("t1", "shopping")
        #expect(count.n == 2)
    }
}
}
