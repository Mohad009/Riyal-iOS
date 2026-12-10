import Foundation
import RiyalEngine

/// Settings › Lists (Android's "lists" section of `MainViewModel`): keywords filed without
/// asking, kinds of message taught, who is read, and what is ignored. Every entry can be
/// taken back.
extension AppModel {

    /// A keyword typed in Lists: the same rule "Always" leaves when a record's category is
    /// changed. A name marked "ask me every time" never gets one, so none is reported.
    func addRule(_ pattern: String, _ categoryId: String) {
        let key = UserRule.patternOf(pattern)
        let name = Categories.byId(categoryId).name
        write { store in
            if store.askEachTime.contains(key) {
                Verbose.shared.info(key: "log_no_rule_ask_short", key)
                return
            }
            let changed = store.addRule(UserRule(pattern: key, categoryId: categoryId))
            Verbose.shared.ok(key: "log_rule_saved_recat", key, name, AppStrings().plural("count_transactions", changed))
        }
    }

    /// Forgets a keyword; the records it filed go back to how they were read.
    func removeRule(_ pattern: String) {
        write { store in
            let changed = store.removeRule(pattern)
            let v = Verbose.shared
            v.info(v.str("log_rule_removed", pattern)
                + (changed > 0 ? v.str("log_rule_removed_undone", AppStrings().plural("count_records", changed)) : ""))
        }
    }

    /// Forgets a kind of message the user taught; its messages are read afresh.
    func forgetTaught(_ key: String) {
        let sender = String(key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        write { store in
            store.clearLabel(key)
            Verbose.shared.info(key: "log_taught_forgotten", sender)
        }
        readAgainSoon()
    }

    /// An ignored sender read again.
    func restoreSender(_ sender: String) {
        let key = sender.kTrim.lowercased()
        prefs.excludedSenders = prefs.excludedSenders.filter { $0.kTrim.lowercased() != key }
        refreshSenderLists()
        Verbose.shared.info(key: "log_sender_restored", sender)
        Verbose.shared.flush()
        readAgainSoon()
    }

    /// A sender back to the gate's own say: neither ignored nor added.
    func leaveOutSender(_ sender: String) {
        let key = sender.kTrim.lowercased()
        prefs.excludedSenders = prefs.excludedSenders.filter { $0.kTrim.lowercased() != key }
        prefs.senderAllowlist = prefs.senderAllowlist.filter { $0.kTrim.lowercased() != key }
        refreshSenderLists()
        Verbose.shared.info(key: "log_sender_left_out", sender)
        Verbose.shared.flush()
        readAgainSoon()
    }

    /// Never read again; its accounts go with it.
    func ignoreSender(_ sender: String) {
        excludeSender(sender)
        readAgainSoon()
    }

    /// Whether a sender holds any of the user's accounts, so ignoring it asks first.
    func holdsAccounts(_ sender: String) -> Bool {
        let key = sender.kTrim.lowercased()
        return accounts.contains { a in a.senderIds.contains { $0.kTrim.lowercased() == key } }
    }

    /// A kind dismissed for good comes back to Review.
    func undismissKind(_ kind: MutedTemplate) {
        write { store in
            let back = store.unmute(kind.template)
            Verbose.shared.info(key: "log_kind_undismissed", kind.sender, back)
        }
    }
}

/// Settings › Deleted: what was removed, brought back.
extension AppModel {

    func restoreRecord(_ entry: BinRecord) {
        let amount = Money.format(entry.shown.amountMinor, entry.shown.currency)
        let sender = entry.shown.sender
        write { store in
            store.restoreRecord(entry)
            Verbose.shared.info(key: "log_record_restored", amount, sender)
        }
    }

    /// A deleted account back. Deleted with a sender said not to be a bank, the sender is
    /// read again too, or the account would never hear from it.
    func restoreAccount(_ entry: BinAccount) {
        let senders = Set(entry.account.senderIds.map { $0.kTrim.lowercased() })
        let wasIgnored = prefs.excludedSenders.contains { senders.contains($0.kTrim.lowercased()) }
        if wasIgnored {
            prefs.excludedSenders = prefs.excludedSenders.filter { !senders.contains($0.kTrim.lowercased()) }
            refreshSenderLists()
        }
        let name = entry.account.displayName
        write { store in
            store.restoreAccount(entry)
            Verbose.shared.info(key: "log_account_restored", name)
        }
        if wasIgnored { readAgainSoon() }
    }
}
