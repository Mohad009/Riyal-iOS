import Foundation
import RiyalEngine
import Testing
@testable import Riyal

// Made-up messages only.

/// The app model over a made-up inbox and an empty store: it loads, scans what the
/// Shortcut handed over, and the screens' figures follow the store.
@MainActor
@Suite(.serialized) final class AppModelTests {

    let dir = FileManager.default.temporaryDirectory.appending(path: "riyal-model-\(UUID().uuidString)")
    let suite = "riyal-model-\(UUID().uuidString)"
    let hour: Int64 = 3_600_000

    deinit {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        Categories.setCustom([])
    }

    func model(onboarded: Bool = true) -> AppModel {
        let prefs = Prefs(UserDefaults(suiteName: suite)!)
        prefs.onboardingDone = onboarded
        return AppModel(prefs: prefs, inbox: InboxStore(url: dir.appending(path: "Inbox.jsonl")),
                        storeFile: dir.appending(path: "riyal_store.json"))
    }

    func message(_ body: String, hoursAgo: Int64) throws {
        let at = Prefs.nowMillis() - hoursAgo * hour
        try InboxStore(url: dir.appending(path: "Inbox.jsonl")).append(
            InboxEntry(sender: "BankMuscat", body: body, atMillis: at, route: .shortcut, capturedAtMillis: at))
    }

    func aMonth() throws {
        try message("OMR 500.000 is credited to your a/c 0427XXXXXXXX1234 on 28/08/2026 14:05:11. New Available Balance is OMR 600.000.", hoursAgo: 4)
        try message("OMR 12.500 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 15:05:11. New Available Balance is OMR 587.500.", hoursAgo: 3)
        try message("OMR 7.500 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 16:05:11. New Available Balance is OMR 580.000.", hoursAgo: 2)
    }

