import Foundation

/// An amount to save towards. What came in and did not go out since `sinceMillis` is what
/// was saved, on top of `startMinor`, what was already put by then.
public struct Goal: Hashable, Sendable {
    public var id: String
    public var name: String
    public var targetMinor: Int64
    public var currency: String
    /// What was already put by at `sinceMillis`.
    public var startMinor: Int64 = 0
    /// From when the money saved counts towards the goal.
    public var sinceMillis: Int64 = 0

    public init(id: String, name: String, targetMinor: Int64, currency: String, startMinor: Int64 = 0, sinceMillis: Int64 = 0) {
        self.id = id; self.name = name; self.targetMinor = targetMinor; self.currency = currency
        self.startMinor = startMinor; self.sinceMillis = sinceMillis
    }

    public static let ID_PREFIX = "goal_"
}

/// How far a `Goal` is, and how long the rest takes at the rate money has been saved
/// lately: what came in less what went out, a month at a time, over the last full months.
public enum Goals {

    /// The full months the rate of saving is taken over.
    public static let MONTHS = 3

    /// The category salaries are filed under, counted to give the wait in pay days.
    public static let SALARY = "salary"

    /// Past this the wait is "over ten years", not a date.
    public static let MAX_MONTHS = 120

    /// A month in days, on average.
    private static let DAYS_PER_MONTH = 30.436875

    /// How far into a month the records may begin and still count it whole.
    private static let FIRST_DAYS = 3

    public struct Estimate: Hashable, Sendable {
        public var savedMinor: Int64
        public var targetMinor: Int64
        /// What a month saved, on average, over the last full months.
        public var monthlyMinor: Int64?
        public var daysLeft: Int?
        public var monthsLeft: Int?
        public var salariesLeft: Int?

        public var reached: Bool { savedMinor >= targetMinor }

        public var fraction: Float {
            targetMinor <= 0 ? 1 : min(max(Float(Double(savedMinor) / Double(targetMinor)), 0), 1)
        }
    }

    public static func estimate(_ goal: Goal, _ txns: [Txn], now: Int64 = Prefs.nowMillis(),
                                zone: TimeZone = .current) -> Estimate {
        let since = Stats.totalsIn(txns, goal.sinceMillis, Int64.max, goal.currency)
        let saved = max(goal.startMinor + since.net, 0)
        let months = fullMonths(txns, goal.currency, now, zone)
        if months.isEmpty {
            return Estimate(savedMinor: saved, targetMinor: goal.targetMinor, monthlyMinor: nil, daysLeft: nil,
                            monthsLeft: nil, salariesLeft: nil)
        }
        var net: Int64 = 0
        var salaries = 0
        for m in months {
            let (start, end) = m.bounds(zone)
            net += Stats.totalsIn(txns, start, end, goal.currency).net
            salaries += txns.count {
                $0.type == .INCOME && $0.categoryId == SALARY && $0.currency == goal.currency &&
                    $0.atMillis >= start && $0.atMillis < end
            }
        }
        let monthly = net / Int64(months.count)
        let left = goal.targetMinor - saved
        let none = Estimate(savedMinor: saved, targetMinor: goal.targetMinor, monthlyMinor: monthly, daysLeft: nil,
                            monthsLeft: nil, salariesLeft: nil)
        if left <= 0 || monthly <= 0 { return none }
        let monthsExact = Double(left) / Double(monthly)
        if monthsExact > Double(MAX_MONTHS) { return none }
        // Paid once a month, or twice (Kotlin's roundToInt: half up).
        let pays = Int((Double(salaries) / Double(months.count) + 0.5).rounded(.down))
        return Estimate(
            savedMinor: saved,
            targetMinor: goal.targetMinor,
            monthlyMinor: monthly,
            daysLeft: max(Int((monthsExact * DAYS_PER_MONTH).rounded(.up)), 1),
            monthsLeft: max(Int(monthsExact.rounded(.up)), 1),
            salariesLeft: pays > 0 ? max(Int((monthsExact * Double(pays)).rounded(.up)), 1) : nil
        )
    }

    /// The last `MONTHS` months before `now`'s that the records cover whole.
    static func fullMonths(_ txns: [Txn], _ currency: String, _ now: Int64, _ zone: TimeZone) -> [YearMonth] {
        guard let first = txns.filter({ $0.type.isFlow && $0.currency == currency }).map(\.atMillis).min() else { return [] }
        let firstDay = LocalDate.of(first, zone)
        let from = firstDay.day > FIRST_DAYS ? firstDay.yearMonth.plusMonths(1) : firstDay.yearMonth
        let current = YearMonth.of(now, zone)
        return (1...MONTHS).map { current.minusMonths($0) }.filter { $0 >= from }
    }
}
