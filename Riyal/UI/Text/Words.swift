import Foundation
import RiyalEngine

/// Android's `stringResource(id, args…)` and `counted(plurals, n)`: a string from the app's
/// tables (`Localizable`, then `IOS`), formatted with Latin digits. For text built from
/// parts; a plain key is simply `Text("key")`.
enum Words {
    static func string(_ key: String, _ args: CVarArg...) -> String {
        AppStrings().string(key, args)
    }

    /// A count of things in the plural form its number takes, the number in it.
    static func counted(_ key: String, _ n: Int) -> String {
        AppStrings().plural(key, n)
    }

    /// How long ago `millis` was, in words: just now, minutes, hours or days ago, else the
    /// date (Android's `relativeTime`).
    static func relativeTime(_ millis: Int64, now: Int64 = Prefs.nowMillis()) -> String {
        let minutes = Int((now - millis) / 60_000)
        switch minutes {
        case ..<1: return string("set_just_now")
        case ..<60: return string("set_ago", counted("count_minutes", minutes))
        case ..<(60 * 24): return string("set_ago", counted("count_hours", minutes / 60))
        case ..<(60 * 24 * 7): return string("set_ago", counted("count_days", minutes / (60 * 24)))
        default:
            let date = Dates.pattern("d MMM yyyy").string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
            return string("set_on_date", date)
        }
    }

    /// What is known of the Shortcut, on Settings' row and the captured messages' page: when
    /// its last message came, or that none has yet (iOS only).
    static func capture(_ health: CaptureHealth, last: Int64?) -> String {
        if health == .empty { return string("capture_blank_title") }
        if let last { return string("capture_last_at", relativeTime(last)) }
        return string(health == .waiting ? "capture_waiting" : "capture_never")
    }

    /// The guide's name, as a key, on its page and the row that opens it: an invitation until
    /// messages arrive, then only how it was done ("Turn on" read as if it were off).
    static func captureGuide(_ health: CaptureHealth) -> String {
        switch health {
        case .fine, .quiet: "capture_guide_again"
        case .never, .waiting, .empty: "capture_guide_title"
        }
    }

    /// A payment's rhythm in words: a week, two weeks, a month, three months or a year
    /// when the gap is near one, else the days (Android's `cadenceLabel`).
    static func cadence(_ days: Int) -> String {
        switch days {
        case 6...8: string("cadence_week")
        case 13...16: string("cadence_fortnight")
        case 26...35: string("cadence_month")
        case 85...95: string("cadence_quarter")
        case 355...375: string("cadence_year")
        default: counted("count_days", days)
        }
    }

    /// Why a sender left out looks like money, in a line: its balance moving with what it
    /// sends, or else how many of its messages quote a balance.
    static func moneyEvidence(_ e: SenderEvidence) -> String {
        e.proofs >= MoneySenders.PROOFS
            ? string("money_evidence_moves", counted("count_messages", e.messages))
            : string("money_evidence_quotes", counted("count_messages", e.withBalance))
    }
}

/// How each kind of message and account is named and drawn where the user is asked about
/// one: Android's `KindVisuals.kt`, with SF Symbols for its Material ones.
extension MessageKind {
    var labelKey: String {
        switch self {
        case .OUT: "label_expense"
        case .IN: "label_income"
        case .TRANSFER: "setup_kind_transfer"
        case .NONE: "setup_kind_none"
        }
    }

    var symbol: String {
        switch self {
        case .OUT: "arrow.up"
        case .IN: "arrow.down"
        case .TRANSFER: "arrow.left.arrow.right"
        case .NONE: "nosign"
        }
    }
}

extension AccountKind {
    var labelKey: String {
        switch self {
        case .CURRENT: "acct_kind_current"
        case .SAVINGS: "acct_kind_savings"
        case .CARD: "acct_kind_card"
        case .WALLET: "acct_kind_wallet"
        }
    }

    var symbol: String {
        switch self {
        case .CURRENT: "building.columns"
        case .SAVINGS: "banknote"
        case .CARD: "creditcard"
        case .WALLET: "wallet.pass"
        }
    }
}
