import Foundation

/// Whether the Shortcut still hands messages over (iOS only). Android reads the inbox
/// itself and cannot miss a message; on iPhone a deleted or switched-off automation
/// fails silently, so Home asks when nothing has arrived for longer than usual.
public enum CaptureHealth: Equatable, Sendable {
    case fine
    /// Nothing has ever come through the Shortcut.
    case never
    /// Nothing for unusually long: whole days since the last message.
    case quiet(days: Int)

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

    /// `captures`: when each Shortcut message arrived, any order.
    public static func of(_ captures: [Int64], now: Int64) -> CaptureHealth {
        guard let last = captures.max() else { return .never }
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
