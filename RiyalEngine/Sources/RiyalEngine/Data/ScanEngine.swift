import Foundation

/// One pass over the inbox, narrated to the log: what was read, which messages matched,
/// how each was read, and - loudly - which could not be read and why (those go to Review).
///
/// The pass is in stages, because a record cannot name its account until the accounts
/// exist: everything is read first, then accounts are discovered from those reads, then
/// each record is routed to one and paired transfers are nominated.
///
/// Android reads the phone's SMS inbox (`SmsReader`); here `inbox` hands over the messages
/// from Riyal's own inbox, newest first, from a moment on. Everything else is the same.
public final class ScanEngine: @unchecked Sendable {

    /// How far a pass has got. `phase` and `noun` are string keys.
    public struct Progress: Hashable, Sendable {
        public var processed: Int
        public var total: Int
        public var phase: String = "scan_phase_reading"
        public var noun: String = "scan_noun_messages"

        public init(_ processed: Int, _ total: Int, _ phase: String = "scan_phase_reading", _ noun: String = "scan_noun_messages") {
            self.processed = processed; self.total = total; self.phase = phase; self.noun = noun
        }
    }

    static let MAX_SKIP_LINES = 400
    /// How sure a record read from learned words is: under a proof or an answer.
    static let LEARNED_CONFIDENCE = 80
    /// How many lines of per-record narration a single pass may write.
    static let MAX_RECORD_LINES = 1200
    /// Stored records read back per bank on a pass that reads only what is new.
    static let ANCHORS_PER_SENDER = 40

    private let prefs: Prefs
    private let store: Store
    private let inbox: (Int64) -> [RawSms]
    private let log: VerboseLog
    private let now: () -> Int64
    private let appBuild: String

    /// The time of the newest message the last `run` read. A run that does not commit
    /// leaves the preferences alone; a repair writes this once its copy is accepted.
    public private(set) var readUpTo: Int64 = 0
    /// When the last `run` started: history put in before then was read by it.
    public private(set) var startedAt: Int64 = 0

    /// - Parameter appBuild: the app's build number (`CFBundleVersion`; Android's version
    ///   code), part of the fingerprint so the first scan after an update reads everything.
    /// - Parameter inbox: the messages received at or after a moment (0 for all), newest first.
    public init(prefs: Prefs, store: Store, log: VerboseLog = Verbose.shared, appBuild: String = "0",
                now: @escaping () -> Int64 = { Prefs.nowMillis() }, inbox: @escaping (Int64) -> [RawSms]) {
        self.prefs = prefs
        self.store = store
        self.inbox = inbox
        self.log = log
        self.appBuild = appBuild
        self.now = now
    }

    /// A message that parsed cleanly, held until accounts are known.
    private struct ParsedMsg {
        let id: String
        let msg: RawSms
        let result: SmsParser.Parsed
    }

    /// One message the reader got to, with what is needed to decide what it was.
    private struct Read {
        let id: String
        let msg: RawSms
        var result: SmsParser.Result
        /// Amount, balance and account, whichever way the money went; nil with no amount.
        var facts: SmsParser.Parsed?
        let key: String
        let trusted: Bool
        /// Where its kind keeps its facts, when that is known.
        var fields: TemplateFields?

        func point() -> BalanceChain.Point? { facts.flatMap { ScanEngine.pointOf(id, msg.sender, msg.atMillis, $0) } }
    }

    /// A stored record read back for its balance.
    private struct Anchor {
        let txn: Txn
        let facts: SmsParser.Parsed
    }

    /// - Parameter full: read the whole range again rather than only what is new: the only
    ///   pass that notices a message gone from the inbox, and the only one that re-reads
    ///   old records.
    /// - Parameter commit: write what the run read up to, and what it read with, to the
    ///   preferences. A repair's run into a copy of the store does not: nothing changes
    ///   until the copy is accepted.
    /// What a pass started now would read, without reading anything (iOS: the capture
    /// action reads a new message at once only when the pass would read only what is new).
    public func plan(full: Bool = false) -> ScanWindow.Plan {
        window(full: full, at: now()).plan
    }

    private func window(full: Bool, at startedAt: Int64) -> (months: Int, freshStart: Int64, since: Int64,
                                                             fingerprint: String, plan: ScanWindow.Plan) {
        let months = prefs.scanRangeMonths
        let rolling: Int64 = months <= 0 ? 0 : ScanEngine.monthsBefore(startedAt, months)
        // Two floors, and the later one wins: a rolling window would undo a fresh start.
        let freshStart = prefs.scanSinceMillis
        let since = max(rolling, freshStart)
        // What the stored records were produced with: if any of it changed, they are stale.
        let fingerprint = fingerprintOf()
        let plan = ScanWindow.plan(full: full, sinceMillis: since, highWaterMillis: prefs.scanHighWaterMillis,
                                   storedFingerprint: prefs.scanFingerprint, fingerprint: fingerprint,
                                   overlapMillis: Prefs.SCAN_OVERLAP_MILLIS,
                                   historyAdded: prefs.scanHistoryAddedAt > 0)
        return (months, freshStart, since, fingerprint, plan)
    }

