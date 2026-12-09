import Foundation

// Port of data/Model.kt. Names and fields as on Android; the JSON lives in Store, as there.

/// Which way money moved *in one message*: the parser's vocabulary only. Stored records
/// speak `TxnType`, because a transfer is money out and money in at once.
public enum Direction: String, Sendable, Hashable, CaseIterable { case EXPENSE, INCOME }

/// The three operations a record can be. A TRANSFER moves money between two of the user's
/// own accounts, so it must never land in an income or an expense total.
public enum TxnType: String, Sendable, Hashable, CaseIterable {
    case INCOME, EXPENSE, TRANSFER

    public var isFlow: Bool { self != .TRANSFER }

    public static func of(_ direction: Direction) -> TxnType {
        direction == .INCOME ? .INCOME : .EXPENSE
    }
}

public struct Category: Hashable, Sendable {
    public var id: String
    public var name: String
    public var income: Bool = false
    /// ARGB colour; 0 means "use the built-in/default colour for this id".
    public var color: Int32 = 0
    /// True for user-created categories, which can be renamed, recoloured, deleted.
    public var custom: Bool = false
    /// Which icon to draw, for user categories; blank draws the generic shape.
    public var icon: String = ""

    public init(_ id: String, _ name: String, income: Bool = false, color: Int32 = 0, custom: Bool = false, icon: String = "") {
        self.id = id
        self.name = name
        self.income = income
        self.color = color
        self.custom = custom
        self.icon = icon
    }
}

/// The category registry: fixed built-ins plus whatever the user added. `Store` calls
/// `setCustom` whenever the user's list loads or changes.
public enum Categories {

    /// Display order, and the ranking a picker falls back to. Ids are permanent: records,
    /// rules and budget lines point at them.
    public static let builtin: [Category] = [
        Category("food", "Food & Dining"),
        Category("groceries", "Groceries"),
        Category("transport", "Transport & Fuel"),
        Category("car", "Car & Service"),
        Category("publictransport", "Public Transport"),
        Category("bills", "Phone & Internet"),
        Category("utilities", "Utilities"),
        Category("rent", "Rent"),
        Category("shopping", "Shopping"),
        Category("health", "Health"),
        Category("entertainment", "Entertainment"),
        Category("subscriptions", "Subscriptions"),
        Category("travel", "Travel"),
        Category("education", "Education"),
        Category("personalcare", "Personal Care"),
        Category("home", "Home & Furniture"),
        Category("insurance", "Insurance"),
        Category("loan", "Loan & Credit"),
        Category("charity", "Charity & Zakat"),
        Category("giving", "Gifts Given"),
        Category("government", "Government & Taxes"),
        Category("fees", "Fees & Charges"),
        Category("cash", "Cash & ATM"),
        Category("sending", "Money Sent"),
        Category("transfer", "Transfers"),
        Category("other", "Other"),
        Category("salary", "Salary", income: true),
        Category("business", "Business & Freelance", income: true),
        Category("investment", "Investment & Interest", income: true),
        Category("rental", "Rent Received", income: true),
        Category("reimbursement", "Reimbursement", income: true),
        Category("cashback", "Cashback & Rewards", income: true),
        Category("refund", "Refunds", income: true),
        Category("gift", "Gifts & Support", income: true),
        Category("borrowed", "Loan Received", income: true),
        Category("income", "Other Income", income: true),
    ]

