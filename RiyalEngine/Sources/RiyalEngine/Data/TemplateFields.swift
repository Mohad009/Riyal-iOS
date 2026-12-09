import Foundation

/// Where a kind of message keeps its facts: which of its amounts moved, which is the
/// balance after it, and where the shop's name sits. Port of `data/TemplateFields.kt`.
///
/// Amounts are counted in the order the message quotes them (`SmsParser.amountChoices`).
/// The shop is found from the word written right before it (the how-manieth time it
/// comes), up to the word written right after it.
public struct TemplateFields: Hashable, Sendable {
    /// Which of its amounts moved, counted from the start; nil leaves it to the reader.
    public var amount: Int?
    /// Which is the balance after it, or `NO_BALANCE`; nil leaves it to the reader.
    public var balance: Int?
    /// The word right before the shop's name.
    public var shopAfter: String?
    /// Which time that word comes, from the start: 0 for the first.
    public var shopAfterNth: Int = 0
    /// The word right after the shop's name, if a word comes next.
    public var shopUntil: String?
    /// The user said nobody is named.
    public var noShop: Bool = false
    /// Shown by the user rather than worked out; never replaced by a worked-out one.
    public var taught: Bool = false
    public var atMillis: Int64 = 0

    public init(amount: Int? = nil, balance: Int? = nil, shopAfter: String? = nil, shopAfterNth: Int = 0,
                shopUntil: String? = nil, noShop: Bool = false, taught: Bool = false, atMillis: Int64 = 0) {
        self.amount = amount; self.balance = balance; self.shopAfter = shopAfter
        self.shopAfterNth = shopAfterNth; self.shopUntil = shopUntil; self.noShop = noShop
        self.taught = taught; self.atMillis = atMillis
    }

    /// Whether it says anything at all.
    public var placesAnything: Bool { amount != nil || balance != nil || shopAfter != nil || noShop }

    /// "It quotes no balance": the reader must not take one of its amounts for it.
    public static let NO_BALANCE = -1
}

/// Which of a template's amounts is the amount and which the balance, by arithmetic: in
/// one account's messages written alike, the balance moves from one message to the next
/// by exactly that message's amount.
public enum FieldInference {

    /// One message of a template, with its amounts and how the reader took them.
    public struct Sample: Hashable, Sendable {
        public var key: String
        public var atMillis: Int64
        public var amounts: [SmsParser.AmountChoice]
        /// Which of `amounts` the reader took as the amount; nil when none.
        public var readAmount: Int?
        /// Which it took as the balance; nil when none.
        public var readBalance: Int?

        public init(key: String, atMillis: Int64, amounts: [SmsParser.AmountChoice], readAmount: Int?, readBalance: Int?) {
            self.key = key; self.atMillis = atMillis; self.amounts = amounts
            self.readAmount = readAmount; self.readBalance = readBalance
        }
    }

    /// Times a pair must move the balance by the amount, with no other pair as often.
    public static let LINKS = 2

    private struct Pair: Hashable { let i: Int; let j: Int }
    private struct Read: Hashable { let amount: Int?; let balance: Int? }

    public static func infer(_ samples: [Sample]) -> [String: TemplateFields] {
        var out: [String: TemplateFields] = [:]
        for (key, group) in groupBy(samples, \.key) {
            if group.count <= LINKS { continue }
            let ordered = group.kSortedBy(\.atMillis)
            var links: [Pair: Int] = [:]
            for k in 1..<ordered.count {
                let before = ordered[k - 1].amounts
                let now = ordered[k].amounts
                for i in now.indices {
                    guard let amount = now[i].minor, amount > 0 else { continue }
                    for j in now.indices {
                        if i == j || j >= before.count { continue }
                        let after = now[j]
                        let was = before[j]
                        guard let balance = after.minor, let previous = was.minor else { continue }
                        if after.currency != now[i].currency || was.currency != after.currency { continue }
                        let moved = balance - previous
                        if moved == amount || moved == -amount { links[Pair(i: i, j: j), default: 0] += 1 }
                    }
                }
            }
            guard let bestValue = links.values.max() else { continue }
            if bestValue < LINKS || links.values.filter({ $0 == bestValue }).count > 1 { continue }
            let best = links.first { $0.value == bestValue }!.key
            // How the reader takes it most of the time: if that is the pair, nothing to learn.
            var counts: [(Read, Int)] = []
            for s in group {
                let r = Read(amount: s.readAmount, balance: s.readBalance)
                if let at = counts.firstIndex(where: { $0.0 == r }) { counts[at].1 += 1 } else { counts.append((r, 1)) }
            }
            let read = counts.kMaxBy { $0.1 }?.0
            if read == Read(amount: best.i, balance: best.j) { continue }
            out[key] = TemplateFields(amount: best.i, balance: best.j)
        }
        return out
    }

    /// Which of `amounts` is `minor` in `currency`: the first, skipping `not`.
    public static func indexOf(_ amounts: [SmsParser.AmountChoice], _ minor: Int64?, _ currency: String?, not: Int? = nil) -> Int? {
        guard let minor, let currency else { return nil }
        return amounts.indices.first { k in k != not && amounts[k].minor == minor && amounts[k].currency == currency }
    }
}

/// Kotlin `groupBy`: groups in the order their keys first appear.
func groupBy<T, K: Hashable>(_ items: [T], _ key: (T) -> K) -> [(K, [T])] {
    var order: [K] = []
    var groups: [K: [T]] = [:]
    for item in items {
        let k = key(item)
        if groups[k] == nil { order.append(k) }
        groups[k, default: []].append(item)
    }
    return order.map { ($0, groups[$0]!) }
}
