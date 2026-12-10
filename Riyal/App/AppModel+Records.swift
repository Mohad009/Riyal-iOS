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
}
