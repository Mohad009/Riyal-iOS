import RiyalEngine
import SwiftUI

enum Days {
    /// A list's day header: Today, Yesterday, else "Monday, 05 Oct 2026".
    static func label(_ date: LocalDate) -> String {
        let today = LocalDate.now()
        if date == today { return Words.string("day_today") }
        if date == today.plusDays(-1) { return Words.string("day_yesterday") }
        return Dates.pattern("EEEE, dd MMM yyyy").string(from: date.date())
    }

    /// Records grouped by their day, newest day first, in the order given within a day.
    static func grouped(_ txns: [Txn]) -> [(day: LocalDate, txns: [Txn])] {
        var order: [LocalDate] = []
        var byDay: [LocalDate: [Txn]] = [:]
        for t in txns {
            let d = LocalDate.of(t.atMillis)
            if byDay[d] == nil { order.append(d) }
            byDay[d, default: []].append(t)
        }
        return order.map { ($0, byDay[$0]!) }
    }
}

/// One record (Android's `TxnRow`): its category's badge, the shop (or the category when
/// there is none), the time, category and account, and the amount. A transfer is drawn
/// apart: no red, no green, no sign, both ends named, since it made the user neither
/// poorer nor richer.
struct TxnRow: View {
    let txn: Txn
    var accounts: [Account] = []
    /// False where a day header above the row already gives the date.
    var showDate = true
    /// False where the list is narrowed to one account already.
    var showAccount = true
    /// The bank took this payment back: it counts towards nothing.
    var reversed = false
    /// The money that came back for such a payment: it counts towards nothing either.
    var moneyBack = false

    @Environment(\.riyal) private var colors

    var body: some View {
        let category = Categories.byId(txn.categoryId)
        let transfer = txn.type == .TRANSFER
        HStack(spacing: RowBadge.gap) {
            RowBadge(categoryId: category.id)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: transfer ? Words.string("label_transfer") : txn.merchant.map(Bits.unmasked) ?? category.name)
                    .riyalFont(.body)
                    .lineLimit(1)
                Text(verbatim: detail(category, transfer: transfer))
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
                    .lineLimit(1)
            }
            // All the room up to the amount: a spacer between them took the row's spacing
            // twice, and cut names that had 20 points left.
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                MoneyText(minor: txn.amountMinor, currency: txn.currency,
                          sign: transfer ? .NONE : txn.type == .EXPENSE ? .OUT : .IN,
                          role: .row)
                    .foregroundStyle(transfer || reversed || moneyBack ? colors.onSurfaceVariant
                                     : txn.type == .EXPENSE ? colors.error : colors.success)
                // Bought abroad: what the shop charged, under what it counts as.
                if txn.isConverted, let amount = txn.originalAmountMinor, let currency = txn.originalCurrency {
                    MoneyText(minor: amount, currency: currency, sign: .NONE, role: .second)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                // Why a transfer's amount is neither red nor green.
                if transfer || reversed || moneyBack {
                    Text(reversed ? "row_reversed" : moneyBack ? "row_money_back" : "row_not_counted")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            // The amount is whole before the name gives way.
            .layoutPriority(1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ category: RiyalEngine.Category, transfer: Bool) -> String {
        let time = Dates.pattern(showDate ? "dd MMM · h:mm a" : "h:mm a")
            .string(from: Date(timeIntervalSince1970: Double(txn.atMillis) / 1000))
        if transfer {
            // An end that is none of the user's accounts goes unsaid: "From Wallet" rather
            // than Android's "Wallet → unassigned", which on the iPhone left no room for
            // the time and read like a raw value (owner, 2026-12-17). The time is first here too.
            let from = accountName(txn.fromAccountId)
            let to = accountName(txn.toAccountId)
            switch (from, to) {
            case let (from?, to?):
                return Words.string("row_ios_transfer_route", from, to, time)
            case let (from?, nil):
                return Words.string("row_transfer_from", from, time)
            case let (nil, to?):
                return Words.string("row_transfer_to", to, time)
            case (nil, nil):
                return time
            }
        }
        // The time first: the line is cut where it is too long, and last it was the time
        // that went, on every iPhone, the one part that tells two alike records apart.
        // The category is said in words only when the headline is a shop: without one the
        // headline already is the category.
        return [
            time,
            txn.merchant != nil ? category.name : nil,
            showAccount ? (accountName(txn.accountId) ?? txn.sender) : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    /// A bank name on every row of a one-bank inbox says nothing, so it goes, as the date
    /// does under a day header.
    private func accountName(_ id: String?) -> String? {
        guard let id, let account = accounts.first(where: { $0.id == id }) else { return nil }
        let banks = Set(accounts.map { $0.bankName.kTrim }.filter { !$0.isEmpty })
        return banks.count <= 1 ? account.shortName : account.displayName
    }
}
