import Foundation
import RiyalEngine

/// Transactions' list, worked out once per change rather than at every draw (M17: the tab
/// was slow to show the first time). Searching, filtering, sorting and grouping every
/// record by day ran in the tab's `body`, again each time anything on the screen moved;
/// now the result is kept until the store, the filter or the tab's own choices change,
/// and the list the tab opens on is made ahead, off the main thread, after each change.
struct RecordListKey: Hashable, Sendable {
    let page: TxnPage
    let kind: TxnType?
    let sort: TxnSort
    let query: String
    let filter: RecordFilter
}

/// The records one choice of page, kind, order, search and filter shows.
struct RecordList: Sendable {
    /// One day's records, newest or oldest first as the order asks.
    struct Day: Sendable {
        let day: LocalDate
        let txns: [Txn]
    }

    /// In the order chosen.
    let records: [Txn]
    /// The same records by day, for the date orders; empty for the amount orders.
    let days: [Day]

    static func make(_ key: RecordListKey, index: Stats.RecordIndex, archivedIds: Set<String>) -> RecordList {
        let records = key.sort.applyTo(index.find(key.query).filter { t in
            key.filter.admits(t) && (key.kind == nil || t.type == key.kind)
                && (key.page == .archived) == archivedIds.contains(t.id)
        })
        let days = key.sort.byDate ? Days.grouped(records).map { Day(day: $0.day, txns: $0.txns) } : []
        return RecordList(records: records, days: days)
    }
}

/// The one list kept, and what it was made from. Not observed: it follows what is.
final class RecordListCache: @unchecked Sendable {
    private let lock = NSLock()
    /// The index itself, held: compared by identity, a new index could otherwise take a
    /// freed one's address and pass for it.
    private var kept: (key: RecordListKey, index: Stats.RecordIndex, archived: Set<String>, list: RecordList)?

    func get(_ key: RecordListKey, index: Stats.RecordIndex, archived: Set<String>) -> RecordList? {
        lock.withLock {
            guard let kept, kept.key == key, kept.index === index, kept.archived == archived
            else { return nil }
            return kept.list
        }
    }

    func put(_ list: RecordList, _ key: RecordListKey, index: Stats.RecordIndex, archived: Set<String>) {
        lock.withLock { kept = (key, index, archived, list) }
    }
}

extension AppModel {

    /// The list for `key`, from the one kept when nothing it depends on has changed.
    func recordList(_ key: RecordListKey) -> RecordList {
        let index = recordIndex, archived = archivedIds
        if let list = recordListCache.get(key, index: index, archived: archived) { return list }
        let list = RecordList.make(key, index: index, archivedIds: archived)
        recordListCache.put(list, key, index: index, archived: archived)
        return list
    }

    /// The list Transactions opens on (the records, every kind, newest first, no search),
    /// made off the main thread after a change, so the tab finds it ready.
    func prepareRecordList() {
        let key = RecordListKey(page: .records, kind: nil, sort: .NEWEST, query: "", filter: filter)
        let index = recordIndex, archived = archivedIds, cache = recordListCache
        Task.detached(priority: .utility) {
            guard cache.get(key, index: index, archived: archived) == nil else { return }
            cache.put(RecordList.make(key, index: index, archivedIds: archived), key, index: index, archived: archived)
        }
    }
}