    public static let DEFAULT_EXPENSE = "other"
    public static let DEFAULT_INCOME = "income"
    public static let CUSTOM_ID_PREFIX = "u_"
    /// The category every TRANSFER record carries; kept out of the pickers.
    public static let TRANSFER_ID = "transfer"

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var custom: [Category] = []
        var localized: [Category] = Categories.builtin
        var localizedById: [String: Category] = Dictionary(uniqueKeysWithValues: Categories.builtin.map { ($0.id, $0) })
    }

    private static let state = State()

    private static func read<T>(_ body: (State) -> T) -> T {
        state.lock.lock()
        defer { state.lock.unlock() }
        return body(state)
    }

    /// Called by `Store` on load and on every change to the user's categories.
    public static func setCustom(_ list: [Category]) {
        let marked = list.map { c -> Category in var c = c; c.custom = true; return c }
        state.lock.lock()
        state.custom = marked
        state.lock.unlock()
    }

    /// Built-in names in the app's language.
    public static func setNames(_ translated: [String: String]) {
        let localized = builtin.map { cat -> Category in
            guard let name = translated[cat.id] else { return cat }
            var c = cat; c.name = name; return c
        }
        state.lock.lock()
        state.localized = localized
        state.localizedById = Dictionary(uniqueKeysWithValues: localized.map { ($0.id, $0) })
        state.lock.unlock()
    }

    /// Built-ins first (their order is meaningful), then user categories.
    public static var ALL: [Category] { read { $0.localized + $0.custom } }

    public static var custom: [Category] { read { $0.custom } }

    public static func byId(_ id: String) -> Category {
        read { s in
            s.localizedById[id] ?? s.custom.first { $0.id == id } ?? s.localizedById[DEFAULT_EXPENSE]!
        }
    }

    /// Pickable categories for one direction of money, transfers excluded.
    public static func forDirection(_ direction: Direction) -> [Category] {
        ALL.filter { $0.income == (direction == .INCOME) && $0.id != TRANSFER_ID }
    }

    /// Pickable categories for a record type; a transfer has no choice to make.
    public static func forType(_ type: TxnType) -> [Category] {
        switch type {
        case .INCOME: return forDirection(.INCOME)
        case .EXPENSE: return forDirection(.EXPENSE)
        case .TRANSFER: return []
        }
    }

    public static func defaultFor(_ type: TxnType) -> String {
        switch type {
        case .INCOME: return DEFAULT_INCOME
        case .EXPENSE: return DEFAULT_EXPENSE
        case .TRANSFER: return TRANSFER_ID
        }
    }

    private static let builtinColors: [String: UInt32] = [
        "food": 0xFFFF7043, "groceries": 0xFF26A69A, "transport": 0xFF42A5F5, "car": 0xFF3949AB,
        "publictransport": 0xFF00ACC1, "bills": 0xFFFFB300, "utilities": 0xFFF9A825, "rent": 0xFF00838F,
        "shopping": 0xFFEC407A, "health": 0xFF66BB6A, "entertainment": 0xFFAB47BC,
        "subscriptions": 0xFF7C4DFF, "travel": 0xFF29B6F6, "education": 0xFF7E57C2,
        "personalcare": 0xFF8E24AA, "home": 0xFF6D4C41, "insurance": 0xFF546E7A, "loan": 0xFFC62828,
        "charity": 0xFFAD1457, "giving": 0xFFE64A19, "government": 0xFF455A64, "fees": 0xFF8D6E63,
        "cash": 0xFF78909C, "sending": 0xFFFF8A65, "transfer": 0xFFFFA726, "other": 0xFF9E9E9E,
        "salary": 0xFF43A047, "business": 0xFF00897B, "investment": 0xFF5C6BC0, "rental": 0xFF00BFA5,
        "reimbursement": 0xFF0288D1, "cashback": 0xFFAFB42B, "refund": 0xFF26C6DA, "gift": 0xFFD4A017,
        "borrowed": 0xFFEF6C00, "income": 0xFF9CCC65,
    ]

    /// The palette offered to user categories (also used to auto-assign on create).
    public static let PALETTE: [Int32] = [
        0xFFEF5350, 0xFFEC407A, 0xFFAB47BC, 0xFF7E57C2, 0xFF5C6BC0, 0xFF42A5F5, 0xFF29B6F6,
        0xFF26A69A, 0xFF66BB6A, 0xFF9CCC65, 0xFFFFB300, 0xFFFF7043, 0xFF8D6E63, 0xFF78909C,
    ].map { Int32(bitPattern: $0) }

    /// ARGB as Android's `Int` (negative for opaque colours), so stored values match.
    public static func colorFor(_ id: String) -> Int32 {
        if let c = builtinColors[id] { return Int32(bitPattern: c) }
        let custom = read { $0.custom.first { $0.id == id }?.color ?? 0 }
        return custom != 0 ? custom : Int32(bitPattern: builtinColors["other"]!)
    }
}