    func settle(_ m: AppModel) async {
        // Up to 90 s: scans run below the screen's priority (1.8.7), and a CI simulator that
        // has only just started kept two of them waiting past 20 s, where the same scans take
        // 0.2 s a minute later. It returns as soon as the scan ends.
        for _ in 0..<3600 {
            if case .done = m.scanState { break }
            if case .failed = m.scanState { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
        // Let the store's change notice land too.
        try? await Task.sleep(for: .milliseconds(50))
    }

    @Test func anEmptyStoreLoadsReady() async {
        let m = model()
        #expect(!m.storeReady)
        await m.load()
        #expect(m.storeReady)
        #expect(m.txns.isEmpty)
        #expect(m.pendingReviewCount == 0)
        #expect(!m.accountsNeedConfirming)
    }

    @Test func openingScansWhatTheShortcutHandedOver() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.autoScanOnLaunch(fresh: true)
        #expect(m.isScanning)
        #expect(!m.scanSheetVisible)
        await settle(m)
        guard case .done(let summary) = m.scanState else {
            Issue.record("the scan did not finish: \(m.scanState)")
            return
        }
        #expect(summary.parsed == 3)
        #expect(m.txns.count == 3)
        #expect(m.countedTxns.count == 3)
        #expect(m.accounts.count == 1)
        #expect(m.accountsNeedConfirming)
        #expect(m.prefs.lastScanAt == summary.at)
    }

    @Test func aRelaunchDoesNotScanTwiceUnlessItIsFresh() async throws {
        let m = model()
        await m.load()
        m.autoScanOnLaunch(fresh: true)
        await settle(m)
        m.closeScanSheet()
        m.autoScanOnLaunch(fresh: false)
        #expect(!m.isScanning)
        #expect(m.scanState == .idle)
    }

    @Test func theWelcomeOpensTheTabsAndReadsEverything() async {
        let m = model(onboarded: false)
        m.prefs.scanRangeMonths = 3
        #expect(!m.onboardingDone)
        m.finishOnboarding()
        #expect(m.onboardingDone)
        #expect(m.prefs.onboardingDone)
        #expect(m.prefs.scanRangeMonths == 0)
        #expect(m.prefs.scanSinceMillis == 0)
    }

    @Test func theSetupReadsChecksAsksAndOpensTheTabs() async throws {
        try aMonth()
        let m = model()
        await m.load()
        #expect(!m.setupDone)
        m.startSetup()
        let setup = try #require(m.setup)
        #expect(setup.step == .history)
        setup.continueFromHistory()
        #expect(setup.step == .capture)
        setup.continueFromCapture()
        #expect(setup.step == .reading)
        for _ in 0..<800 where setup.step == .reading {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(setup.step == .accounts)
        #expect(m.accounts.count == 1)

        setup.confirmAccounts()
        #expect(m.prefs.accountsConfirmed)
        #expect(!m.accountsNeedConfirming)
        #expect(setup.step == .questions || setup.step == .done)
        var answered = 0
        while setup.step == .questions, setup.flow?.question != nil, answered < 40 {
            setup.answer(right: true)
            answered += 1
        }
        if setup.step == .questions { setup.finish() }
        #expect(setup.step == .done)
        #expect(setup.taught == answered)
        #expect(m.prefs.setupDone)
        // The tabs open only once Done has been seen.
        #expect(!m.setupDone)
        m.closeSetup()
        #expect(m.setupDone)
        #expect(m.setup == nil)
        if answered > 0 {
            await settle(m)
            #expect(m.labels.count >= 1)
        }
    }

    @Test func aPasteAddsWhatIsNewAndTheNextScanReadsEverything() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        #expect(m.prefs.scanHighWaterMillis > 0)
        #expect(m.prefs.scanHistoryAddedAt == 0)

        // One message already in (the Shortcut caught it), one from last year.
        let text = """
            OMR 7.500 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 16:05:11. New Available Balance is OMR 580.000.

            OMR 3.000 is debited from your a/c 0427XXXXXXXX1234 on 02/01/2025 10:00:00. New Available Balance is OMR 90.000.
            """
        let added = await m.paste(text, sender: "BankMuscat", date: Date())
        #expect(added == AppModel.Added(added: 1, skipped: 1))
        #expect(m.inbox.load().entries.count == 4)
        // Behind the scan's mark, so the next scan reads from the start.
        #expect(m.prefs.scanHistoryAddedAt > 0)

        let again = await m.paste(text, sender: "BankMuscat", date: Date())
        #expect(again == AppModel.Added(added: 0, skipped: 2))
        #expect(m.inbox.load().entries.count == 4)
    }

    @Test func liveCaptureShowsTheShortcutsNewestMessageOnly() async throws {
        let m = model()
        #expect(await m.lastShortcutMessage() == nil)
        try message("OMR 1.000 is debited from your a/c 0427XXXXXXXX1234.", hoursAgo: 5)
        try message("OMR 2.000 is debited from your a/c 0427XXXXXXXX1234.", hoursAgo: 1)
        _ = await m.paste("OMR 3.000 is debited from your a/c 0427XXXXXXXX1234.", sender: "BankDhofar", date: Date())
        #expect(m.inboxStamp != nil)
        let last = try #require(await m.lastShortcutMessage())
        #expect(last.body.contains("2.000"))
        #expect(last.sender == "BankMuscat")
    }

    @Test func homeAsksWhenTheShortcutHasGoneQuiet() async throws {
        let m = model()
        await m.refreshCaptureHealth()
        #expect(m.captureHealth == .never)
        try aMonth()
        await m.refreshCaptureHealth()
        #expect(m.captureHealth == .fine)
        // A few messages say nothing yet about what is usual: a week's quiet is asked about.
        let later = Prefs.nowMillis() + 8 * 24 * hour
        await m.refreshCaptureHealth(now: later)
        #expect(m.captureHealth == .quiet(days: 8))
    }

    /// Nothing brought in: no page asks "Are these your accounts?" about none (M21), and the
    /// accounts found later are still to be checked.
    @Test(arguments: [false, true]) func aSetupWithNothingToCheckEndsAtOnce(aFriendsText: Bool) async throws {
        let m = model()
        await m.load()
        if aFriendsText {
            let at = Prefs.nowMillis()
            try InboxStore(url: dir.appending(path: "Inbox.jsonl")).append(
                InboxEntry(sender: "+96890000000", body: "OMR test", atMillis: at, route: .shortcut, capturedAtMillis: at))
        }
        m.startSetup()
        let setup = try #require(m.setup)
        setup.continueFromHistory()
        setup.continueFromCapture()
        for _ in 0..<800 where setup.step == .reading {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(setup.step == .done)
        #expect(m.prefs.setupDone)
        #expect(!m.prefs.accountsConfirmed)
    }

    // MARK: - A sender Riyal doesn't know (M22)

    func fromNewSender(_ body: String = "OMR 4.100 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 17:05:11. New Available Balance is OMR 100.500.",
                       sender: String = "alerts@example.com") throws -> InboxEntry {
        let at = Prefs.nowMillis()
        let entry = InboxEntry(sender: sender, body: body, atMillis: at, route: .shortcut, capturedAtMillis: at)
        try InboxStore(url: dir.appending(path: "Inbox.jsonl")).append(entry)
        return entry
    }

    @Test func aNewSenderIsAskedAboutAndAYesMakesTheRecord() async throws {
        let m = model()
        setUp(m)
        let entry = try fromNewSender()
        await m.readCaptured(entry)
        #expect(m.newSenders.map(\.message) == [entry])
        #expect(m.store?.txns.isEmpty == true)
        m.addNewSender(entry.sender)
        #expect(m.newSenders.isEmpty)
        for _ in 0..<1_200 where m.store?.txns.isEmpty != false { try? await Task.sleep(for: .milliseconds(25)) }
        await settle(m)
        #expect(m.store?.txns.map(\.amountMinor) == [4_100])
        guard case .read = m.outcome(of: entry) else { Issue.record("\(m.outcome(of: entry))"); return }
    }

    @Test func aNewSenderTurnedAwayStaysAwayUnlessUndone() async throws {
        let m = model()
        setUp(m)
        await m.load()
        _ = try fromNewSender()
        await m.refreshCaptureHealth()
        #expect(m.newSenders.map(\.sender) == ["alerts@example.com"])
        m.turnAwaySender("alerts@example.com")
        #expect(m.newSenders.isEmpty)
        let again = try fromNewSender("OMR 1.250 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 18:05:11. New Available Balance is OMR 99.250.")
        await m.readCaptured(again)
        #expect(m.newSenders.isEmpty)
        #expect(m.outcome(of: again) == .notRead(.IGNORED))
        m.notices.current?.perform?()
        #expect(m.newSenders.map(\.message) == [again])
    }

    /// The setup's accounts page asks too, and an answer goes on from there.
    @Test(arguments: [true, false]) func theSetupAsksAboutANewSender(yes: Bool) async throws {
        let m = model()
        await m.load()
        let entry = try fromNewSender()
        m.startSetup()
        let setup = try #require(m.setup)
        setup.continueFromHistory()
        setup.continueFromCapture()
        func read() async {
            for _ in 0..<1_200 where setup.step == .reading { try? await Task.sleep(for: .milliseconds(25)) }
        }
        await read()
        #expect(setup.step == .accounts)
        #expect(m.newSenders.map(\.message) == [entry])
        if yes {
            setup.add(entry.sender)
            await read()
            #expect(setup.step == .accounts)
            #expect(m.store?.accounts.count == 1)
            #expect(m.newSenders.isEmpty)
        } else {
            setup.turnAway(entry.sender)
            #expect(setup.step == .done)
            #expect(m.store?.txns.isEmpty == true)
        }
    }

    /// iOS can't say whether the Shortcut is made, so Riyal takes the user's word and never
    /// says it isn't on (M21).
    @Test func theUsersWordForTheShortcutStandsForAWeek() async {
        let m = model()
        let now = Prefs.nowMillis()
        m.captureMade(now: now)
        #expect(m.prefs.captureMadeAt == now)
        await m.refreshCaptureHealth(now: now + hour)
        #expect(m.captureHealth == .waiting)
        #expect(!m.captureHealth.needsLooking)
        #expect(Words.capture(m.captureHealth, last: nil) == "Waiting for the first message")
        await m.refreshCaptureHealth(now: now + 8 * 24 * hour)
        #expect(m.captureHealth == .quiet(days: 8))
        #expect(m.captureHealth.needsLooking)
    }

    @Test func aRunWithNoTextIsRemembered() async throws {
        let m = model()
        m.captureNotices = false
        let now = Prefs.nowMillis()
        // The first proves the Shortcut exists: run by hand while making it.
        await m.capturedNothing(now: now)
        #expect(m.prefs.captureMadeAt == now)
        #expect(m.captureHealth == .waiting)
        // One hours later was a message with nothing handed over.
        await m.capturedNothing(now: now + 5 * hour)
        #expect(m.prefs.captureMadeAt == now)
        #expect(m.captureHealth == .empty)
        // Nothing of it is kept as a message.
        #expect(m.inbox.load().entries.isEmpty)
    }

    @Test func transactionsListIsKeptUntilSomethingChanges() {
        let day: Int64 = 24 * hour
        let now = LocalDate.now().atStartOfDay() + 12 * hour
        func txn(_ id: String, _ at: Int64, _ type: TxnType = .EXPENSE, merchant: String = "Example Cafe") -> Txn {
            Txn(id: id, atMillis: at, amountMinor: 1000, currency: "OMR", type: type,
                merchant: merchant, sender: "BankMuscat", body: "", categoryId: "food",
                categorySource: "auto", confidence: 100)
        }
        let index = Stats.RecordIndex([txn("a", now), txn("b", now - day, .INCOME), txn("c", now - hour, merchant: "Sample Shop"),
                                       txn("d", now - 2 * day)])
        func key(_ page: TxnPage = .records, kind: TxnType? = nil, sort: TxnSort = .NEWEST, query: String = "") -> RecordListKey {
            RecordListKey(page: page, kind: kind, sort: sort, query: query, filter: RecordFilter())
        }
        let all = RecordList.make(key(), index: index, archivedIds: ["d"])
        #expect(all.records.map(\.id) == ["a", "c", "b"])
        #expect(all.days.map { $0.txns.map(\.id) } == [["a", "c"], ["b"]])
        #expect(RecordList.make(key(.archived), index: index, archivedIds: ["d"]).records.map(\.id) == ["d"])
        #expect(RecordList.make(key(kind: .INCOME), index: index, archivedIds: []).records.map(\.id) == ["b"])
        #expect(RecordList.make(key(query: "sample"), index: index, archivedIds: []).records.map(\.id) == ["c"])
        #expect(RecordList.make(key(sort: .OLDEST), index: index, archivedIds: ["d"]).records.map(\.id) == ["b", "c", "a"])
        #expect(RecordList.make(key(sort: .BIGGEST_OUT), index: index, archivedIds: []).days.isEmpty)

        let cache = RecordListCache()
        cache.put(all, key(), index: index, archived: ["d"])
        #expect(cache.get(key(), index: index, archived: ["d"])?.records.map(\.id) == ["a", "c", "b"])
        #expect(cache.get(key(), index: index, archived: []) == nil)
        #expect(cache.get(key(kind: .EXPENSE), index: index, archived: ["d"]) == nil)
        #expect(cache.get(key(), index: Stats.RecordIndex([]), archived: ["d"]) == nil)
    }

    @Test func recordsGroupByDayNewestFirst() {
        let day: Int64 = 24 * hour
        let now = LocalDate.now().atStartOfDay() + 12 * hour
        func txn(_ id: String, _ at: Int64) -> Txn {
            Txn(id: id, atMillis: at, amountMinor: 1000, currency: "OMR", type: .EXPENSE,
                merchant: "Example Cafe", sender: "BankMuscat", body: "", categoryId: "food",
                categorySource: "auto", confidence: 100)
        }
        let groups = Days.grouped([txn("a", now), txn("b", now - hour), txn("c", now - day)])
        #expect(groups.map(\.txns.count) == [2, 1])
        #expect(groups.first?.day == LocalDate.now())
        #expect(Days.label(LocalDate.now()) == Words.string("day_today"))
        #expect(Days.label(LocalDate.now().plusDays(-1)) == Words.string("day_yesterday"))
    }

    @Test func aSenderSetAsideTakesItsAccountsWithIt() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        #expect(m.accounts.count == 1)
        m.excludeSender("BankMuscat")
        #expect(m.ignoredSenders.contains("BankMuscat"))
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.accounts.isEmpty)
        m.includeSender("BankMuscat")
        #expect(!m.ignoredSenders.contains("BankMuscat"))
        #expect(m.addedSenders.contains("BankMuscat"))
    }

