import Foundation

/// Folding one pass's findings into what is already stored. A full pass replaces; an
/// incremental pass is the truth only about the messages it read. One message must
/// produce exactly one record.
public enum ScanMerge {

    /// - Parameters:
    ///   - previous: every record currently stored, including manual ones.
    ///   - scanned: what this pass produced, already filtered and with user edits applied.
    ///   - examinedIds: the messages this pass read, or nil when it read everything.
    ///   - manuals: manual records to carry through, keyed by their own id.
    public static func records(previous: [Txn], scanned: [Txn], examinedIds: Set<String>?, manuals: [Txn]) -> [Txn] {
        // A pass over the whole range says everything it did not find is gone.
        let untouched = examinedIds.map { ids in previous.filter { !$0.manual && !ids.contains($0.id) } } ?? []
        // What this pass found wins over an older copy of the same record.
        return (scanned + untouched + manuals).kDistinctBy(\.id)
    }

    /// The same rule for anything else keyed by the message it came from.
    public static func keepUnexamined<T>(_ previous: [T], _ examinedIds: Set<String>?, _ id: (T) -> String) -> [T] {
        guard let examinedIds else { return [] }
        return previous.filter { !examinedIds.contains(id($0)) }
    }
}