/// The sorts of account a bank texts about.
public enum AccountKind: String, Sendable, Hashable, CaseIterable { case CURRENT, SAVINGS, CARD, WALLET }

/// One bank account. The live balance is `opening + (money in) - (money out)` after
/// `openingAtMillis`, never stored.
public struct Account: Hashable, Sendable {
    public var id: String
    public var name: String
    public var bankName: String
    /// Last 3-6 digits the bank quotes ("a/c XXXX1234"), used to route messages here.
    public var last4: String?
    public var currency: String
    public var openingBalanceMinor: Int64
    public var openingAtMillis: Int64
    /// SMS sender ids whose messages belong to this account.
    public var senderIds: Set<String> = []
    public var color: Int32 = 0
    public var archived: Bool = false
    public var needsBalance: Bool = false
    public var kind: AccountKind = .CURRENT
    /// Other digits proven to be this account (or an account merged into it).
    public var aliases: Set<String> = []

    public init(id: String, name: String, bankName: String, last4: String?, currency: String,
                openingBalanceMinor: Int64, openingAtMillis: Int64, senderIds: Set<String> = [],
                color: Int32 = 0, archived: Bool = false, needsBalance: Bool = false,
                kind: AccountKind = .CURRENT, aliases: Set<String> = []) {
        self.id = id; self.name = name; self.bankName = bankName; self.last4 = last4
        self.currency = currency; self.openingBalanceMinor = openingBalanceMinor
        self.openingAtMillis = openingAtMillis; self.senderIds = senderIds; self.color = color
        self.archived = archived; self.needsBalance = needsBalance; self.kind = kind; self.aliases = aliases
    }

    /// Whether a message quoting `tail` is about this account.
    public func answersTo(_ tail: String) -> Bool { last4 == tail || aliases.contains(tail) }

    /// "Bank Muscat · 0019", or the nickname the user set.
    public var displayName: String {
        let n = name.kTrim
        return n.isEmpty ? Account.defaultNameOf(bankName, last4) : n
    }

    /// The account named for a list where every row already says the same bank: "0019".
    public var shortName: String {
        let n = name.kTrim
        if !n.isEmpty { return n }
        if let tail = last4?.kTrim, !tail.isEmpty { return tail }
        let bank = Account.bankLabel(bankName)
        return bank.isEmpty ? displayName : bank
    }

    public static let ID_PREFIX = "acc_"

    private final class Names: @unchecked Sendable {
        let lock = NSLock()
        var generic = "Account"
        var banks: [String: String] = [:]
    }

    private static let names = Names()

    /// "Account" in the app's language.
    public static var genericName: String {
        get { names.lock.lock(); defer { names.lock.unlock() }; return names.generic }
        set { names.lock.lock(); names.generic = newValue; names.lock.unlock() }
    }

    /// Bank names in the app's language, by the name stored on the account.
    public static var bankNames: [String: String] {
        get { names.lock.lock(); defer { names.lock.unlock() }; return names.banks }
        set { names.lock.lock(); names.banks = newValue; names.lock.unlock() }
    }

    public static func bankLabel(_ bankName: String) -> String {
        let bank = bankName.kTrim
        return bankNames[bank] ?? bank
    }

    /// The name an account carries when the user hasn't nicknamed it.
    public static func defaultNameOf(_ bankName: String, _ last4: String?) -> String {
        let bank = bankLabel(bankName)
        let tail = last4?.kTrim
        let hasTail = !(tail ?? "").isEmpty
        if !bank.isEmpty && hasTail { return "\(bank) · \(tail!)" }
        if !bank.isEmpty { return bank }
        if hasTail { return "\(genericName) · \(tail!)" }
        return genericName
    }
}

/// One budget plan: a period plus a spending cap per expense category.
public struct BudgetPlan: Hashable, Sendable {
    public var id: String
    public var label: String
    public var startMillis: Int64
    public var endExclusiveMillis: Int64
    /// categoryId -> cap in minor units. Only positive caps are kept.
    public var lines: [String: Int64] = [:]

