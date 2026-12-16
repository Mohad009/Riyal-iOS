import Foundation

/// What a repair would change: the records and accounts as the inbox reads now, from a
/// clean start, against what the store holds. Records are matched by id, which is a hash
/// of their message, so a record read again is the same record, read the same or not.
public struct RepairChanges: Hashable, Sendable {
    /// Records the reading makes that are not here.
    public var added: Int
    /// Records here that the reading no longer makes.
    public var removed: Int
    /// Records read differently: their kind, amount, account, category or shop.
    public var changed: Int
    /// Accounts the reading finds that are not here, by name.
    public var accountsAdded: [String]
    /// Accounts here that the reading does not find, by name.
    public var accountsRemoved: [String]
    /// Payments that come out marked as taken back by the bank.
    public var reversed: Int

    public init(added: Int, removed: Int, changed: Int, accountsAdded: [String], accountsRemoved: [String], reversed: Int) {
        self.added = added; self.removed = removed; self.changed = changed
        self.accountsAdded = accountsAdded; self.accountsRemoved = accountsRemoved; self.reversed = reversed
    }

    public var none: Bool {
        added == 0 && removed == 0 && changed == 0 && accountsAdded.isEmpty && accountsRemoved.isEmpty && reversed == 0
    }
}

/// Android `data/Repair.kt`.
public enum Repair {

    /// The store's copy a repair reads into, beside the real one.
    public static let FILE_NAME = "riyal_repair.json"

    public static func compare(_ before: [Txn], _ after: [Txn],
                               accountsBefore: [Account], accountsAfter: [Account],
                               reversedBefore: Set<String>, reversedAfter: Set<String>) -> RepairChanges {
        // Kotlin's associateBy keeps the last of a repeated id.
        let was = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let now = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let changed = now.count(where: { pair in was[pair.key].map { readDifferently($0, pair.value) } ?? false })
        let idsBefore = Set(accountsBefore.map(\.id))
        let idsAfter = Set(accountsAfter.map(\.id))
        return RepairChanges(
            added: Set(now.keys).subtracting(was.keys).count,
            removed: Set(was.keys).subtracting(now.keys).count,
            changed: changed,
            accountsAdded: accountsAfter.filter { !idsBefore.contains($0.id) }.map(\.displayName),
            accountsRemoved: accountsBefore.filter { !idsAfter.contains($0.id) }.map(\.displayName),
            reversed: reversedAfter.subtracting(reversedBefore).count
        )
    }

    private static func readDifferently(_ a: Txn, _ b: Txn) -> Bool {
        a.type != b.type || a.amountMinor != b.amountMinor || a.currency != b.currency ||
            a.fromAccountId != b.fromAccountId || a.toAccountId != b.toAccountId ||
            a.categoryId != b.categoryId || a.merchant != b.merchant
    }
}
