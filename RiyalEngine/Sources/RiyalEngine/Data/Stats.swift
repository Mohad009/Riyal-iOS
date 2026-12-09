import Foundation

/// Pure aggregation helpers for the Home, Categories and Analysis screens (Stats.kt).
///
/// One rule runs through all of it: **a transfer is never money earned or money spent.**
/// `flows` is the single gate that enforces it. And what comes in here has already been
/// through `counted`, so an archived record reaches none of these sums.
public enum Stats {

    /// Every record but the `archived` ones: what a figure is allowed to add up.
    public static func counted(_ txns: [Txn], _ archived: Set<String>) -> [Txn] {
        archived.isEmpty ? txns : txns.filter { !archived.contains($0.id) }
    }

    public static func ym(_ millis: Int64) -> YearMonth { YearMonth.of(millis) }

    /// The currency you actually transact in, most frequent one, falling back to the setting.
    public static func primaryCurrency(_ txns: [Txn], _ fallback: String) -> String {
        groupBy(txns, \.currency).kMaxBy { $0.1.count }?.0 ?? fallback
    }

    /// The records that count as money in or money out, in one currency, optionally
    /// narrowed to one account. Transfers are excluded here and nowhere else.
    private static func flows(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                              _ accountId: String?) -> [Txn] {
        txns.filter {
            $0.type.isFlow && $0.currency == currency && $0.atMillis >= start && $0.atMillis < endExclusive &&
                (accountId == nil || $0.touches(accountId!))
        }
    }

    public struct MonthTotals: Hashable, Sendable {
        public var spent: Int64
        public var received: Int64
        public var otherCurrencyCount: Int
        public var net: Int64 { received - spent }
    }

    public static func totalsFor(_ txns: [Txn], _ month: YearMonth, _ currency: String,
                                 accountId: String? = nil) -> MonthTotals {
        let (start, end) = month.bounds()
        return totalsIn(txns, start, end, currency, accountId: accountId)
    }

    public static func totalsIn(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                accountId: String? = nil) -> MonthTotals {
        var spent: Int64 = 0
        var received: Int64 = 0
        var other = 0
        for t in txns {
            if !t.type.isFlow { continue }
            if t.atMillis < start || t.atMillis >= endExclusive { continue }
            if let accountId, !t.touches(accountId) { continue }
            if t.currency != currency {
                other += 1
                continue
            }
            if t.isExpense { spent += t.amountMinor } else { received += t.amountMinor }
        }
        return MonthTotals(spent: spent, received: received, otherCurrencyCount: other)
    }

    /// What moved between the user's own accounts in a period; shown, never counted.
    public static func transferTotalIn(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                       accountId: String? = nil) -> Int64 {
        txns.filter {
            $0.isTransfer && $0.currency == currency && $0.atMillis >= start && $0.atMillis < endExclusive &&
                (accountId == nil || $0.touches(accountId!))
        }.reduce(0) { $0 + $1.amountMinor }
    }

    public struct Slice: Hashable, Sendable {
        public var categoryId: String
        public var amountMinor: Int64
        public var fraction: Float
    }

    /// Category split of one side of the ledger, biggest first.
    public static func breakdownIn(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                   accountId: String? = nil, type: TxnType = .EXPENSE) -> [Slice] {
        let matching = flows(txns, start, endExclusive, currency, accountId).filter { $0.type == type }
        let total = sum(matching)
        if total <= 0 { return [] }
        return groupBy(matching, \.categoryId)
            .map { ($0.0, sum($0.1)) }
            .kSortedBy { -$0.1 }
            .map { Slice(categoryId: $0.0, amountMinor: $0.1, fraction: Float($0.1) / Float(total)) }
    }

    public static func categoryTotalIn(_ txns: [Txn], _ categoryId: String, _ start: Int64, _ endExclusive: Int64,
                                       _ currency: String, accountId: String? = nil) -> Int64 {
        sum(flows(txns, start, endExclusive, currency, accountId).filter { $0.categoryId == categoryId })
    }

