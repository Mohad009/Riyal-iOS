import Foundation

/// The first-run answer to "how much of my inbox should this read?".
///
/// `fromNow` is the one that changes the shape of the app rather than its size: the
/// history starts empty and fills in as the banks text, so accounts appear one at a
/// time, on the day their bank first says something.
public enum ScanHistory: String, CaseIterable, Sendable {
    case all, year, quarter, fromNow

    /// String keys, as Android's `R.string` names.
    public var label: String {
        switch self {
        case .all: "history_all"
        case .year: "history_year"
        case .quarter: "history_quarter"
        case .fromNow: "history_from_now"
        }
    }

    public var explanation: String { label + "_explained" }

    public var months: Int {
        switch self {
        case .all, .fromNow: 0
        case .year: 12
        case .quarter: 3
        }
    }
}

/// User-controlled settings. Everything the scanner does is driven from here:
/// which keywords gate a message, which senders are allowed, how far back to look.
///
/// Android keeps these in SharedPreferences "riyal_prefs"; here they are a
/// `UserDefaults` suite of the same name, with the same keys and defaults. Tests pass
/// a throwaway suite.
public final class Prefs: @unchecked Sendable {

    private let sp: UserDefaults

    public init(_ defaults: UserDefaults) { sp = defaults }

    public convenience init() { self.init(UserDefaults(suiteName: "riyal_prefs") ?? .standard) }

    private func bool(_ key: String, _ fallback: Bool) -> Bool {
        sp.object(forKey: key) == nil ? fallback : sp.bool(forKey: key)
    }

    private func int(_ key: String, _ fallback: Int) -> Int {
        sp.object(forKey: key) == nil ? fallback : sp.integer(forKey: key)
    }

    private func long(_ key: String, _ fallback: Int64) -> Int64 {
        (sp.object(forKey: key) as? NSNumber)?.int64Value ?? fallback
    }

    private func set(_ key: String) -> Set<String>? {
        (sp.array(forKey: key) as? [String]).map(Set.init)
    }

    private func put(_ key: String, _ v: Set<String>) { sp.set(v.sorted(), forKey: key) }

    public var onboardingDone: Bool {
        get { bool("onboarding_done", false) }
        set { sp.set(newValue, forKey: "onboarding_done") }
    }

    /// 0 means "everything in the inbox", the default.
    public var scanRangeMonths: Int {
        get { int("scan_range_months", 0) }
        set { sp.set(newValue, forKey: "scan_range_months") }
    }

    /// A fixed floor on what any scan reads; 0 means no floor. Written by "start fresh".
    public var scanSinceMillis: Int64 {
        get { long("scan_since_millis", 0) }
        set { sp.set(NSNumber(value: newValue), forKey: "scan_since_millis") }
    }

    /// Applies a first-run history choice to the two settings that carry it.
    public func applyScanHistory(_ choice: ScanHistory, nowMillis: Int64 = Prefs.nowMillis()) {
        scanRangeMonths = choice.months
        scanSinceMillis = choice == .fromNow ? nowMillis : 0
    }

    public var defaultCurrency: String {
        get { sp.string(forKey: "default_currency") ?? "OMR" }
        set { sp.set(newValue, forKey: "default_currency") }
    }

    /// Exchange rates the user corrected, as "CODE=rials per unit" lines.
    public var fxRates: Set<String> {
        get { set("fx_rates") ?? [] }
        set { put("fx_rates", newValue) }
    }

    public var bankSendersOnly: Bool {
        get { bool("bank_senders_only", true) }
        set { sp.set(newValue, forKey: "bank_senders_only") }
    }

    public var scanOnLaunch: Bool {
        get { bool("scan_on_launch", true) }
        set { sp.set(newValue, forKey: "scan_on_launch") }
    }

    public var smartRules: Bool {
        get { bool("smart_rules", true) }
        set { sp.set(newValue, forKey: "smart_rules") }
    }

    public var budgetsEnabled: Bool {
        get { bool("budgets_enabled", false) }
        set { sp.set(newValue, forKey: "budgets_enabled") }
    }

    public var goalsEnabled: Bool {
        get { bool("goals_enabled", false) }
        set { sp.set(newValue, forKey: "goals_enabled") }
    }

    public var accountsConfirmed: Bool {
        get { bool("accounts_confirmed", false) }
        set { sp.set(newValue, forKey: "accounts_confirmed") }
    }

    public var autoConfirmTransfers: Bool {
        get { bool("auto_confirm_transfers", true) }
        set { sp.set(newValue, forKey: "auto_confirm_transfers") }
    }

    public var swipeTourSeen: Bool {
        get { bool("swipe_tour_seen", false) }
        set { sp.set(newValue, forKey: "swipe_tour_seen") }
    }

    public var listsTourSeen: Bool {
        get { bool("lists_tour_seen", false) }
        set { sp.set(newValue, forKey: "lists_tour_seen") }
    }

    public var backupIncludeMessages: Bool {
        get { bool("backup_include_messages", true) }
        set { sp.set(newValue, forKey: "backup_include_messages") }
    }

    public var senderFilterEnabled: Bool {
        get { bool("sender_filter_enabled", false) }
        set { sp.set(newValue, forKey: "sender_filter_enabled") }
    }

    public var senderAllowlist: Set<String> {
        get { set("sender_allowlist") ?? [] }
        set { put("sender_allowlist", newValue) }
    }

    public var allowlistCleaned: Bool {
        get { bool("allowlist_cleaned", false) }
        set { sp.set(newValue, forKey: "allowlist_cleaned") }
    }

    /// Senders the user said are not their bank. Never read.
    public var excludedSenders: Set<String> {
        get { set("excluded_senders") ?? [] }
        set { put("excluded_senders", newValue) }
    }

