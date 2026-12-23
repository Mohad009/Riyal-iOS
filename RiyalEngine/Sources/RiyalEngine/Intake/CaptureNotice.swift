import Foundation

/// iOS only: what the notification says about one message the Shortcut handed over, once a
/// scan has read it (M11). Android has no such notification: it reads the phone's inbox
/// when it opens.
///
/// Worked out from the store alone, after the scan, so it says what the app will show:
/// the record the message became, whether its category is known, or that it waits in
/// Review. A message the scan left alone (not a bank's, an advert, a kind the user
/// dismissed, a copy of one already read) says nothing.
public enum CaptureNotice: Hashable, Sendable {
    /// A record whose category is known: spent at, or received from, a place.
    case filed(Txn)
    /// A record left under Other or Income with nobody's answer yet: Needs a category.
    case needsCategory(Txn)
    /// Money moved between the user's own accounts.
    case transfer(Txn)
    /// Two records that may be one move between accounts, waiting for a yes: Review.
    case pairToConfirm(Txn)
    /// A message read only in part (the amount, when known, but not which way): Review.
    case review(ReviewItem)
    /// Money a payment took back.
    case moneyBack(amountMinor: Int64, currency: String, merchant: String?)

    /// Where a tap on the notification goes.
    public enum Opens: String, Sendable {
        case home, needsCategory, review
        /// The live-capture guide, from the notice that the Shortcut ran with no text.
        case guide
        /// Home, and a scan, from the notice that a message waits to be read.
        case scan
    }

    public var opens: Opens {
        switch self {
        case .needsCategory: .needsCategory
        case .pairToConfirm, .review: .review
        case .filed, .transfer, .moneyBack: .home
        }
    }

    /// The id the engine gives `entry`'s message: its record's id, or its Review item's.
    public static func messageId(_ entry: InboxEntry) -> String {
        ScanEngine.hashOf(RawSms(id: 0, sender: entry.sender, body: entry.body, atMillis: entry.atMillis))
    }

    /// What `store` says `entry` became, or nil when it became nothing to tell.
    public static func of(_ entry: InboxEntry, in store: Store) -> CaptureNotice? {
        of(messageId(entry), txns: store.txns, reviews: store.reviews, transfers: store.transfers,
           reversed: store.reversed, archived: store.archivedIds, deferred: store.deferredIds)
    }

    public static func of(_ id: String, txns: [Txn], reviews: [ReviewItem], transfers: [TransferProposal],
                          reversed: [String: Reversal], archived: Set<String>, deferred: Set<String>) -> CaptureNotice? {
        if let review = reviews.first(where: { $0.id == id }) {
            // Dismissed: a kind the user said never to ask about again.
            return review.state == ReviewItem.STATE_PENDING ? .review(review) : nil
        }
        // A bank's note that a payment was taken back makes no record of its own.
        if let back = reversed.values.first(where: { $0.id == id }) {
            let payment = reversed.first { $0.value.id == id }.flatMap { pair in txns.first { $0.id == pair.key } }
            return .moneyBack(amountMinor: back.amountMinor, currency: back.currency, merchant: payment?.merchant)
        }
        guard let txn = txns.first(where: { $0.id == id || $0.legIds.contains(id) }),
              !archived.contains(txn.id) else { return nil }
        // Money back written as money in: counted nowhere, said as what it is.
        if let back = reversed.values.first(where: { $0.recordId == txn.id }) {
            return .moneyBack(amountMinor: back.amountMinor, currency: back.currency, merchant: txn.merchant)
        }
        if transfers.contains(where: {
            $0.state == TransferProposal.STATE_PENDING && ($0.outTxnId == txn.id || $0.inTxnId == txn.id)
        }) {
            return .pairToConfirm(txn)
        }
        if txn.isTransfer { return .transfer(txn) }
        if !Stats.unfiled([txn], archived: archived, deferred: deferred).isEmpty { return .needsCategory(txn) }
        return .filed(txn)
    }

    /// An amount as plain text, for a notification, which cannot draw the rial sign: the
    /// code before the figure in English ("OMR 3.500"), the currency's own letters after it
    /// in Arabic ("3.500 ر.ع."), where the app's drawn sign sits. The figure stays in a
    /// left-to-right isolate, so it reads the same way round in an Arabic line.
    public static func plainAmount(_ minor: Int64, _ currency: String, arabic: Bool) -> String {
        let figure = MoneyWriting.LRI + Money.formatAmount(Int64(clamping: minor.magnitude), currency) + MoneyWriting.PDI
        if arabic, let info = Currencies.of(currency), info.symbolAfter, info.glyph.contains(where: \.isLetter) {
            return figure + " " + info.glyph
        }
        return MoneyWriting.LRI + currency + " " + Money.formatAmount(Int64(clamping: minor.magnitude), currency) + MoneyWriting.PDI
    }
}