    // ── comparison against the previous, equally long period ──

    /// The window of the same length immediately before `start`.
    public static func previousWindow(_ start: Int64, _ endExclusive: Int64) -> (Int64, Int64) {
        let length = endExclusive - start
        return (start - length, start)
    }

    /// Change from `before` to `now` as a fraction (0.25 = up a quarter). Nil when there
    /// is nothing to compare against.
    public static func deltaPct(_ now: Int64, _ before: Int64) -> Float? {
        if before <= 0 { return nil }
        return Float(now - before) / Float(before)
    }

    public struct Mover: Hashable, Sendable {
        public var categoryId: String
        public var nowMinor: Int64
        public var beforeMinor: Int64
        public var deltaMinor: Int64 { nowMinor - beforeMinor }
        public var pct: Float? { deltaPct(nowMinor, beforeMinor) }
    }

    /// The categories whose spending changed most against the previous period.
    public static func biggestMovers(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                     accountId: String? = nil, limit: Int = 3, minMinor: Int64 = 0) -> [Mover] {
        let (prevStart, prevEnd) = previousWindow(start, endExclusive)
        let nowSlices = breakdownIn(txns, start, endExclusive, currency, accountId: accountId)
        let beforeSlices = breakdownIn(txns, prevStart, prevEnd, currency, accountId: accountId)
        var now: [String: Int64] = [:]
        var before: [String: Int64] = [:]
        for s in nowSlices { now[s.categoryId] = s.amountMinor }
        for s in beforeSlices { before[s.categoryId] = s.amountMinor }
        let keys = (nowSlices.map(\.categoryId) + beforeSlices.map(\.categoryId)).kDistinctBy { $0 }
        return Array(keys.map { Mover(categoryId: $0, nowMinor: now[$0] ?? 0, beforeMinor: before[$0] ?? 0) }
            .filter { abs($0.deltaMinor) > minMinor }
            .kSortedBy { -abs($0.deltaMinor) }
            .prefix(limit))
    }

    // ── cashflow ──

    public struct CashflowPoint: Hashable, Sendable {
        public var label: String
        public var spent: Int64
        public var received: Int64
        public var net: Int64 { received - spent }
    }

    /// `java.time`'s "uu" is a two-digit year; ICU's "u" is the extended year.
    static let monthYearPattern = "MMM yy"

    private static func label(_ day: LocalDate, _ pattern: String, _ zone: TimeZone) -> String {
        let f = Dates.pattern(pattern)
        let saved = f.timeZone
        f.timeZone = zone
        defer { f.timeZone = saved }
        return f.string(from: Date(timeIntervalSince1970: Double(day.atStartOfDay(zone)) / 1000))
    }

    /// Money in against money out, bucketed: days for a short window, weeks for a season,
    /// months beyond that.
    public static func cashflow(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                accountId: String? = nil, zone: TimeZone = .current) -> [CashflowPoint] {
        let startDay = LocalDate.of(start, zone)
        let endDay = LocalDate.of(endExclusive - 1, zone)
        let lastDay = min(endDay, LocalDate.now(zone))
        if lastDay < startDay { return [] }

        let inSlice = flows(txns, start, endExclusive, currency, accountId)
        let spanDays = lastDay.epochDay - startDay.epochDay + 1

        func bucket(_ list: [Txn]) -> (Int64, Int64) {
            var s: Int64 = 0, r: Int64 = 0
            for t in list { if t.isExpense { s += t.amountMinor } else { r += t.amountMinor } }
            return (s, r)
        }

        var out: [CashflowPoint] = []
        if spanDays <= 14 {
            var byDay: [LocalDate: [Txn]] = [:]
            for t in inSlice { byDay[LocalDate.of(t.atMillis, zone), default: []].append(t) }
            var day = startDay
            while day <= lastDay {
                let (s, r) = bucket(byDay[day] ?? [])
                out.append(CashflowPoint(label: label(day, "d MMM", zone), spent: s, received: r))
                day = day.plusDays(1)
            }
        } else if spanDays <= 120 {
            var byWeek: [LocalDate: [Txn]] = [:]
            for t in inSlice {
                let d = LocalDate.of(t.atMillis, zone)
                byWeek[startDay.plusDays(((d.epochDay - startDay.epochDay) / 7) * 7), default: []].append(t)
            }
            var weekStart = startDay
            while weekStart <= lastDay {
                let (s, r) = bucket(byWeek[weekStart] ?? [])
                out.append(CashflowPoint(label: label(weekStart, "d MMM", zone), spent: s, received: r))
                weekStart = weekStart.plusWeeks(1)
            }
        } else {
            var byMonth: [YearMonth: [Txn]] = [:]
            for t in inSlice { byMonth[YearMonth.of(t.atMillis, zone), default: []].append(t) }
            var m = startDay.yearMonth
            while m <= lastDay.yearMonth {
                let (s, r) = bucket(byMonth[m] ?? [])
                out.append(CashflowPoint(label: label(m.atDay(1), monthYearPattern, zone), spent: s, received: r))
                m = m.plusMonths(1)
            }
        }
        return out
    }

