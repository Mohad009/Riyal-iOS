import Foundation

/// iOS only (M13): a charge that comes back on a schedule, kept so the user is reminded
/// before it renews. Android has no subscriptions; the store keeps them under keys of
/// their own, which Android leaves alone.
public struct Subscription: Hashable, Sendable {

    /// How often it renews. A month steps by calendar months, keeping its day.
    public enum Every: String, CaseIterable, Hashable, Sendable {
        case WEEK, FORTNIGHT, MONTH, QUARTER, YEAR

        /// The step nearest a gap found between charges, as `Stats.recurring` finds them.
        public static func of(days: Int) -> Every? {
            switch days {
            case 6...8: return .WEEK
            case 13...16: return .FORTNIGHT
            case 26...35: return .MONTH
            case 85...95: return .QUARTER
            case 355...375: return .YEAR
            default: return nil
            }
        }

        /// The `n`th renewal after `from`. A month's day that a shorter month lacks falls on
        /// its last day, and the months after go back to the day.
        public func after(_ from: LocalDate, _ n: Int) -> LocalDate {
            switch self {
            case .WEEK: return from.plusDays(7 * Int64(n))
            case .FORTNIGHT: return from.plusDays(14 * Int64(n))
            case .MONTH: return Every.months(from, n)
            case .QUARTER: return Every.months(from, 3 * n)
            case .YEAR: return Every.months(from, 12 * n)
            }
        }

        /// How many days before its date a charge still counts as that renewal: banks bill
        /// a little early, and a message can carry an earlier day.
        var earlyDays: Int64 {
            switch self {
            case .WEEK: return 2
            case .FORTNIGHT: return 4
            case .MONTH: return 7
            case .QUARTER: return 14
            case .YEAR: return 30
            }
        }

        private static func months(_ from: LocalDate, _ n: Int) -> LocalDate {
            let ym = from.yearMonth.plusMonths(n)
            let length = ym.plusMonths(1).atDay(1).plusDays(-1).day
            return ym.atDay(min(from.day, length))
        }
    }

    public var id: String
    public var name: String
    public var amountMinor: Int64
    public var currency: String
    public var every: Every
    /// A renewal day, as the start of that day: the schedule counts on from it.
    public var renewsMillis: Int64
    /// Days before a renewal the reminder comes; 0 for none.
    public var remindDays: Int
    /// The day a free trial must be cancelled by, as the start of that day.
    public var trialEndsMillis: Int64?
    /// The shop its charges come from, as the records name it: a charge there moves the
    /// next renewal on. Nil for one added by hand without a shop.
    public var merchant: String?
    public var categoryId: String?

    public init(id: String, name: String, amountMinor: Int64, currency: String, every: Every, renewsMillis: Int64,
                remindDays: Int = Subscriptions.DEFAULT_REMIND, trialEndsMillis: Int64? = nil,
                merchant: String? = nil, categoryId: String? = nil) {
        self.id = id; self.name = name; self.amountMinor = amountMinor; self.currency = currency
        self.every = every; self.renewsMillis = renewsMillis; self.remindDays = remindDays
        self.trialEndsMillis = trialEndsMillis; self.merchant = merchant; self.categoryId = categoryId
    }

    public static let ID_PREFIX = "sub_"
}

/// Where each subscription stands today, the reminders to set for them, and the steady
/// charges in the records that may be ones the user hasn't added. Nothing here goes online:
/// the reminders are the phone's own notifications.
public enum Subscriptions {

    /// The reminder choices: none, or so many days before.
    public static let REMIND_CHOICES = [0, 1, 3, 7]
    public static let DEFAULT_REMIND = 3
    /// The hour of the day a reminder comes, on the phone's clock.
    public static let REMIND_HOUR = 9
    /// Renewals ahead reminded of per subscription, so reminders keep coming for a while
    /// even if Riyal isn't opened.
    public static let AHEAD = 3
    /// iOS keeps 64 pending notifications per app; this leaves room.
    public static let MAX_REMINDERS = 60

    /// How a shop's name is compared: the records' names and a subscription's.
    public static func key(_ merchant: String) -> String { merchant.kTrim.lowercased() }

