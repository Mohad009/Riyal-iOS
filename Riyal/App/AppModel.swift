import Foundation
import Observation
import RiyalEngine
import UserNotifications

/// One model for every screen, as Android's `MainViewModel`: the store's contents as the
/// screens read them, scanning, and the choices that hold across tabs (the filter, Home's
/// and Analysis's periods).
///
/// The store and the scan run off the main thread; this class takes their results on it.
/// `Store.onChange` re-reads everything after each change, as Android's flows did. The
/// screens' edits (accounts, transfers, categories, review, setup, lists, data) are added
/// with their screens in M6.
@MainActor
@Observable
final class AppModel {

    /// The app's one model. The Shortcut's action runs in the app's process (launched in
    /// the background when needed) and reads through this same model, so it and the open
    /// app never hold two copies of the store.
    /// With `-RiyalDemo` (CI's screenshots), the made-up store instead (`AppModel+Demo`).
    static let shared = isDemo ? AppModel.demo() : AppModel()

    let prefs: Prefs
    let inbox: InboxStore
    @ObservationIgnored let storeFile: URL
    @ObservationIgnored private(set) var store: Store?

    /// Once the store has been read from disk. The launch splash stays until then.
    private(set) var storeReady = false
    @ObservationIgnored private var loading = false

    /// What Settings' backup saved last, chosen again next time (Android's `backupParts`).
    @ObservationIgnored var lastBackupParts: Set<Backup.Part> = Set(Backup.Part.allCases)

    init(prefs: Prefs = Prefs(), inbox: InboxStore = .shared,
         storeFile: URL = URL.applicationSupportDirectory.appending(path: "riyal_store.json")) {
        self.prefs = prefs
        self.inbox = inbox
        self.storeFile = storeFile
        accountsConfirmed = prefs.accountsConfirmed
        onboardingDone = prefs.onboardingDone
        setupDone = prefs.setupDone
        defaultCurrency = prefs.defaultCurrency
        // The rates the user corrected apply from launch, as Android's `RiyalApp` sets them.
        let rates = Currencies.decode(prefs.fxRates)
        fxOverrides = rates
        Currencies.setOverrides(rates)
        budgetsOn = prefs.budgetsEnabled
        goalsOn = prefs.goalsEnabled
        autoConfirmOn = prefs.autoConfirmTransfers
        smartRules = prefs.smartRules
        scanOnLaunch = prefs.scanOnLaunch
        captureNotices = prefs.captureNotices
        Verbose.shared.attach(AppStrings())
    }

    /// Reads the store off the main thread, then follows it. Called once, at launch.
    func load() async {
        guard store == nil, !loading else { return }
        loading = true
        let file = storeFile
        let auto = prefs.autoConfirmTransfers
        let opened = await Task.detached(priority: .userInitiated) {
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            return Store(file: file, autoConfirmTransfers: auto)
        }.value
        // The model lives as long as the app, so it is held strongly.
        opened.onChange = {
            Task { @MainActor in self.reread() }
        }
        store = opened
        reread()
        storeReady = true
    }

    // MARK: - What the store holds