    // ── the backlog waiting for a category ──

    /// How often the user has filed into each category, counting their own answers only.
    public static func categoryUse(_ txns: [Txn]) -> [String: Int] {
        var out: [String: Int] = [:]
        for t in txns where t.categorySource == "user" && t.type != .TRANSFER { out[t.categoryId, default: 0] += 1 }
        return out
    }

    /// `cats` most-used first; a stable sort keeps the declared order for the rest.
    public static func rankCategories(_ cats: [Category], _ use: [String: Int]) -> [Category] {
        cats.kSortedBy { -(use[$0.id] ?? 0) }
    }

    public struct MerchantGroup: Hashable, Sendable {
        public var merchant: String
        public var type: TxnType
        public var amountMinor: Int64
        public var currency: String
        /// Newest first, the way every other list in the app reads.
        public var txns: [Txn]
        public var count: Int { txns.count }
        public var txnIds: [String] { txns.map(\.id) }
    }

    /// Records the scan could not place: still on the category it falls back to, and never
    /// touched by the user.
    public static func unfiled(_ txns: [Txn], archived: Set<String> = [], deferred: Set<String> = []) -> [Txn] {
        txns.filter {
            $0.type != .TRANSFER && $0.categorySource != "user" && $0.categoryId == Categories.defaultFor($0.type) &&
                !archived.contains($0.id) && !deferred.contains($0.id)
        }
    }

    /// The backlog as decisions rather than rows, biggest money first. Records naming no
    /// merchant cannot be batched, so they are left out.
    public static func unfiledByMerchant(_ txns: [Txn], _ currency: String, archived: Set<String> = [],
                                         deferred: Set<String> = []) -> [MerchantGroup] {
        struct Key: Hashable { let pattern: String; let type: TxnType }
        let named = unfiled(txns, archived: archived, deferred: deferred)
            .filter { !isBlank($0.merchant) && $0.currency == currency }
        return groupBy(named) { Key(pattern: UserRule.patternOf($0.merchant!), type: $0.type) }
            .map { key, list in
                MerchantGroup(merchant: displayName(list), type: key.type, amountMinor: sum(list), currency: currency,
                              txns: list.kSortedBy { -$0.atMillis })
            }
            .kSortedWith { a, b in a.amountMinor != b.amountMinor ? a.amountMinor > b.amountMinor : a.merchant.kCompare(b.merchant) < 0 }
    }

    /// Which of a group's spellings to put on the row: the one used most, the shortest on
    /// a tie, cleaned of a dangling connector first.
    private static func displayName(_ list: [Txn]) -> String {
        groupBy(list) { UserRule.stripDangling($0.merchant!) }
            .map { ($0.0, $0.1.count) }
            .kSortedWith { a, b in a.1 != b.1 ? a.1 > b.1 : a.0.kLength < b.0.kLength }
            .first!.0
    }

