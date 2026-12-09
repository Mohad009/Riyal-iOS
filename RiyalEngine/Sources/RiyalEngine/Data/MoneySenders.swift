import Foundation

/// What the gate's left-out senders show, carried across scans in `Store.senderEvidence`.
public struct SenderEvidence: Hashable, Sendable {
    public var sender: String
    /// Messages it sent, of the ones scanned.
    public var messages: Int
    /// Messages quoting an amount and a balance.
    public var withBalance: Int
    /// Messages whose balance moved by exactly their amount from an earlier one's.
    public var proofs: Int
    /// The newest message counted, so a later short scan adds only what is newer.
    public var newestAt: Int64
    /// The last balance it quoted, so a later scan can go on proving from it.
    public var lastBalanceMinor: Int64?
    public var lastBalanceCurrency: String?
    public var lastAt: Int64 = 0

    public init(sender: String, messages: Int, withBalance: Int, proofs: Int, newestAt: Int64,
                lastBalanceMinor: Int64? = nil, lastBalanceCurrency: String? = nil, lastAt: Int64 = 0) {
        self.sender = sender; self.messages = messages; self.withBalance = withBalance; self.proofs = proofs
        self.newestAt = newestAt; self.lastBalanceMinor = lastBalanceMinor
        self.lastBalanceCurrency = lastBalanceCurrency; self.lastAt = lastAt
    }

    /// Worth asking about: its balance moved by exactly the amount at least twice, or
    /// enough of what it sends quotes an amount and a balance together.
    public var looksLikeMoney: Bool {
        proofs >= MoneySenders.PROOFS ||
            (withBalance >= MoneySenders.BALANCES && withBalance * MoneySenders.SHARE >= messages)
    }
}

/// Finds the senders worth asking about among those the gate leaves out, by what they
/// send. Nothing from them is recorded until the user says "read them".
public enum MoneySenders {

    /// Balances moving by exactly the amount, this many times, make a sender worth asking.
    public static let PROOFS = 2
    /// Or this many messages quoting an amount and a balance...
    public static let BALANCES = 3
    /// ...that are at least one in this many of all it sends.
    public static let SHARE = 3

    /// One message from a sender left out, as far as it was read.
    public struct Seen: Hashable, Sendable {
        public var id: String
        public var atMillis: Int64
        public var amountMinor: Int64?
        public var currency: String?
        public var balanceMinor: Int64?
        public var balanceCurrency: String?

        public init(_ id: String, _ atMillis: Int64, amountMinor: Int64? = nil, currency: String? = nil,
                    balanceMinor: Int64? = nil, balanceCurrency: String? = nil) {
            self.id = id; self.atMillis = atMillis; self.amountMinor = amountMinor; self.currency = currency
            self.balanceMinor = balanceMinor; self.balanceCurrency = balanceCurrency
        }
    }

    /// A message read only for its amount and balance; its text is not kept.
    public static func seen(_ id: String, _ atMillis: Int64, _ body: String, _ parser: SmsParser) -> Seen {
        if !mightBeMoney(body) { return Seen(id, atMillis) }
        let facts: SmsParser.Parsed?
        switch parser.parse(body) {
        case .parsed(let p): facts = p
        case .needsReview(let r): facts = r.amountMinor != nil ? parser.parseAs(body, .EXPENSE) : nil
        case .skipped: facts = nil
        }
        guard let facts else { return Seen(id, atMillis) }
        return Seen(id, atMillis, amountMinor: facts.amountMinor, currency: facts.currency,
                    balanceMinor: facts.balanceMinor,
                    balanceCurrency: facts.balanceMinor != nil ? (facts.balanceCurrency ?? facts.currency) : nil)
    }

    /// An amount in a currency somewhere in it: anything else has nothing to show.
    public static func mightBeMoney(_ body: String) -> Bool {
        body.kAny(KotlinText.isDigit) &&
            (SmsParser.curFirst.containsMatch(in: body) || SmsParser.curAfter.containsMatch(in: body))
    }

    /// What `sender`'s `seen` messages show, added to what earlier scans found (`before`).
    public static func evidence(_ sender: String, _ seen: [Seen], _ before: SenderEvidence?) -> SenderEvidence {
        let fresh = before.map { b in seen.filter { $0.atMillis > b.newestAt } } ?? seen
        var points: [BalanceChain.Point] = []
        if let before, let minor = before.lastBalanceMinor, let currency = before.lastBalanceCurrency {
            // Where the last scan left the balance. It moved no money itself.
            points.append(BalanceChain.Point(CARRIED, sender, nil, before.lastAt, 0, currency, minor, currency))
        }
        var withBalance = 0
        for s in fresh {
            guard let amount = s.amountMinor, let currency = s.currency, let balance = s.balanceMinor,
                  let balanceCurrency = s.balanceCurrency else { continue }
            withBalance += 1
            points.append(BalanceChain.Point(s.id, sender, nil, s.atMillis, amount, currency, balance, balanceCurrency))
        }
        let proofs = BalanceChain.directions(points).keys.count { $0 != CARRIED }
        let last = fresh.filter { $0.balanceMinor != nil && $0.balanceCurrency != nil }.kMaxBy(\.atMillis)
        return SenderEvidence(
            sender: before?.sender ?? sender,
            messages: (before?.messages ?? 0) + fresh.count,
            withBalance: (before?.withBalance ?? 0) + withBalance,
            proofs: (before?.proofs ?? 0) + proofs,
            newestAt: max(before?.newestAt ?? 0, fresh.map(\.atMillis).max() ?? 0),
            lastBalanceMinor: last?.balanceMinor ?? before?.lastBalanceMinor,
            lastBalanceCurrency: last?.balanceCurrency ?? before?.lastBalanceCurrency,
            lastAt: last?.atMillis ?? before?.lastAt ?? 0
        )
    }

    private static let CARRIED = "carried-over"
}
