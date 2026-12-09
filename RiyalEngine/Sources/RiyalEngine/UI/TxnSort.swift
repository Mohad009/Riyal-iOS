import Foundation

/// How Transactions orders its records. Ported from Android's `ui/compose/TxnSort.kt`; the
/// chip and its menu are the app's, this is the order.
public enum TxnSort: String, CaseIterable, Sendable {
    case NEWEST, OLDEST, BIGGEST_OUT, BIGGEST_IN

    /// The string key of its name.
    public var label: String {
        switch self {
        case .NEWEST: return "sort_newest"
        case .OLDEST: return "sort_oldest"
        case .BIGGEST_OUT: return "sort_biggest_out"
        case .BIGGEST_IN: return "sort_biggest_in"
        }
    }

    /// The date orders group by day; the amount orders are one ranked list.
    public var byDate: Bool { self == .NEWEST || self == .OLDEST }

    /// Only meaningful for the amount orders; the date orders group by day instead.
    public func applyTo(_ txns: [Txn]) -> [Txn] {
        switch self {
        case .NEWEST: return txns.kSortedBy { -$0.atMillis }
        case .OLDEST: return txns.kSortedBy { $0.atMillis }
        // A ranking of spending should not be led by income that happens to be larger,
        // so the other side is ranked below rather than mixed in.
        case .BIGGEST_OUT: return TxnSort.ranked(txns, first: .EXPENSE)
        case .BIGGEST_IN: return TxnSort.ranked(txns, first: .INCOME)
        }
    }

    private static func ranked(_ txns: [Txn], first: TxnType) -> [Txn] {
        txns.kSortedWith { a, b in
            let aFirst = a.type == first, bFirst = b.type == first
            if aFirst != bFirst { return aFirst }
            return a.amountMinor > b.amountMinor
        }
    }
}