    // ── where the money went ──

    /// One place the money went in a period: every expense naming it. `key` is the way a
    /// rule is keyed, so the spellings a bank produces fold into the one shop they are.
    public struct Place: Hashable, Sendable {
        public var key: String
        public var name: String
        public var amountMinor: Int64
        public var count: Int
        /// The category most of the money here was filed under.
        public var categoryId: String
        /// For a place the user merged, the names it was made of; empty for any other.
        public var mergedFrom: [String] = []

        public var merged: Bool { key.hasPrefix(PlaceGroup.ID_PREFIX) }

        /// Is `query` in the name, or in a name it was merged from, whatever its case?
        public func matches(_ query: String) -> Bool {
            let q = searchKey(query)
            return searchKey(name).kContains(q) || mergedFrom.contains { searchKey($0).kContains(q) }
        }
    }

    private static func isBlank(_ s: String?) -> Bool { s == nil || s!.kIsBlank }

    /// Which place a record is at: the merged place its name was put in, or its own.
    private static func placeKeyOf(_ t: Txn, _ into: [String: PlaceGroup]) -> String? {
        guard let merchant = t.merchant, !merchant.kIsBlank else { return nil }
        let own = UserRule.patternOf(merchant)
        return into[own]?.id ?? own
    }

    private static func membersOf(_ groups: [PlaceGroup]) -> [String: PlaceGroup] {
        var out: [String: PlaceGroup] = [:]
        for g in groups { for m in g.members { out[m] = g } } // toMap: the last wins
        return out
    }

    /// What each of `keys` is called in the records; a key no record carries is shown as it is.
    public static func placeNames(_ txns: [Txn], _ keys: Set<String>) -> [String: String] {
        let found = txns.filter { t in
            guard let m = t.merchant, !m.kIsBlank else { return false }
            return keys.contains(UserRule.patternOf(m))
        }
        var names: [String: String] = [:]
        for (key, list) in groupBy(found, { UserRule.patternOf($0.merchant!) }) { names[key] = displayName(list) }
        var out: [String: String] = [:]
        for k in keys { out[k] = names[k] ?? k }
        return out
    }

    /// A name for places about to be merged: what their names begin with, when that is a
    /// word or more, else the first of them. `names` come biggest first.
    public static func suggestedName(_ names: [String]) -> String {
        guard let first = names.first?.kTrim else { return "" }
        let a = Array(first.utf16)
        var shared = a.count
        for other in names.dropFirst() {
            let o = Array(other.kTrim.utf16)
            var i = 0
            while i < shared && i < o.count && equalsIgnoreCase(a[i], o[i]) { i += 1 }
            shared = i
        }
        let prefix = first.kTake(shared).kTrimEnd { !KotlinText.isLetterOrDigit($0) }
        return prefix.kLength >= 3 ? prefix : first
    }

    /// Kotlin `Char.equals(other, ignoreCase = true)`.
    private static func equalsIgnoreCase(_ a: UInt16, _ b: UInt16) -> Bool {
        if a == b { return true }
        guard let x = Unicode.Scalar(a), let y = Unicode.Scalar(b) else { return false }
        return x.properties.uppercaseMapping == y.properties.uppercaseMapping ||
            x.properties.lowercaseMapping == y.properties.lowercaseMapping
    }

    /// A period's spending by place, biggest first, with what names no place beside it.
    public struct Places: Hashable, Sendable {
        public var places: [Place]
        public var unnamedMinor: Int64
        public var unnamedCount: Int
    }

