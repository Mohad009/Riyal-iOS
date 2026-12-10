import Foundation

/// What the user picked about one message: which of its amounts moved, which is the balance
/// after it (`TemplateFields.NO_BALANCE` for none), and who was paid. Ported from Android's
/// `ui/compose/Reading.kt`; the pickers and the dialog are the app's.
public struct ReadingPick: Hashable, Sendable {
    public var amount: Int?
    public var balance: Int?
    public var shop: String?
    public var noShop: Bool

    public init(amount: Int? = nil, balance: Int? = nil, shop: String? = nil, noShop: Bool = false) {
        self.amount = amount; self.balance = balance; self.shop = shop; self.noShop = noShop
    }

    /// This amount moved. An amount cannot be its own balance.
    public func choosingAmount(_ i: Int) -> ReadingPick {
        var p = self
        p.amount = i
        p.balance = balance.flatMap { $0 != i ? $0 : nil } ?? TemplateFields.NO_BALANCE
        return p
    }
}

/// A message's amounts and names, as the pickers offer them.
public struct ReadingChoices: Sendable {
    public let body: String
    public let parser: SmsParser
    public let amounts: [SmsParser.AmountChoice]
    public let shops: [String]

    public init(_ body: String, defaultCurrency: String) {
        self.body = body
        parser = SmsParser(expenseKeywords: [], incomeKeywords: [], defaultCurrency: defaultCurrency)
        amounts = parser.amountChoices(body)
        shops = parser.shopChoices(body)
    }

    /// Something to pick between.
    public var worthAsking: Bool { amounts.count >= 2 || !shops.isEmpty }

    /// How the reader took it, to start from: `amountMinor` in `currency`, and `merchant`.
    public func start(_ amountMinor: Int64?, _ currency: String?, _ merchant: String?) -> ReadingPick {
        let amount = FieldInference.indexOf(amounts, amountMinor, currency)
        return ReadingPick(
            amount: amount,
            balance: amounts.indices.last { $0 != amount && amounts[$0].nearBalance } ?? TemplateFields.NO_BALANCE,
            shop: merchant.flatMap { m in shops.first { $0.caseInsensitiveCompare(m) == .orderedSame } },
            noShop: false
        )
    }

    /// What `pick` changed from `start`, as the fields of the message's kind: only the parts
    /// the user moved, so the rest is still the reader's to decide. `amountNeeded` keeps the
    /// amount even unmoved, for a message the reader found none in.
    public func fields(_ start: ReadingPick, _ pick: ReadingPick, amountNeeded: Bool = false) -> TemplateFields? {
        var f = TemplateFields(
            amount: pick.amount.flatMap { amountNeeded || $0 != start.amount ? $0 : nil },
            balance: pick.balance.flatMap { $0 != start.balance ? $0 : nil },
            noShop: pick.noShop && !start.noShop
        )
        if let shop = pick.shop, shop != start.shop {
            f = parser.placeShop(body, shop, f) ?? f
        }
        return f.placesAnything ? f : nil
    }
}
