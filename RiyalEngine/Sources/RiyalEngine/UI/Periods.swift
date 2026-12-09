import Foundation

/// Port of `TimeSlice` from `ui/compose/Periods.kt`: one selected period of time, shared by
/// Home, Analysis, the budget section and the category pages, so "the period I'm looking
/// at" means the same thing everywhere.
///
/// Chevrons shift it by its own length; a slice that is exactly one calendar month keeps
/// stepping through calendar months rather than drifting by 30 days at a time.
///
/// Android kept an English `label` and a string resource beside it; here `name` says what
/// the slice is and the app words it (`period_range`, `period_last_n_months`,
/// `period_all_time`, a month's or a year's own name).
public struct TimeSlice: Hashable, Sendable {

    public enum Name: Hashable, Sendable {
        case month(YearMonth)
        case days(LocalDate, LocalDate)
        case lastMonths(Int)
        case year(Int)
        case allTime
    }

    public let start: Int64
    public let endExclusive: Int64
    public let name: Name
    /// Set when the slice is exactly one calendar month.
    public let month: YearMonth?
    public let zone: TimeZone

    public init(start: Int64, endExclusive: Int64, name: Name, month: YearMonth? = nil, zone: TimeZone = .current) {
        self.start = start
        self.endExclusive = endExclusive
        self.name = name
        self.month = month
        self.zone = zone
    }

    /// The first and last calendar days it covers.
    public var firstDay: LocalDate { .of(start, zone) }
    public var lastDay: LocalDate { .of(endExclusive - 1, zone) }

    public var lengthDays: Int64 { lastDay.epochDay - firstDay.epochDay + 1 }

    public func contains(_ millis: Int64) -> Bool { millis >= start && millis < endExclusive }

    public func shifted(back: Bool) -> TimeSlice {
        if let month { return .ofMonth(back ? month.minusMonths(1) : month.plusMonths(1), zone) }
        let length = lengthDays
        let shift = back ? -length : length
        return .ofDays(firstDay.plusDays(shift), lastDay.plusDays(shift), zone)
    }

    public static func ofMonth(_ m: YearMonth, _ zone: TimeZone = .current) -> TimeSlice {
        TimeSlice(
            start: m.atDay(1).atStartOfDay(zone),
            endExclusive: m.plusMonths(1).atDay(1).atStartOfDay(zone),
            name: .month(m), month: m, zone: zone
        )
    }

    public static func thisMonth(_ zone: TimeZone = .current) -> TimeSlice {
        ofMonth(LocalDate.now(zone).yearMonth, zone)
    }

    public static func ofDays(_ startDay: LocalDate, _ endDay: LocalDate, _ zone: TimeZone = .current) -> TimeSlice {
        TimeSlice(
            start: startDay.atStartOfDay(zone),
            endExclusive: endDay.plusDays(1).atStartOfDay(zone),
            name: .days(startDay, endDay), zone: zone
        )
    }

    /// Sunday to Saturday, as Android's `dayOfWeek.value % 7`.
    public static func thisWeek(_ zone: TimeZone = .current) -> TimeSlice {
        let today = LocalDate.now(zone)
        let start = today.plusDays(-Int64(today.dayOfWeek % 7))
        return ofDays(start, start.plusDays(6), zone)
    }

    public static func lastMonths(_ n: Int, _ zone: TimeZone = .current) -> TimeSlice {
        let end = LocalDate.now(zone).yearMonth
        return TimeSlice(
            start: end.minusMonths(n - 1).atDay(1).atStartOfDay(zone),
            endExclusive: end.plusMonths(1).atDay(1).atStartOfDay(zone),
            name: .lastMonths(n), zone: zone
        )
    }

    public static func thisYear(_ zone: TimeZone = .current) -> TimeSlice {
        let year = LocalDate.now(zone).year
        return TimeSlice(
            start: LocalDate(year, 1, 1).atStartOfDay(zone),
            endExclusive: LocalDate(year + 1, 1, 1).atStartOfDay(zone),
            name: .year(year), zone: zone
        )
    }

    /// From the day of the oldest record (today if none) to the end of today.
    public static func allTime(_ txns: [Txn], _ zone: TimeZone = .current) -> TimeSlice {
        let oldest = txns.map(\.atMillis).min() ?? Prefs.nowMillis()
        return TimeSlice(
            start: LocalDate.of(oldest, zone).atStartOfDay(zone),
            endExclusive: LocalDate.now(zone).plusDays(1).atStartOfDay(zone),
            name: .allTime, zone: zone
        )
    }
}

extension LocalDate {
    /// ISO day of the week, Monday 1 to Sunday 7, as `java.time.DayOfWeek.value`.
    public var dayOfWeek: Int {
        let d = (epochDay + 3) % 7
        return Int(d < 0 ? d + 7 : d) + 1
    }
}

/// Port of `MainViewModel.RecordFilter`: which accounts and categories the screens show,
/// one choice for Home, Transactions and Analysis alike. Made on any of them, it holds on
/// all of them until cleared. Empty is all.
public struct RecordFilter: Hashable, Sendable {
    public var accounts: Set<String>
    public var categories: Set<String>

    public init(accounts: Set<String> = [], categories: Set<String> = []) {
        self.accounts = accounts
        self.categories = categories
    }

    public var count: Int { accounts.count + categories.count }

    /// One account chosen: what the figures narrow to, its transfers in and out included.
    public var oneAccount: String? { accounts.count == 1 ? accounts.first : nil }

    public func admits(_ t: Txn) -> Bool {
        (categories.isEmpty || categories.contains(t.categoryId))
            && (accounts.isEmpty || accounts.contains(where: t.touches))
    }

    public func apply(_ txns: [Txn]) -> [Txn] { count == 0 ? txns : txns.filter(admits) }

    public func togglingAccount(_ id: String) -> RecordFilter {
        var f = self
        if f.accounts.contains(id) { f.accounts.remove(id) } else { f.accounts.insert(id) }
        return f
    }

    public func togglingCategory(_ id: String) -> RecordFilter {
        var f = self
        if f.categories.contains(id) { f.categories.remove(id) } else { f.categories.insert(id) }
        return f
    }

    /// Drops accounts that no longer exist: one deleted while chosen would leave every
    /// screen empty, with nothing to say why.
    public func keepingAccounts(_ ids: Set<String>) -> RecordFilter {
        RecordFilter(accounts: accounts.intersection(ids), categories: categories)
    }
}
