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

    public init(_ id: String, _ sender: String, _ atMillis: Int64, _ amountMinor: Int64, _ currency: String) {
        self.id = id; self.sender = sender; self.atMillis = atMillis; self.amountMinor = amountMinor; self.currency = currency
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
}
