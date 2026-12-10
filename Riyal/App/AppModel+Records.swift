import Foundation
import RiyalEngine

/// What a record's swipe does, shared by every list that draws one (Android's
/// `TxnRowActions.kt` and the view model's `archiveTxn`/`ignoreTxn`), so archiving from
/// Transactions and archiving from a category say and do the same thing.
extension AppModel {

    /// Puts a record out of every figure, or brings it back, with Undo on the notice.
    func archive(_ txn: Txn, _ archive: Bool) {
        setArchived(txn, archive)
        notices.show(Words.string(archive ? "row_archived" : "row_unarchived"),
                     action: Words.string("action_undo")) { [weak self] in
            self?.setArchived(txn, !archive)
        }
    }

    private func setArchived(_ txn: Txn, _ archive: Bool) {
        write { store in
            store.archiveTxn(txn, archive)
            Verbose.shared.info(key: archive ? "log_archived" : "log_unarchived",
                                Money.format(txn.amountMinor, txn.currency))
        }
    }

    /// Removes a record for good: it goes to Deleted, and a scanned one's message stays out
    /// of every later scan. No Undo, and deliberately no offer of one: the notice says what
    /// happened, which a button that could not deliver would not.
    func remove(_ txn: Txn) {
        write { store in
            store.ignoreTxn(txn)
            let line = Verbose.shared.str("log_removed", Money.format(txn.amountMinor, txn.currency), txn.sender)
            Verbose.shared.info(line + (txn.manual ? "" : Verbose.shared.str("log_removed_ignored")))
        }
        notices.show(Words.string(txn.manual ? "row_deleted" : "row_removed"))
    }

    /// What removing a record is called: one the user added is deleted; a transfer goes
    /// with its other half.
    static func removeLabel(_ txn: Txn) -> String {
        txn.manual ? "action_delete" : txn.type == .TRANSFER ? "row_remove_both" : "row_remove"
    }

    // MARK: - The record sheet's edits (Android's `setCategory`, `setTxnAccount`, …)

    /// Files a record, and with `rule` every other record of its shop, now and later.
    func setCategory(_ txn: Txn, _ categoryId: String, rule: String?) {
        write { store in AppModel.file(store, txn, categoryId, rule: rule) }
    }

    /// Marks a shop or person as one to ask about every time, or lets it be remembered
    /// again. Marking is also an undo: a rule already saved for the name goes, with what
    /// it filed.
    func setAskEachTime(_ merchant: String, _ on: Bool) {
        let pattern = UserRule.patternOf(merchant)
        guard !pattern.kIsBlank else { return }
        write { store in
            let undone = store.setAskEachTime(pattern, on)
            let v = Verbose.shared
            if on {
                v.info(v.str("log_ask_each_on", pattern)
                    + (undone > 0 ? v.str("log_ask_each_undone", AppStrings().plural("count_records", undone)) : ""))
            } else {
                v.info(key: "log_ask_each_off", pattern)
            }
        }
    }

    /// Puts a record in another account, or in one at all when the bank didn't say.
    func setTxnAccount(_ txn: Txn, _ accountId: String) {
        let name = accounts.first { $0.id == accountId }?.displayName ?? accountId
        write { store in
            store.setTxnAccount(txn.id, accountId)
            Verbose.shared.ok(key: "log_account_set", Money.format(txn.amountMinor, txn.currency), name)
        }
    }

    /// The money only moved between the user's own accounts: it counts as neither side.
    func markAsTransfer(_ txn: Txn, from: String?, to: String?) {
        write { store in
            store.markAsTransfer(txn, from: from, to: to)
            Verbose.shared.ok(key: "log_marked_transfer", Money.format(txn.amountMinor, txn.currency))
        }
    }

    /// It wasn't a transfer: both sides count again.
    func splitTransfer(_ txn: Txn) {
        write { store in
            store.splitTransfer(txn)
            Verbose.shared.info(key: "log_transfer_split")
        }
    }

    /// The user showed where messages like `body` from `sender` keep their facts: which
    /// amount moved, the balance after it, the shop. Every message of the kind is read again
    /// with it, so the full scan waits for the fields to be stored, and for any scan running.
    func teachReading(sender: String, body: String, fields: TemplateFields) {
        guard let store else { return }
        var taught = fields
        taught.taught = true
        taught.atMillis = Prefs.nowMillis()
        let shown = taught
        Task {
            await Task.detached(priority: .userInitiated) {
                store.setFields(Skeleton.of(sender, body), shown)
                Verbose.shared.ok(key: "log_reading_taught", sender)
                Verbose.shared.flush()
            }.value
            await scanFinished()
            startScan(showSheet: false, full: true)
        }
    }

    // MARK: - Manual add

    /// A record typed in by hand (Android's `addManual`): converted exactly as a scanned one
    /// is, into the currency of the account it touches, or the app's own when it touches none.
    func addManual(amountMinor: Int64, currency: String, type: TxnType, merchant: String?, categoryId: String,
                   from: String?, to: String?, atMillis: Int64 = Prefs.nowMillis()) {
        let accountId = type == .INCOME ? to : from
        let home = accounts.first { $0.id == accountId }?.currency ?? prefs.defaultCurrency
        let converted = currency == home ? nil : Currencies.convert(amountMinor, from: currency, to: home)
        let txn = Txn(
            id: "man-" + String(UUID().uuidString.lowercased().prefix(8)),
            atMillis: atMillis,
            amountMinor: converted ?? amountMinor,
            currency: converted == nil ? currency : home,
            type: type,
            fromAccountId: from,
            toAccountId: to,
            merchant: merchant,
            sender: Words.string("manual_entry_sender"),
            body: Words.string("manual_entry_body"),
            categoryId: categoryId,
            categorySource: "user",
            confidence: 100,
            manual: true,
            originalAmountMinor: converted == nil ? nil : amountMinor,
            originalCurrency: converted == nil ? nil : currency
        )
        write { store in
            store.addManual(txn)
            Verbose.shared.ok(key: "log_manual_added", Money.format(amountMinor, currency), Categories.byId(categoryId).name)
        }
    }
}