    public static func placesIn(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                accountId: String? = nil, groups: [PlaceGroup] = []) -> Places {
        let into = membersOf(groups)
        var byId: [String: PlaceGroup] = [:]
        for g in groups { byId[g.id] = g }
        let spending = flows(txns, start, endExclusive, currency, accountId).filter(\.isExpense)
        let named = spending.filter { !isBlank($0.merchant) }
        let unnamed = spending.filter { isBlank($0.merchant) }
        let places = groupBy(named) { placeKeyOf($0, into)! }
            .map { key, list -> Place in
                let group = byId[key]
                let category = groupBy(list, \.categoryId).kMaxBy { sum($0.1) }!.0
                let mergedFrom = group == nil ? [] :
                    groupBy(list) { UserRule.patternOf($0.merchant!) }.map { displayName($0.1) }.sorted { $0.kCompare($1) < 0 }
                return Place(key: key, name: group?.name ?? displayName(list), amountMinor: sum(list), count: list.count,
                             categoryId: category, mergedFrom: mergedFrom)
            }
            .kSortedWith { a, b in a.amountMinor != b.amountMinor ? a.amountMinor > b.amountMinor : a.name.kCompare(b.name) < 0 }
        return Places(places: places, unnamedMinor: sum(unnamed), unnamedCount: unnamed.count)
    }

    /// The expenses behind the `Place` with this `key`, merged places included.
    public static func recordsAt(_ txns: [Txn], _ key: String, _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                 accountId: String? = nil, groups: [PlaceGroup] = []) -> [Txn] {
        let into = membersOf(groups)
        return flows(txns, start, endExclusive, currency, accountId).filter { $0.isExpense && placeKeyOf($0, into) == key }
    }

    // ── searching the records ──

    /// The records a search for `query` finds, by what their rows say or their amount.
    public static func search(_ txns: [Txn], _ query: String, accounts: [Account] = [],
                              groups: [PlaceGroup] = []) -> [Txn] {
        RecordIndex(txns, accounts: accounts, groups: groups).find(query)
    }

    private static let spaces = JRegex("\\s+")

    /// What a search compares: Latin digits, lower case, one space between words.
    public static func searchKey(_ text: String) -> String {
        spaces.replace(Numerals.latin(text).lowercased(), " ").kTrim
    }

    /// Every record's searchable words, worked out once.
    public final class RecordIndex: @unchecked Sendable {
        private let txns: [Txn]
        private let words: [String]
        private let figures: [String]

        /// Between one field and the next, so a search never matches across two.
        private static let SEPARATOR = "\u{0001}"

        public init(_ txns: [Txn], accounts: [Account] = [], groups: [PlaceGroup] = []) {
            self.txns = txns
            var names: [String: String] = [:]
            for a in accounts { names[a.id] = a.displayName }
            let into = membersOf(groups)
            var english: [String: String] = [:]
            for c in Categories.builtin { english[c.id] = c.name }
            words = txns.map { t in
                let place = t.merchant.flatMap { $0.kIsBlank ? nil : $0 }
                let parts: [String?] = [
                    place,
                    place.flatMap { into[UserRule.patternOf($0)]?.name },
                    Categories.byId(t.categoryId).name,
                    english[t.categoryId],
                    t.fromAccountId.flatMap { names[$0] },
                    t.toAccountId.flatMap { names[$0] },
                    t.sender,
                ]
                return searchKey(parts.compactMap { $0 }.joined(separator: RecordIndex.SEPARATOR))
            }
            figures = txns.map { t in
                var parts = [Money.toMajorPlain(t.amountMinor, t.currency)]
                if let minor = t.originalAmountMinor, let cur = t.originalCurrency { parts.append(Money.toMajorPlain(minor, cur)) }
                return parts.joined(separator: RecordIndex.SEPARATOR)
            }
        }

        /// The records `query` finds; all of them for a blank one.
        public func find(_ query: String) -> [Txn] {
            let q = searchKey(query)
            if q.isEmpty { return txns }
            let plain = q.replacingOccurrences(of: ",", with: "")
            let figure: String? = plain.kAny(KotlinText.isDigit) && plain.kAll { KotlinText.isDigit($0) || $0 == 0x2E }
                ? plain : nil
            return txns.indices.filter { i in
                words[i].kContains(q) || (figure != nil && figures[i].kContains(figure!))
            }.map { txns[$0] }
        }
    }

