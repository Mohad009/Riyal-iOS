import Foundation

/// A made-up store for screenshots: two banks, a wallet, three months of records (a few at
/// shops with no category yet), two messages for Review, a budget, a goal and a
/// subscription, laid out around "now" so the current month always has some.
/// iOS only (no Kotlin file): the app opens it with the `-RiyalDemo` launch argument, in a
/// store of its own, so CI can photograph every screen without anyone's data.
///
/// Every name, number and message here is invented, in the shape real ones take.
public enum DemoData {

    public struct Contents: Sendable {
        public let accounts: [Account]
        public let txns: [Txn]
        public let budget: BudgetPlan
        public let goal: Goal
        public let subscription: Subscription
        /// Messages the reader stopped at, for Review.
        public let reviews: [ReviewItem]
    }

    public static let CURRENCY = "OMR"
    public static let MAIN_ACCOUNT = "demo_main"
    public static let SAVINGS_ACCOUNT = "demo_savings"
    public static let WALLET_ACCOUNT = "demo_wallet"

    private static let DAY: Int64 = 86_400_000

    /// One made-up record: where in its month it falls (0 the first day, 1 today or the
    /// month's last day), how much, and where.
    private struct Line {
        let at: Double
        let baisa: Int64
        let type: TxnType
        let merchant: String?
        let category: String
        var account = MAIN_ACCOUNT
        var to: String? = nil
    }

    /// The same month repeats with small changes, so the months compare.
    private static func month(_ n: Int) -> [Line] {
        let bump = Int64(n) * 350
        return [
            Line(at: 0.02, baisa: 850_000, type: .INCOME, merchant: "Example Company LLC", category: "salary", account: MAIN_ACCOUNT),
            Line(at: 0.05, baisa: 180_000, type: .EXPENSE, merchant: "Example Properties", category: "rent"),
            Line(at: 0.08, baisa: 14_200 + bump, type: .EXPENSE, merchant: "Sample Fuel Station", category: "transport"),
            Line(at: 0.12, baisa: 32_750 + bump, type: .EXPENSE, merchant: "Example Hypermarket", category: "groceries"),
            Line(at: 0.15, baisa: 3_600, type: .EXPENSE, merchant: "Example Cafe", category: "food"),
            Line(at: 0.18, baisa: 12_000, type: .EXPENSE, merchant: "Sample Telecom", category: "bills"),
            Line(at: 0.22, baisa: 100_000, type: .TRANSFER, merchant: nil, category: "transfer",
                 account: MAIN_ACCOUNT, to: SAVINGS_ACCOUNT),
            Line(at: 0.26, baisa: 8_450, type: .EXPENSE, merchant: "Example Pharmacy", category: "health"),
            Line(at: 0.31, baisa: 4_990, type: .EXPENSE, merchant: "Sample Streaming", category: "subscriptions"),
            Line(at: 0.35, baisa: 21_300 + bump, type: .EXPENSE, merchant: "Example Hypermarket", category: "groceries"),
            Line(at: 0.40, baisa: 2_400, type: .EXPENSE, merchant: "Example Cafe", category: "food", account: WALLET_ACCOUNT),
            Line(at: 0.44, baisa: 46_000, type: .EXPENSE, merchant: "Sample Electronics", category: "shopping"),
            Line(at: 0.49, baisa: 25_000, type: .EXPENSE, merchant: "Example Utilities Co", category: "utilities"),
            Line(at: 0.53, baisa: 15_100, type: .EXPENSE, merchant: "Sample Fuel Station", category: "transport"),
            Line(at: 0.58, baisa: 6_750, type: .EXPENSE, merchant: "Example Burger", category: "food"),
            Line(at: 0.62, baisa: 3_250, type: .INCOME, merchant: "Sample Rewards", category: "cashback"),
            Line(at: 0.67, baisa: 19_900, type: .EXPENSE, merchant: "Sample Clothing", category: "shopping"),
            Line(at: 0.72, baisa: 5_000, type: .EXPENSE, merchant: nil, category: "other", account: WALLET_ACCOUNT),
            Line(at: 0.78, baisa: 28_640 + bump, type: .EXPENSE, merchant: "Example Hypermarket", category: "groceries"),
            Line(at: 0.83, baisa: 9_500, type: .EXPENSE, merchant: "Sample Cinema", category: "entertainment"),
            Line(at: 0.88, baisa: 4_150, type: .EXPENSE, merchant: "Example Cafe", category: "food"),
            Line(at: 0.94, baisa: 1_234_560, type: .EXPENSE, merchant: "Example Car Showroom", category: "car",
                 account: SAVINGS_ACCOUNT),
            Line(at: 0.97, baisa: 13_800, type: .EXPENSE, merchant: "Sample Fuel Station", category: "transport"),
            // No category found: Needs a category, one name long enough to wrap.
            Line(at: 0.47, baisa: 7_250, type: .EXPENSE, merchant: "Sample Trading", category: "other"),
            Line(at: 0.91, baisa: 18_400 + bump, type: .EXPENSE,
                 merchant: "Example General Trading and Contracting Company", category: "other"),
        ].filter { n == 0 || $0.category != "car" } // the big one is this month's only
    }

