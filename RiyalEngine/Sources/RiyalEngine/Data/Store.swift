import Foundation

/// On-device persistence: one JSON file, written atomically, in Android's format (same
/// keys, same optional fields, `SCHEMA_VERSION` 2), so a backup moves between the two.
/// Scanned records are rebuilt from the inbox on every scan; what must survive a rescan is
/// the user's word - category overrides, account assignments, transfer decisions, rules,
/// manual entries and answered Review items - and it does.
///
/// Transfers are derived, never baked in: the file stores the raw two-legged scan output
/// plus a yes/no per proposal, and `txns` is recomputed from both.
///
/// Android's store loads on a coroutine and exposes flows; this one loads in `init` and is
/// read through properties under a lock, with `onChange` called after every change for
/// the app model to re-read.
public final class Store: @unchecked Sendable {

    /// Bumped for accounts + transfer types + dated budgets; older files are discarded.
    public static let SCHEMA_VERSION = 2
    /// The most removed records kept to be brought back; the oldest go first.
    static let BIN_SIZE = 500
    /// The placeholder nickname discovery used to write, e.g. "Account ···0019".
    private static let LEGACY_AUTO_NAME = JRegex("^Account [·.]{0,3}\\d{2,6}$")

    private let lock = NSLock()
    private let file: URL
    private let log: VerboseLog
    private let now: @Sendable () -> Int64