    // ── the shape of a period's spending ──

    /// What a period's spending was made of, beyond its total.
    public struct Spread: Hashable, Sendable {
        public var payments: Int
        public var deposits: Int
        public var medianMinor: Int64
        public var averageMinor: Int64
        public var activeDays: Int
        public var periodDays: Int
        public var busiestDayMillis: Int64?
        public var busiestDayMinor: Int64

        /// Share of what came in that was still there at the end, or nil if nothing came in.
        public func savedFraction(_ received: Int64, _ spent: Int64) -> Float? {
            received <= 0 ? nil : Float(received - spent) / Float(received)
        }
    }

    public static func spread(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                              accountId: String? = nil, zone: TimeZone = .current) -> Spread {
        let inPeriod = flows(txns, start, endExclusive, currency, accountId)
        let out = inPeriod.filter(\.isExpense)
        let amounts = out.map(\.amountMinor).sorted()
        let median: Int64 =
            amounts.isEmpty ? 0 :
            amounts.count % 2 == 1 ? amounts[amounts.count / 2] :
            (amounts[amounts.count / 2 - 1] + amounts[amounts.count / 2]) / 2
        let byDay = groupBy(out) { LocalDate.of($0.atMillis, zone) }
        let worst = byDay.kMaxBy { sum($0.1) }
        let days = max(Int((endExclusive - start) / 86_400_000), 1)
        return Spread(
            payments: out.count,
            deposits: inPeriod.count { $0.isIncome },
            medianMinor: median,
            averageMinor: out.isEmpty ? 0 : amounts.reduce(0, +) / Int64(out.count),
            activeDays: byDay.count,
            periodDays: days,
            busiestDayMillis: worst.map { $0.0.atStartOfDay(zone) },
            busiestDayMinor: worst.map { sum($0.1) } ?? 0
        )
    }

    public static func biggestExpenseIn(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                        accountId: String? = nil) -> Txn? {
        flows(txns, start, endExclusive, currency, accountId).filter(\.isExpense).kMaxBy(\.amountMinor)
    }

    // ── recurring charges ──

    public struct Recurring: Hashable, Sendable {
        public var merchant: String
        public var categoryId: String
        public var typicalMinor: Int64
        public var occurrences: Int
        public var intervalDays: Int
        public var lastAtMillis: Int64
        public var nextAtMillis: Int64
    }

    /// Subscriptions and standing charges: the same merchant billing at a steady cadence
    /// for a steady amount, at least three times.
    public static func recurring(_ txns: [Txn], _ currency: String, accountId: String? = nil,
                                 now: Int64 = Prefs.nowMillis(), limit: Int = 6) -> [Recurring] {
        let candidates = txns.filter {
            $0.isExpense && $0.currency == currency && !isBlank($0.merchant) && (accountId == nil || $0.touches(accountId!))
        }
        let found: [Recurring] = groupBy(candidates) { $0.merchant!.kTrim.lowercased() }.compactMap { _, group in
            if group.count < 3 { return nil }
            let sorted = group.kSortedBy(\.atMillis)
            let gapsDays = zip(sorted, sorted.dropFirst()).map { Int(($1.atMillis - $0.atMillis) / DAY_MILLIS) }
            let cadence = medianInt(gapsDays)
            guard let period = CADENCES.first(where: { $0.contains(cadence) }) else { return nil }
            // Every gap must sit near the cadence, or this is just a busy merchant.
            if gapsDays.contains(where: { !period.contains($0) }) { return nil }
            let amounts = sorted.map(\.amountMinor)
            let typical = medianLong(amounts)
            if typical <= 0 { return nil }
            if Double(amounts.max()!) / Double(amounts.min()!) > AMOUNT_TOLERANCE { return nil }
            let last = sorted.last!
            return Recurring(merchant: last.merchant!.kTrim, categoryId: last.categoryId, typicalMinor: typical,
                             occurrences: sorted.count, intervalDays: cadence, lastAtMillis: last.atMillis,
                             nextAtMillis: last.atMillis + Int64(cadence) * DAY_MILLIS)
        }
        return Array(found.filter { $0.nextAtMillis > now - GRACE_MILLIS }.kSortedBy { -$0.typicalMinor }.prefix(limit))
    }

