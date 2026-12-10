import Foundation
import RiyalEngine

/// Review's answers (Android's `teach`, `dismissReview`, `resolveReview`, the transfer
/// decisions and their undos). Each says what it did in a notice, with Undo where the
/// answer can be taken back.
extension AppModel {

    // MARK: - Transfers to confirm

    func acceptTransfer(_ proposal: TransferProposal) {
        write { store in
            store.acceptTransfer(proposal)
            Verbose.shared.ok(key: "log_transfer_confirmed", Money.format(proposal.amountMinor, proposal.currency))
        }
        notices.show(Words.string("review_merged"))
    }

    func rejectTransfer(_ proposal: TransferProposal) {
        write { store in
            store.rejectTransfer(proposal)
            Verbose.shared.info(key: "log_transfer_rejected")
        }
        notices.show(Words.string("review_kept_separate"))
    }

    /// Pairs confirmed without asking, which never reach Review, so the page can say so.
    var autoConfirmedCount: Int {
        transfers.count { $0.state == TransferProposal.STATE_ACCEPTED }
    }

    // MARK: - Messages that could not be read

    /// What a kind of message is, answered in Review, and, for a sender that holds none of
    /// the user's accounts, which account its money moved in (`accountId`; nil leaves the
    /// scan to give the sender an account of its own). Every message like it is read again.
    func teach(_ item: ReviewItem, _ kind: MessageKind, accountId: String?, fields: TemplateFields?) {
        guard let store else { return }
        let key = Skeleton.of(item.sender, item.body)
        // What its kind was taught before, for Undo to put back.
        let beforeLabel = store.labels[key]
        let beforeFields = store.fields[key]
        let word = AppStrings().string(Self.wordKey(kind), [])
        let accountName = accountId.map { id in accounts.first { $0.id == id }?.displayName ?? id }
        var shown = fields
        shown?.taught = true
        shown?.atMillis = Prefs.nowMillis()
        let taught = shown
        Task {
            await Task.detached(priority: .userInitiated) {
                // Where its facts sit first, so the reading the label brings uses them.
                if let taught { store.setFields(key, taught) }
                store.setLabel(key, kind, accountId: accountId)
                Verbose.shared.ok(key: "log_taught", item.sender, word, 0)
                if let accountName { Verbose.shared.ok(key: "log_taught_account", accountName) }
                Verbose.shared.flush()
            }.value
            await scanFinished()
            startScan(showSheet: false, full: true)
        }
        notices.show(Words.string("review_taught"), action: Words.string("action_undo")) { [weak self] in
            self?.untaught(item, label: beforeLabel, fields: beforeFields)
        }
    }

    /// Undo of an answer: its kind goes back to what it was taught before, and the inbox is
    /// read again with that, once the answer's own reading is done.
    private func untaught(_ item: ReviewItem, label: TemplateLabel?, fields: TemplateFields?) {
        guard let store else { return }
        let key = Skeleton.of(item.sender, item.body)
        Task {
            await Task.detached(priority: .userInitiated) {
                if let label { store.setLabel(key, label.kind, accountId: label.accountId) } else { store.clearLabel(key) }
                if let fields { store.setFields(key, fields) } else { store.clearFields(key) }
                Verbose.shared.info(key: "log_taught_undone", item.sender)
                Verbose.shared.flush()
            }.value
            await scanFinished()
            startScan(showSheet: false, full: true)
        }
    }

    /// It was never a transaction. With `alsoSimilar`, every message written like it is
    /// dismissed too, now and later.
    func dismissReview(_ item: ReviewItem, alsoSimilar: Bool) {
        let template = Skeleton.of(item.sender, item.body)
        let similar = alsoSimilar
            ? reviews.count { $0.state == ReviewItem.STATE_PENDING && $0.id != item.id && Skeleton.of($0.sender, $0.body) == template }
            : 0
        write { store in
            let extra = store.dismissReview(item, smart: alsoSimilar)
            let v = Verbose.shared
            v.info(v.str("log_review_dismissed", item.sender, ReviewReason.reasonText(item.reason))
                + (alsoSimilar ? v.str("log_review_dismissed_smart", AppStrings().plural("count_similar_messages", extra)) : ""))
        }
        let text = similar > 0 ? Words.string("review_dismissed_plus_similar", similar)
            : alsoSimilar ? Words.string("review_dismissed_future") : Words.string("review_dismissed_one")
        notices.show(text, action: Words.string("action_undo")) { [weak self] in
            self?.restoreReview(item, quietly: true)
        }
    }

    /// Back to Review, with the similar ones dismissed with it.
    func restoreReview(_ item: ReviewItem, quietly: Bool = false) {
        write { store in
            let extra = store.restoreReview(item)
            let v = Verbose.shared
            v.info(v.str("log_review_restored")
                + (extra > 0 ? v.str("log_review_restored_extra", AppStrings().plural("count_similar_messages", extra)) : ""))
        }
        if !quietly { notices.show(Words.string("review_restored")) }
    }

    /// A message recorded by hand from Review: it becomes a record of the user's, in the
    /// account's currency as any record. With `learnSimilar`, messages like it always reach
    /// Review.
    func resolveReview(_ item: ReviewItem, amountMinor: Int64, currency: String, type: TxnType, merchant: String?,
                       categoryId: String, from: String?, to: String?, learnSimilar: Bool) {
        let counted = countedIn(amountMinor, currency, type == .INCOME ? to : from)
        let txn = Txn(
            id: "man-" + item.id, atMillis: item.atMillis,
            amountMinor: counted.amountMinor, currency: counted.currency, type: type,
            fromAccountId: from, toAccountId: to, merchant: merchant,
            sender: item.sender, body: item.body, categoryId: categoryId,
            categorySource: "user", confidence: 100, manual: true,
            originalAmountMinor: counted.originalAmountMinor, originalCurrency: counted.originalCurrency
        )
        write { store in
            store.resolveReview(item.id, txn, learn: learnSimilar)
            let v = Verbose.shared
            v.ok(v.str("log_review_resolved", Money.format(amountMinor, currency), Categories.byId(categoryId).name)
                + (learnSimilar ? v.str("log_review_resolved_learn") : ""))
        }
        notices.show(Words.string("review_recorded"), action: Words.string("action_undo")) { [weak self] in
            self?.write { store in
                store.unresolveReview(item.id, "man-" + item.id)
                Verbose.shared.info(key: "log_review_unresolved", item.sender)
            }
        }
    }

    /// An amount as a record counts it: in the currency of the account it touches, or the
    /// app's own when it touches none, and what it was typed in when that differs
    /// (Android's `countedIn`).
    func countedIn(_ amountMinor: Int64, _ currency: String, _ accountId: String?)
        -> (amountMinor: Int64, currency: String, originalAmountMinor: Int64?, originalCurrency: String?) {
        let home = accounts.first { $0.id == accountId }?.currency ?? prefs.defaultCurrency
        guard currency != home, let converted = Currencies.convert(amountMinor, from: currency, to: home) else {
            return (amountMinor, currency, nil, nil)
        }
        return (converted, home, amountMinor, currency)
    }
}
