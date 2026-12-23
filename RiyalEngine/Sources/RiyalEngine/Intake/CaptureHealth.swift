import Foundation

/// What is known of the Shortcut that hands messages over (iOS only). Android reads the
/// inbox itself and cannot miss a message; on iPhone a deleted or switched-off automation
/// fails silently, and iOS tells no app whether one exists or is on. So this only ever says
/// what has been seen: a message, the user's word that they made it (`madeAt`), a run with
/// no text in it (`emptyAt`), or nothing (M21: Home said "isn't on" of one just made).
public enum CaptureHealth: Equatable, Sendable {
    case fine
    /// Nothing has ever come through, and the user hasn't said they made the Shortcut.
    case never
    /// The user made it (or made it again), and its first message is still to come.
    case waiting
    /// Nothing for unusually long: whole days since the last message, or since it was made.
    case quiet(days: Int)
    /// The last thing it handed over had no text: its Text field holds nothing.
    case empty

    static let DAY: Int64 = 86_400_000
    /// Messages minutes apart are one sitting (a code, then the payment), not a rhythm.
    static let SITTING: Int64 = 3_600_000
    /// How many of the latest gaps set what is usual.
    static let GAPS = 20
    /// Fewer gaps than this say nothing yet about what is usual.
    static let ENOUGH = 5
    /// Quiet is this many times the usual gap...
    static let FACTOR: Int64 = 4
    /// ...and never less than this, nor, before the usual is known, less than `UNKNOWN`.
    static let FLOOR: Int64 = 3 * DAY
    static let UNKNOWN: Int64 = 7 * DAY

    /// - Parameters:
    ///   - captures: when each Shortcut message arrived, any order.
    ///   - madeAt: when the user said they made it, or 0.
    ///   - emptyAt: when it last ran with no text, or 0. Within a sitting of being made that
    ///     is the user trying it by hand (▶ has no message to hand over), not a fault.
    public static func of(_ captures: [Int64], madeAt: Int64 = 0, emptyAt: Int64 = 0, now: Int64) -> CaptureHealth {
        let last = captures.max() ?? 0
        if emptyAt > last && emptyAt > madeAt + SITTING { return .empty }
        if madeAt > last {
            return now - madeAt > UNKNOWN ? .quiet(days: Int((now - (last > 0 ? last : madeAt)) / DAY)) : .waiting
        }
        guard last > 0 else { return .never }
        let times = captures.sorted()
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.filter { $0 >= SITTING }.suffix(GAPS)
        let limit: Int64
        if gaps.count >= ENOUGH {
            let sorted = gaps.sorted()
            limit = max(FLOOR, sorted[sorted.count / 2] * FACTOR)
        } else {
            limit = UNKNOWN
        }
        let since = now - last
        return since > limit ? .quiet(days: Int(since / DAY)) : .fine
    }
}
