import Foundation

/// iOS only (M12): what the Home Screen widget shows, worked out by the app and handed to
/// the widget as a small file in the App Group's shared folder.
///
/// The widget never opens the store. The app writes this after every change to the store
/// (a capture, an edit, a scan), so the widget reads a few numbers instead of every
/// record, and the store stays where it always was: nothing to move, and if the shared
/// folder doesn't work under a sideload the app is untouched (the widget only asks for
/// the app to be opened).
///
/// The figures are Home's: spent this month in the main currency (`Stats.totalsFor`), and
/// what is left of the budget for this month, chosen as Home's budget card chooses it.
/// Time moves while the file sits still, so the snapshot keeps enough to be read at a later
/// moment (`figures(at:)`): a new month starts at nothing spent, and the budget that covers
/// the new month, if one was made ahead, takes over.
public struct WidgetSnapshot: Codable, Hashable, Sendable {

    /// Bumped when the shape changes; a widget reading a file it doesn't know shows the
    /// "open Riyal" face until the app writes it again.
    public static let VERSION = 1

    /// The budgets kept: those reaching into this month and the next two.
    static let AHEAD_MONTHS = 2

    public var version: Int
    public var madeAtMillis: Int64
    /// The month `spentMinor` belongs to, as `YearMonth.description` (`2026-12`).
    public var month: String
    public var currency: String
    public var spentMinor: Int64
    /// Budgets in the store's order (Home takes the first that fits), empty when budgets
    /// are off.
    public var budgets: [Budget]

    public struct Budget: Codable, Hashable, Sendable {
        public var startMillis: Int64
        public var endExclusiveMillis: Int64
        public var capMinor: Int64
        /// Spent in the budgeted categories, as Home's card counts it.
        public var spentMinor: Int64
        /// A plan with no caps shows as no budget, as on Home.
        public var hasLines: Bool
    }

    /// What the widget draws at one moment.
    public struct Figures: Hashable, Sendable {
        public var currency: String
        public var spentMinor: Int64
        public var budget: BudgetFigures?

        public init(currency: String, spentMinor: Int64, budget: BudgetFigures?) {
            self.currency = currency; self.spentMinor = spentMinor; self.budget = budget
        }
    }

    public struct BudgetFigures: Hashable, Sendable {
        public var capMinor: Int64
        public var spentMinor: Int64
        /// Whole days left, counting today, as Home's "N days left".
        public var daysLeft: Int

        public init(capMinor: Int64, spentMinor: Int64, daysLeft: Int) {
            self.capMinor = capMinor; self.spentMinor = spentMinor; self.daysLeft = daysLeft
        }

        public var leftMinor: Int64 { capMinor - spentMinor }
        public var over: Bool { spentMinor > capMinor }
        public var fraction: Double { capMinor > 0 ? min(Double(spentMinor) / Double(capMinor), 1) : 0 }
    }

    static let DAY_MILLIS: Int64 = 24 * 60 * 60 * 1000

    /// The snapshot of what the store holds now. `counted` is `Store.countedTxns`.
    public static func make(counted: [Txn], budgets: [BudgetPlan], budgetsOn: Bool, defaultCurrency: String,
                            now: Int64 = Prefs.nowMillis(), zone: TimeZone = .current) -> WidgetSnapshot {
        let currency = Stats.primaryCurrency(counted, defaultCurrency)
        let month = YearMonth.of(now, zone)
        let (from, monthEnd) = month.bounds(zone)
        let spent = Stats.totalsIn(counted, from, monthEnd, currency).spent
        let (_, until) = month.plusMonths(AHEAD_MONTHS).bounds(zone)
        let kept = budgetsOn ? budgets.filter { $0.overlaps(from, until) } : []
        return WidgetSnapshot(
            version: VERSION, madeAtMillis: now, month: month.description, currency: currency, spentMinor: spent,
            budgets: kept.map { plan in
                Budget(startMillis: plan.startMillis, endExclusiveMillis: plan.endExclusiveMillis,
                       capMinor: plan.totalMinor,
                       spentMinor: plan.lines.isEmpty ? 0
                           : Stats.budgetProgress(plan, counted, currency, now: now).totalSpentMinor,
                       hasLines: !plan.lines.isEmpty)
            })
    }

    /// What to show at `now`, which may be long after the snapshot was made. Nil when the
    /// snapshot is from a later month than `now` (the clock went back): the widget then
    /// asks for the app to be opened rather than show a month that hasn't come.
    public func figures(at now: Int64, zone: TimeZone = .current) -> Figures? {
        let month = YearMonth.of(now, zone)
        let spent: Int64
        if month.description == self.month {
            spent = spentMinor
        } else if month.description > self.month {
            // Nothing came in since the month turned, or the app would have written again.
            spent = 0
        } else {
            return nil
        }
        // Home's choice: the plan made for exactly this month, else the first that overlaps it.
        let (start, end) = month.bounds(zone)
        let plan = budgets.first { $0.startMillis == start && $0.endExclusiveMillis == end }
            ?? budgets.first { $0.startMillis < end && $0.endExclusiveMillis > start }
        let budget = plan.flatMap { p -> BudgetFigures? in
            guard p.hasLines else { return nil }
            // A plan that hadn't started when the snapshot was made had nothing in it then.
            let days = now >= p.endExclusiveMillis ? 0
                : Int((p.endExclusiveMillis - max(now, p.startMillis) + Self.DAY_MILLIS - 1) / Self.DAY_MILLIS)
            return BudgetFigures(capMinor: p.capMinor, spentMinor: p.spentMinor, daysLeft: days)
        }
        return Figures(currency: currency, spentMinor: spent, budget: budget)
    }

    /// The moments after `now` at which the figures change by themselves: each midnight
    /// (days left) up to the start of next month (spent goes back to nothing), at most
    /// `limit` of them. The widget's timeline holds one entry for each.
    public static func changes(after now: Int64, limit: Int = 40, zone: TimeZone = .current) -> [Int64] {
        let today = LocalDate.of(now, zone)
        let (_, monthEnd) = today.yearMonth.bounds(zone)
        var out: [Int64] = []
        var day = today.plusDays(1)
        while out.count < limit {
            let at = day.atStartOfDay(zone)
            out.append(at)
            if at >= monthEnd { break }
            day = day.plusDays(1)
        }
        return out
    }

    // MARK: - The file

    public static let FILE_NAME = "widget.json"

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }

    /// The snapshot in `data`, or nil when it is missing, cut short or of another version.
    public static func decode(_ data: Data?) -> WidgetSnapshot? {
        guard let data, let s = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              s.version == VERSION
        else { return nil }
        return s
    }
}
