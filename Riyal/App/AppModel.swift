import Foundation
import Observation
import RiyalEngine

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

    let prefs: Prefs
    let inbox: InboxStore
    @ObservationIgnored private let storeFile: URL
    @ObservationIgnored private(set) var store: Store?

    /// Once the store has been read from disk. The launch splash stays until then.
    private(set) var storeReady = false
    @ObservationIgnored private var loading = false

    init(prefs: Prefs = Prefs(), inbox: InboxStore = .shared,
         storeFile: URL = URL.applicationSupportDirectory.appending(path: "riyal_store.json")) {
        self.prefs = prefs
        self.inbox = inbox
        self.storeFile = storeFile
        accountsConfirmed = prefs.accountsConfirmed
        onboardingDone = prefs.onboardingDone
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
    private(set) var archivedIds: Set<String> = []
    /// Records left under Other for now. They come back on the next scan.
    private(set) var deferredIds: Set<String> = []
    private(set) var lastSummary: ScanSummary?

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
        archivedIds = store.archivedIds
        deferredIds = store.deferredIds
        lastSummary = store.lastSummary
        categoryUse = Stats.categoryUse(txns)
        needsCategoryCount = Stats.unfiled(txns, archived: archivedIds, deferred: deferredIds).count
        // An account deleted while it was chosen would leave every screen empty, with
        // nothing to say why.
        let kept = filter.keepingAccounts(Set(accounts.map(\.id)))
        if kept != filter { filter = kept }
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

    private(set) var scanState: ScanState = .idle
    var scanSheetVisible = false

    /// The Add button is on every tab, so its request lives here.
    var manualAddVisible = false

    /// Notices, shown over whichever tab is open.
    let notices = Notices()

    var isScanning: Bool { if case .running = scanState { true } else { false } }

    @ObservationIgnored private var launchScanDone = false

    /// Scans when the app opens (Settings toggle, on by default). Quiet: no sheet.
    ///
    /// - Parameter fresh: the app came to the front, rather than a view being rebuilt.
    func autoScanOnLaunch(fresh: Bool) {
        if launchScanDone && !fresh { return }
        launchScanDone = true
        countNewMessages()
        guard prefs.onboardingDone, prefs.scanOnLaunch else { return }
        Verbose.shared.info(key: "log_scan_on_launch")
        Verbose.shared.flush()
        startScan(showSheet: false)
    }

    /// - Parameter full: read the whole range again instead of only what is new; for the
    ///   user asking in Settings. Launch and pull-to-refresh are incremental (unless older
    ///   history was put in since, which the engine notices itself).
    func startScan(showSheet: Bool = true, full: Bool = false) {
        if isScanning {
            if showSheet { scanSheetVisible = true }
            return
        }
        guard let store else { return }
        scanState = .running(processed: 0, total: 0, phase: "scan_phase_reading", noun: "scan_noun_messages")
        // Set both ways, so an old request never brings the sheet up later.
        scanSheetVisible = showSheet
        let prefs = self.prefs
        let inbox = self.inbox
        Task.detached(priority: .userInitiated) {
            // The engine asks for what came in at or after a moment, newest first.
            let engine = ScanEngine(prefs: prefs, store: store) { since in
                Array(Inbox.messages(inbox.entries()).filter { $0.atMillis >= since }.reversed())
            }
            let summary = engine.run(full: full) { p in
                Task { @MainActor in
                    guard self.isScanning else { return }
                    self.scanState = .running(processed: p.processed, total: p.total, phase: p.phase, noun: p.noun)
                }
            }
            await MainActor.run {
                prefs.lastScanAt = summary.at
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

    /// Which accounts and categories Home, Transactions and Analysis show. Empty is all.
    var filter = RecordFilter()

    func toggleFilterAccount(_ id: String) { filter = filter.togglingAccount(id) }
    func toggleFilterCategory(_ id: String) { filter = filter.togglingCategory(id) }
    func clearFilter() { filter = RecordFilter() }

    /// The period Home shows. Kept here so walking to another tab and back never returns
    /// it to this month while the user was reading an earlier one. Separate from
    /// Analysis's on purpose: two questions asked at once.
    var homeSlice = TimeSlice.thisMonth()

    /// The period Analysis reads, kept here so opening a category and coming back finds
    /// the same one.
    var analysisSlice = TimeSlice.thisMonth()

    /// Set while Analysis has yet to show what Home's Top spending card asked for.
    private(set) var analysisFromHome = false

    func showHomeSpendingInAnalysis() {
        analysisSlice = homeSlice
        analysisFromHome = true
    }

    func analysisFromHomeShown() { analysisFromHome = false }
}
