import Foundation
import RiyalEngine
import UserNotifications

/// The subscriptions' reminders (M13), set as the phone's own notifications: they come at
/// their time whether Riyal is open or not, and nothing goes online. Set again whenever
/// what they say changes; only Riyal's own reminders (ids under
/// `Subscriptions.REMINDER_PREFIX`) are touched, never the capture notifications.
@MainActor
final class SubscriptionReminders {

    static let shared = SubscriptionReminders()

    /// In a reminder's user info: a tap opens Subscriptions.
    nonisolated static let OPENS_KEY = "subscriptions"
    /// Groups the reminders in Notification Centre.
    nonisolated static let THREAD = "subscriptions"

    private var center: UNUserNotificationCenter { .current() }
    /// What was set last, each reminder's id to what it says and when; nil until set once.
    private var lastSet: [String: String]?
    /// One update at a time, in the order asked: the store can change twice in a moment.
    private var running: Task<Void, Never>?

    func update(_ reminders: [Subscriptions.Reminder]) {
        let previous = running
        running = Task {
            await previous?.value
            await apply(reminders)
        }
    }

    private func apply(_ reminders: [Subscriptions.Reminder]) async {
        let arabic = Bundle.main.preferredLocalizations.first == "ar"
        let texts = reminders.map { (reminder: $0, text: Self.text($0, arabic: arabic)) }
        var wanted: [String: String] = [:]
        for t in texts { wanted[t.reminder.id] = "\(t.reminder.fireAtMillis)|\(t.text)" }
        if wanted == lastSet { return }

        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Subscriptions.REMINDER_PREFIX) }
        let stale = pending.filter { wanted[$0] == nil }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }

        let allowed = await center.notificationSettings().authorizationStatus
        guard allowed == .authorized || allowed == .provisional || allowed == .ephemeral else {
            // Asked again at the next change, in case the user allows them meanwhile.
            lastSet = nil
            return
        }
        let calendar = Calendar.current
        for t in texts {
            let content = UNMutableNotificationContent()
            content.title = t.reminder.name
            content.body = t.text
            content.sound = .default
            content.threadIdentifier = Self.THREAD
            content.userInfo = [Self.OPENS_KEY: t.reminder.subscriptionId]
            let when = Date(timeIntervalSince1970: Double(t.reminder.fireAtMillis) / 1000)
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when),
                repeats: false)
            // The same id replaces the reminder set before it.
            try? await center.add(UNNotificationRequest(identifier: t.reminder.id, content: content, trigger: trigger))
        }
        lastSet = wanted
    }

    // MARK: - The words

    /// The reminder's line, under the subscription's name: "Renews in 3 days (Tue 22 Dec),
    /// OMR 4.500", or a trial's last day to cancel by.
    static func text(_ r: Subscriptions.Reminder, arabic: Bool) -> String {
        let when = r.daysBefore == 1 ? Words.string("subs_tomorrow")
            : Words.string("subs_in", Words.counted("count_days", r.daysBefore))
        let date = SubscriptionWords.date(r.due)
        switch r.kind {
        case .renews:
            return Words.string("subs_notif_renews", when, date,
                                CaptureNotice.plainAmount(r.amountMinor, r.currency, arabic: arabic))
        case .trialEnds:
            return Words.string("subs_notif_trial", when, date)
        }
    }
}

/// How the subscriptions' days are written, on the page and in the reminders.
enum SubscriptionWords {

    /// How far ahead a day still names one day of one year.
    private static let YEAR_SAID_AFTER: Int64 = 300

    /// "Tue 22 Dec", in the app's language; "22 Dec 2027" once it is so far off that the
    /// year is in doubt. `about`: a day only guessed at, without its weekday. Its spaces
    /// don't break, so a line never ends inside a date.
    static func date(_ d: LocalDate, about: Bool = false) -> String {
        let millis = d.atStartOfDay() + 12 * 3_600_000
        let now = LocalDate.now()
        let near = d >= now.plusDays(-YEAR_SAID_AFTER) && d <= now.plusDays(YEAR_SAID_AFTER)
        let pattern = !near ? "d MMM yyyy" : about ? "d MMM" : "EEE d MMM"
        return Dates.pattern(pattern).string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
            .replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// "today", "tomorrow" or "in 5 days".
    static func whenIn(_ days: Int) -> String {
        switch days {
        case ...0: return Words.string("subs_today")
        case 1: return Words.string("subs_tomorrow")
        default: return Words.string("subs_in", Words.counted("count_days", days))
        }
    }

    /// The step's name: "Every month".
    static func every(_ e: Subscription.Every) -> String {
        Words.string("subs_every_" + e.rawValue.lowercased())
    }
}