    /// Every record, archived ones included: for the archive's own list, the export and a
    /// backup. Figures read `countedTxns`.
    private(set) var txns: [Txn] = []
    /// The records that count, archived and reversed ones left out. Every figure reads these.
    private(set) var countedTxns: [Txn] = []
    private(set) var reviews: [ReviewItem] = []
    private(set) var transfers: [TransferProposal] = []
    private(set) var accounts: [Account] = []
    private(set) var balances: [String: Int64] = [:]
    // Qualified: the Objective-C runtime has a `Category` too.
    private(set) var categories: [RiyalEngine.Category] = []
    private(set) var budgets: [BudgetPlan] = []
    private(set) var goals: [Goal] = []
    /// Charges the user follows, with a reminder before each renews (iOS only).
    private(set) var subscriptions: [Subscription] = []
    /// Shops (keys) whose steady charges the user said are not a subscription.
    private(set) var notSubscriptions: Set<String> = []
    private(set) var archivedIds: Set<String> = []
    /// Payment id to the reversal that took it back: Transactions marks these Reversed.
    private(set) var reversed: [String: Reversal] = [:]
    /// The records that brought such a payment back: marked Money back, counted nowhere.
    private(set) var moneyBack: Set<String> = []
    /// Branches of one chain the user merged into one place; search finds a record by it.
    private(set) var placeGroups: [PlaceGroup] = []
    /// Shops and people the user wants asked about every time: no rule is saved for them.
    private(set) var askEachTime: Set<String> = []
    /// What each record can be searched by, worked out once per change, not at every letter.
    private(set) var recordIndex = Stats.RecordIndex([])
    /// Transactions' list as last worked out (`AppModel+RecordList`).
    @ObservationIgnored let recordListCache = RecordListCache()
    /// Records left under Other for now. They come back on the next scan.
    private(set) var deferredIds: Set<String> = []
    private(set) var lastSummary: ScanSummary?
    /// Everyone who sent a message the scan saw, read or not.
    private(set) var senders: Set<String> = []
    private(set) var senderEvidence: [SenderEvidence] = []
    private(set) var templates: [TemplateStat] = []
    /// Names filed under a category without asking (Lists' keywords).
    private(set) var rules: [UserRule] = []
    /// Kinds of message dismissed for good (Lists' ignored).
    private(set) var muted: [MutedTemplate] = []
    /// Records and accounts removed, a tap from coming back (Settings › Deleted).
    private(set) var bin: [BinRecord] = []
    private(set) var binAccounts: [BinAccount] = []
    private(set) var labels: [String: TemplateLabel] = [:]
    /// Senders the user ignored, and those they asked to be read (Settings › Lists).
    private(set) var ignoredSenders: Set<String> = []
    private(set) var addedSenders: Set<String> = []

    /// How often the user has filed into each category, for the pickers' order.
    private(set) var categoryUse: [String: Int] = [:]
    /// Records the scan could not place and the user has not answered for.
    private(set) var needsCategoryCount = 0

    var pendingTransfers: [TransferProposal] {
        transfers.filter { $0.state == TransferProposal.STATE_PENDING }
    }

    /// What the Home card and the tab badge count: unreadable messages plus transfer
    /// pairs waiting on an answer. Both are "the app needs you to decide something".
    var pendingReviewCount: Int {
        reviews.count(where: { $0.state == ReviewItem.STATE_PENDING }) + pendingTransfers.count
    }

    private var accountsConfirmed: Bool

    // MARK: - Settings the screens follow

    // Prefs are not observed, so the settings a screen shows are kept here too, read from
    // Prefs at start and after a wipe. Change them only through `AppModel+Settings`.

    /// The currency new accounts and manual records start in, and figures fall back to.
    var defaultCurrency: String
    /// The user's own rates for floating currencies, rials per unit.
    var fxOverrides: [String: Decimal]
    var budgetsOn: Bool
    var goalsOn: Bool
    var autoConfirmOn: Bool
    /// Remember a shop's category when the user changes it.
    var smartRules: Bool
    var scanOnLaunch: Bool
    /// Say in a notification what each captured message was (iOS only).
    var captureNotices: Bool
    /// What the user answered iOS's notification question; nil until first read.
    var noticeStatus: UNAuthorizationStatus? = nil

    /// Everything kept from the settings, read again (after a wipe, from the defaults).
    func readSettings() {
        accountsConfirmed = prefs.accountsConfirmed
        onboardingDone = prefs.onboardingDone
        setupDone = prefs.setupDone
        defaultCurrency = prefs.defaultCurrency
        let rates = Currencies.decode(prefs.fxRates)
        fxOverrides = rates
        Currencies.setOverrides(rates)
        budgetsOn = prefs.budgetsEnabled
        goalsOn = prefs.goalsEnabled
        autoConfirmOn = prefs.autoConfirmTransfers
        smartRules = prefs.smartRules
        scanOnLaunch = prefs.scanOnLaunch
        captureNotices = prefs.captureNotices
        refreshSenderLists()
        Task { await publishWidget() }
    }