    @Test func noScanBeforeOnboarding() async {
        let m = model(onboarded: false)
        await m.load()
        m.autoScanOnLaunch(fresh: true)
        #expect(!m.isScanning)
    }

    @Test func aScanAskedForShowsItsSheet() async {
        let m = model()
        await m.load()
        m.startScan()
        #expect(m.scanSheetVisible)
        await settle(m)
        m.closeScanSheet()
        #expect(!m.scanSheetVisible)
        #expect(m.scanState == .idle)
    }

    @Test func theFilterAndPeriodsHoldAcrossScreens() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let account = try #require(m.accounts.first)
        m.toggleFilterAccount(account.id)
        m.toggleFilterAccount("acc_gone")
        #expect(m.filter.count == 2)
        // A change to the store drops accounts that are no more.
        m.startScan(showSheet: false, full: true)
        await settle(m)
        #expect(m.filter.accounts == [account.id])
        #expect(m.filter.oneAccount == account.id)
        m.clearFilter()
        #expect(m.filter.count == 0)

        // One period for the whole app (1.8.7): Home's dates are Analysis's.
        let earlier = TimeSlice.thisMonth().shifted(back: true)
        m.slice = earlier
        m.showHomeSpendingInAnalysis()
        #expect(m.slice == earlier)
        #expect(m.analysisFromHome)
        m.analysisFromHomeShown()
        #expect(!m.analysisFromHome)
    }

    @Test func aSwipeArchivesWithUndoAndRemovesForGood() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let txn = try #require(m.txns.first { $0.amountMinor == 12_500 })
        #expect(AppModel.removeLabel(txn) == "row_remove")
        // Search finds a record by what it says or by its amount.
        #expect(m.recordIndex.find("12.5").map(\.id) == [txn.id])
        #expect(m.recordIndex.find("").count == 3)

        m.archive(txn, true)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.archivedIds.contains(txn.id))
        #expect(m.countedTxns.count == 2)
        #expect(m.txns.count == 3)
        #expect(m.notices.current?.action == Words.string("action_undo"))
        m.notices.current?.perform?()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(!m.archivedIds.contains(txn.id))
        #expect(m.countedTxns.count == 3)

        m.remove(txn)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.txns.count == 2)
        #expect(m.notices.current?.text == Words.string("row_removed"))
        // Undo brings it back from Deleted (the owner, 2026-12-18), and removing it again
        // keeps it out.
        #expect(m.notices.current?.action == Words.string("action_undo"))
        m.notices.current?.perform?()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.txns.contains { $0.id == txn.id })
        #expect(!m.bin.contains { $0.shown.id == txn.id })
        m.remove(txn)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.txns.count == 2)
        // Its message stays out of every later scan.
        m.startScan(showSheet: false, full: true)
        await settle(m)
        #expect(!m.txns.contains { $0.id == txn.id })
    }

    @Test func oldestFirstListsTheOldestDayFirst() {
        let day: Int64 = 24 * hour
        let now = LocalDate.now().atStartOfDay() + 12 * hour
        func txn(_ id: String, _ at: Int64) -> Txn {
            Txn(id: id, atMillis: at, amountMinor: 1000, currency: "OMR", type: .EXPENSE,
                merchant: "Example Cafe", sender: "BankMuscat", body: "", categoryId: "food",
                categorySource: "auto", confidence: 100)
        }
        let records = [txn("a", now), txn("b", now - day), txn("c", now - 2 * day)]
        #expect(Days.grouped(TxnSort.OLDEST.applyTo(records)).map(\.txns.first!.id) == ["c", "b", "a"])
        #expect(Days.grouped(TxnSort.NEWEST.applyTo(records.reversed())).map(\.txns.first!.id) == ["a", "b", "c"])
    }

    @Test func theRecordSheetFilesMarksAndSplits() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let txn = try #require(m.txns.first { $0.amountMinor == 12_500 })

        m.setCategory(txn, "transport", rule: nil)
        try? await Task.sleep(for: .milliseconds(200))
        let filed = try #require(m.txns.first { $0.id == txn.id })
        #expect(filed.categoryId == "transport")
        #expect(filed.categorySource == "user")

        m.markAsTransfer(filed, from: filed.accountId, to: nil)
        try? await Task.sleep(for: .milliseconds(200))
        let moved = try #require(m.txns.first { $0.type == .TRANSFER })
        #expect(m.txns.count == 3)
        m.splitTransfer(moved)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(!m.txns.contains { $0.type == .TRANSFER })
        #expect(m.txns.first { $0.id == txn.id }?.type == .EXPENSE)

        m.setAskEachTime("Example Cafe", true)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.askEachTime.contains("example cafe"))
        m.setAskEachTime("Example Cafe", false)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.askEachTime.isEmpty)
    }

    @Test func timesAgoReadAsAndroidsDo() {
        let now: Int64 = 1_800_000_000_000
        let minute: Int64 = 60_000
        #expect(Words.relativeTime(now - 10_000, now: now) == Words.string("set_just_now"))
        #expect(Words.relativeTime(now - 5 * minute, now: now)
            == Words.string("set_ago", Words.counted("count_minutes", 5)))
        #expect(Words.relativeTime(now - 3 * hour, now: now)
            == Words.string("set_ago", Words.counted("count_hours", 3)))
        #expect(Words.relativeTime(now - 30 * 24 * hour, now: now).hasPrefix(Words.string("set_on_date", "").kTrim))
    }

    @Test func aRhythmNearAWeekOrMonthIsNamedElseCountedInDays() {
        #expect(Words.cadence(7) == Words.string("cadence_week"))
        #expect(Words.cadence(14) == Words.string("cadence_fortnight"))
        #expect(Words.cadence(30) == Words.string("cadence_month"))
        #expect(Words.cadence(91) == Words.string("cadence_quarter"))
        #expect(Words.cadence(365) == Words.string("cadence_year"))
        #expect(Words.cadence(10) == Words.counted("count_days", 10))
    }

    @Test func subscriptionsAreWordedInTheAppsLanguage() {
        for every in Subscription.Every.allCases {
            #expect(SubscriptionWords.every(every) != "subs_every_" + every.rawValue.lowercased())
        }
        #expect(SubscriptionWords.whenIn(0) == Words.string("subs_today"))
        #expect(SubscriptionWords.whenIn(1) == Words.string("subs_tomorrow"))
        #expect(SubscriptionWords.whenIn(5) == Words.string("subs_in", Words.counted("count_days", 5)))
        // The year only where it is in doubt, and no space a line could end on.
        let near = LocalDate.now().plusDays(20), far = LocalDate.now().plusDays(340)
        #expect(!SubscriptionWords.date(near).contains(String(near.year)))
        #expect(SubscriptionWords.date(far).contains(String(far.year)))
        #expect(!SubscriptionWords.date(far).contains(" "))
        let reminder = Subscriptions.Reminder(id: "sub.sub_a.2026-12-25", subscriptionId: "sub_a", kind: .renews,
                                              fireAtMillis: 0, due: LocalDate(2026, 12, 25), daysBefore: 3,
                                              name: "Example Stream", amountMinor: 4_500, currency: "OMR")
        let text = SubscriptionReminders.text(reminder, arabic: false)
        #expect(text.contains("4.500"))
        #expect(!text.contains("subs_"))
        var trial = reminder
        trial.kind = .trialEnds
        trial.daysBefore = 1
        #expect(SubscriptionReminders.text(trial, arabic: false).contains(Words.string("subs_tomorrow")))
    }

    @Test func aFoundSubscriptionIsFollowedOrTurnedDownWithUndo() async throws {
        let m = model()
        await m.load()
        let day: Int64 = 24 * hour
        let now = Prefs.nowMillis()
        m.write { store in
            for (i, back) in [95, 65, 35, 5].enumerated() {
                store.addManual(Txn(id: "sub-m\(i)", atMillis: now - Int64(back) * day, amountMinor: 4_500, currency: "OMR",
                                    type: .EXPENSE, merchant: "Example Stream", sender: "", body: "made-up \(i)",
                                    categoryId: "entertainment", categorySource: "user", confidence: 100,
                                    manual: true))
            }
        }
        try? await Task.sleep(for: .milliseconds(300))
        let found = try #require(m.foundSubscriptions.first)
        #expect(found.recurring.merchant == "Example Stream")

        m.turnDownFound(found)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(m.foundSubscriptions.isEmpty)
        #expect(m.notSubscriptions == ["example stream"])
        m.notices.current?.perform?()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(m.foundSubscriptions.count == 1)

        var sub = Subscriptions.from(found, id: "sub_t")
        sub.remindDays = 0 // no notification question in a test
        m.saveSubscription(sub)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(m.subscriptions.map(\.id) == ["sub_t"])
        #expect(m.foundSubscriptions.isEmpty)
        m.deleteSubscription("sub_t")
        try? await Task.sleep(for: .milliseconds(300))
        #expect(m.subscriptions.isEmpty)
    }

    @Test func aReadingShownIsKeptForTheKindAndEverythingIsReadAgain() async throws {
        try message("Purchase of OMR 5.000 at EXAMPLE CAFE. Available limit OMR 95.000", hoursAgo: 2)
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let txn = try #require(m.txns.first)
        let choices = ReadingChoices(txn.body, defaultCurrency: "OMR")
        let start = choices.start(txn.amountMinor, txn.currency, txn.merchant)
        var pick = start
        pick.balance = 1
        let fields = try #require(choices.fields(start, pick))
        let before = m.prefs.lastScanAt
        m.teachReading(sender: txn.sender, body: txn.body, fields: fields)
        for _ in 0..<800 where m.prefs.lastScanAt == before {
            try? await Task.sleep(for: .milliseconds(25))
        }
        await settle(m)
        let kept = try #require(m.store?.fields[Skeleton.of(txn.sender, txn.body)])
        #expect(kept.balance == 1)
        #expect(kept.taught)
        #expect(m.prefs.lastScanAt != before)
    }

    @Test func aRecordAddedByHandCountsInItsAccountsCurrency() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let account = try #require(m.accounts.first)
        m.addManual(amountMinor: 1_000, currency: "USD", type: .EXPENSE, merchant: "Example Cafe",
                    categoryId: "food", from: account.id, to: nil)
        try? await Task.sleep(for: .milliseconds(200))
        let added = try #require(m.txns.first { $0.manual })
        #expect(added.id.hasPrefix("man-"))
        #expect(added.currency == account.currency)
        #expect(added.originalCurrency == "USD")
        #expect(added.originalAmountMinor == 1_000)
        #expect(added.amountMinor == Currencies.convert(1_000, from: "USD", to: account.currency))
        #expect(added.categorySource == "user")
        #expect(AppModel.removeLabel(added) == "action_delete")

        // In the app's own currency, with no account, nothing is converted.
        m.addManual(amountMinor: 2_500, currency: m.prefs.defaultCurrency, type: .INCOME, merchant: nil,
                    categoryId: Categories.defaultFor(.INCOME), from: nil, to: nil)
        try? await Task.sleep(for: .milliseconds(200))
        let plain = try #require(m.txns.first { $0.manual && $0.type == .INCOME })
        #expect(plain.amountMinor == 2_500)
        #expect(plain.originalCurrency == nil)
    }

    @Test func reviewDismissesWithUndoAndAnAnswerReadsTheKindAgain() async throws {
        try aMonth()
        try message("A charge of OMR 4.000 on a/c 0427XXXXXXXX1234 on 28/08/2026. Ref 0000.", hoursAgo: 1)
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let item = try #require(m.reviews.first { $0.state == ReviewItem.STATE_PENDING })
        #expect(m.pendingReviewCount == 1)

        m.dismissReview(item, alsoSimilar: false)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.pendingReviewCount == 0)
        #expect(m.notices.current?.text == Words.string("review_dismissed_one"))
        m.notices.current?.perform?()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.pendingReviewCount == 1)

        let before = m.txns.count
        m.teach(item, .OUT, accountId: nil, fields: nil)
        for _ in 0..<800 where m.txns.count == before {
            try? await Task.sleep(for: .milliseconds(25))
        }
        await settle(m)
        #expect(m.txns.contains { $0.amountMinor == 4_000 && $0.type == .EXPENSE })
        #expect(m.pendingReviewCount == 0)
        #expect(m.labels[Skeleton.of(item.sender, item.body)]?.kind == .OUT)
    }

    @Test func aNameFiledWholeIsRememberedAndTheRestCanWait() async throws {
        try message("Purchase of OMR 5.000 at ALPHA BETA LLC. Available limit OMR 95.000", hoursAgo: 4)
        try message("Purchase of OMR 3.000 at ALPHA BETA LLC. Available limit OMR 92.000", hoursAgo: 3)
        try message("Purchase of OMR 2.000 at GAMMA DELTA LLC. Available limit OMR 90.000", hoursAgo: 2)
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let currency = Stats.primaryCurrency(m.txns, m.prefs.defaultCurrency)
        let groups = Stats.unfiledByMerchant(m.txns, currency, archived: m.archivedIds, deferred: m.deferredIds)
        let alpha = try #require(groups.first { $0.merchant.lowercased() == "alpha beta llc" })
        #expect(alpha.count == 2)

        m.fileMerchant(alpha, "food", Set(alpha.txnIds))
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.txns.filter { alpha.txnIds.contains($0.id) }.allSatisfy { $0.categoryId == "food" })
        #expect(m.store?.rules.contains { $0.pattern == "alpha beta llc" && $0.categoryId == "food" } == true)

        let left = Stats.unfiled(m.txns, archived: m.archivedIds, deferred: m.deferredIds)
        #expect(!left.isEmpty)
        m.deferAll(left.map(\.id))
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.needsCategoryCount == 0)
        #expect(m.deferredIds.isSuperset(of: left.map(\.id)))
    }

    @Test func aChangeIsJudgedByWhichWayIsWelcome() {
        #expect(Delta.of(120, 100, upIsGood: false).good == false)
        #expect(Delta.of(120, 100, upIsGood: true).good == true)
        #expect(Delta.of(120, 100, upIsGood: true).text == Words.string("an_delta_up", 20))
        #expect(Delta.of(80, 100, upIsGood: false).text == Words.string("an_delta_down", 20))
        // A change from nothing is not a fact.
        #expect(Delta.of(50, 0, upIsGood: true).good == nil)
        #expect(Delta.of(50, 0, upIsGood: true).text == Words.string("an_no_baseline"))
        #expect(Delta.of(100, 100, upIsGood: true).text == Words.string("an_level"))
    }

    @Test func anAccountIsAddedEditedMergedAndDeleted() async throws {
        let m = model()
        await m.load()
        var first = m.blankAccount()
        first.bankName = "Example Bank"
        first.last4 = "1234"
        first.senderIds = ["ExampleBank"]
        first.needsBalance = false
        m.saveAccount(first)
        var second = m.blankAccount()
        second.bankName = "Example Bank"
        second.last4 = "5678"
        second.needsBalance = false
        m.saveAccount(second)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.accounts.count == 2)

        // The same bank makes each a candidate for the other.
        #expect(AppModel.mergeTargets(for: first, in: m.accounts).map(\.id) == [second.id])

        first.name = "Salary"
        first.openingBalanceMinor = 10_000
        m.saveAccount(first)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.accounts.count == 2)
        #expect(m.accounts.first { $0.id == first.id }?.displayName == "Salary")

        m.mergeAccount(second, into: first)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.accounts.map(\.id) == [first.id])
        #expect(m.accounts.first?.aliases.contains("5678") == true)

        m.deleteAccount(first.id)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.accounts.isEmpty)
    }

    @Test func branchesMergeIntoOnePlaceThatCanBeRenamedAndTakenApart() async throws {
        try message("Purchase of OMR 5.000 at ALPHA MART NORTH. Available limit OMR 95.000", hoursAgo: 4)
        try message("Purchase of OMR 3.000 at ALPHA MART SOUTH. Available limit OMR 92.000", hoursAgo: 3)
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let currency = Stats.primaryCurrency(m.countedTxns, m.prefs.defaultCurrency)
        let day: Int64 = 24 * hour
        let now = Prefs.nowMillis()
        let before = Stats.placesIn(m.countedTxns, now - day, now + day, currency, groups: m.placeGroups)
        #expect(before.places.count == 2)

        m.mergePlaces(Set(before.places.map(\.key)), "  Alpha Mart ")
        try? await Task.sleep(for: .milliseconds(200))
        let group = try #require(m.placeGroups.first)
        #expect(group.name == "Alpha Mart")
        let merged = Stats.placesIn(m.countedTxns, now - day, now + day, currency, groups: m.placeGroups)
        #expect(merged.places.count == 1)
        #expect(merged.places.first?.amountMinor == 8_000)

        m.renamePlace(group.id, "Alpha")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.placeGroups.first?.name == "Alpha")

        // Down to one name, it is no merge at all.
        let member = try #require(group.members.first)
        m.separatePlace(group.id, member: member, memberName: member, placeName: "Alpha")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.placeGroups.isEmpty)
    }

    @Test func aSettingIsSavedFollowedAndLogged() async {
        let m = model()
        await m.load()
        defer { Currencies.setOverrides([:]) }

        m.setBudgetsOn(true)
        #expect(m.budgetsOn && m.prefs.budgetsEnabled)
        m.setSmartRules(false)
        #expect(!m.smartRules && !m.prefs.smartRules)
        m.setDefaultCurrency("USD")
        #expect(m.defaultCurrency == "USD" && m.prefs.defaultCurrency == "USD")

        // A euro typed as 1.2 dollars is kept in rials, and read back by a model started later.
        m.setRate("EUR", omrPerUnit: ExchangeRates.omrPerUnit(perBase: Decimal(string: "1.2")!, base: "USD"))
        #expect(Currencies.isOverridden("EUR"))
        #expect(ExchangeRates.text(of: "EUR", in: "USD") == "1.2")
        Currencies.setOverrides([:])
        let again = model()
        #expect(again.fxOverrides["EUR"] != nil)
        #expect(Currencies.isOverridden("EUR"))

        m.setRate("EUR", omrPerUnit: nil)
        #expect(!Currencies.isOverridden("EUR"))
        #expect(m.prefs.fxRates.isEmpty)
    }

    @Test func deletingEverythingStartsOverButKeepsTheMessages() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        #expect(!m.txns.isEmpty)
        m.setGoalsOn(true)

        await m.wipeAll()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(m.txns.isEmpty)
        #expect(m.accounts.isEmpty)
        #expect(!m.onboardingDone)
        #expect(!m.setupDone)
        #expect(m.goalsOn == m.prefs.goalsEnabled)
        #expect(m.scanState == .idle)
        // Riyal's inbox is the only copy of what the Shortcut handed over.
        #expect(m.inbox.entries().count == 3)
    }

    @Test func aKeywordAndASenderCanEachBeTakenBack() async throws {
        try message("Purchase of OMR 5.000 at EXAMPLE CAFE. Available limit OMR 95.000", hoursAgo: 3)
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)

        m.addRule("Example Cafe", "food")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.rules.map(\.pattern) == ["example cafe"])
        #expect(m.txns.first?.categoryId == "food")
        m.removeRule("example cafe")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.rules.isEmpty)

        // A sender the gate leaves out is added to be read; a bank is read by its name.
        m.readSender("ExampleWallet")
        #expect(m.addedSenders.contains("ExampleWallet"))
        m.readSender("Example Bank")
        #expect(!m.addedSenders.contains("Example Bank"))
        m.leaveOutSender("ExampleWallet")
        #expect(!m.addedSenders.contains("ExampleWallet"))
        m.ignoreSender("ExampleWallet")
        #expect(m.ignoredSenders.contains("ExampleWallet"))
        m.restoreSender("ExampleWallet")
        #expect(m.ignoredSenders.isEmpty)
    }

    @Test func aCategoryOfOnesOwnIsMadeChangedAndDeleted() async throws {
        let m = model()
        await m.load()
        m.addCategory("  Example Club ", income: false, color: Categories.PALETTE[2], icon: CategoryIcons.KEYS[1])
        try? await Task.sleep(for: .milliseconds(200))
        let made = try #require(m.categories.first { $0.custom })
        #expect(made.name == "Example Club")
        #expect(!made.income)
        #expect(Categories.forType(.EXPENSE).contains { $0.id == made.id })

        m.updateCategory(made.id, name: "Example Gym", color: made.color, icon: made.icon)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.categories.first { $0.id == made.id }?.name == "Example Gym")

        m.deleteCategory(made.id)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(!m.categories.contains { $0.id == made.id })
    }

    @Test func aRemovedRecordWaitsInTheBinAndComesBack() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let txn = try #require(m.txns.first)

        m.remove(txn)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(!m.txns.contains { $0.id == txn.id })
        let entry = try #require(m.bin.first { $0.shown.id == txn.id })

        m.restoreRecord(entry)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.txns.contains { $0.id == txn.id })
        #expect(m.bin.isEmpty)
    }

    @Test func aBudgetAndAGoalAreSavedChangedAndDeleted() async throws {
        let m = model()
        await m.load()
        let slice = TimeSlice.thisMonth()

        m.saveBudget(BudgetPlan(id: "", label: "This month", startMillis: slice.start,
                                endExclusiveMillis: slice.endExclusive, lines: ["food": 50_000]))
        try? await Task.sleep(for: .milliseconds(200))
        var plan = try #require(m.budgets.first)
        #expect(plan.id.hasPrefix(BudgetPlan.ID_PREFIX))
        plan.lines = ["food": 40_000, "transport": 20_000]
        m.saveBudget(plan)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.budgets.count == 1)
        #expect(m.budgets.first?.totalMinor == 60_000)
        m.deleteBudget(plan.id)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.budgets.isEmpty)

        m.saveGoal(Goal(id: "", name: "Example trip", targetMinor: 300_000, currency: "OMR"))
        try? await Task.sleep(for: .milliseconds(200))
        let goal = try #require(m.goals.first)
        #expect(goal.id.hasPrefix(Goal.ID_PREFIX))
        m.deleteGoal(goal.id)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(m.goals.isEmpty)
    }

    @Test func theExportAndABackupHoldEveryRecordAndTheBackupComesBack() async throws {
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let count = m.txns.count
        #expect(count > 0)

        let csv = await m.exportCsv()
        let lines = csv.split(separator: "\n")
        #expect(lines.first.map(String.init) == RecordsCsv.HEADER)
        #expect(lines.count == count + 1)

        let json = try #require(await m.backupJson(Set(Backup.Part.allCases), withMessages: true))
        #expect(m.prefs.backupIncludeMessages)
        #expect(m.lastBackupParts == Set(Backup.Part.allCases))
        let store = try #require(m.store)
        let offer = try #require(BackupImport.open(json, store: store))
        #expect(offer.records == count)
        #expect(!offer.textMissing)

        // Without the text the records still go, and the import screen will say so.
        let bare = try #require(await m.backupJson([.RECORDS], withMessages: false))
        #expect(try #require(BackupImport.open(bare, store: store)).textMissing)
        #expect(!m.prefs.backupIncludeMessages)
    }

    @Test func aPickedFileIsStillKnownForWhatItIsAfterThePickerCloses() async throws {
        let importer = HistoryImporter()
        importer.picking = .export
        importer.picking = nil
        #expect(importer.pickedFor == .export)
        importer.picking = .backup
        importer.picking = nil          // as SwiftUI does before handing the file over
        #expect(importer.pickedFor == .backup)

        // And the backup file itself reads, through the coordinated read.
        try aMonth()
        let m = model()
        await m.load()
        m.startScan(showSheet: false)
        await settle(m)
        let json = try #require(await m.backupJson(Set(Backup.Part.allCases), withMessages: true))
        let file = dir.appending(path: "riyal-backup-test.json")
        try json.write(to: file, atomically: true, encoding: .utf8)
        let offer = try #require(await m.openBackup(file))
        #expect(offer.records == m.txns.count)
    }

    @Test func clearingTheLogLeavesOneLineSayingSo() {
        let m = model()
        Verbose.shared.info("something happened")
        Verbose.shared.flush()
        m.clearLog()
        #expect(Verbose.shared.lines.count == 1)
        #expect(!m.logText().contains("something happened"))
    }

    // MARK: - M11: a captured message read at once

    func setUp(_ m: AppModel) {
        m.prefs.setupDone = true
        m.closeSetup()
        // Tests post nothing: iOS's question is never asked here.
        m.captureNotices = false
    }

    func captured(_ body: String) throws -> InboxEntry {
        let at = Prefs.nowMillis()
        let entry = InboxEntry(sender: "BankMuscat", body: body, atMillis: at, route: .shortcut, capturedAtMillis: at)
        try InboxStore(url: dir.appending(path: "Inbox.jsonl")).append(entry)
        return entry
    }

    @Test func aCapturedMessageIsReadAtOnce() async throws {
        try aMonth()
        let m = model()
        setUp(m)
        await m.load()
        m.autoScanOnLaunch(fresh: true)
        await settle(m)
        let entry = try captured("OMR 3.500 is debited from your a/c 0427XXXXXXXX1234 at Example Qx on 28/08/2026 17:05:11. New Available Balance is OMR 576.500.")
        await m.readCaptured(entry)
        let store = try #require(m.store)
        #expect(store.txns.contains { $0.id == CaptureNotice.messageId(entry) })
        guard case .needsCategory = CaptureNotice.of(entry, in: store) else {
            Issue.record("\(String(describing: CaptureNotice.of(entry, in: store)))")
            return
        }
    }

    @Test func aCapturedMessageWaitsWhileTheSetupRuns() async throws {
        try aMonth()
        let m = model()
        m.captureNotices = false
        let entry = try captured("OMR 3.500 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 17:05:11. New Available Balance is OMR 576.500.")
        await m.readCaptured(entry)
        #expect(!m.isScanning)
        #expect(m.txns.isEmpty)
    }

    /// The first message after a setup with nothing brought in: no scan has read anything,
    /// so this pass reads everything, and there is little of it (M21: it waited unsaid).
    @Test func theFirstCapturedMessageIsReadAtOnce() async throws {
        let m = model()
        setUp(m)
        let entry = try captured("OMR 3.500 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 17:05:11. New Available Balance is OMR 576.500.")
        await m.readCaptured(entry)
        #expect(m.store?.txns.count == 1)
        #expect(m.prefs.scanHighWaterMillis == entry.atMillis)
    }

    @Test func aLongFirstReadIsLeftForTheAppToOpen() async throws {
        let now = Prefs.nowMillis()
        try InboxStore(url: dir.appending(path: "Inbox.jsonl")).append(contentsOf: (1...AppModel.READ_ALL_UP_TO).map {
            InboxEntry(sender: "BankMuscat", body: "Offer \($0) of the week", atMillis: now - Int64($0) * hour,
                       route: .export, capturedAtMillis: now)
        })
        let m = model()
        setUp(m)
        let entry = try captured("OMR 3.500 is debited from your a/c 0427XXXXXXXX1234 on 28/08/2026 17:05:11. New Available Balance is OMR 576.500.")
        await m.readCaptured(entry)
        #expect(m.store?.txns.isEmpty == true)
        #expect(m.prefs.scanHighWaterMillis == 0)
        #expect(m.outcome(of: entry) == .waiting)
        // A tap on its notification reads it.
        m.open(.scan)
        for _ in 0..<800 where m.scanState == .idle { try? await Task.sleep(for: .milliseconds(25)) }
        await settle(m)
        #expect(m.store?.txns.count == 1)
        guard case .read = m.outcome(of: entry) else { Issue.record("\(m.outcome(of: entry))"); return }
    }

    @Test func aTappedNotificationOpensItsPageOnHome() {
        let m = model()
        setUp(m)
        m.tab = .settings
        m.open(.needsCategory)
        #expect(m.tab == .home)
        #expect(m.homeOpens == .needsCategory)
        m.open(.review)
        #expect(m.homeOpens == .review)
    }

    @Test func theNotificationSaysTheAmountThePlaceAndTheCategory() {
        let txn = Txn(id: "a", atMillis: 0, amountMinor: 3_500, currency: "OMR", type: .EXPENSE,
                      merchant: "Example Cafe", sender: "BankMuscat", body: "", categoryId: "food",
                      categorySource: "auto", confidence: 100)
        let filed = CaptureNotifier.text(.filed(txn))
        #expect(filed.contains("3.500"))
        #expect(filed.contains("Example Cafe"))
        #expect(filed.contains(Categories.byId("food").name))
        var unfiled = txn
        unfiled.categoryId = Categories.DEFAULT_EXPENSE
        let asks = CaptureNotifier.text(.needsCategory(unfiled))
        #expect(asks.contains("Example Cafe"))
        #expect(!asks.contains(Categories.byId(Categories.DEFAULT_EXPENSE).name))
        #expect(!asks.contains("notif_"), "every key has its words")
    }
}