    public init(id: String, label: String, startMillis: Int64, endExclusiveMillis: Int64, lines: [String: Int64] = [:]) {
        self.id = id; self.label = label; self.startMillis = startMillis
        self.endExclusiveMillis = endExclusiveMillis; self.lines = lines
    }

    public var totalMinor: Int64 { lines.values.reduce(0, +) }

    public func covers(_ millis: Int64) -> Bool { millis >= startMillis && millis < endExclusiveMillis }

    /// True when this plan's period overlaps `start ..< endExclusive` at all.
    public func overlaps(_ start: Int64, _ endExclusive: Int64) -> Bool {
        startMillis < endExclusive && start < endExclusiveMillis
    }

    public static let ID_PREFIX = "bp_"
}

/// A candidate internal transfer, never applied silently.
public struct TransferProposal: Hashable, Sendable {
    public var id: String
    public var outTxnId: String
    public var inTxnId: String
    public var fromAccountId: String?
    public var toAccountId: String?
    public var amountMinor: Int64
    public var currency: String
    public var atMillis: Int64
    public var state: String = TransferProposal.STATE_PENDING

    public init(id: String, outTxnId: String, inTxnId: String, fromAccountId: String?, toAccountId: String?,
                amountMinor: Int64, currency: String, atMillis: Int64, state: String = TransferProposal.STATE_PENDING) {
        self.id = id; self.outTxnId = outTxnId; self.inTxnId = inTxnId; self.fromAccountId = fromAccountId
        self.toAccountId = toAccountId; self.amountMinor = amountMinor; self.currency = currency
        self.atMillis = atMillis; self.state = state
    }

    public static let STATE_PENDING = "pending"
    public static let STATE_ACCEPTED = "accepted"
    public static let STATE_REJECTED = "rejected"

    /// Stable across rescans, because transaction ids hash the message itself.
    public static func idFor(_ outTxnId: String, _ inTxnId: String) -> String { "\(outTxnId)|\(inTxnId)" }
}

/// One record. An expense only has a source, income only a destination, a transfer both.
public struct Txn: Hashable, Sendable {
    public var id: String
    public var atMillis: Int64
    public var amountMinor: Int64
    public var currency: String
    public var type: TxnType
    /// EXPENSE: the account it left · TRANSFER: the source · INCOME: nil.
    public var fromAccountId: String?
    /// INCOME: the account it landed in · TRANSFER: the destination · EXPENSE: nil.
    public var toAccountId: String?
    public var merchant: String?
    public var sender: String
    /// For a scanned record this is the SMS text itself; it is the row's description.
    public var body: String
    public var categoryId: String
    public var categorySource: String // "auto" | "user"
    public var confidence: Int // 0...100
    public var manual: Bool = false
    /// TRANSFER only: the ids of the two messages merged into this record.
    public var legIds: [String] = []
    /// What the bank actually charged, when it charged another currency.
    public var originalAmountMinor: Int64?
    public var originalCurrency: String?

    public init(id: String, atMillis: Int64, amountMinor: Int64, currency: String, type: TxnType,
                fromAccountId: String? = nil, toAccountId: String? = nil, merchant: String?, sender: String,
                body: String, categoryId: String, categorySource: String, confidence: Int, manual: Bool = false,
                legIds: [String] = [], originalAmountMinor: Int64? = nil, originalCurrency: String? = nil) {
        self.id = id; self.atMillis = atMillis; self.amountMinor = amountMinor; self.currency = currency
        self.type = type; self.fromAccountId = fromAccountId; self.toAccountId = toAccountId
        self.merchant = merchant; self.sender = sender; self.body = body; self.categoryId = categoryId
        self.categorySource = categorySource; self.confidence = confidence; self.manual = manual
        self.legIds = legIds; self.originalAmountMinor = originalAmountMinor; self.originalCurrency = originalCurrency
    }

    public var isConverted: Bool { originalCurrency != nil && originalAmountMinor != nil }
    public var isExpense: Bool { type == .EXPENSE }
    public var isIncome: Bool { type == .INCOME }
    public var isTransfer: Bool { type == .TRANSFER }

    /// The single account a flow record belongs to (nil for an unassigned one).
    public var accountId: String? { fromAccountId ?? toAccountId }

