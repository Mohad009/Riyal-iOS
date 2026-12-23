import Testing
import Foundation
@testable import RiyalEngine

extension SharedState {
/// An Android backup brought into a new iPhone: its records, the user's edits and lists,
/// and - what only iPhone needs - its messages in Riyal's inbox, so a rescan makes the
/// same records again. The backup is made by the engine itself from a made-up inbox, as
/// Android makes one (the same Store and Backup code, the same file).
@Suite(.serialized) final class BackupImportTests {

    let dir: URL
    let base: Int64 = 1_800_000_000_000
    let hour: Int64 = 3_600_000
    var suites: [String] = []

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("riyal-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
        for s in suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }
        Categories.setCustom([])
    }

    /// One phone: a store, its settings and its inbox.
    final class Phone {
        let store: Store
        let prefs: Prefs
        var inbox: [InboxEntry] = []
        init(store: Store, prefs: Prefs) { self.store = store; self.prefs = prefs }
    }

    func phone(_ name: String) -> Phone {
        let suite = "riyal-import-\(name)-\(UUID().uuidString)"
        suites.append(suite)
        return Phone(store: Store(file: dir.appendingPathComponent("\(name).json"), log: VerboseLog(), now: { [base] in base }),
                     prefs: Prefs(UserDefaults(suiteName: suite)!))
    }

    func scan(_ p: Phone, full: Bool = false) {
        ScanEngine(prefs: p.prefs, store: p.store, log: VerboseLog(), now: { [base, hour] in base + 1_000 * hour }) { since in
            Inbox.messages(p.inbox).filter { $0.atMillis >= since }.reversed()
        }.run(full: full)
    }

    func receive(_ p: Phone, _ body: String, at hours: Int64, from sender: String = "BankMuscat") {
        p.inbox.append(InboxEntry(sender: sender, body: body, atMillis: base + hours * hour, route: .shortcut,
                                  capturedAtMillis: base + hours * hour))
    }

    /// The "Android phone": a month of made-up messages, a record re-filed, a sender ignored.
    func android() -> Phone {
        let a = phone("android")
        receive(a, "OMR 500.000 is credited to your a/c 0427XXXXXXXX1234 on 01/03/2027 08:00:00. New Available Balance is OMR 600.000.", at: 0)
        receive(a, "OMR 12.500 is debited from your a/c 0427XXXXXXXX1234 on 01/03/2027 10:05:11. New Available Balance is OMR 587.500.", at: 2)
        receive(a, "Purchase of OMR 3.250 at EXAMPLE CAFE MUSCAT with card ending 1234 on 02/03/2027. Avl Bal OMR 584.250", at: 5)
        receive(a, "A charge of OMR 4.000 on a/c 0427XXXXXXXX1234 on 05/03/2027. Ref 0000.", at: 8)
        scan(a)
        a.store.setCategory(a.store.txns.first { $0.merchant?.contains("EXAMPLE CAFE") == true }!.id, "shopping")
        a.prefs.excludedSenders = ["examplepromo"]
        a.prefs.budgetsEnabled = true
        return a
    }

    func backup(_ a: Phone, messages: Bool = true) throws -> String {
        try Backup.write(a.store.fileJson(), BackupImport.settings(a.prefs), Set(Backup.Part.allCases), includeMessages: messages)
    }

