import Foundation

/// Messages pasted into Riyal: copied from Messages one bubble at a time, or a batch kept
/// in Notes. Blocks are separated by a blank line; the user names the sender and a date
/// once for the whole paste.
///
/// Time matters more than it looks: balance lines join a message to the one before it, so
/// pasted messages must keep their order. Most bank messages quote their own date ("on
/// 01/03/2027 10:05:11"), and that is used where there is one. The rest are placed at the
/// date the user gave, a minute apart, in the order pasted - oldest first, as Messages
/// lists them top to bottom.
public enum Paste {

    public struct Message: Hashable, Sendable {
        public var body: String
        public var atMillis: Int64
        /// The time came from the message's own text, not from the date asked.
        public var dated: Bool
    }

    /// The pasted text as message bodies: blocks between blank lines, each trimmed.
    public static func blocks(_ text: String) -> [String] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [String] = []
        var current: [String] = []
        func close() {
            let body = current.joined(separator: "\n").kTrim
            if !body.isEmpty { out.append(body) }
            current = []
        }
        for line in lines {
            if line.kIsBlank { close() } else { current.append(line) }
        }
        close()
        return out
    }

    /// `text` read as messages from one sender. `fallbackAt` is the date the user gave, for
    /// messages that quote none.
    public static func read(_ text: String, fallbackAt: Int64, zone: TimeZone = .current) -> [Message] {
        blocks(text).enumerated().map { i, body in
            // The minute added keeps the paste's order among messages on one day.
            let step = Int64(i) * 60_000
            if let found = dateIn(body, zone: zone) {
                return Message(body: body, atMillis: found.millis + (found.hasTime ? 0 : step), dated: true)
            }
            return Message(body: body, atMillis: fallbackAt + step, dated: false)
        }
    }

    /// Inbox lines for `messages`, as from `sender`.
    public static func entries(_ messages: [Message], sender: String, capturedAt: Int64) -> [InboxEntry] {
        messages.map { InboxEntry(sender: sender.kTrim, body: $0.body, atMillis: $0.atMillis, route: .paste, capturedAtMillis: capturedAt) }
    }

    /// `messages` without the ones already in the inbox: the same sender and the same
    /// words. A pasted time is often a guess (the date asked, a minute apart, or noon), so
    /// the inbox's own time-window test would keep a second copy of a message pasted twice
    /// or already caught by the Shortcut. Bank messages carry a balance or a quoted time, so
    /// the same words from one sender are the same message. Copies within this one paste
    /// are all kept: the user put them there.
    public static func fresh(_ messages: [Message], sender: String, inbox: [InboxEntry],
                             senderKey: SenderKey = SenderKey()) -> [Message] {
        let who = senderKey.of(sender)
        let have = Set(inbox.filter { senderKey.of($0.sender) == who }.map { Inbox.bodyKey($0.body) })
        return messages.filter { !have.contains(Inbox.bodyKey($0.body)) }
    }

    // ── a date the message quotes ──

    /// 2027/03/01 or 2027-03-01, with a time or without.
    static let YEAR_FIRST = JRegex(#"(?<!\d)(\d{4})[/-](\d{1,2})[/-](\d{1,2})(?!\d)(?:[\sT,]*(\d{1,2}):(\d{2})(?::(\d{2}))?)?"#)
    /// 01/03/2027, 01-03-27: day first, as Omani banks write it.
    static let DAY_FIRST = JRegex(#"(?<!\d)(\d{1,2})[/-](\d{1,2})[/-](\d{4}|\d{2})(?!\d)(?:[\s,]*(?:at\s*)?(\d{1,2}):(\d{2})(?::(\d{2}))?)?"#)

    /// The first real date `body` quotes, in `zone`: noon of that day when it gives no time.
    static func dateIn(_ body: String, zone: TimeZone) -> (millis: Int64, hasTime: Bool)? {
        let text = Numerals.latin(body)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func at(_ y: Int, _ mo: Int, _ d: Int, _ m: JMatch) -> (Int64, Bool)? {
            let year = y < 100 ? 2000 + y : y
            guard (2000...2099).contains(year), (1...12).contains(mo), (1...31).contains(d) else { return nil }
            let hasTime = !m.groupValues[4].isEmpty
            let h = hasTime ? Int(m.groupValues[4])! : 12
            let mi = hasTime ? Int(m.groupValues[5])! : 0
            let s = m.groupValues[6].isEmpty ? 0 : Int(m.groupValues[6])!
            guard h < 24, mi < 60, s < 60 else { return nil }
            let parts = DateComponents(year: year, month: mo, day: d, hour: h, minute: mi, second: s)
            // A day that does not exist (31/02) is no date.
            guard let date = calendar.date(from: parts),
                  calendar.component(.day, from: date) == d, calendar.component(.month, from: date) == mo else { return nil }
            return (Int64((date.timeIntervalSince1970 * 1000).rounded()), hasTime)
        }
        var found: [(at: Int, value: (Int64, Bool))] = []
        for m in YEAR_FIRST.findAll(text) {
            if let v = at(Int(m.groupValues[1])!, Int(m.groupValues[2])!, Int(m.groupValues[3])!, m) { found.append((m.range.lowerBound, v)); break }
        }
        for m in DAY_FIRST.findAll(text) {
            if let v = at(Int(m.groupValues[3])!, Int(m.groupValues[2])!, Int(m.groupValues[1])!, m) { found.append((m.range.lowerBound, v)); break }
        }
        return found.kMinBy { $0.at }.map { (millis: $0.value.0, hasTime: $0.value.1) }
    }
}
