import Foundation
import RiyalEngine
import UserNotifications

/// Settings' switches and choices (Android's setters in `MainViewModel` and the
/// `note(...)` lines `SettingsScreen` writes). Each is saved to Prefs, mirrored where the
/// screens follow it, and said in the activity log.
extension AppModel {

    /// "setting changed by you: …", one line per change the user makes here.
    func noteSetting(_ key: String, _ args: CVarArg...) {
        Verbose.shared.info(key: "log_setting_changed", Verbose.shared.str(key, args))
        Verbose.shared.flush()
    }

    func setDefaultCurrency(_ code: String) {
        guard code != prefs.defaultCurrency else { return }
        prefs.defaultCurrency = code
        defaultCurrency = code
        noteSetting("log_note_currency", code)
        Task { await publishWidget() }
    }

    /// Corrects one floating rate, as rials per unit; nil goes back to the built-in one.
    /// Converted records were worked out at the old rate, so the next scan reads every
    /// message again: the rates are part of the scan's fingerprint.
    func setRate(_ code: String, omrPerUnit: Decimal?) {
        var next = fxOverrides
        if let rate = omrPerUnit, rate > 0 { next[code] = rate } else { next[code] = nil }
        prefs.fxRates = Currencies.encode(next)
        Currencies.setOverrides(next)
        fxOverrides = next
        Verbose.shared.info(key: "log_rate_changed", code, omrPerUnit.map { "\($0)" } ?? "-")
        Verbose.shared.flush()
    }

    func setScanOnLaunch(_ on: Bool) {
        prefs.scanOnLaunch = on
        scanOnLaunch = on
        noteSetting(on ? "log_note_scan_open_on" : "log_note_scan_open_off")
    }

    /// The capture notifications (iOS only). Turned on, iOS's question is asked if it
    /// never was.
    func setCaptureNotices(_ on: Bool) {
        prefs.captureNotices = on
        captureNotices = on
        noteSetting(on ? "log_note_notices_on" : "log_note_notices_off")
        guard on else { return }
        Task {
            if noticeStatus == nil { await refreshNoticeStatus() }
            if noticeStatus == .notDetermined {
                await CaptureNotifier.shared.ask()
                await refreshNoticeStatus()
            }
        }
    }

    /// Reads iOS's answer about notifications again: it can change in the iPhone's Settings.
    func refreshNoticeStatus() async {
        let status = await CaptureNotifier.shared.status()
        if status != noticeStatus {
            noticeStatus = status
            // Allowed in the iPhone's Settings since: the subscriptions' reminders can be set.
            setSubscriptionReminders()
        }
    }

    func setBudgetsOn(_ on: Bool) {
        prefs.budgetsEnabled = on
        budgetsOn = on
        noteSetting(on ? "log_note_budget_on" : "log_note_budget_off")
        Task { await publishWidget() }
    }

    func setGoalsOn(_ on: Bool) {
        prefs.goalsEnabled = on
        goalsOn = on
        noteSetting(on ? "log_note_goals_on" : "log_note_goals_off")
    }

    /// Whether a matched pair becomes a transfer without being asked. Flipping it
    /// re-answers only the pairs the user never answered themselves.
    func setAutoConfirm(_ on: Bool) {
        prefs.autoConfirmTransfers = on
        autoConfirmOn = on
        noteSetting(on ? "log_note_autoconfirm_on" : "log_note_autoconfirm_off")
        write { store in
            store.setAutoConfirmTransfers(on)
            Verbose.shared.info(key: on ? "log_auto_confirm_on" : "log_auto_confirm_off")
        }
    }

    func setSmartRules(_ on: Bool) {
        prefs.smartRules = on
        smartRules = on
        noteSetting(on ? "log_note_smart_on" : "log_note_smart_off")
    }

    /// The app's version as Settings' About shows it ("1.0.1"), the release's own number
    /// (owner, 2026-12-19: no build number beside it). The Changelog marks the release
    /// with this name as installed, so it must stay the bare version.
    nonisolated static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// The build number alone (`CFBundleVersion`), which the scan's fingerprint holds so
    /// the first scan after an update reads every message again (Android's version code).
    nonisolated static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }
}
