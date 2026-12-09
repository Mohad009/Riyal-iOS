import Foundation

/// How much of the inbox one pass has to read.
public enum ScanWindow {

    public struct Plan: Hashable, Sendable {
        /// Read the whole range: this pass is the truth about every message in it.
        public var readEverything: Bool
        /// The earliest message date to read.
        public var fromMillis: Int64
        /// Why, for the log.
        public var reason: Reason
    }

    public enum Reason: String, Hashable, Sendable {
        /// The user asked for it in Settings.
        case ASKED
        /// The keywords, sender rules or parser changed, so stored records are stale.
        case RULES_CHANGED
        /// Nothing has ever been read, so there is no mark to start from.
        case NOTHING_READ_YET
        /// iOS only: messages dated before the mark were put into the inbox (a backup, a
        /// paste, an export). On Android the inbox only gains new messages.
        case HISTORY_ADDED
        /// The usual case: only what arrived since last time.
        case ONLY_WHAT_IS_NEW
    }

    public static func plan(full: Bool, sinceMillis: Int64, highWaterMillis: Int64, storedFingerprint: String,
                            fingerprint: String, overlapMillis: Int64, historyAdded: Bool = false) -> Plan {
        let reason: Reason =
            full ? .ASKED :
            storedFingerprint != fingerprint ? .RULES_CHANGED :
            highWaterMillis <= 0 ? .NOTHING_READ_YET :
            historyAdded ? .HISTORY_ADDED : .ONLY_WHAT_IS_NEW
        if reason != .ONLY_WHAT_IS_NEW {
            return Plan(readEverything: true, fromMillis: sinceMillis, reason: reason)
        }
        // A message can be dated before one already read, so start before the mark; the
        // floor the user chose still wins.
        return Plan(readEverything: false, fromMillis: max(sinceMillis, highWaterMillis - overlapMillis), reason: reason)
    }

    /// Call after putting `entries` into the inbox (iOS only): if any is dated before what
    /// the next scan would start from, marks the next scan to read everything.
    public static func noteAdded(_ entries: [InboxEntry], prefs: Prefs, overlapMillis: Int64 = Prefs.SCAN_OVERLAP_MILLIS,
                                 now: Int64 = Prefs.nowMillis()) {
        let mark = prefs.scanHighWaterMillis
        guard mark > 0, entries.contains(where: { $0.atMillis < mark - overlapMillis }) else { return }
        prefs.scanHistoryAddedAt = now
    }
}