    /// Settings' Delete everything (Android's `wipeAll`): the records, what was learned and
    /// the settings, down to having been welcomed, so the window goes back to the welcome.
    ///
    /// The messages in Riyal's inbox stay, as Android leaves the phone's SMS inbox alone:
    /// they are the only copy of what the Shortcut handed over, and the setup reads them
    /// again.
    func wipeAll() async {
        readAgain?.cancel()
        setup?.cancel()
        setup = nil
        await scanFinished()
        guard let store else { return }
        let prefs = self.prefs
        await Task.detached(priority: .userInitiated) {
            store.wipe()
            prefs.wipe()
            store.setAutoConfirmTransfers(prefs.autoConfirmTransfers)
        }.value
        readSettings()
        filter = RecordFilter()
        slice = .thisMonth()
        tab = .home
        newMessages = 0
        captureStamp = nil
        scanState = .idle
        isScanning = false
        Verbose.shared.info(key: "log_wiped")
        Verbose.shared.flush()
    }

    /// The welcome has been through. Until then the window shows it instead of the tabs.
    private(set) var onboardingDone: Bool

    /// The welcome's one way on. Everything the user brings in or hands over is read
    /// (iOS has no inbox to limit; Android's "how far back" question is not asked).
    func finishOnboarding() {
        prefs.applyScanHistory(.all)
        prefs.onboardingDone = true
        onboardingDone = true
    }

    /// Accounts were proposed from messages but the user hasn't checked them yet.
    var accountsNeedConfirming: Bool { !accounts.isEmpty && !accountsConfirmed }

    func balanceOf(_ account: Account) -> Int64 { AccountDiscovery.balanceOf(account, countedTxns) }

    /// Senders the gate leaves out whose messages look like a bank's or a wallet's, the
    /// strongest evidence first: Home, the setup and Lists ask about them. Gone once the
    /// user has read, ignored or added the sender.
    var moneySenders: [SenderEvidence] {
        senderEvidence
            .filter {
                $0.looksLikeMoney
                    && SenderLists.statusOf($0.sender, accounts, ignoredSenders, addedSenders) == .LEFT_OUT
            }
            .enumerated()
            // Stable, as Kotlin's sort: equal evidence keeps the store's order.
            .sorted { a, b in
                (b.element.proofs, b.element.withBalance, a.offset) < (a.element.proofs, a.element.withBalance, b.offset)
            }
            .map(\.element)
    }

    func refreshSenderLists() {
        ignoredSenders = prefs.excludedSenders
        addedSenders = prefs.senderAllowlist
    }

    /// Runs a change to the store off the main thread; `onChange` brings the result back.
    func write(_ body: @escaping @Sendable (Store) -> Void) {
        guard let store else { return }
        Task.detached(priority: .userInitiated) {
            body(store)
            Verbose.shared.flush()
        }
    }

    // MARK: - Edits the setup makes

    /// The user vouched for the accounts found: the "we never saw a balance for this one"
    /// flag has served its purpose and comes off.
    func confirmAccounts() {
        prefs.accountsConfirmed = true
        accountsConfirmed = true
        let count = accounts.count
        write { store in
            for a in store.accounts where a.needsBalance {
                var a = a
                a.needsBalance = false
                store.updateAccount(a)
            }
            Verbose.shared.ok(key: "log_accounts_confirmed", AppStrings().plural("count_accounts", count))
        }
    }

    /// The user says a sender is not their bank: it is never read again, and the accounts
    /// made from its messages go with it.
    func excludeSender(_ sender: String) {
        let key = sender.kTrim.lowercased()
        prefs.excludedSenders = prefs.excludedSenders.union([sender.kTrim])
        prefs.senderAllowlist = prefs.senderAllowlist.filter { $0.kTrim.lowercased() != key }
        refreshSenderLists()
        write { store in
            for a in store.accounts where a.senderIds.contains(where: { $0.kTrim.lowercased() == key }) {
                store.deleteAccount(a.id)
            }
            Verbose.shared.info(key: "log_sender_excluded", sender)
        }
    }

    /// A bank the first read missed: its messages are read from now on.
    func includeSender(_ sender: String) {
        let key = sender.kTrim.lowercased()
        prefs.excludedSenders = prefs.excludedSenders.filter { $0.kTrim.lowercased() != key }
        prefs.senderAllowlist = prefs.senderAllowlist.union([sender.kTrim])
        refreshSenderLists()
        Verbose.shared.info(key: "log_sender_included", sender)
        Verbose.shared.flush()
    }

