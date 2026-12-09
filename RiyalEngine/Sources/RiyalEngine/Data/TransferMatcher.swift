import Foundation

/// Finds internal transfers: money moved between the user's own accounts, which the inbox
/// reports as two unrelated messages. Strict, because a false pair silently deletes a
/// real expense and a real income: same amount, same currency, two different accounts,
/// opposite directions, close in time. `propose` only nominates.
public enum TransferMatcher {

    /// Two legs of a transfer within one bank land within minutes of each other.
    public static let DEFAULT_WINDOW_MILLIS: Int64 = 15 * 60_000

    /// Between two banks the money has to settle first: three hours, not more.
    public static let CROSS_BANK_WINDOW_MILLIS: Int64 = 3 * 60 * 60_000

    /// When the wording itself says "transfer", a slower settlement is believable.
    public static let HINTED_WINDOW_MILLIS: Int64 = 24 * 60 * 60_000

    /// Nominates pairs from `txns`, each transaction used at most once, closest pair first.
    public static func propose(_ txns: [Txn], hintedIds: Set<String> = [], windowMillis: Int64 = DEFAULT_WINDOW_MILLIS,
                               hintedWindowMillis: Int64 = HINTED_WINDOW_MILLIS, accounts: [Account] = [],
                               crossBankWindowMillis: Int64 = CROSS_BANK_WINDOW_MILLIS,
                               bankStamps: [String: String] = [:]) -> [TransferProposal] {
        var bankOf: [String: String] = [:]
        for a in accounts { bankOf[a.id] = a.bankName.kTrim.lowercased() }
        let outs = txns.filter { $0.type == .EXPENSE }
        let ins = txns.filter { $0.type == .INCOME }
        if outs.isEmpty || ins.isEmpty { return [] }

        var candidates: [(Int64, Txn, Txn)] = []
        for o in outs {
            for i in ins {
                if !pairable(o, i) { continue }
                // One bank stamp on both messages settles it, however late the second text.
                if let stamp = bankStamps[o.id], stamp == bankStamps[i.id] {
                    candidates.append((0, o, i))
                    continue
                }
                let gap = abs(o.atMillis - i.atMillis)
                let limit: Int64 =
                    hintedIds.contains(o.id) || hintedIds.contains(i.id) ? max(windowMillis, hintedWindowMillis) :
                    crossesBanks(bankOf, o.fromAccountId, i.toAccountId) ? max(windowMillis, crossBankWindowMillis) :
                    windowMillis
                if gap > limit { continue }
                candidates.append((gap, o, i))
            }
        }
        candidates = candidates.kSortedWith { a, b in
            if a.0 != b.0 { return a.0 < b.0 }
            let c = a.1.id.kCompare(b.1.id)
            if c != 0 { return c < 0 }
            return a.2.id.kCompare(b.2.id) < 0
        }

        var used = Set<String>()
        var out: [TransferProposal] = []
        for (_, expense, income) in candidates {
            if used.contains(expense.id) || used.contains(income.id) { continue }
            used.insert(expense.id)
            used.insert(income.id)
            out.append(TransferProposal(
                id: TransferProposal.idFor(expense.id, income.id), outTxnId: expense.id, inTxnId: income.id,
                fromAccountId: expense.fromAccountId, toAccountId: income.toAccountId,
                amountMinor: expense.amountMinor, currency: expense.currency,
                atMillis: min(expense.atMillis, income.atMillis)))
        }
        return out.kSortedBy { -$0.atMillis }
    }

    /// Whether the two legs belong to accounts at different banks. Unknown means no.
    private static func crossesBanks(_ bankOf: [String: String], _ fromAccountId: String?, _ toAccountId: String?) -> Bool {
        guard let a = fromAccountId.flatMap({ bankOf[$0] }), !a.isEmpty,
              let b = toAccountId.flatMap({ bankOf[$0] }), !b.isEmpty else { return false }
        return a != b
    }

    private static func pairable(_ expense: Txn, _ income: Txn) -> Bool {
        if expense.amountMinor != income.amountMinor || expense.currency != income.currency { return false }
        let from = expense.fromAccountId
        let to = income.toAccountId
        // Not from an account to itself, and not two unassigned legs.
        if from == nil && to == nil { return false }
        if from != nil && from == to { return false }
        return true
    }

    /// Collapses an accepted proposal's two legs into the single record that replaces
    /// them, keeping both ids so a rescan can re-apply the decision.
    public static func merge(_ proposal: TransferProposal, _ expense: Txn, _ income: Txn) -> Txn {
        Txn(id: "trf-" + proposal.id.kTake(33), atMillis: min(expense.atMillis, income.atMillis),
            amountMinor: proposal.amountMinor, currency: proposal.currency, type: .TRANSFER,
            fromAccountId: expense.fromAccountId, toAccountId: income.toAccountId, merchant: nil,
            sender: expense.sender, body: expense.body, categoryId: Categories.TRANSFER_ID, categorySource: "user",
            confidence: 100, manual: expense.manual && income.manual, legIds: [expense.id, income.id])
    }
}