    @discardableResult
    public func run(full: Bool = false, commit: Bool = true, onProgress: (Progress) -> Void = { _ in }) -> ScanSummary {
        let startedAt = now()
        self.startedAt = startedAt
        let (months, freshStart, since, fingerprint, plan) = window(full: full, at: startedAt)
        let readEverything = plan.readEverything
        let from = plan.fromMillis

        log.scan(key: "scanlog_started")
        log.scan(key: "scanlog_mode")
        if since == 0 {
            log.scan(key: "scanlog_range_all")
        } else if since == freshStart {
            log.scan(key: "scanlog_range_fresh", fmtDate(freshStart))
        } else {
            log.scan(key: "scanlog_range_months", log.count("count_months", months), fmtDate(since))
        }
        log.scan(key: "scanlog_kw_out", prefs.expenseKeywords.joined(separator: ", "))
        log.scan(key: "scanlog_kw_in", prefs.incomeKeywords.joined(separator: ", "))
        let allowlistOn = prefs.senderFilterEnabled
        let byName: (String, String) -> Bool = { $0.kCompare($1) < 0 }
        var allowlist = Set(prefs.senderAllowlist.map { $0.lowercased() })
        let bankOnly = prefs.bankSendersOnly
        if allowlistOn {
            log.scan(key: "scanlog_allowlist_on", prefs.senderAllowlist.kSortedWith(byName).joined(separator: ", "))
        } else if bankOnly {
            log.scan(key: "scanlog_bank_first")
            if !allowlist.isEmpty {
                log.scan(key: "scanlog_approved_senders", prefs.senderAllowlist.kSortedWith(byName).joined(separator: ", "))
            }
        } else {
            log.scan(key: "scanlog_filters_off")
        }

        switch plan.reason {
        case .ASKED: log.scan(key: "scanlog_reason_asked")
        case .RULES_CHANGED: log.scan(key: "scanlog_reason_rules")
        case .NOTHING_READ_YET: log.scan(key: "scanlog_reason_first")
        case .HISTORY_ADDED: log.scan(key: "scanlog_reason_history") // iOS only: IOS.xcstrings
        case .ONLY_WHAT_IS_NEW:
            log.scan(key: "scanlog_reason_new", fmtDateTime(from),
                     log.count("count_hours", Int(Prefs.SCAN_OVERLAP_MILLIS / 3_600_000)))
        }

        let tQuery0 = now()
        let messages = inbox(from)
        let queryMs = now() - tQuery0
        let seenSenders = Set(messages.map(\.sender))
        log.scan(key: "scanlog_inbox_query", log.count("count_messages", messages.count),
                 log.count("count_senders", seenSenders.count), queryMs)

        let parser = SmsParser(expenseKeywords: prefs.expenseKeywords, incomeKeywords: prefs.incomeKeywords,
                               defaultCurrency: prefs.defaultCurrency)
        let rules = store.rules
        let mutedTemplates = Set(store.muted.map(\.template))
        let neededTemplates = store.needed
        if !mutedTemplates.isEmpty {
            log.scan(key: "scanlog_muted_kinds", log.count("count_dismissed_kinds", mutedTemplates.count))
        }
        var parsedMsgs: [ParsedMsg] = []
        var parsedIds = Set<String>()
        // Messages of a kind the user taught are moves between their own accounts.
        var taughtTransfers = Set<String>()
        // Messages of a kind the user taught to land in one account.
        var taughtAccounts: [String: String] = [:]
        var reviews: [ReviewItem] = []
        var skipped = 0, matched = 0, needsReview = 0, autoDismissed = 0, duplicates = 0
        var skipLinesLogged = 0, recordLinesLogged = 0
        var reversals: [Reversal] = []
        var learnedReads = 0

        // A record is described in about a dozen lines; past the cap records are still
        // made and counted, just no longer each described.
        func logRecord(_ text: String, _ kind: LogLine.Kind = .INFO) {
            if recordLinesLogged < ScanEngine.MAX_RECORD_LINES {
                log.log(kind, text)
                recordLinesLogged += 1
            } else if recordLinesLogged == ScanEngine.MAX_RECORD_LINES {
                log.scan(key: "scanlog_more_records")
                recordLinesLogged += 1
            }
        }

        func logSkip(_ text: String) {
            if skipLinesLogged < ScanEngine.MAX_SKIP_LINES {
                log.skip(text)
                skipLinesLogged += 1
            } else if skipLinesLogged == ScanEngine.MAX_SKIP_LINES {
                log.skip(key: "scanlog_more_skips")
                skipLinesLogged += 1
            }
        }

        // The accounts already known: a sender that holds one of them is a bank.
        let existingAccounts = store.accounts

        // An earlier version approved any sender whose message happened to parse. Drop the
        // ones that hold no account and look nothing like a bank. Once only.
        if commit && !allowlist.isEmpty && !prefs.allowlistCleaned {
            let bogus = allowlist.filter { name in
                !(Banks.looksLikeBank(name) || AccountDiscovery.isKnownSender(existingAccounts, name))
            }
            if !bogus.isEmpty {
                prefs.senderAllowlist = prefs.senderAllowlist.filter { !bogus.contains($0.lowercased()) }
                allowlist.subtract(bogus)
                log.scan(key: "scanlog_removed_bogus", log.count("count_approved_senders", bogus.count),
                         bogus.kSortedWith(byName).joined(separator: ", "))
            }
        }
        if commit { prefs.allowlistCleaned = true }

        // ── stage 1: read every message ──
        //
        // An incremental scan is only the truth about the messages it read, so the store
        // is told which those were. Nil for a full pass.
        var examined: Set<String>? = readEverything ? nil : []
        let tParse0 = now()
        let excluded = Set(prefs.excludedSenders.map { $0.kTrim.lowercased() })
        var reads: [Read] = []
        let placed = store.fields
        // What the gate leaves out is still looked at, never recorded.
        var leftOut: [(String, [MoneySenders.Seen])] = []
        var leftOutAt: [String: Int] = [:]
        var leftOutNames: [String: String] = [:]
        func lookAtLeftOut(_ msg: RawSms, _ msgId: String) {
            let key = msg.sender.kTrim.lowercased()
            if leftOutNames[key] == nil { leftOutNames[key] = msg.sender.kTrim }
            let seen = MoneySenders.seen(msgId, msg.atMillis, msg.body, parser)
            if let i = leftOutAt[key] { leftOut[i].1.append(seen) } else {
                leftOutAt[key] = leftOut.count
                leftOut.append((key, [seen]))
            }
        }
        for (index, msg) in messages.enumerated() {
            if index % 25 == 0 { onProgress(Progress(index, messages.count)) }
            // Before any filter, or a message a changed sender rule now excludes would keep a
            // record nothing re-read.
            let msgId = ScanEngine.hashOf(msg)
            examined?.insert(msgId)
            let lower = msg.sender.lowercased()

            // The user said this sender is not their bank.
            if excluded.contains(msg.sender.kTrim.lowercased()) {
                skipped += 1
                logSkip(log.str("scanlog_skip_excluded", msg.sender))
                continue
            }
            // People send from phone numbers; never read unless approved.
            if SenderLists.isPhoneNumber(msg.sender) && !allowlist.contains(lower) {
                skipped += 1
                logSkip(log.str("scanlog_skip_numeric", msg.sender))
                continue
            }
            // Advertisers send offers and draws, even under a bank's name.
            if SenderLists.isAdvertSender(msg.sender) && !allowlist.contains(lower) {
                skipped += 1
                logSkip(log.str("scanlog_skip_advert_sender", msg.sender))
                continue
            }
            if allowlistOn && !allowlist.contains(lower) {
                lookAtLeftOut(msg, msgId)
                skipped += 1
                logSkip(log.str("scanlog_skip_not_allowlisted", msg.sender))
                continue
            }
            // Bank gate: only a bank can move money in a bank account. "A bank" is a bank-like
            // name, a sender holding one of the user's accounts, or one they approved.
            let bankSender = Banks.looksLikeBank(msg.sender) || allowlist.contains(lower) ||
                AccountDiscovery.isKnownSender(existingAccounts, msg.sender)
            if bankOnly && !bankSender {
                lookAtLeftOut(msg, msgId)
                skipped += 1
                logSkip(log.str("scanlog_skip_not_bank", msg.sender))
                continue
            }
            let key = Skeleton.of(msg.sender, msg.body)
            let fields = placed[key]
            let result = parser.parse(msg.body, fields)
            reads.append(Read(id: msgId, msg: msg, result: result, facts: factsOf(parser, msg.body, result, fields),
                              key: key, trusted: !bankOnly || bankSender, fields: fields))
        }

        // ── stage 1a: where each kind keeps its amount and its balance ──
        let learnedFields = FieldInference.infer(reads.compactMap { r -> FieldInference.Sample? in
            guard let facts = r.facts, r.trusted, placed[r.key]?.taught != true else { return nil }
            let amounts = parser.amountChoices(r.msg.body)
            guard amounts.count >= 2 else { return nil }
            let amountAt = FieldInference.indexOf(amounts, facts.amountMinor, facts.currency)
            return FieldInference.Sample(key: r.key, atMillis: r.msg.atMillis, amounts: amounts, readAmount: amountAt,
                                         readBalance: FieldInference.indexOf(amounts, facts.balanceMinor, facts.balanceCurrency, not: amountAt))
        })
        if !learnedFields.isEmpty {
            log.scan(key: "scanlog_fields_learned", learnedFields.count)
            for k in reads.indices {
                guard let fields = learnedFields[reads[k].key] else { continue }
                let result = parser.parse(reads[k].msg.body, fields)
                reads[k].result = result
                reads[k].facts = factsOf(parser, reads[k].msg.body, result, fields)
                reads[k].fields = fields
            }
        }

        // ── stage 1b: the senders left out, and what they showed ──
        func stillLeftOut(_ sender: String) -> Bool {
            let key = sender.kTrim.lowercased()
            if excluded.contains(key) || SenderLists.isPhoneNumber(sender) || SenderLists.isAdvertSender(sender) { return false }
            if allowlistOn { return !allowlist.contains(sender.lowercased()) }
            let bank = Banks.looksLikeBank(sender) || allowlist.contains(sender.lowercased()) ||
                AccountDiscovery.isKnownSender(existingAccounts, sender)
            return bankOnly && !bank
        }
        let earlierList = readEverything ? [] : store.senderEvidence
        var earlierEvidence: [String: SenderEvidence] = [:]
        for e in earlierList { earlierEvidence[e.sender.kTrim.lowercased()] = e }
        let senderEvidence = (earlierList.filter { leftOutAt[$0.sender.kTrim.lowercased()] == nil }.kDistinctBy { $0.sender.kTrim.lowercased() } +
            leftOut.map { key, seen in MoneySenders.evidence(leftOutNames[key]!, seen, earlierEvidence[key]) })
            .filter { stillLeftOut($0.sender) }
        let offered = senderEvidence.filter(\.looksLikeMoney)
        if !offered.isEmpty {
            log.scan(key: "scanlog_money_senders", offered.map(\.sender).joined(separator: ", "))
        }

        // ── stage 1c: what the user taught, and what the inbox proves ──
        //
        // The user's answer about a kind, a balance that moved by exactly the amount, and a
        // kind whose balances proved its direction all come before the words.
        let labels = store.labels
        let anchors = readEverything ? [] : anchorsFor(reads, parser, placed)
        let chains = BalanceChain.chain(reads.compactMap { $0.point() } +
            anchors.compactMap { ScanEngine.pointOf($0.txn.id, $0.txn.sender, $0.txn.atMillis, $0.facts) })
        let proven = chains.directions
        let sightings = reads.map { r in
            TemplateInference.Observation(key: r.key, sender: r.msg.sender, messageId: r.id, atMillis: r.msg.atMillis,
                                          body: r.msg.body, read: r.result.parsed?.direction, proven: proven[r.id],
                                          selfTransfer: r.result.parsed?.selfTransferTo != nil,
                                          skipped: r.result.skipped != nil, hasAmount: r.facts != nil)
        }
        // Kotlin keeps these maps in the order their kinds were met; so do these lists.
        let sightingKeys = sightings.map(\.key).kDistinct()
        let stored = store.templates
        var known: [String: TemplateStat] = [:]
        var knownOrder: [String] = []
        for t in stored where known[t.key] == nil { known[t.key] = t; knownOrder.append(t.key) }
        let firstPass = TemplateInference.infer(sightings)
        for key in sightingKeys {
            guard let t = firstPass[key] else { continue }
            if let old = known[key] { known[key] = TemplateInference.merge(old, t) } else { known[key] = t; knownOrder.append(key) }
        }
        let learner = WordLearner.train(knownOrder.map { known[$0]! }, labels)
        if learner.size > 0 { log.scan(key: "scanlog_learned_words", learner.size) }
        let templates = TemplateInference.infer(sightings, learner.guess)
        if !proven.isEmpty { log.scan(key: "scanlog_proven", log.count("count_messages", proven.count)) }
        let provenTemplates = templates.values.filter(TemplateInference.isProven).count
        if provenTemplates > 0 { log.scan(key: "scanlog_proven_kinds", provenTemplates) }
        if !labels.isEmpty { log.scan(key: "scanlog_taught_kinds", labels.count) }

        // What earlier passes proved still holds when this short one could not prove it.
        var earlier: [String: TemplateStat] = [:]
        for t in stored where earlier[t.key] == nil { earlier[t.key] = t }
        for r in reads {
            let msg = r.msg
            let msgId = r.id
            let template = templates[r.key].flatMap { TemplateInference.isProven($0) ? $0 : nil }
                ?? earlier[r.key].flatMap { TemplateInference.isProven($0) ? $0 : nil }
                ?? templates[r.key]
            let label = labels[r.key]
            // Never for a kind the user dismissed, or a sender read only because one of its
            // kinds was wanted once.
            let result = decide(r, label, proven[r.id], template, parser,
                                r.trusted && !mutedTemplates.contains(r.key) ? learner : nil)
            if result.parsed?.trace.last?.id == "trace_learned" { learnedReads += 1 }
            // A payment taken back: nothing to record, but the payment must stop counting.
            if result.skipped != nil && r.trusted, let p = parser.reversalOf(msg.body) {
                reversals.append(Reversal(msgId, msg.sender, msg.atMillis, p.amountMinor, p.currency))
            }
            if label?.kind == .TRANSFER && result.parsed != nil { taughtTransfers.insert(msgId) }
            if let id = label?.accountId, existingAccounts.contains(where: { $0.id == id }), result.parsed != nil {
                taughtAccounts[msgId] = id
            }
            switch result {
            case .skipped(let note):
                skipped += 1
                logSkip(log.str("scanlog_skip_reason", msg.sender, note.text(log)))
            case .needsReview(let review):
                let template = r.key
                if !r.trusted && !neededTemplates.contains(template) {
                    skipped += 1
                    logSkip(log.str("scanlog_skip_unparsable", msg.sender))
                    continue
                }
                matched += 1
                if mutedTemplates.contains(template) {
                    autoDismissed += 1
                    logSkip(log.str("scanlog_skip_auto_dismissed", msg.sender))
                    reviews.append(ReviewItem(id: msgId, atMillis: msg.atMillis, sender: msg.sender, body: msg.body,
                                              reason: review.reason, state: ReviewItem.STATE_DISMISSED,
                                              amountMinor: review.amountMinor, currency: review.currency,
                                              suggestedWords: review.suggestedWords))
                    continue
                }
                needsReview += 1
                log.fail(key: "scanlog_could_not_read", msg.sender, fmtDateTime(msg.atMillis),
                         ReviewReason.reasonText(review.reason, log))
                for note in review.trace { log.fail(key: "scanlog_trace", note.text(log)) }
                if !r.trusted { log.fail(key: "scanlog_kept_by_history") }
                log.fail(key: "scanlog_added_to_review")
                reviews.append(ReviewItem(id: msgId, atMillis: msg.atMillis, sender: msg.sender, body: msg.body,
                                          reason: review.reason, amountMinor: review.amountMinor,
                                          currency: review.currency, suggestedWords: review.suggestedWords))
            case .parsed(let parsed):
                matched += 1
                if parsedIds.contains(msgId) {
                    duplicates += 1
                    logSkip(log.str("scanlog_skip_duplicate", msg.sender))
                    continue
                }
                parsedIds.insert(msgId)
                parsedMsgs.append(ParsedMsg(id: msgId, msg: msg, result: parsed))
            }
        }

        if learnedReads > 0 { log.scan(key: "scanlog_learned_reads", learnedReads) }

        let parseMs = now() - tParse0
        onProgress(Progress(messages.count, messages.count, "scan_phase_accounts"))

        // ── stage 2: accounts ──
        // Discovery runs on every scan: a bank that has never texted before owns no
        // account yet. Accounts already known are left as they are.
        var accounts = existingAccounts
        let observations = AccountDiscovery.resolveMaskedTails(
            parsedMsgs.map { pm in
                // One taught to an account is placed already, so it founds no account.
                observationOf(pm.msg.sender, pm.msg.atMillis, pm.result, pm.result.direction,
                              chains.lineOf[pm.id], taughtAccounts[pm.id])
            } + anchors.map { a in
                observationOf(a.txn.sender, a.txn.atMillis, a.facts, a.txn.type == .INCOME ? .INCOME : .EXPENSE,
                              chains.lineOf[a.txn.id], a.txn.accountId)
            })
        // Each message's account number as the bank's messages settle it, for routing.
        var settledTail: [String: String] = [:]
        for (i, pm) in parsedMsgs.enumerated() { if let t = observations[i].accountTail { settledTail[pm.id] = t } }
        // Accounts an earlier reading made of a reference or the other party's number. A
        // pass over everything runs every rule; any pass runs those one message can prove.
        if !accounts.isEmpty && !observations.isEmpty {
            let foreign = readEverything ? AccountDiscovery.foreignAccounts(accounts, observations)
                : AccountDiscovery.headFolds(accounts, observations)
            for fromId in foreign.keys.kSortedWith(byName) {
                let intoId = foreign[fromId]!
                let fromName = accounts.first { $0.id == fromId }?.displayName ?? fromId
                let intoName = accounts.first { $0.id == intoId }?.displayName ?? intoId
                store.mergeAccount(fromId, into: intoId)
                log.ok(key: "scanlog_account_folded", fromName, intoName)
            }
            if !foreign.isEmpty { accounts = store.accounts }
            let renumbered = AccountDiscovery.renumbered(accounts, observations, full: readEverything)
            for id in renumbered.keys.kSortedWith(byName) {
                let last4 = renumbered[id]!
                let name = accounts.first { $0.id == id }?.displayName ?? id
                store.renumberAccount(id, last4)
                log.ok(key: "scanlog_account_renumbered", name, last4)
            }
            if !renumbered.isEmpty { accounts = store.accounts }
        }
        if !parsedMsgs.isEmpty {
            let found = AccountDiscovery.proposeMissing(accounts, observations)
            if !found.isEmpty {
                let firstRun = accounts.isEmpty
                accounts += found
                store.replaceAccounts(accounts)
                log.scan(key: firstRun ? "scanlog_accounts_found" : "scanlog_new_accounts")
                for a in found {
                    let tail = a.last4.map { log.str("scanlog_account_tail", $0) } ?? ""
                    if a.needsBalance {
                        log.ok(key: "scanlog_account_needs_balance", a.displayName, a.currency, tail)
                    } else {
                        log.ok(key: "scanlog_account_opening", a.displayName, a.currency, tail,
                               Money.format(a.openingBalanceMinor, a.currency), fmtDateTime(a.openingAtMillis))
                    }
                }
                log.scan(key: firstRun ? "scanlog_check_on_home" : "scanlog_new_bank")
            }
        }

        onProgress(Progress(0, parsedMsgs.count, "scan_phase_building", "scan_noun_records"))
        // ── stage 3: build records, routed to an account ──
        var txns: [Txn] = []
        var hinted = Set<String>()
        // txnId -> the bank's own transaction time, which proves two messages are one movement.
        var bankStamps: [String: String] = [:]
        var unrouted = 0, skippedNonBank = 0, built = 0
        // Which account each balance line is.
        let lineAccounts = AccountDiscovery.lineAccounts(accounts, observations)
        for pm in parsedMsgs {
            if built % 200 == 0 { onProgress(Progress(built, parsedMsgs.count, "scan_phase_building", "scan_noun_records")) }
            built += 1
            let result = pm.result
            // Where the user said this kind of message moves money, while that account is here.
            let taughtAccount = taughtAccounts[pm.id].flatMap { id in accounts.contains { $0.id == id } ? id : nil }
            // A sender that owns none of the user's accounts cannot have moved their money.
            if taughtAccount == nil && !accounts.isEmpty && !AccountDiscovery.isKnownSender(accounts, pm.msg.sender) {
                logRecord(log.str("scanlog_msg_header", pm.msg.sender, fmtDateTime(pm.msg.atMillis)))
                logRecord(log.str("scanlog_not_your_bank"))
                skippedNonBank += 1
                continue
            }
            let tail = settledTail[pm.id] ?? result.accountTail
            let accountId = taughtAccount
                ?? (result.tailIsCard ? nil : tail.flatMap { AccountDiscovery.ownerOf(accounts, pm.msg.sender, $0) })
                ?? chains.lineOf[pm.id].flatMap { lineAccounts[$0] }
                ?? AccountDiscovery.routeTo(accounts, pm.msg.sender, tail, tailIsCard: result.tailIsCard)
            if accountId == nil { unrouted += 1 }
            if result.transferHint { hinted.insert(pm.id) }
            if let stamp = result.bankStamp { bankStamps[pm.id] = pm.msg.sender.kTrim.lowercased() + "|" + stamp }
            // A message naming both ends is already a whole transfer.
            let selfTo = result.selfTransferTo
                .flatMap { AccountDiscovery.routeTo(accounts, pm.msg.sender, $0) }
                .flatMap { $0 != accountId ? $0 : nil }
            let cat = Categorizer.categorize(result.direction, result.merchant, pm.msg.body, rules, sender: pm.msg.sender)
            let taughtTransfer = taughtTransfers.contains(pm.id)
            let type: TxnType = selfTo != nil || taughtTransfer ? .TRANSFER : TxnType.of(result.direction)
            // A taught transfer names only the account that texted: money arriving puts it at
            // the receiving end.
            let arriving = taughtTransfer && selfTo == nil && result.direction == .INCOME
            // Money spent abroad is counted in the account's currency; what the bank charged
            // stays on the record beside it.
            let homeCurrency = accounts.first { $0.id == accountId }?.currency ?? prefs.defaultCurrency
            let converted = result.currency != homeCurrency
                ? Currencies.convert(result.amountMinor, from: result.currency, to: homeCurrency) : nil
            logRecord(log.str("scanlog_msg_header", pm.msg.sender, fmtDateTime(pm.msg.atMillis)))
            for note in result.trace { logRecord(log.str("scanlog_trace", note.text(log))) }
            if let converted {
                logRecord(log.str("scanlog_converted", Money.format(result.amountMinor, result.currency),
                                  Money.format(converted, homeCurrency)))
            }
            logRecord(log.str("scanlog_category", Categories.byId(cat.categoryId).name, cat.source.text(log)))
            logRecord(log.str("scanlog_account",
                              accounts.first { $0.id == accountId }?.displayName ?? log.str("scanlog_account_unmatched")))
            let shownAmount = converted ?? result.amountMinor
            let shownCurrency = converted != nil ? homeCurrency : result.currency
            if type == .TRANSFER {
                logRecord(log.str("scanlog_recorded_transfer", Money.format(shownAmount, shownCurrency)), .OK)
            } else {
                logRecord(log.str("scanlog_recorded", Money.formatSigned(shownAmount, shownCurrency, expense: type == .EXPENSE),
                                  result.confidence), .OK)
            }
            let fromAccount: String? = type == .INCOME || arriving ? nil : accountId
            let toAccount: String?
            switch type {
            case .TRANSFER: toAccount = selfTo ?? (arriving ? accountId : nil)
            case .INCOME: toAccount = accountId
            default: toAccount = nil
            }
            txns.append(Txn(id: pm.id, atMillis: pm.msg.atMillis, amountMinor: shownAmount, currency: shownCurrency,
                            type: type, fromAccountId: fromAccount, toAccountId: toAccount, merchant: result.merchant,
                            sender: pm.msg.sender, body: pm.msg.body,
                            categoryId: type == .TRANSFER ? Categories.TRANSFER_ID : cat.categoryId,
                            categorySource: "auto", confidence: result.confidence,
                            originalAmountMinor: converted != nil ? result.amountMinor : nil,
                            originalCurrency: converted != nil ? result.currency : nil))
        }

        onProgress(Progress(txns.count, txns.count, "scan_phase_transfers", "scan_noun_records"))
        // ── stage 4: nominate transfers ──
        let proposals = TransferMatcher.propose(txns, hintedIds: hinted, accounts: accounts, bankStamps: bankStamps)
        if !proposals.isEmpty {
            log.scan(key: "scanlog_transfers_header")
            for p in proposals {
                log.scan(key: "scanlog_transfer_pair", Money.format(p.amountMinor, p.currency),
                         accountName(accounts, p.fromAccountId), accountName(accounts, p.toAccountId), fmtDateTime(p.atMillis))
            }
            log.scan(key: prefs.autoConfirmTransfers ? "scanlog_transfers_auto" : "scanlog_transfers_manual")
        }

        var summary = ScanSummary(at: now(), tookMs: 0, scanned: messages.count, matched: matched, parsed: txns.count,
                                  review: needsReview, skipped: skipped, transfers: proposals.count)
        onProgress(Progress(txns.count, txns.count, "scan_phase_saving", "scan_noun_records"))
        let tStore0 = now()
        var saved = summary
        saved.tookMs = now() - startedAt
        store.applyScan(txns, proposals: proposals, newReviews: reviews, seenSenders: seenSenders, summary: saved,
                        examinedIds: examined,
                        templates: sightingKeys.compactMap { templates[$0] },
                        senderEvidence: senderEvidence, learnedFields: learnedFields, reversals: reversals)
        let storeMs = now() - tStore0
        let took = now() - startedAt

        // The high-water mark moves only after the store has taken the work.
        readUpTo = messages.map(\.atMillis).max() ?? 0
        if commit {
            prefs.scanHighWaterMillis = max(prefs.scanHighWaterMillis, readUpTo)
            prefs.scanFingerprint = fingerprint
            // Everything was read, so history added before this pass began is in. History
            // added while it ran may have been missed: that keeps its mark for the next pass.
            if prefs.scanHistoryAddedAt <= startedAt { prefs.scanHistoryAddedAt = 0 }
        }

        log.scan(key: "scanlog_finished", String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), Double(took) / 1000))
        log.scan(key: "scanlog_time", queryMs, parseMs, storeMs)
        log.scan(key: "scanlog_summary", summary.scanned, summary.matched, summary.parsed,
                 duplicates > 0 ? log.str("scanlog_summary_dupes", log.count("count_duplicates", duplicates)) : "",
                 summary.review, summary.skipped)
        if needsReview > 0 { log.scan(key: "scanlog_needs_review", log.count("count_messages", needsReview)) }
        if skippedNonBank > 0 { log.scan(key: "scanlog_non_bank", log.count("count_messages", skippedNonBank)) }
        if unrouted > 0 { log.scan(key: "scanlog_unrouted", log.count("count_records", unrouted)) }
        if autoDismissed > 0 { log.scan(key: "scanlog_auto_dismissed", log.count("home_unreadable_messages", autoDismissed)) }
        log.scan(key: "scanlog_skipped_note")
        log.flush()
        summary.tookMs = took
        return summary
    }

    /// Everything that decides what a stored record would say if it were read again. Any
    /// change means every stored record could read differently, so the inbox is read again.
    /// Not a hash as a whole: it is worth being able to look at.
    public func fingerprint() -> String { fingerprintOf() }

    func fingerprintOf() -> String {
        let byName: (String, String) -> Bool = { $0.kCompare($1) < 0 }
        func text(_ v: Any?) -> String { v.map { "\($0)" } ?? "null" }
        let labels = store.labels
        let taught = labels.keys.kSortedWith(byName).map { key -> String in
            let l = labels[key]!
            return key + "=" + l.kind.rawValue + (l.accountId.map { "@" + $0 } ?? "")
        }.joined(separator: ",")
        let fields = store.fields
        let placed = fields.keys.kSortedWith(byName).map { key -> String in
            let f = fields[key]!
            return key + "=" + text(f.amount) + "/" + text(f.balance) + "/" + text(f.shopAfter) + String(f.shopAfterNth) +
                "/" + text(f.shopUntil) + "/" + String(f.noShop)
        }.joined(separator: ",")
        return [
            "v\(SmsParser.VERSION)",
            // Every update reads the inbox again: a change to how messages are read does not
            // always come with a version above, and records read the old way stayed so.
            "app=\(appBuild)",
            prefs.expenseKeywords.kSortedWith(byName).joined(separator: ","),
            prefs.incomeKeywords.kSortedWith(byName).joined(separator: ","),
            prefs.defaultCurrency,
            "range=\(prefs.scanRangeMonths)",
            "fresh=\(prefs.scanSinceMillis)",
            "bankOnly=\(prefs.bankSendersOnly)",
            "allowOnly=\(prefs.senderFilterEnabled)",
            prefs.senderAllowlist.map { $0.lowercased() }.kSortedWith(byName).joined(separator: ","),
            // A corrected exchange rate changes what every converted record is worth.
            "fx=" + Currencies.fingerprint(),
            "skeleton=\(Skeleton.VERSION)",
            "accounts=\(AccountDiscovery.VERSION)",
            "cats=\(Categorizer.VERSION)",
            "excluded=" + prefs.excludedSenders.map { $0.lowercased() }.kSortedWith(byName).joined(separator: ","),
            // Hashed, as Kotlin's Int.toString(16): there can be hundreds of templates.
            "taught=" + String(Int(taught.kHashCode), radix: 16),
            "fields=" + String(Int(placed.kHashCode), radix: 16),
        ].joined(separator: "|")
    }

    /// The newest stored records of every bank this pass heard from, read back, so a new
    /// message still finds the balance line it continues.
    private func anchorsFor(_ reads: [Read], _ parser: SmsParser, _ placed: [String: TemplateFields]) -> [Anchor] {
        let senders = Set(reads.map { $0.msg.sender.kTrim.lowercased() })
        let readIds = Set(reads.map(\.id))
        let candidates = store.txns.filter { t in
            !t.manual && t.legIds.isEmpty && !readIds.contains(t.id) && senders.contains(t.sender.kTrim.lowercased())
        }
        return groupBy(candidates) { $0.sender.kTrim.lowercased() }
            .flatMap { _, list in list.kSortedBy { -$0.atMillis }.prefix(ScanEngine.ANCHORS_PER_SENDER) }
            .compactMap { t in
                let direction: Direction = t.type == .INCOME ? .INCOME : .EXPENSE
                return parser.parseAs(t.body, direction, placed[Skeleton.of(t.sender, t.body)]).map { Anchor(txn: t, facts: $0) }
            }
    }

    private func observationOf(_ sender: String, _ at: Int64, _ f: SmsParser.Parsed, _ direction: Direction,
                               _ line: Int?, _ accountId: String? = nil) -> AccountDiscovery.Observation {
        // The balance says what the account holds; a purchase abroad says what the shop charged.
        AccountDiscovery.Observation(sender, f.accountTail, f.balanceCurrency ?? f.currency, f.balanceMinor, at,
                                     direction == .EXPENSE ? -f.amountMinor : f.amountMinor,
                                     tailIsCard: f.tailIsCard, line: line, accountId: accountId,
                                     head: f.tailIsCard ? nil : f.accountHead, groups: f.tailIsCard ? nil : f.accountGroups)
    }

    /// What one message was, strongest evidence first: what the user taught about its kind,
    /// what its own balance proves, what its kind's balances proved, and only then its words.
    private func decide(_ r: Read, _ label: TemplateLabel?, _ proven: Direction?, _ template: TemplateStat?,
                        _ parser: SmsParser, _ learner: WordLearner?) -> SmsParser.Result {
        let read = r.result
        if let label {
            let direction: Direction
            switch label.kind {
            case .NONE: return .skipped(ParseNote("skip_taught_none"))
            case .OUT: direction = .EXPENSE
            case .IN: direction = .INCOME
            // A transfer has no direction of its own: the balance, the words, or a debit.
            case .TRANSFER: direction = proven ?? read.parsed?.direction ?? .EXPENSE
            }
            return reread(r, direction, parser, ParseNote("trace_taught", [.note(ParseNote(kindWord(label.kind)))]))
        }
        if let proven {
            return reread(r, proven, parser, ParseNote("trace_proven", [.note(ParseNote(kindWord(MessageKind.of(proven))))]))
        }
        if let template, TemplateInference.isProven(template), let spread = template.guess?.direction {
            return reread(r, spread, parser, ParseNote("trace_kind_proven", [.note(ParseNote(kindWord(MessageKind.of(spread))))]))
        }
        // Nothing settles it and its words named no direction: what the settled kinds
        // taught about words may. Recorded, but less sure than anything above.
        if let review = read.needsReview, review.amountMinor != nil, let learner, let g = learner.guess(r.key) {
            let why = ParseNote("trace_learned", [.text(g.word), .note(ParseNote(kindWord(MessageKind.of(g.direction))))])
            return reread(r, g.direction, parser, why, ScanEngine.LEARNED_CONFIDENCE)
        }
        return read
    }

    /// Facts that do not depend on the direction, for a message whose words named none.
    private func factsOf(_ parser: SmsParser, _ body: String, _ result: SmsParser.Result, _ fields: TemplateFields?) -> SmsParser.Parsed? {
        switch result {
        case .parsed(let p): return p
        case .needsReview(let r): return r.amountMinor != nil ? parser.parseAs(body, .EXPENSE, fields) : nil
        case .skipped: return nil
        }
    }

    /// `r` read as `direction`, with `why` at the end of its trace.
    private func reread(_ r: Read, _ direction: Direction, _ parser: SmsParser, _ why: ParseNote,
                        _ confidence: Int = 100) -> SmsParser.Result {
        if var read = r.result.parsed, read.direction == direction {
            read.trace.append(why)
            read.confidence = confidence
            return .parsed(read)
        }
        // A message with no amount stays what it was.
        guard var again = parser.parseAs(r.msg.body, direction, r.fields) else { return r.result }
        if let read = r.result.parsed {
            log.info(key: "scanlog_overruled", r.msg.sender, log.str(kindWord(MessageKind.of(read.direction))))
        }
        again.trace.append(why)
        again.confidence = confidence
        return .parsed(again)
    }

    private func kindWord(_ kind: MessageKind) -> String {
        switch kind {
        case .OUT: return "log_word_out"
        case .IN: return "log_word_in"
        case .TRANSFER: return "label_transfer"
        case .NONE: return "kind_none"
        }
    }

    private func accountName(_ accounts: [Account], _ id: String?) -> String {
        accounts.first { $0.id == id }?.displayName ?? log.str("review_unassigned_account")
    }

    /// The identity of a message: same sender, same instant, same text, same record. The
    /// first 8 bytes of SHA-256 over "sender|millis|body" in UTF-8, as Android makes it,
    /// so a record's id - and everything keyed by it - is the same on both.
    public static func hashOf(_ m: RawSms) -> String {
        let bytes = Array(m.sender.utf8) + [0x7C] + Array(String(m.atMillis).utf8) + [0x7C] + Array(m.body.utf8)
        return SHA256.hex(SHA256.hash(bytes).prefix(8))
    }

    static func pointOf(_ id: String, _ sender: String, _ at: Int64, _ f: SmsParser.Parsed) -> BalanceChain.Point? {
        guard let balance = f.balanceMinor else { return nil }
        let tail = f.tailIsCard ? nil
            : f.accountGroups.map { $0.map { $0.kTakeLast(4) }.kDistinct().kSortedWith { $0.kCompare($1) < 0 }.joined(separator: "|") }
            ?? f.accountTail
        return BalanceChain.Point(id, sender, tail, at, f.amountMinor, f.currency, balance, f.balanceCurrency ?? f.currency)
    }

    /// `ZonedDateTime.now().minusMonths(months)` in the device's zone.
    static func monthsBefore(_ millis: Int64, _ months: Int) -> Int64 {
        let date = Date(timeIntervalSince1970: Double(millis) / 1000)
        let earlier = Calendar(identifier: .gregorian).date(byAdding: .month, value: -months, to: date) ?? date
        return Int64((earlier.timeIntervalSince1970 * 1000).rounded())
    }

    private func fmtDate(_ millis: Int64) -> String {
        Dates.pattern("dd MMM yyyy").string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }

    private func fmtDateTime(_ millis: Int64) -> String {
        Dates.pattern("dd MMM yyyy h:mm a").string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }
}