    /// The demo as of `now`: this month up to today, and the months before it in full,
    /// `months` in all. Three for the screenshots; many more to time a long history (M17:
    /// Transactions was slow to show on its first open).
    public static func build(now: Int64, zone: TimeZone = .current, months: Int = 3) -> Contents {
        let thisMonth = YearMonth.of(now, zone)
        let (monthStart, monthEnd) = thisMonth.bounds(zone)
        let months = max(months, 1)
        let opening = thisMonth.minusMonths(months).bounds(zone).0

        let accounts = [
            Account(id: MAIN_ACCOUNT, name: "Example Bank", bankName: "Example Bank", last4: "1234",
                    currency: CURRENCY, openingBalanceMinor: 1_240_500, openingAtMillis: opening,
                    senderIds: ["EXAMPLEBNK"]),
            Account(id: SAVINGS_ACCOUNT, name: "Sample Bank", bankName: "Sample Bank", last4: "5678",
                    currency: CURRENCY, openingBalanceMinor: 3_500_000, openingAtMillis: opening,
                    senderIds: ["SAMPLEBANK"], kind: .SAVINGS),
            Account(id: WALLET_ACCOUNT, name: "Example Pay", bankName: "Example Pay", last4: nil,
                    currency: CURRENCY, openingBalanceMinor: 40_000, openingAtMillis: opening,
                    senderIds: ["EXAMPLEPAY"], kind: .WALLET),
        ]

        var txns: [Txn] = []
        for back in 0..<months {
            let (start, end) = back == 0 ? (monthStart, min(now, monthEnd)) : thisMonth.minusMonths(back).bounds(zone)
            // This month's records spread over the days so far, ending an hour ago.
            let span = max(end - start - DAY / 24, DAY / 24)
            for (i, line) in month(back).enumerated() {
                // Never ahead of now, even an hour into a month.
                let at = min(start + Int64(Double(span) * line.at), now - 60_000)
                txns.append(txn(line, at: at, month: back, index: i, accounts: accounts))
            }
        }
        txns.sort { $0.atMillis > $1.atMillis }

        let budget = BudgetPlan(id: "demo_budget", label: "", startMillis: monthStart, endExclusiveMillis: monthEnd,
                                lines: ["groceries": 120_000, "food": 40_000, "transport": 50_000, "shopping": 60_000])
        let goal = Goal(id: "demo_goal", name: "Example trip", targetMinor: 1_500_000, currency: CURRENCY,
                        startMinor: 400_000, sinceMillis: opening)
        let renews = LocalDate.of(now, zone).plusDays(9).atStartOfDay(zone)
        let subscription = Subscription(id: Subscription.ID_PREFIX + "demo", name: "Sample Streaming",
                                        amountMinor: 4_990, currency: CURRENCY, every: .MONTH, renewsMillis: renews,
                                        merchant: "Sample Streaming", categoryId: "subscriptions")
        let reviews = [
            // The figure read, only its direction unknown.
            ReviewItem(id: "demo_review_1", atMillis: now - 3 * DAY / 24, sender: "EXAMPLEBNK",
                       body: "OMR 6.500 a/c XXXX1234 Example Laundry ref 0000. Avl Bal OMR ####.###",
                       reason: ReviewReason.DIRECTION_UNKNOWN, amountMinor: 6_500, currency: CURRENCY),
            // No amount the reader could take.
            ReviewItem(id: "demo_review_2", atMillis: now - DAY, sender: "SAMPLEBANK",
                       body: "Your card ending 5678 was used at Sample Online Store. Call us if this wasn't you.",
                       reason: ReviewReason.NO_AMOUNT),
        ].filter { $0.atMillis >= opening }
        return Contents(accounts: accounts, txns: txns, budget: budget, goal: goal, subscription: subscription,
                        reviews: reviews)
    }

    /// A payment written by someone Riyal doesn't know, in Arabic as many of Oman's are, for
    /// the screens that ask whether it is the user's bank (M22). A yes makes it a record.
    public static func newSender(now: Int64) -> InboxEntry {
        let at = now - 40 * 60_000
        return InboxEntry(sender: "alerts@example.com",
                          body: "تم خصم OMR 6.400 من حسابك رقم 0427XXXXXXXX9012 بإستخدام بطاقة الخصم المباشر في "
                              + "EXAMPLE TRADING MUSCAT بتاريخ \(day(at)). رصيدك الحالي هو OMR 218.500.",
                          atMillis: at, route: .shortcut, capturedAtMillis: at)
    }

    /// The day as banks here write one, 20261223.
    private static func day(_ millis: Int64) -> String {
        Dates.pattern("yyyyMMdd").string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }

    private static func txn(_ line: Line, at: Int64, month: Int, index: Int, accounts: [Account]) -> Txn {
        let account = accounts.first { $0.id == line.account }!
        let amount = Money.format(line.baisa, CURRENCY)
        let tail = account.last4.map { "a/c XXXX\($0)" } ?? "your wallet"
        let body: String
        switch line.type {
        case .EXPENSE:
            body = "\(amount) was debited from \(tail) at \(line.merchant ?? "a merchant"). Avl Bal OMR ####.###"
        case .INCOME:
            body = "\(amount) was credited to \(tail) from \(line.merchant ?? "a sender"). Avl Bal OMR ####.###"
        case .TRANSFER:
            body = "\(amount) was transferred from \(tail) to a/c XXXX5678."
        }
        return Txn(id: "demo_\(month)_\(index)", atMillis: at, amountMinor: line.baisa, currency: CURRENCY,
                   type: line.type,
                   fromAccountId: line.type == .INCOME ? nil : line.account,
                   toAccountId: line.type == .INCOME ? line.account : line.to,
                   merchant: line.merchant, sender: account.senderIds.first!, body: body,
                   // Filed as if by the user: a made-up shop's category isn't one the categorizer
                   // would find, so an auto one would fall back to Other whenever the rules are
                   // applied again (a name filed in Needs a category). Other stays auto, to ask.
                   categoryId: line.category, categorySource: line.category == "other" ? "auto" : "user",
                   confidence: 90)
    }
}