    /// Called after every change, outside the lock.
    public var onChange: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onChange }
        set { lock.lock(); _onChange = newValue; lock.unlock() }
    }
    private var _onChange: (@Sendable () -> Void)?

    /// Whether a freshly matched pair counts as a transfer straight away. A pair the user
    /// answered by hand is never touched by it, in either direction.
    private var autoConfirm: Bool

    /// What the scan produced plus manual entries, before transfer pairs are collapsed.
    private var rawTxns: [Txn] = []
    private var _txns: [Txn] = []
    private var _reviews: [ReviewItem] = []
    private var _rules: [UserRule] = []
    /// Counterparties the user marked "ask me every time": no rule may exist for them.
    private var _askEachTime: Set<String> = []
    private var _placeGroups: [PlaceGroup] = []
    private var _senders: Set<String> = []
    /// Message kinds the user dismissed; similar future messages are auto-dismissed.
    private var _muted: [MutedTemplate] = []
    /// Message kinds the user recorded from Review; similar ones always reach Review.
    private var _needed: Set<String> = []
    private var _categories: [Category] = []
    private var _accounts: [Account] = []
    private var _budgets: [BudgetPlan] = []
    private var _goals: [Goal] = []
    /// iOS only (M13): charges the user follows, and the shops (keys) they said are not one.
    private var _subscriptions: [Subscription] = []
    private var _notSubscriptions: Set<String> = []
    private var _transfers: [TransferProposal] = []
    private var _lastSummary: ScanSummary?
    /// What the user taught about kinds of message, keyed by `Skeleton`.
    private var _labels: [String: TemplateLabel] = [:]
    private var _templates: [TemplateStat] = []
    private var _fields: [String: TemplateFields] = [:]
    private var _senderEvidence: [SenderEvidence] = []
    /// txnId → categoryId chosen by the user; reapplied after every rescan.
    private var overrides: [String: String] = [:]
    /// txnId → accountId chosen by the user.
    private var accountOverrides: [String: String] = [:]
    /// proposalId → accepted | rejected | pending.
    private var transferDecisions: [String: String] = [:]
    /// txnId → the two ends of a transfer the user declared by hand.
    private var manualTransfers: [String: (String?, String?)] = [:]
    /// Txn ids the user removed as "not a real transaction"; dropped on every rescan.
    private var ignored: Set<String> = []
    /// Txn ids the user archived: kept, and counted in nothing.
    private var archived: Set<String> = []
    private var _bin: [BinRecord] = []
    private var _binAccounts: [BinAccount] = []
    private var _reversals: [Reversal] = []
    private var _reversed: [String: Reversal] = [:]
    /// Txn ids left under Other for now; cleared by the next scan.
    private var deferred: Set<String> = []
    /// How many times the file has been written: a repair checks nothing changed under it.
    private var _writes: Int64 = 0

    /// Opens the store at `file`, reading it if it is there.
    public init(file: URL, autoConfirmTransfers: Bool = true, log: VerboseLog = Verbose.shared,
                now: @escaping @Sendable () -> Int64 = { Prefs.nowMillis() }) {
        self.file = file
        self.log = log
        self.now = now
        self.autoConfirm = autoConfirmTransfers
        lock.lock()
        loadLocked()
        lock.unlock()
    }

    // MARK: - Reading

    private func read<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// Changes state under the lock, then tells `onChange`.
    @discardableResult
    private func mutate<T>(_ body: () -> T) -> T {
        lock.lock()
        let result = body()
        let callback = _onChange
        lock.unlock()
        callback?()
        return result
    }

    public var txns: [Txn] { read { _txns } }
    public var reviews: [ReviewItem] { read { _reviews } }
    public var rules: [UserRule] { read { _rules } }
    public var askEachTime: Set<String> { read { _askEachTime } }
    public var placeGroups: [PlaceGroup] { read { _placeGroups } }
    public var senders: Set<String> { read { _senders } }
    public var muted: [MutedTemplate] { read { _muted } }
    public var needed: Set<String> { read { _needed } }
    public var categories: [Category] { read { _categories } }
    public var accounts: [Account] { read { _accounts } }
    public var budgets: [BudgetPlan] { read { _budgets } }
    public var goals: [Goal] { read { _goals } }
    public var subscriptions: [Subscription] { read { _subscriptions } }
    public var notSubscriptions: Set<String> { read { _notSubscriptions } }
    public var transfers: [TransferProposal] { read { _transfers } }
    public var lastSummary: ScanSummary? { read { _lastSummary } }
    public var labels: [String: TemplateLabel] { read { _labels } }
    public var templates: [TemplateStat] { read { _templates } }
    public var fields: [String: TemplateFields] { read { _fields } }
    public var senderEvidence: [SenderEvidence] { read { _senderEvidence } }
    public var archivedIds: Set<String> { read { archived } }
    public var deferredIds: Set<String> { read { deferred } }
    public var bin: [BinRecord] { read { _bin } }
    public var binAccounts: [BinAccount] { read { _binAccounts } }
    /// Payment id to the reversal that took it back; a return written as money in of its own
    /// is named by its `recordId`.
    public var reversed: [String: Reversal] { read { _reversed } }

    /// The records that count: all of them but the archived and the reversed. Every figure
    /// reads this; `txns` is for the archive's own list, a scan, the export and a backup.
    public var countedTxns: [Txn] { read { countedLocked() } }
    /// How many times the file has been written (or wiped) since this store was opened.
    public var writes: Int64 { read { _writes } }

    private func countedLocked() -> [Txn] {
        Stats.counted(_txns, _reversed.isEmpty ? archived
            : archived.union(_reversed.keys).union(_reversed.values.compactMap(\.recordId)))
    }

    /// Live balance per account id, the one place every screen reads a balance from.
    public var balances: [String: Int64] {
        read {
            let counted = countedLocked()
            return Dictionary(_accounts.map { ($0.id, AccountDiscovery.balanceOf($0, counted)) }, uniquingKeysWith: { a, _ in a })
        }
    }

    // MARK: - Scanning

    /// Takes the result of one pass over the inbox. `examinedIds` names the messages this
    /// pass read: anything it read is replaced by what it found, anything it never looked
    /// at is left as it was. Nil means the pass read the whole range.
    public func applyScan(_ scanned: [Txn], proposals: [TransferProposal], newReviews: [ReviewItem],
                          seenSenders: Set<String>, summary: ScanSummary, examinedIds: Set<String>? = nil,
                          templates: [TemplateStat] = [], senderEvidence: [SenderEvidence]? = nil,
                          learnedFields: [String: TemplateFields] = [:], reversals: [Reversal] = []) {
        mutate {
            // A message answered by hand can become readable later. The parsed record wins,
            // because it knows the merchant and the account; it inherits the user's category.
            var superseded: [(String, Txn)] = []
            for m in rawTxns where m.manual {
                if let parsed = scanned.first(where: { $0.id == m.id || "man-" + $0.id == m.id }) {
                    superseded.removeAll { $0.0 == parsed.id }
                    superseded.append((parsed.id, m))
                }
            }
            for (parsedId, manual) in superseded {
                if overrides[parsedId] == nil { overrides[parsedId] = manual.categoryId }
                log.info(key: "log_store_manual_kept", Money.format(manual.amountMinor, manual.currency),
                         Categories.byId(manual.categoryId).name)
            }
            let withOverrides = scanned.filter { !ignored.contains($0.id) }.map(applyUserEdits)
            let before = rawTxns
            let beforeReviews = _reviews
            let beforeTransfers = _transfers
            let beforeSenders = _senders
            let manuals = rawTxns.filter { m in m.manual && !superseded.contains { $0.1.id == m.id } }
            rawTxns = ScanMerge.records(previous: rawTxns, scanned: withOverrides, examinedIds: examinedIds, manuals: manuals)
                .kSortedBy { -$0.atMillis }

            // A proposal the user already answered keeps that answer; a pair with a leg in
            // this pass was re-decided by it.
            let keptProposals = ScanMerge.keepUnexamined(_transfers, examinedIds) { p in
                examinedIds?.contains(p.outTxnId) == true ? p.outTxnId : p.inTxnId
            }
            _transfers = (proposals + keptProposals).kDistinctBy(\.id).map { p in
                transferDecisions[p.id].map { with(p, state: $0) } ?? p
            }.kSortedBy { -$0.atMillis }
            applyAutoConfirmLocked()
            recomputeTxnsLocked()

            let previous = Dictionary(_reviews.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let keptReviews = ScanMerge.keepUnexamined(_reviews, examinedIds) { $0.id }
            // Two byte-identical messages hash to one id; a list keyed by id must not hold it twice.
            _reviews = (newReviews + keptReviews).kDistinctBy(\.id).map { r in
                var r = r
                if let old = previous[r.id], old.state != ReviewItem.STATE_PENDING { r.state = old.state }
                return r
            }.kSortedBy { -$0.atMillis }

            _senders.formUnion(seenSenders)
            _lastSummary = summary
            let beforeTemplates = _templates
            // A full pass knows every template there is; a short one only the ones it met.
            if examinedIds == nil {
                _templates = templates
            } else {
                let fresh = Dictionary(templates.map { ($0.key, $0) }, uniquingKeysWith: { _, b in b })
                let kept = _templates.map { old in fresh[old.key].map { TemplateInference.merge(old, $0) } ?? old }
                let keptKeys = Set(kept.map(\.key))
                _templates = kept + templates.filter { !keptKeys.contains($0.key) }
            }
            // Only a sender coming to look like money, or no longer, is worth a write.
            func offered() -> Set<String> { Set(_senderEvidence.filter(\.looksLikeMoney).map { $0.sender.lowercased() }) }
            let offeredBefore = offered()
            if let senderEvidence { _senderEvidence = senderEvidence }
            let offeredChanged = offered() != offeredBefore
            // Reversals the pass read replace their earlier selves; the rest are kept.
            let beforeReversals = _reversals
            _reversals = (reversals + ScanMerge.keepUnexamined(_reversals, examinedIds) { $0.id }).kDistinctBy(\.id)
            if _reversals != beforeReversals { recomputeTxnsLocked() }
            // What the balances placed, over what they placed before, never over what the user showed.
            let beforeFields = _fields
            for (key, f) in learnedFields where _fields[key]?.taught != true { _fields[key] = f }
            // "You'll be asked about these again next time" was the deal. This is next time.
            if !deferred.isEmpty {
                log.info(key: "log_store_deferred_back", log.count("count_records", deferred.count))
                deferred.removeAll()
            }
            // Writing the whole file to say nothing arrived cost more than the scan.
            let changed = rawTxns != before || _reviews != beforeReviews || _transfers != beforeTransfers ||
                _senders != beforeSenders || _templates != beforeTemplates || _fields != beforeFields ||
                _reversals != beforeReversals || offeredChanged
            if changed { persistLocked() } else { log.info(key: "log_store_nothing_changed") }
        }
    }

    private func with(_ p: TransferProposal, state: String) -> TransferProposal {
        var p = p
        p.state = state
        return p
    }

    private func applyUserEdits(_ t: Txn) -> Txn {
        var out = t
        if let c = overrides[t.id] { out.categoryId = c; out.categorySource = "user" }
        if let acc = accountOverrides[t.id] {
            if out.type == .INCOME { out.toAccountId = acc } else { out.fromAccountId = acc }
        }
        return out
    }

    /// Applies a hand-declared transfer mark to one record.
    private func asMarkedTransfer(_ t: Txn, _ ends: (String?, String?)) -> Txn {
        var out = t
        out.type = .TRANSFER
        out.fromAccountId = ends.0
        out.toAccountId = ends.1
        out.categoryId = Categories.TRANSFER_ID
        out.categorySource = "user"
        // One leg: marks it as made from a real record, so the UI can split it back apart.
        out.legIds = [t.id]
        return out
    }

    /// Rebuilds `txns` from the raw scan output by collapsing every accepted transfer pair.
    private func recomputeTxnsLocked() {
        let accepted = _transfers.filter { $0.state == TransferProposal.STATE_ACCEPTED }
        let byId = Dictionary(rawTxns.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        var consumed = Set<String>()
        var merged: [Txn] = []
        for p in accepted {
            guard let out = byId[p.outTxnId], let income = byId[p.inTxnId] else { continue }
            if consumed.contains(out.id) || consumed.contains(income.id) { continue }
            consumed.insert(out.id)
            consumed.insert(income.id)
            merged.append(TransferMatcher.merge(p, out, income))
        }
        _txns = (rawTxns.filter { !consumed.contains($0.id) }
            .map { t in manualTransfers[t.id].map { asMarkedTransfer(t, $0) } ?? t } + merged)
            .kSortedBy { -$0.atMillis }
        // After the merges: a payment that became half of a transfer is not one to take back.
        // Taken back by a message of its own first, then by money written as coming back.
        let byMessage = Reversals.pair(_txns, _reversals)
        _reversed = byMessage.merging(Reversals.returned(_txns, Set(byMessage.keys))) { _, new in new }
    }

    // MARK: - Learning

    /// The user showed where messages of `key`'s kind keep their facts.
    public func setFields(_ key: String, _ fields: TemplateFields) {
        mutate {
            _fields[key] = fields
            persistLocked()
        }
    }

    /// What the user showed about a kind of message, taken back.
    public func clearFields(_ key: String) {
        mutate {
            guard _fields.removeValue(forKey: key) != nil else { return }
            persistLocked()
        }
    }

    /// Teaches what a kind of message means, and with `accountId` which account its money moved in.
    public func setLabel(_ key: String, _ kind: MessageKind, accountId: String? = nil) {
        mutate {
            _labels[key] = TemplateLabel(kind, now(), accountId: accountId)
            persistLocked()
        }
    }

    public func clearLabel(_ key: String) {
        mutate {
            guard _labels.removeValue(forKey: key) != nil else { return }
            persistLocked()
        }
    }

    // MARK: - Transfers

    /// Confirms a pair really was one movement between the user's own accounts.
    public func acceptTransfer(_ proposal: TransferProposal) { decide(proposal.id, TransferProposal.STATE_ACCEPTED) }

    /// Keeps both legs as a real expense and a real income, and stops asking.
    public func rejectTransfer(_ proposal: TransferProposal) { decide(proposal.id, TransferProposal.STATE_REJECTED) }

    /// Undoes an earlier answer, putting the pair back in the queue. Pending is recorded as
    /// a decision of its own, so auto-confirm does not quietly answer for the user.
    public func reopenTransfer(_ proposalId: String) { decide(proposalId, TransferProposal.STATE_PENDING) }

    private func decide(_ id: String, _ state: String) {
        mutate {
            transferDecisions[id] = state
            setTransferStateLocked(id, state)
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Undoes a transfer from a record, whichever way it became one: a confirmed pair goes
    /// back to two records, a hand-declared one to what the scanner originally read.
    public func splitTransfer(_ txn: Txn) {
        mutate {
            if txn.legIds.count == 2 {
                let id = TransferProposal.idFor(txn.legIds[0], txn.legIds[1])
                transferDecisions[id] = TransferProposal.STATE_REJECTED
                setTransferStateLocked(id, TransferProposal.STATE_REJECTED)
            }
            for leg in txn.legIds { manualTransfers.removeValue(forKey: leg) }
            manualTransfers.removeValue(forKey: txn.id)
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Records a transfer the user declared by hand, e.g. when only one bank texted.
    public func markAsTransfer(_ txn: Txn, from fromAccountId: String?, to toAccountId: String?) {
        mutate {
            manualTransfers[txn.id] = (fromAccountId, toAccountId)
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Turns auto-confirm on or off. Only pairs the user never answered move.
    public func setAutoConfirmTransfers(_ enabled: Bool) {
        mutate {
            guard autoConfirm != enabled else { return }
            autoConfirm = enabled
            applyAutoConfirmLocked()
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Applies the auto-confirm setting to every proposal the user has not answered.
    private func applyAutoConfirmLocked() {
        var changed = 0
        _transfers = _transfers.map { p in
            if transferDecisions[p.id] != nil { return p }
            if autoConfirm && p.state == TransferProposal.STATE_PENDING {
                changed += 1
                return with(p, state: TransferProposal.STATE_ACCEPTED)
            }
            if !autoConfirm && p.state == TransferProposal.STATE_ACCEPTED {
                changed += 1
                return with(p, state: TransferProposal.STATE_PENDING)
            }
            return p
        }
        if changed > 0 {
            if autoConfirm {
                log.info(key: "log_store_auto_confirmed", log.count("count_matching_pairs", changed))
            } else {
                log.info(key: "log_store_auto_unconfirmed", log.count("count_confirmed_transfers", changed))
            }
        }
    }

    private func setTransferStateLocked(_ proposalId: String, _ state: String) {
        _transfers = _transfers.map { $0.id == proposalId ? with($0, state: state) : $0 }
    }

    // MARK: - Accounts

    /// Replaces the account list wholesale (first-run confirmation). Ids are made unique.
    public func replaceAccounts(_ list: [Account]) {
        mutate {
            _accounts = list.kDistinctBy(\.id)
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    private static func shortId() -> String { UUID().uuidString.lowercased().kTake(8) }

    @discardableResult
    public func addAccount(_ account: Account) -> String {
        mutate {
            let taken = Set(_accounts.map(\.id))
            var id = account.id.kIsBlank ? Account.ID_PREFIX + Store.shortId() : account.id
            while taken.contains(id) { id = Account.ID_PREFIX + Store.shortId() }
            var added = account
            added.id = id
            _accounts.append(added)
            persistLocked()
            return id
        }
    }

    public func updateAccount(_ account: Account) {
        mutate {
            _accounts = _accounts.map { $0.id == account.id ? account : $0 }
            persistLocked()
        }
    }

    /// Deletes an account. Records that pointed at it are detached rather than removed: the
    /// money still moved. The account is kept to be brought back, with those links.
    public func deleteAccount(_ id: String) {
        mutate {
            if let gone = _accounts.first(where: { $0.id == id }) {
                let links: [BinAccount.Link] = rawTxns.compactMap { t in
                    if t.fromAccountId == id { return BinAccount.Link(t.id, true) }
                    if t.toAccountId == id { return BinAccount.Link(t.id, false) }
                    return nil
                }
                _binAccounts = [BinAccount(account: gone, atMillis: now(), links: links)] +
                    _binAccounts.filter { $0.account.id != id }
            }
            _accounts.removeAll { $0.id == id }
            rawTxns = rawTxns.map { t in
                var t = t
                if t.fromAccountId == id { t.fromAccountId = nil } else if t.toAccountId == id { t.toAccountId = nil }
                return t
            }
            accountOverrides = accountOverrides.filter { $0.value != id }
            // A kind of message taught to go to it goes nowhere in particular again.
            _labels = _labels.mapValues { l in
                var l = l
                if l.accountId == id { l.accountId = nil }
                return l
            }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Folds one account into another: they were the same account all along. Its records
    /// move across, and its digits stay with the survivor as an alias.
    public func mergeAccount(_ fromId: String, into intoId: String) {
        mutate {
            if mergeAccountLocked(fromId, intoId) {
                recomputeTxnsLocked()
                persistLocked()
            }
        }
    }

    /// `mergeAccount` under the lock, leaving the recompute and the write to the caller.
    private func mergeAccountLocked(_ fromId: String, _ intoId: String) -> Bool {
        guard fromId != intoId,
              let from = _accounts.first(where: { $0.id == fromId }),
              let into = _accounts.first(where: { $0.id == intoId }) else { return false }
        var digits = from.aliases.union(from.last4.map { [$0] } ?? [])
        if let l = into.last4 { digits.remove(l) }
        // The balance starts from whichever of the two was quoted last; that figure already
        // counts everything before it.
        let opening = [into, from].filter { !$0.needsBalance }.kMaxBy(\.openingAtMillis) ?? into
        var merged = into
        merged.aliases = into.aliases.union(digits)
        merged.senderIds = into.senderIds.union(from.senderIds)
        merged.openingBalanceMinor = opening.openingBalanceMinor
        merged.openingAtMillis = opening.openingAtMillis
        merged.needsBalance = opening.needsBalance
        _accounts = _accounts.compactMap { a in a.id == fromId ? nil : a.id == intoId ? merged : a }
        rawTxns = rawTxns.map { t in
            var t = t
            if t.fromAccountId == fromId { t.fromAccountId = intoId }
            if t.toAccountId == fromId { t.toAccountId = intoId }
            return t
        }
        for (k, v) in accountOverrides where v == fromId { accountOverrides[k] = intoId }
        _labels = _labels.mapValues { l in
            var l = l
            if l.accountId == fromId { l.accountId = intoId }
            return l
        }
        return true
    }

    /// `last4` becomes the account's number; the number it had becomes an alias.
    public func renumberAccount(_ id: String, _ last4: String) {
        mutate {
            _accounts = _accounts.map { a in
                guard a.id == id, a.last4 != last4 else { return a }
                var a = a
                var aliases = a.aliases
                aliases.remove(last4)
                if let old = a.last4 { aliases.insert(old) }
                a.aliases = aliases
                a.last4 = last4
                return a
            }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Routes one record to an account by hand, and remembers it across rescans.
    public func setTxnAccount(_ txnId: String, _ accountId: String) {
        mutate {
            accountOverrides[txnId] = accountId
            rawTxns = rawTxns.map { $0.id == txnId ? applyUserEdits($0) : $0 }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    // MARK: - Budgets and goals

    @discardableResult
    public func addBudget(_ plan: BudgetPlan) -> String {
        mutate {
            var plan = plan
            if plan.id.kIsBlank { plan.id = BudgetPlan.ID_PREFIX + Store.shortId() }
            _budgets = (_budgets + [plan]).kSortedBy { -$0.startMillis }
            persistLocked()
            return plan.id
        }
    }

    public func updateBudget(_ plan: BudgetPlan) {
        mutate {
            _budgets = _budgets.map { $0.id == plan.id ? plan : $0 }.kSortedBy { -$0.startMillis }
            persistLocked()
        }
    }

    public func deleteBudget(_ id: String) {
        mutate {
            _budgets.removeAll { $0.id == id }
            persistLocked()
        }
    }

    /// Saves `goal` in place of the one with its id, or after the others when it is new.
    public func saveGoal(_ goal: Goal) {
        mutate {
            if _goals.contains(where: { $0.id == goal.id }) {
                _goals = _goals.map { $0.id == goal.id ? goal : $0 }
            } else {
                _goals.append(goal)
            }
            persistLocked()
        }
    }

    public func deleteGoal(_ id: String) {
        mutate {
            _goals.removeAll { $0.id == id }
            persistLocked()
        }
    }

    // MARK: - Subscriptions (iOS only)

    /// Saves `sub` in place of the one with its id, or after the others when it is new. A
    /// shop it follows is no longer one the user said is not a subscription.
    public func saveSubscription(_ sub: Subscription) {
        mutate {
            if _subscriptions.contains(where: { $0.id == sub.id }) {
                _subscriptions = _subscriptions.map { $0.id == sub.id ? sub : $0 }
            } else {
                _subscriptions.append(sub)
            }
            if let merchant = sub.merchant { _notSubscriptions.remove(Subscriptions.key(merchant)) }
            persistLocked()
        }
    }

    public func deleteSubscription(_ id: String) {
        mutate {
            _subscriptions.removeAll { $0.id == id }
            persistLocked()
        }
    }

    /// The user says the steady charges at `merchant` are not a subscription, or, with
    /// `not` false, takes that back.
    public func setNotSubscription(_ merchant: String, _ not: Bool = true) {
        mutate {
            let key = Subscriptions.key(merchant)
            if not { _notSubscriptions.insert(key) } else { _notSubscriptions.remove(key) }
            persistLocked()
        }
    }

    // MARK: - Repair

    /// The store as a repair starts it: everything the user decided, and nothing the inbox
    /// was read into. A pass over everything builds the rest again with this version's
    /// reading. Kept: records made by hand, accounts made by hand or that a taught kind of
    /// message is routed to, what the user showed about where a kind keeps its facts, and
    /// every answer, edit, list, budget and goal.
    public func repairSeed() -> String {
        read {
            let root = rootJson()
            let routed = Set(_labels.values.compactMap(\.accountId))
            root.put("txns", JSONArray(rawTxns.filter(\.manual).map { .object(Store.txnToJson($0)) }))
            root.put("accounts", JSONArray(_accounts.filter { $0.senderIds.isEmpty || routed.contains($0.id) }
                .map { .object(Store.accountToJson($0)) }))
            let fields = JSONObject()
            for key in _fields.keys.kSortedWith({ $0.kCompare($1) < 0 }) where _fields[key]!.taught {
                fields.put(key, Store.fieldsToJson(_fields[key]!))
            }
            root.put("fields", fields)
            for key in ["transfers", "templates", "moneySenders", "reversals", "summary", "senders"] { root.remove(key) }
            return root.description
        }
    }

    /// The whole store as its file would hold it now.
    public func exportJson() -> String { read { rootJson().description } }

    /// Everything replaced by `json`, a store's whole file: a repair's copy, once it is
    /// accepted. False, and nothing changed, if the file could not be written.
    @discardableResult
    public func replaceWith(_ json: String) -> Bool {
        mutate {
            guard writeFile(json) else { return false }
            _writes += 1
            clearLocked()
            loadLocked()
            return true
        }
    }

    /// This store's file deleted: a repair's copy, once it has been compared.
    public func deleteFile() {
        read { try? FileManager.default.removeItem(at: file) }
    }

    /// After a repair's reading, what the user did to the accounts it found again: their
    /// names, kinds and colours, a balance they gave one the bank never quotes, the digits
    /// they merged into one (whose account, made again by this reading, is merged into it
    /// again), and the ones they deleted. `old` is the accounts before the repair; one
    /// found again has the same id, which is made from its sender and its number.
    public func adoptAccounts(_ old: [Account], deletedIds: Set<String>) {
        mutate {
            let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            // Deleted, and found again only because its messages are still in the inbox.
            let unwanted = Set(_accounts.filter { deletedIds.contains($0.id) && before[$0.id] == nil }.map(\.id))
            _accounts = _accounts.filter { !unwanted.contains($0.id) }.map { a in
                guard let was = before[a.id] else { return a }
                let opening = a.needsBalance && !was.needsBalance ? was : a
                var a = a
                a.name = was.name
                a.kind = was.kind
                a.color = was.color
                a.archived = was.archived
                a.aliases = a.aliases.union(was.aliases)
                if let l = a.last4 { a.aliases.remove(l) }
                a.openingBalanceMinor = opening.openingBalanceMinor
                a.openingAtMillis = opening.openingAtMillis
                a.needsBalance = opening.needsBalance
                return a
            }
            for was in old {
                for tail in was.aliases.kSortedWith({ $0.kCompare($1) < 0 }) {
                    guard let into = _accounts.first(where: { $0.id == was.id }) else { break }
                    let senders = Set(into.senderIds.map { $0.lowercased() })
                    guard let other = _accounts.first(where: { a in
                        a.id != into.id && a.last4 == tail && a.senderIds.contains { senders.contains($0.lowercased()) }
                    }) else { continue }
                    _ = mergeAccountLocked(other.id, into.id)
                }
            }
            // Whatever pointed at an account that is gone points nowhere in particular.
            let ids = Set(_accounts.map(\.id))
            rawTxns = rawTxns.map { t in
                var t = t
                if let id = t.fromAccountId, !ids.contains(id) { t.fromAccountId = nil }
                if let id = t.toAccountId, !ids.contains(id) { t.toAccountId = nil }
                return t
            }
            for (k, v) in accountOverrides where !ids.contains(v) { accountOverrides.removeValue(forKey: k) }
            _labels = _labels.mapValues { l in
                var l = l
                if let id = l.accountId, !ids.contains(id) { l.accountId = nil }
                return l
            }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    // MARK: - User edits

    /// Files a whole batch under one category in a single write. Returns how many changed.
    @discardableResult
    public func setCategories(_ txnIds: some Collection<String>, _ categoryId: String) -> Int {
        mutate {
            let ids = Set(txnIds)
            if ids.isEmpty { return 0 }
            var changed = 0
            for id in ids {
                if overrides[id] != categoryId { changed += 1 }
                overrides[id] = categoryId
            }
            rawTxns = rawTxns.map { t in
                guard ids.contains(t.id) else { return t }
                var t = t
                t.categoryId = categoryId
                t.categorySource = "user"
                return t
            }
            recomputeTxnsLocked()
            persistLocked()
            return changed
        }
    }

    /// Takes records out of the backlog until the next scan, without answering for them.
    /// Returns how many were newly set aside.
    @discardableResult
    public func deferCategory(_ txnIds: some Collection<String>) -> Int {
        mutate {
            let added = txnIds.filter { deferred.insert($0).inserted }.count
            if added == 0 { return 0 }
            persistLocked()
            return added
        }
    }

    public func setCategory(_ txnId: String, _ categoryId: String) {
        mutate {
            overrides[txnId] = categoryId
            rawTxns = rawTxns.map { t in
                guard t.id == txnId else { return t }
                var t = t
                t.categoryId = categoryId
                t.categorySource = "user"
                return t
            }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Puts a record out of the lists without pretending it never happened.
    public func archiveTxn(_ txn: Txn, _ archive: Bool) {
        mutate {
            let ids = Set(txn.legIds + [txn.id])
            if archive { archived.formUnion(ids) } else { archived.subtract(ids) }
            persistLocked()
        }
    }

    /// Removes a record the user says isn't a real one. A scanned record is remembered as
    /// ignored so rescans keep dropping its message; it is kept in the bin to be brought back.
    public func ignoreTxn(_ txn: Txn) {
        mutate {
            if !txn.manual {
                ignored.insert(txn.id)
                overrides.removeValue(forKey: txn.id)
                // A confirmed transfer stands for two messages; ignoring it ignores both.
                ignored.formUnion(txn.legIds)
            }
            let gone = Set(txn.legIds + [txn.id])
            _bin = Array(([BinRecord(shown: txn, raw: rawTxns.filter { gone.contains($0.id) }, atMillis: now())] +
                _bin.filter { $0.shown.id != txn.id }).prefix(Store.BIN_SIZE))
            for id in gone { manualTransfers.removeValue(forKey: id) }
            rawTxns.removeAll { gone.contains($0.id) }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// Adds or replaces a rule and re-files auto-filed records. Returns how many changed.
    @discardableResult
    public func addRule(_ rule: UserRule) -> Int {
        mutate {
            // A name the user asked to be asked about never gets a rule.
            if _askEachTime.contains(rule.pattern) {
                log.info(key: "log_store_rule_not_saved", rule.pattern)
                log.flush()
                return 0
            }
            // One rule per pattern per side of the ledger.
            let incoming = Categories.byId(rule.categoryId).income
            _rules = _rules.filter { !($0.pattern == rule.pattern && Categories.byId($0.categoryId).income == incoming) } + [rule]
            let changed = recategorizeAutoLocked()
            recomputeTxnsLocked()
            persistLocked()
            return changed
        }
    }

    /// Forgets a rule, and re-files the auto-filed records without it.
    @discardableResult
    public func removeRule(_ pattern: String) -> Int {
        mutate {
            guard _rules.contains(where: { $0.pattern == pattern }) else { return 0 }
            _rules.removeAll { $0.pattern == pattern }
            let changed = recategorizeAutoLocked()
            recomputeTxnsLocked()
            persistLocked()
            return changed
        }
    }

    /// Answers every auto-filed record again against the current rules.
    private func recategorizeAutoLocked() -> Int {
        var changed = 0
        rawTxns = rawTxns.map { t in
            guard t.categorySource == "auto", t.type != .TRANSFER else { return t }
            let direction: Direction = t.type == .INCOME ? .INCOME : .EXPENSE
            let match = Categorizer.categorize(direction, t.merchant, t.body, _rules, sender: t.sender)
            guard match.categoryId != t.categoryId else { return t }
            changed += 1
            var t = t
            t.categoryId = match.categoryId
            return t
        }
        return changed
    }

    /// Makes the places with `keys` one, under `name`. A merged place keeps its id when it
    /// takes more in; no name is ever in two merged places.
    public func mergePlaces(_ keys: Set<String>, _ name: String) {
        mutate {
            let groups = _placeGroups
            let joining = groups.filter { keys.contains($0.id) }
            let members = Set(keys.filter { !$0.kStartsWith(PlaceGroup.ID_PREFIX) }).union(joining.flatMap(\.members))
            guard members.count >= 2, !name.kIsBlank else { return }
            let merged = PlaceGroup(id: joining.first?.id ?? PlaceGroup.ID_PREFIX + UUID().uuidString.lowercased(),
                                    name: name.kTrim, members: members)
            let joiningIds = Set(joining.map(\.id))
            _placeGroups = groups.filter { !joiningIds.contains($0.id) }
                .map { PlaceGroup(id: $0.id, name: $0.name, members: $0.members.subtracting(members)) }
                .filter { $0.members.count >= 2 } + [merged]
            persistLocked()
        }
    }

    public func renamePlace(_ id: String, _ name: String) {
        mutate {
            guard !name.kIsBlank else { return }
            _placeGroups = _placeGroups.map { $0.id == id ? PlaceGroup(id: $0.id, name: name.kTrim, members: $0.members) : $0 }
            persistLocked()
        }
    }

    /// Takes `member` back out of a merged place; one left on its own is no merge at all.
    public func separatePlace(_ id: String, _ member: String) {
        mutate {
            _placeGroups = _placeGroups
                .map { g in g.id == id ? PlaceGroup(id: g.id, name: g.name, members: g.members.subtracting([member])) : g }
                .filter { $0.members.count >= 2 }
            persistLocked()
        }
    }

    /// Marks (or unmarks) a counterparty as one to ask about every time. Marking deletes any
    /// rule saved for that name and undoes its filings. Returns how many records it had claimed.
    @discardableResult
    public func setAskEachTime(_ pattern: String, _ on: Bool) -> Int {
        mutate {
            let key = UserRule.patternOf(pattern)
            if key.kIsBlank { return 0 }
            if on { _askEachTime.insert(key) } else { _askEachTime.remove(key) }
            var undone = 0
            if on && _rules.contains(where: { $0.pattern == key }) {
                _rules.removeAll { $0.pattern == key }
                undone = recategorizeAutoLocked()
                recomputeTxnsLocked()
            }
            persistLocked()
            return undone
        }
    }

    // MARK: - Custom categories

    /// Creates a new user category and returns its id.
    @discardableResult
    public func addCategory(_ name: String, income: Bool, color: Int32, icon: String) -> String {
        mutate {
            var id = Categories.CUSTOM_ID_PREFIX + String(now(), radix: 36)
            // Two made in one millisecond would share an id on Android; here the second waits its turn.
            var bump: Int64 = 1
            while _categories.contains(where: { $0.id == id }) {
                id = Categories.CUSTOM_ID_PREFIX + String(now() + bump, radix: 36)
                bump += 1
            }
            _categories.append(Category(id, name, income: income, color: color, custom: true, icon: icon))
            Categories.setCustom(_categories)
            persistLocked()
            return id
        }
    }

    public func updateCategory(_ id: String, name: String, color: Int32, icon: String) {
        mutate {
            _categories = _categories.map { c in
                guard c.id == id else { return c }
                var c = c
                c.name = name; c.color = color; c.icon = icon
                return c
            }
            Categories.setCustom(_categories)
            persistLocked()
        }
    }

    /// Deletes a user category. Records, rules, budget lines and overrides pointing at it
    /// move to the default so nothing dangles at an unknown id.
    public func deleteCategory(_ id: String) {
        mutate {
            guard let removed = _categories.first(where: { $0.id == id }) else { return }
            _categories.removeAll { $0.id == id }
            Categories.setCustom(_categories)
            let fallback = removed.income ? Categories.DEFAULT_INCOME : Categories.DEFAULT_EXPENSE
            rawTxns = rawTxns.map { t in
                var t = t
                if t.categoryId == id { t.categoryId = fallback }
                return t
            }
            _rules = _rules.map { $0.categoryId == id ? UserRule(pattern: $0.pattern, categoryId: fallback) : $0 }
            _budgets = _budgets.map { b in
                var b = b
                b.lines.removeValue(forKey: id)
                return b
            }
            for (k, v) in overrides where v == id { overrides[k] = fallback }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    public func addManual(_ txn: Txn) {
        addManual([txn])
    }

    /// Several records added as one change: one sort, one recompute and one write (iOS
    /// only, for the demo store's long history).
    public func addManual(_ txns: [Txn]) {
        mutate {
            rawTxns = (rawTxns + txns).kSortedBy { -$0.atMillis }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    // MARK: - Review

    /// Messages put in Review without a scan (iOS only, for the demo store's screenshots).
    /// An id already there is left as it was.
    public func addReviews(_ items: [ReviewItem]) {
        mutate {
            _reviews = (_reviews + items).kDistinctBy(\.id).kSortedBy { -$0.atMillis }
            persistLocked()
        }
    }

    /// Dismisses `item`. With `smart`, similar pending items go with it and the kind is
    /// muted. Returns how many other items were dismissed alongside.
    @discardableResult
    public func dismissReview(_ item: ReviewItem, smart: Bool) -> Int {
        mutate {
            let template = Skeleton.of(item.sender, item.body)
            var extra = 0
            _reviews = _reviews.map { r in
                var r = r
                if r.id == item.id {
                    r.state = ReviewItem.STATE_DISMISSED
                } else if smart && r.state == ReviewItem.STATE_PENDING && Skeleton.of(r.sender, r.body) == template {
                    extra += 1
                    r.state = ReviewItem.STATE_DISMISSED
                }
                return r
            }
            if smart && !_muted.contains(where: { $0.template == template }) {
                _muted.append(MutedTemplate(template: template, sender: item.sender, sample: item.body, at: now()))
            }
            persistLocked()
            return extra
        }
    }

    /// Brings a dismissed `item` back. If its kind was muted, the mute is lifted and every
    /// similarly dismissed item comes back too. Returns how many others returned.
    @discardableResult
    public func restoreReview(_ item: ReviewItem) -> Int {
        mutate {
            let template = Skeleton.of(item.sender, item.body)
            let wasMuted = _muted.contains { $0.template == template }
            if wasMuted { _muted.removeAll { $0.template == template } }
            var extra = 0
            _reviews = _reviews.map { r in
                var r = r
                if r.id == item.id {
                    r.state = ReviewItem.STATE_PENDING
                } else if wasMuted && r.state == ReviewItem.STATE_DISMISSED && Skeleton.of(r.sender, r.body) == template {
                    extra += 1
                    r.state = ReviewItem.STATE_PENDING
                }
                return r
            }
            persistLocked()
            return extra
        }
    }

    /// Lifts a dismissal for good. Returns how many items came back.
    @discardableResult
    public func unmute(_ template: String) -> Int {
        mutate {
            _muted.removeAll { $0.template == template }
            var back = 0
            _reviews = _reviews.map { r in
                guard r.state == ReviewItem.STATE_DISMISSED, Skeleton.of(r.sender, r.body) == template else { return r }
                back += 1
                var r = r
                r.state = ReviewItem.STATE_PENDING
                return r
            }
            persistLocked()
            return back
        }
    }

    public func resolveReview(_ reviewId: String, _ txn: Txn, learn: Bool = true) {
        mutate {
            if learn, let item = _reviews.first(where: { $0.id == reviewId }) {
                // Recording it is the opposite of dismissing: keep showing similar ones.
                let template = Skeleton.of(item.sender, item.body)
                _needed.insert(template)
                _muted.removeAll { $0.template == template }
            }
            _reviews = _reviews.map { r in
                var r = r
                if r.id == reviewId { r.state = ReviewItem.STATE_RESOLVED }
                return r
            }
            rawTxns = (rawTxns + [txn]).kSortedBy { -$0.atMillis }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// A removed record back: its message is read again, and the record is there at once.
    public func restoreRecord(_ entry: BinRecord) {
        mutate {
            let ids = Set(entry.raw.map(\.id) + [entry.shown.id] + entry.shown.legIds)
            ignored.subtract(ids)
            let have = Set(rawTxns.map(\.id))
            rawTxns = (rawTxns + entry.raw.filter { !have.contains($0.id) }).kSortedBy { -$0.atMillis }
            _bin.removeAll { $0.shown.id == entry.shown.id }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// A deleted account back, and its records point at it again where they point nowhere.
    public func restoreAccount(_ entry: BinAccount) {
        mutate {
            let id = entry.account.id
            if !_accounts.contains(where: { $0.id == id }) { _accounts.append(entry.account) }
            var links: [String: Bool] = [:]
            for l in entry.links { links[l.txnId] = l.from }
            rawTxns = rawTxns.map { t in
                var t = t
                switch links[t.id] {
                case true?: if t.fromAccountId == nil { t.fromAccountId = id }
                case false?: if t.toAccountId == nil { t.toAccountId = id }
                case nil: break
                }
                return t
            }
            _binAccounts.removeAll { $0.account.id == id }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    /// A record added from Review taken back: it goes, and its message is waiting again.
    public func unresolveReview(_ reviewId: String, _ txnId: String) {
        mutate {
            rawTxns.removeAll { $0.id == txnId }
            _reviews = _reviews.map { r in
                var r = r
                if r.id == reviewId { r.state = ReviewItem.STATE_PENDING }
                return r
            }
            recomputeTxnsLocked()
            persistLocked()
        }
    }

    public func wipe() {
        mutate {
            clearLocked()
            try? FileManager.default.removeItem(at: file)
            _writes += 1
            log.info(key: "log_store_wiped")
            log.flush()
        }
    }

    /// Everything in memory back to empty, the file left alone.
    private func clearLocked() {
        rawTxns = []; _txns = []; _reviews = []; _rules = []; _askEachTime = []; _placeGroups = []
        _senders = []; _muted = []; _needed = []; _categories = []
        Categories.setCustom([])
        _accounts = []; _budgets = []; _goals = []; _transfers = []; _lastSummary = nil
        _subscriptions = []; _notSubscriptions = []
        _labels = [:]; _templates = []; _senderEvidence = []; _fields = [:]; _reversals = []; _reversed = [:]
        overrides = [:]; accountOverrides = [:]; transferDecisions = [:]; archived = []; deferred = []
        manualTransfers = [:]; ignored = []; _bin = []; _binAccounts = []
    }

    // MARK: - Backups

    /// The store's file as it stands now, for `Backup.write`.
    public func fileJson() -> String {
        read {
            // The same contents written again: not a change a repair has to start over for.
            _ = writeFile(rootJson().description)
            return (try? String(contentsOf: file, encoding: .utf8)) ?? JSONObject().put("v", Store.SCHEMA_VERSION).description
        }
    }

    /// Whether `json` is a backup this version reads; says why not in the log.
    public func canImport(_ json: String) -> Bool {
        let version: Int
        do {
            version = try Backup.versionOf(json)
        } catch {
            log.fail(key: "log_restore_unreadable", "\(error)")
            log.flush()
            return false
        }
        if version != Store.SCHEMA_VERSION {
            log.fail(key: "log_restore_wrong_version", version, Store.SCHEMA_VERSION)
            log.flush()
            return false
        }
        return true
    }

    /// Brings `parts` of the backup `json` in, as `Backup.merge` decides. `settings` are the
    /// `Backup.SETTINGS_KEYS` as they stand; they come back as they should be after the
    /// import, for the caller to write. Nil when the file could not be read.
    public func importFrom(_ json: String, _ parts: Set<Backup.Part>, _ settings: JSONObject) -> JSONObject? {
        guard canImport(json), let theirs = try? JSONObject(json) else { return nil }
        return mutate { () -> JSONObject? in
            persistLocked()
            let mine = (try? String(contentsOf: file, encoding: .utf8)).flatMap { try? JSONObject($0) }
                ?? JSONObject().put("v", Store.SCHEMA_VERSION)
            for key in settings.keys { mine.put(key, settings.opt(key)!) }
            // Built-ins in English and in the language on screen: a friend's "Food" is ours.
            let builtIn = Categories.builtin + Categories.ALL.filter { !$0.custom }
            let merged = Backup.merge(mine, theirs, parts, builtIn)
            let after = JSONObject()
            for key in Backup.SETTINGS_KEYS {
                if let v = merged.opt(key) { after.put(key, v) }
                merged.remove(key)
            }
            guard writeFile(merged.description) else { return nil }
            _writes += 1
            // What was in memory goes first: loading only adds to some of it.
            clearLocked()
            loadLocked()
            return after
        }
    }

    // MARK: - Persistence

    private func writeFile(_ text: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: .atomic)
            return true
        } catch {
            log.fail(key: "log_store_save_failed", "\(error)")
            return false
        }
    }

    private func loadLocked() {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            log.info(key: "log_store_first_run")
            log.flush()
            return
        }
        do {
            let root = try JSONObject(text)
            let version = root.optInt("v", 1)
            if version != Store.SCHEMA_VERSION {
                // Records are rebuilt from the inbox anyway; start clean rather than guess.
                try? FileManager.default.removeItem(at: file)
                log.info(key: "log_store_old_version", version)
                log.flush()
                return
            }
            rawTxns = Store.list(root, "txns", Store.txnFromJson).kSortedBy { -$0.atMillis }
            _reviews = Store.list(root, "reviews", Store.reviewFromJson).kSortedBy { -$0.atMillis }
            _rules = Store.list(root, "rules") { UserRule(pattern: try $0.getString("p"), categoryId: try $0.getString("c")) }
            _askEachTime = Set(Store.strings(root.optJSONArray("askEachTime")))
            _placeGroups = Store.list(root, "placeGroups") {
                PlaceGroup(id: try $0.getString("id"), name: try $0.getString("n"), members: Set(Store.strings($0.optJSONArray("m"))))
            }
            _senders = Set(Store.strings(root.optJSONArray("senders")))
            // Keyed afresh from the message: a kind dismissed under an older fingerprint
            // still matches its messages under this one.
            _muted = Store.list(root, "muted", Store.mutedFromJson)
                .map { m in
                    guard !m.sample.kIsBlank else { return m }
                    var m = m
                    m.template = Skeleton.of(m.sender, m.sample)
                    return m
                }
                .kDistinctBy(\.template)
            _needed = Set(Store.strings(root.optJSONArray("needed")))
            _senderEvidence = Store.list(root, "moneySenders", Store.evidenceFromJson)
            _reversals = Store.list(root, "reversals") {
                Reversal(try $0.getString("id"), try $0.getString("s"), try $0.getLong("at"), try $0.getLong("a"), try $0.getString("c"))
            }
            _categories = Store.list(root, "categories", Store.categoryFromJson)
            Categories.setCustom(_categories)
            _accounts = Store.list(root, "accounts", Store.accountFromJson).kDistinctBy(\.id)
            _budgets = Store.list(root, "budgets", Store.budgetFromJson).kSortedBy { -$0.startMillis }
            _goals = Store.list(root, "goals", Store.goalFromJson).kDistinctBy(\.id)
            _subscriptions = Store.list(root, "subscriptions", Store.subscriptionFromJson).kDistinctBy(\.id)
            _notSubscriptions = Set(Store.strings(root.optJSONArray("notSubscriptions")))
            _transfers = Store.list(root, "transfers", Store.transferFromJson).kSortedBy { -$0.atMillis }
            if let o = root.optJSONObject("overrides") { for k in o.keys { overrides[k] = try o.getString(k) } }
            if let o = root.optJSONObject("accountOverrides") { for k in o.keys { accountOverrides[k] = try o.getString(k) } }
            if let o = root.optJSONObject("transferDecisions") { for k in o.keys { transferDecisions[k] = try o.getString(k) } }
            if let o = root.optJSONObject("manualTransfers") {
                for k in o.keys {
                    let ends = try o.getJSONObject(k)
                    manualTransfers[k] = (ends.optNullableString("from"), ends.optNullableString("to"))
                }
            }
            archived = Set(Store.allStrings(root.optJSONArray("archivedTxns")))
            deferred = Set(Store.allStrings(root.optJSONArray("deferred")))
            ignored = Set(Store.allStrings(root.optJSONArray("ignored")))
            _bin = Store.list(root, "bin") { o in
                BinRecord(shown: try Store.txnFromJson(try o.getJSONObject("shown")),
                          raw: Store.list(o, "raw", Store.txnFromJson), atMillis: o.optLong("at"))
            }
            _binAccounts = Store.list(root, "binAccounts") { o in
                BinAccount(account: try Store.accountFromJson(try o.getJSONObject("acc")), atMillis: o.optLong("at"),
                           links: Store.allStrings(o.optJSONArray("links")).kDistinct().map { link in
                               let cut = link.kLastIndexOf("|")
                               return BinAccount.Link(cut < 0 ? link : link.k(0, cut), link.kEndsWith("|f"))
                           })
            }
            var labels: [String: TemplateLabel] = [:]
            if let o = root.optJSONObject("labels") {
                for key in o.keys {
                    guard let l = o.optJSONObject(key), let kind = MessageKind(rawValue: l.optString("k")) else { continue }
                    let acc = l.optString("acc")
                    labels[key] = TemplateLabel(kind, l.optLong("at"), accountId: acc.kIsBlank ? nil : acc)
                }
            }
            let templates = Store.list(root, "templates", Store.templateFromJson)
            switch root.optInt("skeleton", Skeleton.VERSION) {
            case Skeleton.VERSION:
                _labels = labels
                _templates = templates
                // Keyed by template like the labels; a new shape drops them.
                if let o = root.optJSONObject("fields") {
                    for k in o.keys { if let f = o.optJSONObject(k) { _fields[k] = Store.fieldsFromJson(f) } }
                }
            case Skeleton.LEGACY_VERSION:
                // What was taught is carried over through the stored messages it applies to.
                let messages = templates.map { ($0.sender, $0.sampleBody) } + rawTxns.map { ($0.sender, $0.body) } +
                    _reviews.map { ($0.sender, $0.body) }
                _labels = Skeleton.carryOver(labels, messages)
                if !labels.isEmpty { log.info(key: "log_labels_carried", _labels.count, labels.count) }
            default:
                break // older shapes match nothing; their labels are dropped
            }
            if let s = root.optJSONObject("summary") {
                _lastSummary = ScanSummary(at: try s.getLong("at"), tookMs: try s.getLong("took"),
                                           scanned: try s.getInt("scanned"), matched: try s.getInt("matched"),
                                           parsed: try s.getInt("parsed"), review: try s.getInt("review"),
                                           skipped: try s.getInt("skipped"), transfers: s.optInt("transfers", 0))
            }
            // A pair saved before auto-confirm was on is answered now, on the way in.
            applyAutoConfirmLocked()
            recomputeTxnsLocked()
            log.info(key: "log_store_loaded",
                     log.count("count_transactions", _txns.count),
                     log.count("count_accounts", _accounts.count),
                     log.count("count_transfers", _transfers.count { $0.state == TransferProposal.STATE_PENDING }),
                     log.count("count_review_items", _reviews.count { $0.state == ReviewItem.STATE_PENDING }),
                     log.count("count_rules", _rules.count))
        } catch {
            log.fail(key: "log_store_unreadable", "\(error)")
        }
        log.flush()
    }

    /// The whole store as Android writes it. Sets and maps go out in a fixed order.
    func rootJson() -> JSONObject {
        let byKey: (String, String) -> Bool = { $0.kCompare($1) < 0 }
        func sorted(_ s: Set<String>) -> JSONArray { JSONArray(strings: s.kSortedWith(byKey)) }
        func map(_ m: [String: String]) -> JSONObject {
            let o = JSONObject()
            for k in m.keys.kSortedWith(byKey) { o.put(k, m[k]!) }
            return o
        }
        let root = JSONObject()
        root.put("v", Store.SCHEMA_VERSION)
        root.put("txns", JSONArray(rawTxns.map { .object(Store.txnToJson($0)) }))
        root.put("reviews", JSONArray(_reviews.map { .object(Store.reviewToJson($0)) }))
        root.put("rules", JSONArray(_rules.map { .object(JSONObject().put("p", $0.pattern).put("c", $0.categoryId)) }))
        root.put("askEachTime", sorted(_askEachTime))
        root.put("placeGroups", JSONArray(_placeGroups.map {
            .object(JSONObject().put("id", $0.id).put("n", $0.name).put("m", sorted($0.members)))
        }))
        root.put("senders", sorted(_senders))
        root.put("muted", JSONArray(_muted.map {
            .object(JSONObject().put("t", $0.template).put("sen", $0.sender).put("sample", $0.sample).put("at", $0.at))
        }))
        root.put("needed", sorted(_needed))
        root.put("moneySenders", JSONArray(_senderEvidence.map { .object(Store.evidenceToJson($0)) }))
        root.put("reversals", JSONArray(_reversals.map {
            .object(JSONObject().put("id", $0.id).put("s", $0.sender).put("at", $0.atMillis).put("a", $0.amountMinor).put("c", $0.currency))
        }))
        root.put("categories", JSONArray(_categories.map { .object(Store.categoryToJson($0)) }))
        root.put("accounts", JSONArray(_accounts.map { .object(Store.accountToJson($0)) }))
        root.put("budgets", JSONArray(_budgets.map { .object(Store.budgetToJson($0)) }))
        root.put("goals", JSONArray(_goals.map { .object(Store.goalToJson($0)) }))
        // iOS only, and only once there are any, so a store without them reads as before.
        if !_subscriptions.isEmpty {
            root.put("subscriptions", JSONArray(_subscriptions.map { .object(Store.subscriptionToJson($0)) }))
        }
        if !_notSubscriptions.isEmpty { root.put("notSubscriptions", sorted(_notSubscriptions)) }
        root.put("transfers", JSONArray(_transfers.map { .object(Store.transferToJson($0)) }))
        root.put("overrides", map(overrides))
        root.put("accountOverrides", map(accountOverrides))
        root.put("transferDecisions", map(transferDecisions))
        let manual = JSONObject()
        for k in manualTransfers.keys.kSortedWith(byKey) {
            let ends = manualTransfers[k]!
            manual.put(k, JSONObject().put("from", ends.0).put("to", ends.1))
        }
        root.put("manualTransfers", manual)
        root.put("ignored", sorted(ignored))
        root.put("bin", JSONArray(_bin.map { b in
            .object(JSONObject().put("at", b.atMillis).put("shown", Store.txnToJson(b.shown))
                .put("raw", JSONArray(b.raw.map { .object(Store.txnToJson($0)) })))
        }))
        root.put("binAccounts", JSONArray(_binAccounts.map { b in
            .object(JSONObject().put("at", b.atMillis).put("acc", Store.accountToJson(b.account))
                .put("links", JSONArray(strings: b.links.map { $0.txnId + ($0.from ? "|f" : "|t") })))
        }))
        root.put("archivedTxns", sorted(archived))
        root.put("deferred", sorted(deferred))
        root.put("skeleton", Skeleton.VERSION)
        let labels = JSONObject()
        for key in _labels.keys.kSortedWith(byKey) {
            let l = _labels[key]!
            let o = JSONObject().put("k", l.kind.rawValue).put("at", l.atMillis)
            if let acc = l.accountId { o.put("acc", acc) }
            labels.put(key, o)
        }
        root.put("labels", labels)
        root.put("templates", JSONArray(_templates.map { .object(Store.templateToJson($0)) }))
        let fields = JSONObject()
        for key in _fields.keys.kSortedWith(byKey) { fields.put(key, Store.fieldsToJson(_fields[key]!)) }
        root.put("fields", fields)
        if let s = _lastSummary {
            root.put("summary", JSONObject().put("at", s.at).put("took", s.tookMs).put("scanned", s.scanned)
                .put("matched", s.matched).put("parsed", s.parsed).put("review", s.review)
                .put("skipped", s.skipped).put("transfers", s.transfers))
        }
        return root
    }

    private func persistLocked() {
        if writeFile(rootJson().description) { _writes += 1 }
    }

    // MARK: - JSON rows

    /// One corrupt row never takes the rest down.
    static func list<T>(_ o: JSONObject, _ key: String, _ mapper: (JSONObject) throws -> T) -> [T] {
        guard let a = o.optJSONArray(key) else { return [] }
        return a.items.compactMap { v in
            guard case .object(let row) = v else { return nil }
            return try? mapper(row)
        }
    }

    /// `toStringList`: the non-blank strings.
    static func strings(_ a: JSONArray?) -> [String] {
        guard let a else { return [] }
        return (0..<a.length).map { a.optString($0) }.filter { !$0.kIsBlank }
    }

    /// `toStringSet`: every string as written.
    static func allStrings(_ a: JSONArray?) -> [String] {
        guard let a else { return [] }
        return (0..<a.length).compactMap { try? a.getString($0) }
    }

    static func txnToJson(_ t: Txn) -> JSONObject {
        let o = JSONObject()
        o.put("id", t.id).put("at", t.atMillis).put("amt", t.amountMinor)
        o.put("cur", t.currency).put("type", t.type.rawValue)
        o.put("from", t.fromAccountId).put("to", t.toAccountId)
        o.put("mer", t.merchant).put("sen", t.sender).put("body", t.body)
        o.put("cat", t.categoryId).put("src", t.categorySource)
        o.put("conf", t.confidence).put("man", t.manual)
        if !t.legIds.isEmpty { o.put("legs", JSONArray(strings: t.legIds)) }
        // Only on a converted record, so a file without them reads exactly as before.
        if t.isConverted { o.put("oamt", t.originalAmountMinor!).put("ocur", t.originalCurrency) }
        return o
    }

    static func txnFromJson(_ o: JSONObject) throws -> Txn {
        guard let type = TxnType(rawValue: try o.getString("type")) else { throw JSONError("bad type") }
        return Txn(id: try o.getString("id"), atMillis: try o.getLong("at"), amountMinor: try o.getLong("amt"),
                   currency: try o.getString("cur"), type: type,
                   fromAccountId: o.optNullableString("from"), toAccountId: o.optNullableString("to"),
                   merchant: o.optNullableString("mer"), sender: try o.getString("sen"), body: try o.getString("body"),
                   categoryId: try o.getString("cat"), categorySource: try o.getString("src"),
                   confidence: try o.getInt("conf"), manual: o.optBoolean("man", false),
                   legIds: allStrings(o.optJSONArray("legs")).kDistinct(),
                   originalAmountMinor: o.has("oamt") ? try o.getLong("oamt") : nil,
                   originalCurrency: o.optNullableString("ocur"))
    }

    static func accountToJson(_ a: Account) -> JSONObject {
        let o = JSONObject()
        o.put("id", a.id).put("name", a.name).put("bank", a.bankName)
        o.put("last4", a.last4).put("cur", a.currency)
        o.put("open", a.openingBalanceMinor).put("openAt", a.openingAtMillis)
        o.put("senders", JSONArray(strings: a.senderIds.kSortedWith { $0.kCompare($1) < 0 }))
        o.put("color", a.color).put("archived", a.archived).put("needsBal", a.needsBalance)
        o.put("kind", a.kind.rawValue)
        if !a.aliases.isEmpty { o.put("alias", JSONArray(strings: a.aliases.kSortedWith { $0.kCompare($1) < 0 })) }
        return o
    }

    /// Accounts discovered before accounts named themselves carry a placeholder nickname
    /// ("Main", "Account ···0019"); dropping it lets the bank and digits show instead.
    static func legacyAutoName(_ stored: String) -> String {
        stored == "Main" || LEGACY_AUTO_NAME.matches(stored) ? "" : stored
    }

    static func accountFromJson(_ o: JSONObject) throws -> Account {
        Account(id: try o.getString("id"), name: legacyAutoName(try o.getString("name")),
                bankName: o.optString("bank", ""), last4: o.optNullableString("last4"),
                currency: try o.getString("cur"), openingBalanceMinor: try o.getLong("open"),
                openingAtMillis: try o.getLong("openAt"), senderIds: Set(allStrings(o.optJSONArray("senders"))),
                color: Int32(truncatingIfNeeded: o.optInt("color", 0)), archived: o.optBoolean("archived", false),
                needsBalance: o.optBoolean("needsBal", false),
                kind: AccountKind(rawValue: o.optString("kind")) ?? .CURRENT,
                aliases: Set(allStrings(o.optJSONArray("alias"))))
    }

    static func budgetToJson(_ b: BudgetPlan) -> JSONObject {
        let lines = JSONObject()
        for k in b.lines.keys.kSortedWith({ $0.kCompare($1) < 0 }) { lines.put(k, b.lines[k]!) }
        return JSONObject().put("id", b.id).put("label", b.label).put("start", b.startMillis)
            .put("end", b.endExclusiveMillis).put("lines", lines)
    }

    static func budgetFromJson(_ o: JSONObject) throws -> BudgetPlan {
        var lines: [String: Int64] = [:]
        if let l = o.optJSONObject("lines") {
            for k in l.keys { let v = l.optLong(k); if v > 0 { lines[k] = v } }
        }
        return BudgetPlan(id: try o.getString("id"), label: try o.getString("label"), startMillis: try o.getLong("start"),
                          endExclusiveMillis: try o.getLong("end"), lines: lines)
    }

    static func goalToJson(_ g: Goal) -> JSONObject {
        JSONObject().put("id", g.id).put("name", g.name).put("target", g.targetMinor).put("cur", g.currency)
            .put("start", g.startMinor).put("since", g.sinceMillis)
    }

    static func goalFromJson(_ o: JSONObject) throws -> Goal {
        Goal(id: try o.getString("id"), name: o.optString("name"), targetMinor: try o.getLong("target"),
             currency: try o.getString("cur"), startMinor: o.optLong("start"), sinceMillis: o.optLong("since"))
    }

    static func subscriptionToJson(_ s: Subscription) -> JSONObject {
        let o = JSONObject().put("id", s.id).put("name", s.name).put("amt", s.amountMinor).put("cur", s.currency)
            .put("every", s.every.rawValue.lowercased()).put("renews", s.renewsMillis).put("remind", s.remindDays)
        if let trial = s.trialEndsMillis { o.put("trial", trial) }
        if let merchant = s.merchant { o.put("shop", merchant) }
        if let category = s.categoryId { o.put("cat", category) }
        return o
    }

    static func subscriptionFromJson(_ o: JSONObject) throws -> Subscription {
        let every = Subscription.Every(rawValue: o.optString("every").uppercased()) ?? .MONTH
        return Subscription(id: try o.getString("id"), name: o.optString("name"), amountMinor: try o.getLong("amt"),
                            currency: try o.getString("cur"), every: every, renewsMillis: try o.getLong("renews"),
                            remindDays: max(o.optInt("remind", Subscriptions.DEFAULT_REMIND), 0),
                            trialEndsMillis: o.has("trial") ? o.optLong("trial") : nil,
                            merchant: o.optNullableString("shop"), categoryId: o.optNullableString("cat"))
    }

    static func transferToJson(_ t: TransferProposal) -> JSONObject {
        JSONObject().put("id", t.id).put("out", t.outTxnId).put("in", t.inTxnId)
            .put("from", t.fromAccountId).put("to", t.toAccountId)
            .put("amt", t.amountMinor).put("cur", t.currency).put("at", t.atMillis).put("state", t.state)
    }

    static func transferFromJson(_ o: JSONObject) throws -> TransferProposal {
        TransferProposal(id: try o.getString("id"), outTxnId: try o.getString("out"), inTxnId: try o.getString("in"),
                         fromAccountId: o.optNullableString("from"), toAccountId: o.optNullableString("to"),
                         amountMinor: try o.getLong("amt"), currency: try o.getString("cur"), atMillis: try o.getLong("at"),
                         state: o.optString("state", TransferProposal.STATE_PENDING))
    }

    static func reviewToJson(_ r: ReviewItem) -> JSONObject {
        let o = JSONObject().put("id", r.id).put("at", r.atMillis).put("sen", r.sender)
            .put("body", r.body).put("reason", r.reason).put("state", r.state)
        // Written only when there is something to write.
        if let amt = r.amountMinor { o.put("amt", amt) }
        if let cur = r.currency { o.put("cur", cur) }
        if !r.suggestedWords.isEmpty { o.put("words", JSONArray(strings: r.suggestedWords)) }
        return o
    }

    static func reviewFromJson(_ o: JSONObject) throws -> ReviewItem {
        let cur = o.optString("cur")
        return ReviewItem(id: try o.getString("id"), atMillis: try o.getLong("at"), sender: try o.getString("sen"),
                          body: try o.getString("body"), reason: try o.getString("reason"),
                          state: o.optString("state", ReviewItem.STATE_PENDING),
                          amountMinor: o.has("amt") ? try o.getLong("amt") : nil,
                          currency: cur.kIsBlank ? nil : cur, suggestedWords: strings(o.optJSONArray("words")))
    }

    static func templateToJson(_ t: TemplateStat) -> JSONObject {
        JSONObject().put("key", t.key).put("sen", t.sender).put("n", t.count)
            .put("sid", t.sampleId).put("body", t.sampleBody).put("at", t.sampleAt)
            .put("guess", t.guess?.rawValue).put("conf", Double(t.confidence))
            .put("pout", t.provenOut).put("pin", t.provenIn)
    }

    static func templateFromJson(_ o: JSONObject) throws -> TemplateStat {
        let conf = o.optDouble("conf", 0)
        return TemplateStat(key: try o.getString("key"), sender: try o.getString("sen"), count: try o.getInt("n"),
                            sampleId: try o.getString("sid"), sampleBody: o.optString("body"), sampleAt: o.optLong("at"),
                            guess: o.optNullableString("guess").flatMap(MessageKind.init(rawValue:)),
                            confidence: Float(conf.isNaN ? 0 : conf),
                            provenOut: o.optInt("pout"), provenIn: o.optInt("pin"))
    }

    static func fieldsToJson(_ f: TemplateFields) -> JSONObject {
        let o = JSONObject()
        if let a = f.amount { o.put("a", a) }
        if let b = f.balance { o.put("b", b) }
        if let sa = f.shopAfter { o.put("sa", sa).put("sn", f.shopAfterNth) }
        if let su = f.shopUntil { o.put("su", su) }
        if f.noShop { o.put("ns", true) }
        if f.taught { o.put("t", true) }
        o.put("at", f.atMillis)
        return o
    }

    static func fieldsFromJson(_ o: JSONObject) -> TemplateFields {
        TemplateFields(amount: o.has("a") ? o.optInt("a") : nil, balance: o.has("b") ? o.optInt("b") : nil,
                       shopAfter: o.optNullableString("sa"), shopAfterNth: o.optInt("sn"),
                       shopUntil: o.optNullableString("su"), noShop: o.optBoolean("ns"), taught: o.optBoolean("t"),
                       atMillis: o.optLong("at"))
    }

    static func evidenceToJson(_ e: SenderEvidence) -> JSONObject {
        let o = JSONObject().put("s", e.sender).put("n", e.messages).put("b", e.withBalance).put("p", e.proofs)
            .put("at", e.newestAt).put("la", e.lastAt)
        if let lb = e.lastBalanceMinor { o.put("lb", lb) }
        if let lc = e.lastBalanceCurrency { o.put("lc", lc) }
        return o
    }

    static func evidenceFromJson(_ o: JSONObject) throws -> SenderEvidence {
        SenderEvidence(sender: try o.getString("s"), messages: o.optInt("n"), withBalance: o.optInt("b"),
                       proofs: o.optInt("p"), newestAt: o.optLong("at"),
                       lastBalanceMinor: o.has("lb") ? try o.getLong("lb") : nil,
                       lastBalanceCurrency: o.optNullableString("lc"), lastAt: o.optLong("la"))
    }

    static func categoryToJson(_ c: Category) -> JSONObject {
        JSONObject().put("id", c.id).put("name", c.name).put("income", c.income).put("color", c.color).put("icon", c.icon)
    }

    /// optString for the icon: a category saved before icons existed has no such key.
    static func categoryFromJson(_ o: JSONObject) throws -> Category {
        Category(try o.getString("id"), try o.getString("name"), income: o.optBoolean("income", false),
                 color: Int32(truncatingIfNeeded: o.optInt("color", 0)), custom: true, icon: o.optString("icon", ""))
    }

    static func mutedFromJson(_ o: JSONObject) throws -> MutedTemplate {
        MutedTemplate(template: try o.getString("t"), sender: try o.getString("sen"),
                      sample: try o.getString("sample"), at: try o.getLong("at"))
    }
}
