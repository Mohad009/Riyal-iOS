import Foundation

/// The parts of `java.time` the engine uses: a calendar day and a calendar month, turned
/// to and from epoch millis in a time zone. Proleptic Gregorian, as `java.time` is.
public struct LocalDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year; self.month = month; self.day = day
    }

    public static func < (a: LocalDate, b: LocalDate) -> Bool { a.epochDay < b.epochDay }

    /// ISO `yyyy-MM-dd`, as `LocalDate.toString()`.
    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Days since 1970-01-01 (Howard Hinnant's days-from-civil).
    public var epochDay: Int64 {
        let y = Int64(month <= 2 ? year - 1 : year)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + Int64(day) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public static func ofEpochDay(_ days: Int64) -> LocalDate {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return LocalDate(Int(y), Int(m), Int(d))
    }

    public func plusDays(_ n: Int64) -> LocalDate { .ofEpochDay(epochDay + n) }
    public func plusWeeks(_ n: Int64) -> LocalDate { plusDays(7 * n) }

    public var yearMonth: YearMonth { YearMonth(year, month) }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// The day `millis` falls on in `zone`.
    public static func of(_ millis: Int64, _ zone: TimeZone = .current) -> LocalDate {
        let date = Date(timeIntervalSince1970: Double(millis) / 1000)
        let c = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return LocalDate(c.year!, c.month!, c.day!)
    }

    public static func now(_ zone: TimeZone = .current) -> LocalDate { of(Prefs.nowMillis(), zone) }

    /// The first moment of this day in `zone`, in epoch millis.
    public func atStartOfDay(_ zone: TimeZone = .current) -> Int64 {
        let date = LocalDate.calendar(zone).date(from: DateComponents(year: year, month: month, day: day))!
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}

public struct YearMonth: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(_ year: Int, _ month: Int) { self.year = year; self.month = month }

    public static func < (a: YearMonth, b: YearMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }

    /// ISO `yyyy-MM`, as `YearMonth.toString()`.
    public var description: String { String(format: "%04d-%02d", year, month) }

    public static func of(_ millis: Int64, _ zone: TimeZone = .current) -> YearMonth { LocalDate.of(millis, zone).yearMonth }

    public func plusMonths(_ n: Int) -> YearMonth {
        let total = year * 12 + (month - 1) + n
        let y = total >= 0 ? total / 12 : (total - 11) / 12
        return YearMonth(y, total - y * 12 + 1)
    }

    public func minusMonths(_ n: Int) -> YearMonth { plusMonths(-n) }

    public func atDay(_ day: Int) -> LocalDate { LocalDate(year, month, day) }

    /// Start of the month and start of the next, in epoch millis.
    public func bounds(_ zone: TimeZone = .current) -> (Int64, Int64) {
        (atDay(1).atStartOfDay(zone), plusMonths(1).atDay(1).atStartOfDay(zone))
    }
}