    /// Home's and Lists' "Read it": the sender is read from now on, and its messages are, a
    /// moment later. Only a sender the gate would not read anyway goes on the list of added
    /// ones, as on Android: a bank is read by its name or its accounts.
    func readSender(_ sender: String) {
        let key = sender.kTrim.lowercased()
        prefs.excludedSenders = prefs.excludedSenders.filter { $0.kTrim.lowercased() != key }
        if !Banks.looksLikeBank(sender) && !AccountDiscovery.isKnownSender(accounts, sender) {
            prefs.senderAllowlist = prefs.senderAllowlist.union([sender.kTrim])
        }
        refreshSenderLists()
        Verbose.shared.info(key: "log_sender_included", sender)
        Verbose.shared.flush()
        readAgainSoon()
    }

    @ObservationIgnored private var readAgain: Task<Void, Never>?

    /// A scan shortly, once any running one is done: several changes in a row make one.
    func readAgainSoon() {
        readAgain?.cancel()
        readAgain = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            await scanFinished()
            startScan(showSheet: false)
        }
    }

    /// Every message of kind `key` is read as `kind` from now on, and, when the answer
    /// settled a category, the record is filed and the shop remembered.
    func apply(_ effect: SetupFlow.Effect) {
        let rule = smartRules ? effect.merchant : nil
        let word = AppStrings().string(Self.wordKey(effect.kind), [])
        write { store in
            store.setLabel(effect.key, effect.kind)
            Verbose.shared.ok(key: "log_taught", effect.sender, word, effect.similar)
            if let txn = effect.fileTxn, let category = effect.fileCategory {
                AppModel.file(store, txn, category, rule: rule)
            }
        }
    }

    static func wordKey(_ kind: MessageKind) -> String {
        switch kind {
        case .OUT: "log_word_out"
        case .IN: "log_word_in"
        case .TRANSFER: "label_transfer"
        case .NONE: "kind_none"
        }
    }

    /// Files `txn` under `categoryId`, and with `rule` remembers it for that shop: Android's
    /// `setCategory`.
    nonisolated static func file(_ store: Store, _ txn: Txn, _ categoryId: String, rule: String?) {
        store.setCategory(txn.id, categoryId)
        let name = Categories.byId(categoryId).name
        Verbose.shared.ok(key: "log_category_set", txn.merchant ?? txn.sender, name)
        if let rule, !rule.kIsBlank {
            let pattern = rule.kTrim.lowercased()
            let changed = store.addRule(UserRule(pattern: pattern, categoryId: categoryId))
            Verbose.shared.ok(key: "log_rule_saved_recat", pattern, name,
                              AppStrings().plural("count_past_transactions", changed))
        }
    }

    // MARK: - Setup

    /// The setup has been through once. Until then the window shows it instead of the tabs.
    private(set) var setupDone: Bool

    /// The setup's state, while one runs.
    private(set) var setup: SetupModel?

    func startSetup() {
        let s = SetupModel(app: self)
        setup = s
        s.start()
    }

    /// The setup's Done step has been seen: the tabs open.
    func closeSetup() {
        setupDone = true
        setup = nil
        Task { await publishWidget() }
    }

    private func reread() {
        guard let store else { return }
        txns = store.txns
        countedTxns = store.countedTxns
        reviews = store.reviews
        transfers = store.transfers
        accounts = store.accounts
        balances = store.balances
        categories = store.categories
        budgets = store.budgets
        goals = store.goals
        subscriptions = store.subscriptions
        notSubscriptions = store.notSubscriptions
        archivedIds = store.archivedIds
        reversed = store.reversed
        moneyBack = Set(reversed.values.compactMap(\.recordId))
        placeGroups = store.placeGroups
        askEachTime = store.askEachTime
        recordIndex = Stats.RecordIndex(txns, accounts: accounts, groups: placeGroups)
        deferredIds = store.deferredIds
        lastSummary = store.lastSummary
        senders = store.senders
        senderEvidence = store.senderEvidence
        templates = store.templates
        rules = store.rules
        muted = store.muted
        bin = store.bin
        binAccounts = store.binAccounts
        labels = store.labels
        refreshSenderLists()
        categoryUse = Stats.categoryUse(txns)
        needsCategoryCount = Stats.unfiled(txns, archived: archivedIds, deferred: deferredIds).count
        // An account deleted while it was chosen would leave every screen empty, with
        // nothing to say why.
        let kept = filter.keepingAccounts(Set(accounts.map(\.id)))
        if kept != filter { filter = kept }
        Task { await refreshCaptureHealth() }
        Task { await publishWidget() }
        setSubscriptionReminders()
        prepareRecordList()
    }

    // MARK: - Scanning

    enum ScanState: Equatable {
        case idle
        /// `phase` and `noun` are string keys.
        case running(processed: Int, total: Int, phase: String, noun: String)
        case done(ScanSummary)
        /// A string key and what the error said.
        case failed(key: String, detail: String?)
    }

    /// How a scan is going, step by step: for what shows the steps (the scan sheet,
    /// Settings' status card, Setup). Everything else reads `isScanning`.
    private(set) var scanState: ScanState = .idle

    /// Whether a scan is reading, and nothing about how far: what the tabs' pull to refresh
    /// and the rows that start a scan need. Reading `scanState` there redrew every screen
    /// at every step of a scan, which on launch was most of why the app stuttered. Set
    /// where a scan starts and ends, never at its steps.
    private(set) var isScanning = false

    /// A launch scan is reading: its indicator shows at the top, where a pull's would.
    private(set) var launchScanRunning = false
    var scanSheetVisible = false
    /// A notice for when the scan sheet has gone: it covers the notices (what a paste or a
    /// restore brought in, read at once in the sheet).
    @ObservationIgnored private var afterScanSheet: String?

    /// The Add button is on every tab, so its request lives here.
    var manualAddVisible = false

    /// Notices, shown over whichever tab is open.
    let notices = Notices()

    // Settings' Repair (`AppModel+Repair`); set only there.

    /// What the repair is doing, for its sheet.
    var repair: RepairState = .idle
    /// A repair's reading is running, even one cancelled: another waits until it has ended.
    var repairReading = false
    @ObservationIgnored var repairCopy: RepairCopy?
    /// Numbers each reading, so a cancelled one's result is dropped.
    @ObservationIgnored var repairRun = 0

    @ObservationIgnored private var launchScanDone = false
    @ObservationIgnored private var scanTask: Task<Void, Never>?

    /// Returns once no scan is running.
    func scanFinished() async {
        while let task = scanTask, isScanning {
            await task.value
        }
    }

    /// The least time between two steps of a scan's progress being shown.
    nonisolated static let PROGRESS_EVERY_MS: Int64 = 150

    /// Scans when the app opens (Settings toggle, on by default). Quiet: no sheet.
    ///
    /// - Parameter fresh: the app came to the front, rather than a view being rebuilt.
    func autoScanOnLaunch(fresh: Bool) {
        if launchScanDone && !fresh { return }
        launchScanDone = true
        countNewMessages()
        guard onboardingDone, scanOnLaunch else { return }
        Verbose.shared.info(key: "log_scan_on_launch")
        Verbose.shared.flush()
        // Started as a pull would start it: its indicator over the page, no sheet.
        let already = isScanning
        startScan(showSheet: false)
        if !already && isScanning { launchScanRunning = true }
    }

    /// - Parameter full: read the whole range again instead of only what is new; for the
    ///   user asking in Settings. Launch and pull-to-refresh are incremental (unless older
    ///   history was put in since, which the engine notices itself).
    func startScan(showSheet: Bool = true, full: Bool = false) {
        // A repair is reading into its copy, and its comparison is with the store as it
        // stood: a scan now would change what it compares with.
        if repair != .idle { return }
        if isScanning {
            if showSheet { scanSheetVisible = true }
            return
        }
        guard let store else { return }
        scanState = .running(processed: 0, total: 0, phase: "scan_phase_reading", noun: "scan_noun_messages")
        isScanning = true
        // Set both ways, so an old request never brings the sheet up later.
        scanSheetVisible = showSheet
        let prefs = self.prefs
        let inbox = self.inbox
        // Below the screen's priority, so reading the inbox gives way to drawing instead of
        // competing with it (Android: a thread of its own at background priority).
        scanTask = Task.detached(priority: .utility) {
            // The engine asks for what came in at or after a moment, newest first.
            let engine = ScanEngine(prefs: prefs, store: store, appBuild: AppModel.build) { since in
                Array(Inbox.messages(inbox.entries()).filter { $0.atMillis >= since }.reversed())
            }
            // Often enough to move a bar, and no more: each step redraws what shows it.
            var shownAt: Int64 = 0
            var shownPhase = ""
            let summary = engine.run(full: full) { p in
                let now = Prefs.nowMillis()
                guard p.phase != shownPhase || p.processed >= p.total
                    || now - shownAt >= AppModel.PROGRESS_EVERY_MS else { return }
                shownAt = now
                shownPhase = p.phase
                Task { @MainActor in
                    guard self.isScanning else { return }
                    self.scanState = .running(processed: p.processed, total: p.total, phase: p.phase, noun: p.noun)
                }
            }
            await MainActor.run {
                prefs.lastScanAt = summary.at
                self.launchScanRunning = false
                self.isScanning = false
                self.scanState = .done(summary)
                self.countNewMessages()
                // The figures roll again, changed or not: a refresh should be seen to land.
                Rolls.shared.replay()
            }
        }
    }

    func closeScanSheet() {
        scanSheetVisible = false
        if !isScanning { scanState = .idle }
        if let line = afterScanSheet {
            afterScanSheet = nil
            notices.show(line)
        }
    }

    /// Says `line` now, or once the scan sheet has gone if it is up.
    func showAfterScanSheet(_ line: String) {
        if scanSheetVisible { afterScanSheet = line } else { notices.show(line) }
    }

    /// Messages in Riyal's inbox, from senders the scan reads, that came in after the last
    /// one it read, so Settings says "Up to date" only when there are none.
    private(set) var newMessages = 0

    func countNewMessages() {
        let after = prefs.scanHighWaterMillis
        // Nothing read yet is a first scan, which Settings already asks for.
        guard after > 0 else { newMessages = 0; return }
        let accounts = self.accounts
        let ignored = prefs.excludedSenders
        let added = prefs.senderAllowlist
        let inbox = self.inbox
        Task.detached(priority: .utility) {
            let count = inbox.entries()
                .filter { $0.atMillis > after && SenderLists.reads($0.sender, accounts, ignored, added) }
                .count
            await MainActor.run { self.newMessages = count }
        }
    }

    // MARK: - What the screens show

    /// The tab on screen, here so a screen can send the user to another (Home's See all).
    var tab: MainTab = .home

    /// A page Home is to open, for a tapped notification (Review, Needs a category). Home
    /// opens it and clears it.
    var homeOpens: Page? = nil

    /// Whether the Shortcut still hands messages over, for Home (iOS only).
    var captureHealth: CaptureHealth = .fine
    @ObservationIgnored var captureStamp: Date?
    @ObservationIgnored var captureTimes: [Int64] = []

    /// Which accounts and categories Home, Transactions and Analysis show. Empty is all.
    var filter = RecordFilter()

    func toggleFilterAccount(_ id: String) { filter = filter.togglingAccount(id) }
    func toggleFilterCategory(_ id: String) { filter = filter.togglingCategory(id) }
    func clearFilter() { filter = RecordFilter() }

    /// The period the app is showing, as the filter is its one choice of accounts and
    /// categories: dates chosen on Home are the dates Analysis and its Places read, and
    /// theirs Home's. Kept here so opening a category, or walking to another tab and back,
    /// never quietly returns it to this month.
    var slice = TimeSlice.thisMonth()

    /// Set while Analysis has yet to show what Home's Top spending card asked for:
    /// spending, and the overview from its top. The dates and the filter are already the
    /// ones Home showed.
    private(set) var analysisFromHome = false

    func showHomeSpendingInAnalysis() {
        analysisFromHome = true
    }

    func analysisFromHomeShown() { analysisFromHome = false }
}