    public var setupDone: Bool {
        get { bool("setup_done", false) }
        set { sp.set(newValue, forKey: "setup_done") }
    }

    public var teachRight: Int {
        get { int("teach_right", 0) }
        set { sp.set(newValue, forKey: "teach_right") }
    }

    public var teachWrong: Int {
        get { int("teach_wrong", 0) }
        set { sp.set(newValue, forKey: "teach_wrong") }
    }

    /// In the order they were saved. Order only decides which of two words found at the
    /// same place is named in the trace; the defaults keep Kotlin's `setOf` order.
    public var expenseKeywords: [String] {
        get { sp.array(forKey: "kw_expense") as? [String] ?? Prefs.DEFAULT_EXPENSE_KEYWORDS }
        set { sp.set(newValue.kDistinctBy { $0 }, forKey: "kw_expense") }
    }

    public var incomeKeywords: [String] {
        get { sp.array(forKey: "kw_income") as? [String] ?? Prefs.DEFAULT_INCOME_KEYWORDS }
        set { sp.set(newValue.kDistinctBy { $0 }, forKey: "kw_income") }
    }

    /// The date of the newest message the last successful scan read (see `SCAN_OVERLAP_MILLIS`).
    public var scanHighWaterMillis: Int64 {
        get { long("scan_high_water", 0) }
        set { sp.set(NSNumber(value: newValue), forKey: "scan_high_water") }
    }

    /// What the last scan was reading with; when it changes, everything is read again.
    public var scanFingerprint: String {
        get { sp.string(forKey: "scan_fingerprint") ?? "" }
        set { sp.set(newValue, forKey: "scan_fingerprint") }
    }

    /// iOS only: when older messages were last put into the inbox (a backup, a paste, an
    /// export), or 0. A scan that only reads what is new would never reach them, so the
    /// next scan reads everything; a scan that started after this time clears it.
    public var scanHistoryAddedAt: Int64 {
        get { long("scan_history_added_at", 0) }
        set { sp.set(NSNumber(value: newValue), forKey: "scan_history_added_at") }
    }

    /// iOS only: say in a notification what each message the Shortcut hands over was read
    /// as (M11). On until the user turns it off; iOS's own permission still decides.
    public var captureNotices: Bool {
        get { bool("capture_notices", true) }
        set { sp.set(newValue, forKey: "capture_notices") }
    }

    /// iOS only: when the user said they made the Shortcut that hands messages over, or 0.
    /// iOS tells no app whether one exists, so their word is all there is until a message
    /// comes (`CaptureHealth`).
    public var captureMadeAt: Int64 {
        get { long("capture_made_at", 0) }
        set { sp.set(NSNumber(value: newValue), forKey: "capture_made_at") }
    }

    /// iOS only: when the Shortcut last ran Riyal's action with no text in it, or 0.
    public var captureEmptyAt: Int64 {
        get { long("capture_empty_at", 0) }
        set { sp.set(NSNumber(value: newValue), forKey: "capture_empty_at") }
    }

    public var lastScanAt: Int64 {
        get { long("last_scan_at", 0) }
        set { sp.set(NSNumber(value: newValue), forKey: "last_scan_at") }
    }

    public func resetKeywords() {
        sp.removeObject(forKey: "kw_expense")
        sp.removeObject(forKey: "kw_income")
    }

    /// Every setting back to its default, having been welcomed included. Whether a
    /// backup carries messages survives, as on Android.
    public func wipe() {
        let backupMessages = backupIncludeMessages
        for key in sp.dictionaryRepresentation().keys where Prefs.KEYS.contains(key) {
            sp.removeObject(forKey: key)
        }
        backupIncludeMessages = backupMessages
    }

    public static func nowMillis() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)) }

    // Android's update-check settings (last_update_check_at, last_release_*, skipped
    // updates, beta channel) are not ported: iOS updates come from the store or TestFlight.

    static let KEYS: Set<String> = [
        "onboarding_done", "scan_range_months", "scan_since_millis", "default_currency", "fx_rates",
        "bank_senders_only", "scan_on_launch", "smart_rules", "budgets_enabled", "goals_enabled",
        "accounts_confirmed", "auto_confirm_transfers", "swipe_tour_seen", "lists_tour_seen",
        "backup_include_messages", "sender_filter_enabled", "sender_allowlist", "allowlist_cleaned",
        "excluded_senders", "setup_done", "teach_right", "teach_wrong", "kw_expense", "kw_income",
        "scan_high_water", "scan_fingerprint", "last_scan_at", "scan_history_added_at", "capture_notices",
        "capture_made_at", "capture_empty_at",
    ]

    /// How far before the high-water mark a scan starts reading: twice the widest window
    /// the transfer matcher looks across, so both legs of a pair are re-read together.
    public static let SCAN_OVERLAP_MILLIS: Int64 = 48 * 60 * 60_000

    /// The gate: nothing is processed unless it contains one of these.
    public static let DEFAULT_EXPENSE_KEYWORDS: [String] = [
        "withdraw", "withdrawal", "withdrawn",
        "debited", "purchase", "paid", "payment",
        // "your card was charged OMR 2.000 for annual fees". The phrase, not the
        // verb: "charged" alone sits inside "recharged", which is money going in.
        "was charged",
        "سحب", "خصم", "شراء", "دفع",
    ]

    public static let DEFAULT_INCOME_KEYWORDS: [String] = [
        "deposit", "deposited",
        "credited", "received", "refund", "salary",
        // "لقد استلمت OMR 2.000 من فلان" - money arriving.
        "إيداع", "ايداع", "راتب", "استلمت",
        // A top-up. With "مبلغ" after it, because "إضافة" alone is also "in addition".
        "إضافة مبلغ", "اضافة مبلغ",
    ]
}
