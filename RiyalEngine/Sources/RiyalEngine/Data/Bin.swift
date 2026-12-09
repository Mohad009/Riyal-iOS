import Foundation

/// A record the user removed, kept to be brought back (Settings › Deleted): `shown` as it
/// was listed, and the stored records it stood for - one, or the two halves of a transfer.
public struct BinRecord: Hashable, Sendable {
    public var shown: Txn
    public var raw: [Txn]
    public var atMillis: Int64

    public init(shown: Txn, raw: [Txn], atMillis: Int64) {
        self.shown = shown; self.raw = raw; self.atMillis = atMillis
    }
}

/// An account the user deleted, kept to be brought back with the records that pointed at
/// it: each record's id, and whether the money left by it (true) or arrived in it (false).
public struct BinAccount: Hashable, Sendable {
    public struct Link: Hashable, Sendable {
        public var txnId: String
        public var from: Bool
        public init(_ txnId: String, _ from: Bool) { self.txnId = txnId; self.from = from }
    }

    public var account: Account
    public var atMillis: Int64
    public var links: [Link]

    public init(account: Account, atMillis: Int64, links: [Link]) {
        self.account = account; self.atMillis = atMillis; self.links = links
    }
}