    /// The money that went out at `sub`'s shop in its currency, oldest first.
    public static func charges(_ sub: Subscription, _ txns: [Txn]) -> [Txn] {
        guard let merchant = sub.merchant, !merchant.kIsBlank else { return [] }
        let k = key(merchant)
        return txns.filter { $0.isExpense && $0.currency == sub.currency && $0.merchant.map(key) == k }
            .kSortedBy(\.atMillis)
    }

    /// The day the schedule counts from now: the one saved, or, once a charge has come at
    /// its shop on or near (or after) that day, the renewal after that charge.
    static func anchor(_ sub: Subscription, _ txns: [Txn], zone: TimeZone) -> LocalDate {
        let saved = LocalDate.of(sub.renewsMillis, zone)
        guard let last = charges(sub, txns).last else { return saved }
        let charged = LocalDate.of(last.atMillis, zone)
        if charged < saved.plusDays(-sub.every.earlyDays) { return saved }
        return sub.every.after(charged, 1)
    }

    /// The renewals from today on, the first `count` of them. On its day a renewal is still
    /// to come; the day after, the next one is.
    public static func renewals(_ sub: Subscription, _ txns: [Txn], count: Int, now: Int64 = Prefs.nowMillis(),
                                zone: TimeZone = .current) -> [LocalDate] {
        let start = anchor(sub, txns, zone: zone)
        let today = LocalDate.of(now, zone)
        var n = 0
        // Skip ahead roughly, then step: a weekly one saved years ago stays quick.
        if start < today {
            let days = Int(today.epochDay - start.epochDay)
            let per: Int
            switch sub.every {
            case .WEEK: per = 7
            case .FORTNIGHT: per = 14
            case .MONTH: per = 31
            case .QUARTER: per = 92
            case .YEAR: per = 366
            }
            n = max(days / per - 1, 0)
        }
        while sub.every.after(start, n) < today { n += 1 }
        return (0..<max(count, 0)).map { sub.every.after(start, n + $0) }
    }

    public static func nextRenewal(_ sub: Subscription, _ txns: [Txn], now: Int64 = Prefs.nowMillis(),
                                   zone: TimeZone = .current) -> LocalDate {
        renewals(sub, txns, count: 1, now: now, zone: zone)[0]
    }

    /// The trial's last day, while it is today or still to come.
    public static func trialEnd(_ sub: Subscription, now: Int64 = Prefs.nowMillis(),
                                zone: TimeZone = .current) -> LocalDate? {
        guard let millis = sub.trialEndsMillis else { return nil }
        let end = LocalDate.of(millis, zone)
        return end < LocalDate.of(now, zone) ? nil : end
    }

    /// A subscription as the page lists it.
    public struct Upcoming: Hashable, Sendable {
        public var subscription: Subscription
        public var next: LocalDate
        /// Set while a free trial runs: the day to cancel by.
        public var trialEnd: LocalDate?
        /// Days from today to the trial's end while one runs, else to the renewal: the day
        /// the row names. Renewals before a trial's end are not reminded of either.
        public var daysLeft: Int
    }

    /// Every subscription, the soonest first.
    public static func upcoming(_ subs: [Subscription], _ txns: [Txn], now: Int64 = Prefs.nowMillis(),
                                zone: TimeZone = .current) -> [Upcoming] {
        let today = LocalDate.of(now, zone)
        return subs.map { sub in
            let next = nextRenewal(sub, txns, now: now, zone: zone)
            let trial = trialEnd(sub, now: now, zone: zone)
            let first = trial ?? next
            return Upcoming(subscription: sub, next: next, trialEnd: trial,
                            daysLeft: Int(first.epochDay - today.epochDay))
        }
        .kSortedWith { a, b in
            a.daysLeft != b.daysLeft ? a.daysLeft < b.daysLeft : a.subscription.name.kCompare(b.subscription.name) < 0
        }
    }

    /// A notification to set on the phone.
    public struct Reminder: Hashable, Sendable {
        public enum Kind: String, Hashable, Sendable { case renews, trialEnds }

        /// Names the notification, so setting the same reminder again replaces it.
        public var id: String
        public var subscriptionId: String
        public var kind: Kind
        public var fireAtMillis: Int64
        /// The renewal or the trial's last day.
        public var due: LocalDate
        public var daysBefore: Int
        public var name: String
        public var amountMinor: Int64
        public var currency: String

