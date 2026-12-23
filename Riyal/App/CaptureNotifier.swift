import Foundation
import RiyalEngine
import UserNotifications

/// The notification that says what a message the Shortcut handed over was read as (M11):
/// "OMR 3.500 at Example Cafe — Food". Local only: nothing leaves the phone.
///
/// One per message: its identifier is the message's id, so the same message handed over
/// twice replaces its notification instead of adding a second. A tap opens Needs a
/// category or Review when the record waits on the user there, else Home.
@MainActor
final class CaptureNotifier: NSObject, UNUserNotificationCenterDelegate {

    static let shared = CaptureNotifier()

    /// Where a tap goes, in the notification's user info.
    nonisolated static let OPENS_KEY = "opens"
    /// Groups the capture notifications in Notification Centre.
    nonisolated static let THREAD = "capture"

    private var center: UNUserNotificationCenter { .current() }

    /// Called once at launch, before the app finishes launching, so a tap that launched it
    /// is delivered.
    func start() {
        center.delegate = self
    }

    /// What the user answered iOS's question, if it has been asked.
    func status() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// Asks iOS's question; it shows only the first time. True when notifications may show.
    @discardableResult
    func ask() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Shows `notice` for the message `messageId`, if the user allowed notifications.
    func post(_ notice: CaptureNotice, messageId: String) async {
        await post(id: messageId, body: Self.text(notice), opens: notice.opens)
    }

    /// The Shortcut ran with no text in it (M21). One at a time, however often it happens.
    func postNothing() async {
        await post(id: "capture-nothing", title: Words.string("capture_blank_title"),
                   body: Words.string("capture_blank_body"), opens: .guide)
    }

    /// A message that says money moved, from a sender Riyal doesn't know: whether it is the
    /// user's bank is asked at the top of Home. One a sender: a second message before the
    /// answer replaces the first.
    func postNewSender(_ new: NewSender) async {
        await post(id: "new-sender-" + new.id, title: Words.string("new_sender_title", new.sender),
                   body: Words.string("new_sender_notif"), opens: .home)
    }

    /// `entry` is saved, and not read before the app is opened (M21): it was left in
    /// silence, so a message after an update looked lost.
    func postWaiting(_ entry: InboxEntry) async {
        await post(id: CaptureNotice.messageId(entry), body: Words.string("notif_waiting", entry.sender.kTrim),
                   opens: .scan)
    }

    private func post(id: String, title: String = "", body: String, opens: CaptureNotice.Opens) async {
        let allowed = await status()
        guard allowed == .authorized || allowed == .provisional || allowed == .ephemeral else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = Self.THREAD
        content.userInfo = [Self.OPENS_KEY: opens.rawValue]
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        try? await center.add(request)
    }

    // MARK: - The words

    /// The notification's line, in the app's language.
    static func text(_ notice: CaptureNotice) -> String {
        let arabic = Bundle.main.preferredLocalizations.first == "ar"
        func amount(_ minor: Int64, _ currency: String) -> String {
            CaptureNotice.plainAmount(minor, currency, arabic: arabic)
        }
        func place(_ txn: Txn) -> String? {
            txn.merchant.map(Bits.unmasked).flatMap { $0.kIsBlank ? nil : $0.kTrim }
        }
        switch notice {
        case .filed(let txn):
            let money = amount(txn.amountMinor, txn.currency)
            let category = Categories.byId(txn.categoryId).name
            if let place = place(txn) {
                return Words.string(txn.isIncome ? "notif_in_from" : "notif_spent_at", money, place, category)
            }
            return Words.string(txn.isIncome ? "notif_in" : "notif_spent", money, category)
        case .needsCategory(let txn):
            let money = amount(txn.amountMinor, txn.currency)
            if let place = place(txn) {
                return Words.string(txn.isIncome ? "notif_in_from_uncategorised" : "notif_spent_at_uncategorised",
                                    money, place)
            }
            return Words.string(txn.isIncome ? "notif_in_uncategorised" : "notif_spent_uncategorised", money)
        case .transfer(let txn):
            return Words.string("notif_transfer", amount(txn.amountMinor, txn.currency))
        case .pairToConfirm(let txn):
            return Words.string("notif_pair", amount(txn.amountMinor, txn.currency))
        case .review(let item):
            let sender = item.sender.kIsBlank ? Words.string("capture_unknown_sender") : item.sender.kTrim
            if let minor = item.amountMinor, let currency = item.currency {
                return Words.string("notif_review_amount", amount(minor, currency), sender)
            }
            return Words.string("notif_review", sender)
        case .moneyBack(let minor, let currency, let merchant):
            if let merchant = merchant.map(Bits.unmasked), !merchant.kIsBlank {
                return Words.string("notif_back_from", amount(minor, currency), merchant.kTrim)
            }
            return Words.string("notif_back", amount(minor, currency))
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Shown while Riyal is open too: the user may not be on the screen that changed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let info = response.notification.request.content.userInfo
        // A subscription's reminder (M13) shares this delegate: iOS has one per app.
        if info[SubscriptionReminders.OPENS_KEY] != nil {
            await MainActor.run { AppModel.shared.openSubscriptions() }
            return
        }
        guard let raw = info[Self.OPENS_KEY] as? String,
              let opens = CaptureNotice.Opens(rawValue: raw) else { return }
        await MainActor.run { AppModel.shared.open(opens) }
    }
}