    private static func medianInt(_ values: [Int]) -> Int {
        values.isEmpty ? 0 : values.sorted()[values.count / 2]
    }

    private static func medianLong(_ values: [Int64]) -> Int64 {
        values.isEmpty ? 0 : values.sorted()[values.count / 2]
    }

    // ── budgets ──

    public struct BudgetLineProgress: Hashable, Sendable {
        public var categoryId: String
        public var spentMinor: Int64
        public var capMinor: Int64

        public init(_ categoryId: String, spentMinor: Int64, capMinor: Int64) {
            self.categoryId = categoryId; self.spentMinor = spentMinor; self.capMinor = capMinor
        }

        public var fraction: Float { capMinor > 0 ? Float(spentMinor) / Float(capMinor) : 0 }
        public var over: Bool { spentMinor > capMinor }
        public var remainingMinor: Int64 { capMinor - spentMinor }
    }

    public struct BudgetProgress: Hashable, Sendable {
        public var plan: BudgetPlan
        public var lines: [BudgetLineProgress]
        public var totalSpentMinor: Int64
        public var totalCapMinor: Int64
        /// How much of the plan's period has already gone by, 0...1.
        public var elapsedFraction: Float
        /// Spending outside any budgeted category, so the totals stay honest.
        public var unbudgetedMinor: Int64

        public var fraction: Float { totalCapMinor > 0 ? Float(totalSpentMinor) / Float(totalCapMinor) : 0 }
        public var over: Bool { totalSpentMinor > totalCapMinor }
        /// The money is going faster than the calendar.
        public var aheadOfPace: Bool { elapsedFraction > 0 && fraction > elapsedFraction }
    }

    /// The `n` budget lines closest to (or past) their cap.
    public static func mostAtRisk(_ lines: [BudgetLineProgress], _ n: Int) -> [BudgetLineProgress] {
        Array(lines.kSortedWith { a, b in a.fraction != b.fraction ? a.fraction > b.fraction : a.spentMinor > b.spentMinor }.prefix(n))
    }

    public static func budgetProgress(_ plan: BudgetPlan, _ txns: [Txn], _ currency: String, accountId: String? = nil,
                                      now: Int64 = Prefs.nowMillis()) -> BudgetProgress {
        // Kotlin kept the plan's lines in the order they were saved; a dictionary has no
        // order, so equal caps go by category id.
        let lines = plan.lines.sorted { $0.key.kCompare($1.key) < 0 }
            .map { categoryId, cap in
                BudgetLineProgress(categoryId,
                                   spentMinor: categoryTotalIn(txns, categoryId, plan.startMillis, plan.endExclusiveMillis,
                                                               currency, accountId: accountId),
                                   capMinor: cap)
            }
            .kSortedBy { -$0.capMinor }
        let allSpent = totalsIn(txns, plan.startMillis, plan.endExclusiveMillis, currency, accountId: accountId).spent
        let budgetedSpent = lines.reduce(0) { $0 + $1.spentMinor }
        let span = max(plan.endExclusiveMillis - plan.startMillis, 1)
        let elapsed = min(max(Float(now - plan.startMillis) / Float(span), 0), 1)
        return BudgetProgress(plan: plan, lines: lines, totalSpentMinor: budgetedSpent, totalCapMinor: plan.totalMinor,
                              elapsedFraction: elapsed, unbudgetedMinor: max(allSpent - budgetedSpent, 0))
    }

    // ── time-slice helpers used by Analysis ──

