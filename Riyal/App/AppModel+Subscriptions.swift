import Foundation
import RiyalEngine

/// Subscriptions (M13, iOS only): charges the user follows, with a reminder before each
/// renews, and the steady charges in the records offered as ones.
extension AppModel {

    /// The steady charges no subscription follows and the user hasn't turned down.
    var foundSubscriptions: [Subscriptions.Found] {
        Subscriptions.found(countedTxns, subscriptions, notSubscriptions: notSubscriptions)
    }

    /// Saves a subscription, new (blank id) or changed. A reminder needs notifications, so
    /// iOS's question is asked if it never was.
    func saveSubscription(_ sub: Subscription) {
        var kept = sub
        if kept.id.kIsBlank { kept.id = Subscription.ID_PREFIX + String(UUID().uuidString.lowercased().prefix(8)) }
        let saved = kept
        write { store in
            store.saveSubscription(saved)
            Verbose.shared.ok(key: "log_sub_saved", saved.name, Money.format(saved.amountMinor, saved.currency))
        }
        if saved.remindDays > 0 { askForNotices() }
    }

    func deleteSubscription(_ id: String) {
        let name = subscriptions.first { $0.id == id }?.name ?? id
        write { store in
            store.deleteSubscription(id)
            Verbose.shared.info(key: "log_sub_deleted", name)
        }
    }

    /// Yes to a found one: followed from now on, as it was found.
    func confirmFound(_ found: Subscriptions.Found) {
        let sub = Subscriptions.from(found, id: Subscription.ID_PREFIX + String(UUID().uuidString.lowercased().prefix(8)))
        saveSubscription(sub)
        notices.show(Words.string("subs_added", sub.name), action: Words.string("action_undo")) { [weak self] in
            self?.deleteSubscription(sub.id)
        }
    }

    /// "Not a subscription": that shop isn't offered again, unless undone.
    func turnDownFound(_ found: Subscriptions.Found) {
        let merchant = found.recurring.merchant
        write { store in
            store.setNotSubscription(merchant)
            Verbose.shared.info(key: "log_sub_not", merchant)
        }
        notices.show(Words.string("subs_turned_down", merchant), action: Words.string("action_undo")) { [weak self] in
            self?.write { store in store.setNotSubscription(merchant, false) }
        }
    }

    /// Sets the phone's reminders for the subscriptions as they stand now.
    func setSubscriptionReminders() {
        // A demo's subscription reminds nobody.
        guard !AppModel.isDemo else { return }
        let reminders = Subscriptions.reminders(subscriptions, countedTxns)
        SubscriptionReminders.shared.update(reminders)
    }

    /// A tapped reminder: Subscriptions, over Home.
    func openSubscriptions() {
        guard onboardingDone, setupDone else { return }
        tab = .home
        homeOpens = .subscriptions
    }

    /// Asks iOS's question if it never was, then sets the reminders again: before the
    /// answer they could not be set.
    private func askForNotices() {
        Task {
            if noticeStatus == nil { await refreshNoticeStatus() }
            guard noticeStatus == .notDetermined else { return }
            await CaptureNotifier.shared.ask()
            await refreshNoticeStatus()
            setSubscriptionReminders()
        }
    }
}