    @Test func aBackupOffersItsPartsAndTheMessagesUnderItsRecords() throws {
        let a = android()
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a), store: iphone.store, log: VerboseLog(), now: base))
        #expect(offer.records == 3)
        #expect(offer.recordsWithText == 3)
        #expect(!offer.textMissing)
        // Three records and the one Review item, each once, oldest first, as from a backup.
        #expect(offer.messages.count == 4)
        #expect(offer.messages.map(\.atMillis) == offer.messages.map(\.atMillis).sorted())
        #expect(offer.messages.allSatisfy { $0.route == .androidBackup })
        #expect(offer.contents[.RECORDS] == 3)
    }

    @Test func everythingComesInAndARescanMakesTheSameRecordsWithTheEditsKept() throws {
        let a = android()
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a), store: iphone.store, log: VerboseLog(), now: base))
        let ok = BackupImport.apply(offer, Set(Backup.Part.allCases), store: iphone.store, prefs: iphone.prefs,
                                    log: VerboseLog()) { iphone.inbox += $0 }
        #expect(ok)
        #expect(iphone.inbox.count == 4)
        #expect(Set(iphone.store.txns.map(\.id)) == Set(a.store.txns.map(\.id)))
        #expect(iphone.store.accounts.map(\.id) == a.store.accounts.map(\.id))
        #expect(iphone.prefs.excludedSenders == ["examplepromo"])
        #expect(iphone.prefs.budgetsEnabled)

        // The whole inbox read again, as "Rescan everything" does: nothing lost, nothing
        // doubled, and the record the user re-filed is still filed where they put it.
        scan(iphone, full: true)
        #expect(Set(iphone.store.txns.map(\.id)) == Set(a.store.txns.map(\.id)))
        let cafe = try #require(iphone.store.txns.first { $0.merchant?.contains("EXAMPLE CAFE") == true })
        #expect(cafe.categoryId == "shopping")
        #expect(iphone.store.reviews.count == 1)
    }

    /// The first scan drops added senders not named like a bank, once (`Prefs.addSender`):
    /// a backup's are the user's own answers and must outlive it.
    @Test func addedSendersOutliveTheFirstScan() throws {
        let a = android()
        a.prefs.senderAllowlist = ["ExamplePay"]
        receive(a, "OMR 2.100 is debited from your a/c 0427XXXXXXXX5678 on 06/03/2027 10:05:11. New Available Balance is OMR 97.900.",
                at: 9, from: "ExamplePay")
        scan(a, full: true)
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a), store: iphone.store, log: VerboseLog(), now: base))
        BackupImport.apply(offer, Set(Backup.Part.allCases), store: iphone.store, prefs: iphone.prefs,
                           log: VerboseLog()) { iphone.inbox += $0 }
        scan(iphone, full: true)
        #expect(iphone.prefs.senderAllowlist == a.prefs.senderAllowlist)
        #expect(iphone.store.txns.count == a.store.txns.count)
    }

    @Test func aBackupWithoutMessageTextSaysSoAndBringsNoMessages() throws {
        let a = android()
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a, messages: false), store: iphone.store, log: VerboseLog(), now: base))
        #expect(offer.textMissing)
        #expect(offer.recordsWithText == 0)
        #expect(offer.messages.isEmpty)
    }

    /// iPhone's inbox never held a text-less backup's messages, so a full read would find
    /// none of its records: they come in kept as typed, and stay through one.
    @Test func aBackupWithoutMessageTextKeepsItsRecordsThroughAFullRead() throws {
        let a = android()
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a, messages: false), store: iphone.store, log: VerboseLog(), now: base))
        let ok = BackupImport.apply(offer, Set(Backup.Part.allCases), store: iphone.store, prefs: iphone.prefs,
                                    log: VerboseLog()) { iphone.inbox += $0 }
        #expect(ok)
        #expect(Set(iphone.store.txns.map(\.id)) == Set(a.store.txns.map(\.id)))
        #expect(iphone.store.txns.allSatisfy { $0.manual })
        scan(iphone, full: true)
        #expect(Set(iphone.store.txns.map(\.id)) == Set(a.store.txns.map(\.id)))
        let cafe = try #require(iphone.store.txns.first { $0.merchant?.contains("EXAMPLE CAFE") == true })
        #expect(cafe.categoryId == "shopping")
    }

    @Test func withoutTheRecordsNoMessagesGoIntoTheInbox() throws {
        let a = android()
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a), store: iphone.store, log: VerboseLog(), now: base))
        BackupImport.apply(offer, [.LISTS, .BUDGETS], store: iphone.store, prefs: iphone.prefs, log: VerboseLog()) { iphone.inbox += $0 }
        #expect(iphone.inbox.isEmpty)
        #expect(iphone.store.txns.isEmpty)
        #expect(iphone.prefs.excludedSenders == ["examplepromo"])
    }

    @Test func ifTheInboxCannotTakeTheMessagesNothingChanges() throws {
        struct Full: Error {}
        let a = android()
        let iphone = phone("iphone")
        let offer = try #require(BackupImport.open(try backup(a), store: iphone.store, log: VerboseLog(), now: base))
        let ok = BackupImport.apply(offer, Set(Backup.Part.allCases), store: iphone.store, prefs: iphone.prefs,
                                    log: VerboseLog()) { _ in throw Full() }
        #expect(!ok)
        #expect(iphone.store.txns.isEmpty)
    }

    @Test func messagesAlreadyCapturedAreNotCountedTwice() throws {
        let a = android()
        let iphone = phone("iphone")
        // The Shortcut caught the newest message before the backup came in.
        iphone.inbox.append(a.inbox.last!)
        let offer = try #require(BackupImport.open(try backup(a), store: iphone.store, log: VerboseLog(), now: base))
        BackupImport.apply(offer, Set(Backup.Part.allCases), store: iphone.store, prefs: iphone.prefs, log: VerboseLog()) { iphone.inbox += $0 }
        #expect(Inbox.messages(iphone.inbox).count == 4)
        scan(iphone, full: true)
        #expect(iphone.store.txns.count == 3)
        #expect(iphone.store.reviews.count == 1)
    }

    @Test func emptyOrForeignFilesOfferNothing() {
        let iphone = phone("iphone")
        #expect(BackupImport.open(nil, store: iphone.store, log: VerboseLog()) == nil)
        #expect(BackupImport.open("  ", store: iphone.store, log: VerboseLog()) == nil)
        #expect(BackupImport.open("{\"v\":1}", store: iphone.store, log: VerboseLog()) == nil)
        #expect(BackupImport.open("not json", store: iphone.store, log: VerboseLog()) == nil)
        #expect(BackupImport.open("{\"v\":2,\"parts\":[]}", store: iphone.store, log: VerboseLog()) == nil)
    }
}
}