    /// Average per elapsed day of the slice (days in the future don't dilute it).
    public static func avgSpentPerDayIn(_ spent: Int64, _ start: Int64, _ endExclusive: Int64,
                                        zone: TimeZone = .current) -> Int64 {
        let startDay = LocalDate.of(start, zone)
        let endDay = LocalDate.of(endExclusive - 1, zone)
        let lastCounted = min(endDay, LocalDate.now(zone))
        return spent / max(lastCounted.epochDay - startDay.epochDay + 1, 1)
    }

    public struct TrendPoint: Hashable, Sendable {
        public var label: String
        public var spentCumulative: Int64
        public var receivedCumulative: Int64
    }

    /// Running totals across the slice, day by day (month by month for long slices),
    /// stopping at today.
    public static func cumulativeTrend(_ txns: [Txn], _ start: Int64, _ endExclusive: Int64, _ currency: String,
                                       accountId: String? = nil, zone: TimeZone = .current) -> [TrendPoint] {
        let startDay = LocalDate.of(start, zone)
        let endDay = LocalDate.of(endExclusive - 1, zone)
        let lastDay = min(endDay, LocalDate.now(zone))
        if lastDay < startDay { return [] }
        let inSlice = flows(txns, start, endExclusive, currency, accountId)
        let totalDays = lastDay.epochDay - startDay.epochDay + 1
        var spent: Int64 = 0
        var received: Int64 = 0
        var out: [TrendPoint] = []
        func add(_ list: [Txn]?) {
            for t in list ?? [] { if t.isExpense { spent += t.amountMinor } else { received += t.amountMinor } }
        }
        if totalDays <= 92 {
            var byDay: [LocalDate: [Txn]] = [:]
            for t in inSlice { byDay[LocalDate.of(t.atMillis, zone), default: []].append(t) }
            var day = startDay
            while day <= lastDay {
                add(byDay[day])
                out.append(TrendPoint(label: label(day, "d MMM", zone), spentCumulative: spent, receivedCumulative: received))
                day = day.plusDays(1)
            }
        } else {
            var byMonth: [YearMonth: [Txn]] = [:]
            for t in inSlice { byMonth[YearMonth.of(t.atMillis, zone), default: []].append(t) }
            var m = startDay.yearMonth
            while m <= lastDay.yearMonth {
                add(byMonth[m])
                out.append(TrendPoint(label: label(m.atDay(1), monthYearPattern, zone), spentCumulative: spent,
                                      receivedCumulative: received))
                m = m.plusMonths(1)
            }
        }
        return out
    }

    /// Mood for the mascot: +1 when spending is well under income, -1 when it exceeds it.
    public static func mood(_ totals: MonthTotals) -> Float {
        if totals.received <= 0 { return totals.spent == 0 ? 0.6 : 0.1 }
        let ratio = Float(totals.spent) / Float(totals.received)
        return min(max(1 - (ratio / 1.25) * 2, -1), 1)
    }

    public enum Mood: String, Sendable { case QUIET, NO_INCOME_YET, WELL_UNDER, FINE, CLOSE, OVER }

    public static func moodLabel(_ totals: MonthTotals) -> Mood {
        if totals.received <= 0 { return totals.spent == 0 ? .QUIET : .NO_INCOME_YET }
        let ratio = Float(totals.spent) / Float(totals.received)
        if ratio < 0.5 { return .WELL_UNDER }
        if ratio < 0.8 { return .FINE }
        if ratio <= 1.0 { return .CLOSE }
        return .OVER
    }

    private static let DAY_MILLIS: Int64 = 24 * 60 * 60 * 1000

    /// Weekly, fortnightly, monthly, quarterly and yearly billing, with slack.
    private static let CADENCES: [ClosedRange<Int>] = [6...8, 13...16, 26...35, 85...95, 355...375]

    /// A "same" charge may vary by a third; beyond that it is a variable bill.
    private static let AMOUNT_TOLERANCE = 1.35

    /// A charge stays listed for a while after its due date before it looks stale.
    private static let GRACE_MILLIS: Int64 = 45 * DAY_MILLIS

    private static func sum(_ txns: [Txn]) -> Int64 { txns.reduce(0) { $0 + $1.amountMinor } }
}