        // Swift's memberwise init is internal; the app makes these too (its tests).
        public init(id: String, subscriptionId: String, kind: Kind, fireAtMillis: Int64, due: LocalDate,
                    daysBefore: Int, name: String, amountMinor: Int64, currency: String) {
            self.id = id
            self.subscriptionId = subscriptionId
            self.kind = kind
            self.fireAtMillis = fireAtMillis
            self.due = due
            self.daysBefore = daysBefore
            self.name = name
            self.amountMinor = amountMinor
            self.currency = currency
        }
    }

    /// What the notification ids start with, so the app can clear only its own.
    public static let REMINDER_PREFIX = "sub."

    /// The reminders to have set now: `remindDays` before each of the next renewals, at
    /// `REMIND_HOUR`, and before a trial's end. One whose time has gone is left out, as are
    /// renewals a running trial comes before (its own reminder covers them). Soonest first,
    /// at most `MAX_REMINDERS`.
    public static func reminders(_ subs: [Subscription], _ txns: [Txn], now: Int64 = Prefs.nowMillis(),
                                 zone: TimeZone = .current) -> [Reminder] {
        var out: [Reminder] = []
        for sub in subs where sub.remindDays > 0 {
            func remind(_ kind: Reminder.Kind, _ due: LocalDate) {
                let fire = due.plusDays(-Int64(sub.remindDays)).atStartOfDay(zone) + Int64(REMIND_HOUR) * 3_600_000
                guard fire > now else { return }
                let tag = kind == .trialEnds ? ".trial." : "."
                out.append(Reminder(id: REMINDER_PREFIX + sub.id + tag + due.description, subscriptionId: sub.id,
                                    kind: kind, fireAtMillis: fire, due: due, daysBefore: sub.remindDays,
                                    name: sub.name, amountMinor: sub.amountMinor, currency: sub.currency))
            }
            let trial = trialEnd(sub, now: now, zone: zone)
            if let trial { remind(.trialEnds, trial) }
            for due in renewals(sub, txns, count: AHEAD, now: now, zone: zone) where trial.map({ due > $0 }) ?? true {
                remind(.renews, due)
            }
        }
        return Array(out.kSortedWith { a, b in
            a.fireAtMillis != b.fireAtMillis ? a.fireAtMillis < b.fireAtMillis : a.id.kCompare(b.id) < 0
        }.prefix(MAX_REMINDERS))
    }

    /// A steady charge in the records that no subscription follows and the user hasn't
    /// said is not one.
    public struct Found: Hashable, Sendable {
        public var recurring: Stats.Recurring
        public var currency: String
        public var every: Subscription.Every

        public var key: String { Subscriptions.key(recurring.merchant) }
    }

    /// What `Stats.recurring` finds in every currency, less the shops a subscription
    /// follows and those in `notSubscriptions` (keys), the biggest first.
    public static func found(_ txns: [Txn], _ subs: [Subscription], notSubscriptions: Set<String>,
                             now: Int64 = Prefs.nowMillis()) -> [Found] {
        let followed = Set(subs.compactMap { $0.merchant.map(key) })
        let currencies = txns.filter(\.isExpense).map(\.currency).kDistinct()
        let all = currencies.flatMap { currency in
            Stats.recurring(txns, currency, now: now, limit: Int.max).compactMap { r -> Found? in
                guard let every = Subscription.Every.of(days: r.intervalDays) else { return nil }
                return Found(recurring: r, currency: currency, every: every)
            }
        }
        return all.filter { !followed.contains($0.key) && !notSubscriptions.contains($0.key) }
            .kSortedWith { a, b in
                a.recurring.typicalMinor != b.recurring.typicalMinor
                    ? a.recurring.typicalMinor > b.recurring.typicalMinor
                    : a.key.kCompare(b.key) < 0
            }
    }

    /// The subscription a found charge becomes when the user says yes: its shop, usual
    /// amount and step, renewing a step after its last charge.
    public static func from(_ f: Found, id: String, zone: TimeZone = .current) -> Subscription {
        let last = LocalDate.of(f.recurring.lastAtMillis, zone)
        return Subscription(id: id, name: f.recurring.merchant, amountMinor: f.recurring.typicalMinor,
                            currency: f.currency, every: f.every,
                            renewsMillis: f.every.after(last, 1).atStartOfDay(zone),
                            merchant: f.recurring.merchant, categoryId: f.recurring.categoryId)
    }
}