    /// True when this record touches `accountId` at either end.
    public func touches(_ accountId: String) -> Bool { fromAccountId == accountId || toAccountId == accountId }

    /// What this record does to `accountId`'s balance: negative out, positive in.
    public func signedFor(_ accountId: String) -> Int64 {
        if accountId == fromAccountId { return -amountMinor }
        if accountId == toAccountId { return amountMinor }
        return 0
    }
}

public struct ReviewItem: Hashable, Sendable {
    public var id: String
    public var atMillis: Int64
    public var sender: String
    public var body: String
    public var reason: String
    public var state: String = ReviewItem.STATE_PENDING
    /// The amount read from a message whose direction could not be told.
    public var amountMinor: Int64?
    public var currency: String?
    /// Words that would make its kind readable next time, best first.
    public var suggestedWords: [String] = []

    public init(id: String, atMillis: Int64, sender: String, body: String, reason: String,
                state: String = ReviewItem.STATE_PENDING, amountMinor: Int64? = nil, currency: String? = nil,
                suggestedWords: [String] = []) {
        self.id = id; self.atMillis = atMillis; self.sender = sender; self.body = body; self.reason = reason
        self.state = state; self.amountMinor = amountMinor; self.currency = currency; self.suggestedWords = suggestedWords
    }

    /// Answerable in one tap: the figure is known, only the direction is missing.
    public var directionOnly: Bool { amountMinor != nil }

    public static let STATE_PENDING = "pending"
    public static let STATE_DISMISSED = "dismissed"
    public static let STATE_RESOLVED = "resolved"
}

/// Places the user said are one (a chain named by branch), keyed by `UserRule.patternOf`.
public struct PlaceGroup: Hashable, Sendable {
    public var id: String
    public var name: String
    public var members: Set<String>

    public init(id: String, name: String, members: Set<String>) {
        self.id = id; self.name = name; self.members = members
    }

    /// Starts every id, which no place's own key (a shop's name) ever does.
    public static let ID_PREFIX = "merged:"
}

public struct UserRule: Hashable, Sendable {
    public var pattern: String
    public var categoryId: String

    public init(pattern: String, categoryId: String) {
        self.pattern = pattern; self.categoryId = categoryId
    }

    private static let runOfSpace = JRegex("\\s+")

    /// Connector words that can only be left over at the end of a cut name.
    private static let danglingTail = JRegex(
        "(?:\\s+(?:in|on|at|to|from|for|with|by|of|via|and|into|" +
            "في|فى|من|إلى|الى|لدى|عن|و|ب|ل))+$",
        ignoreCase: true
    )

    /// Drops trailing connector words; a name of nothing but connectors is kept whole.
    public static func stripDangling(_ name: String) -> String {
        let flat = runOfSpace.replace(name.kTrim, " ")
        let stripped = danglingTail.replace(flat, "").kTrim
        return stripped.kIsBlank ? flat : stripped
    }

    /// The one spelling a counterparty is keyed by: case and spacing flattened, a dangling
    /// tail dropped, punctuation kept.
    public static func patternOf(_ merchant: String) -> String { stripDangling(merchant).lowercased() }
}

/// A kind of message the user dismissed from Review.
public struct MutedTemplate: Hashable, Sendable {
    public var template: String
    public var sender: String
    public var sample: String
    public var at: Int64

    public init(template: String, sender: String, sample: String, at: Int64) {
        self.template = template; self.sender = sender; self.sample = sample; self.at = at
    }
}

public struct ScanSummary: Hashable, Sendable {
    public var at: Int64
    public var tookMs: Int64
    public var scanned: Int
    public var matched: Int
    public var parsed: Int
    public var review: Int
    public var skipped: Int
    public var transfers: Int = 0

    public init(at: Int64, tookMs: Int64, scanned: Int, matched: Int, parsed: Int, review: Int, skipped: Int, transfers: Int = 0) {
        self.at = at; self.tookMs = tookMs; self.scanned = scanned; self.matched = matched
        self.parsed = parsed; self.review = review; self.skipped = skipped; self.transfers = transfers
    }
}
