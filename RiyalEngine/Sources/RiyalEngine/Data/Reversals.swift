import Foundation

/// A bank taking a card payment back. Not a record of its own, but the payment it takes
/// back must stop counting.
public struct Reversal: Hashable, Sendable {
    /// The reversal message's own id.
    public var id: String
    public var sender: String
    public var atMillis: Int64
    public var amountMinor: Int64
    public var currency: String
    /// The record that brought the money back, where the bank wrote the return as money in
    /// of its own ("تم إسترجاع ... من <name>"): beside the payment it undoes, it is no
    /// income, so it counts towards nothing either.
    public var recordId: String?

    public init(_ id: String, _ sender: String, _ atMillis: Int64, _ amountMinor: Int64, _ currency: String,
                recordId: String? = nil) {
        self.id = id; self.sender = sender; self.atMillis = atMillis; self.amountMinor = amountMinor; self.currency = currency
        self.recordId = recordId
    }
}

/// Which payment each reversal takes back. The two arrive in either order.
public enum Reversals {

    /// How far apart a payment and its reversal can be, either way round.
    public static let WINDOW_MILLIS: Int64 = 7 * 24 * 60 * 60 * 1000

    /// Payment id to the reversal that took it back: for each reversal, the nearest
    /// money-out record in time from the same sender for the same amount (or what the bank
    /// charged, for one bought abroad) that no other reversal took. Manual records never.
    public static func pair(_ records: [Txn], _ reversals: [Reversal]) -> [String: Reversal] {
        if reversals.isEmpty { return [:] }
        var payments: [String: [Txn]] = [:]
        for t in records where t.type == .EXPENSE && !t.manual {
            payments[t.sender.kTrim.lowercased(), default: []].append(t)
        }
        var taken: [String: Reversal] = [:]
        for r in reversals.kSortedBy(\.atMillis) {
            let candidates = (payments[r.sender.kTrim.lowercased()] ?? []).filter { p in
                taken[p.id] == nil && abs(p.atMillis - r.atMillis) <= WINDOW_MILLIS &&
                    ((p.amountMinor == r.amountMinor && p.currency == r.currency) ||
                        (p.originalAmountMinor == r.amountMinor && p.originalCurrency == r.currency))
            }
            guard let payment = candidates.kMinBy({ abs($0.atMillis - r.atMillis) }) else { continue }
            taken[payment.id] = r
        }
        return taken
    }

    /// Words a bank writes money sent back into the account it left with ("تم إسترجاع ر.ع
    /// 1.000 في حساب ... من <name>", a transfer that did not go through). Such a message is
    /// money in, and read as it; `returned` finds the payment it undoes.
    public static let RETURN_WORDS = ["استرجاع", "إسترجاع"]

    public static func isReturn(_ body: String) -> Bool { RETURN_WORDS.contains { body.kContains($0) } }

    private static let SPACES = JRegex("\\s+")

    /// Payment id to the money-in record that brought it back: for each record worded as a
    /// return, the money-out record from the same sender for the same amount, into the
    /// account it left, within `WINDOW_MILLIS` either way, that nothing else took back -
    /// one to the same name before any other, then the nearest in time. A return that
    /// matches no payment stays the money in it is, and neither side is ever one made by
    /// hand. `taken` are the payments a reversal message already took back.
    public static func returned(_ records: [Txn], _ taken: Set<String>) -> [String: Reversal] {
        let returns = records.filter { $0.type == .INCOME && !$0.manual && isReturn($0.body) }
        if returns.isEmpty { return [:] }
        var payments: [String: [Txn]] = [:]
        for t in records where t.type == .EXPENSE && !t.manual && !taken.contains(t.id) {
            payments[t.sender.kTrim.lowercased(), default: []].append(t)
        }
        var out: [String: Reversal] = [:]
        for r in returns.kSortedBy(\.atMillis) {
            let candidates = (payments[r.sender.kTrim.lowercased()] ?? []).filter { p in
                out[p.id] == nil &&
                    abs(p.atMillis - r.atMillis) <= WINDOW_MILLIS &&
                    ((p.amountMinor == r.amountMinor && p.currency == r.currency) ||
                        (p.originalAmountMinor == r.amountMinor && p.originalCurrency == r.currency)) &&
                    (p.fromAccountId == nil || r.toAccountId == nil || p.fromAccountId == r.toAccountId)
            }
            // Kotlin's minWithOrNull(compareBy(same name, distance)): the first of the least.
            var best: (txn: Txn, name: Int, distance: Int64)?
            for p in candidates {
                let name = sameName(p.merchant, r.merchant) ? 0 : 1
                let distance = abs(p.atMillis - r.atMillis)
                if let b = best, (b.name, b.distance) <= (name, distance) { continue }
                best = (p, name, distance)
            }
            guard let payment = best?.txn else { continue }
            out[payment.id] = Reversal(r.id, r.sender, r.atMillis, r.amountMinor, r.currency, recordId: r.id)
        }
        return out
    }

    private static func sameName(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b, !a.kIsBlank, !b.kIsBlank else { return false }
        func key(_ s: String) -> String { SPACES.replace(s.kTrim.lowercased(), " ") }
        return key(a) == key(b)
    }
}
