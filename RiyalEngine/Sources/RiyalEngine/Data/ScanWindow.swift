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
        /// The usual case: only what arrived since last time.
        case ONLY_WHAT_IS_NEW
    }

    public static func plan(full: Bool, sinceMillis: Int64, highWaterMillis: Int64, storedFingerprint: String,
                            fingerprint: String, overlapMillis: Int64) -> Plan {
        let reason: Reason =
            full ? .ASKED :
            storedFingerprint != fingerprint ? .RULES_CHANGED :
            highWaterMillis <= 0 ? .NOTHING_READ_YET : .ONLY_WHAT_IS_NEW
        if reason != .ONLY_WHAT_IS_NEW {
            return Plan(readEverything: true, fromMillis: sinceMillis, reason: reason)
        }
        // A message can be dated before one already read, so start before the mark; the
        // floor the user chose still wins.
        return Plan(readEverything: false, fromMillis: max(sinceMillis, highWaterMillis - overlapMillis), reason: reason)
    }
}
