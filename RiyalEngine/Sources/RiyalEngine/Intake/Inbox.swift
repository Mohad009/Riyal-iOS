import Foundation

/// Reading and writing `Inbox.jsonl`, and deciding which lines are the same message.
///
/// The file is append-only: the App Intent adds a line and nothing else, so it stays
/// light enough to run in the background with the phone locked. Duplicates are settled
/// when the file is read, in the order the lines were written, the first one kept. The
/// app may then rewrite the file without them (`compacted`).
public enum Inbox {

    /// One message seen through two routes is one message. Its time differs between them
    /// (received, against when the Shortcut ran), so the window is generous.
    public static let crossRouteWindowMillis: Int64 = 10 * 60 * 1000

    /// Through one route, a second copy only comes from the same message handed over
    /// twice (two automations both matching it). Two real purchases written the same way
    /// arrive further apart than this, so both are kept.
    public static let sameRouteWindowMillis: Int64 = 5 * 1000

    // MARK: Lines

    public static func line(_ entry: InboxEntry) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(entry)
        data.append(0x0A)
        return data
    }

    public struct Decoded: Sendable {
        public var entries: [InboxEntry]
        /// Lines that could not be read (a write cut short); kept in the file, never shown.
        public var unreadable: Int
    }

    public static func decode(_ data: Data) -> Decoded {
        let decoder = JSONDecoder()
        var entries: [InboxEntry] = []
        var unreadable = 0
        for raw in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            if let entry = try? decoder.decode(InboxEntry.self, from: Data(raw)) {
                entries.append(entry)
            } else if !raw.allSatisfy({ $0 == 0x20 || $0 == 0x0D || $0 == 0x09 }) {
                unreadable += 1
            }
        }
        return Decoded(entries: entries, unreadable: unreadable)
    }

    // MARK: Duplicates

    /// The form of a body used to compare copies: routes differ in line endings and
    /// spacing, never in words.
    public static func bodyKey(_ body: String) -> String {
        body.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Admits entries one at a time, dropping a copy of one already admitted.
    public struct Index: Sendable {
        private struct Seen: Sendable {
            var atMillis: Int64
            var route: InboxRoute
        }

        public let senderKey: SenderKey
        private var seen: [String: [Seen]] = [:]

        public init(senderKey: SenderKey = SenderKey()) {
            self.senderKey = senderKey
        }

        /// True if `entry` is new; false if it is a copy of one admitted earlier.
        public mutating func admit(_ entry: InboxEntry) -> Bool {
            let key = senderKey.of(entry.sender) + "\u{0}" + Inbox.bodyKey(entry.body)
            let earlier = seen[key, default: []]
            let isCopy = earlier.contains { s in
                let gap = abs(s.atMillis - entry.atMillis)
                if gap == 0 { return true } // the same message imported again
                let window = s.route == entry.route ? Inbox.sameRouteWindowMillis : Inbox.crossRouteWindowMillis
                return gap <= window
            }
            if isCopy { return false }
            seen[key, default: []].append(Seen(atMillis: entry.atMillis, route: entry.route))
            return true
        }
    }

    /// The entries without copies, in the order they were written.
    public static func unique(_ entries: [InboxEntry], senderKey: SenderKey = SenderKey()) -> [InboxEntry] {
        var index = Index(senderKey: senderKey)
        return entries.filter { index.admit($0) }
    }

    /// The file's contents without copies or unreadable lines.
    public static func compacted(_ data: Data, senderKey: SenderKey = SenderKey()) throws -> Data {
        var out = Data()
        for entry in unique(decode(data).entries, senderKey: senderKey) {
            out.append(try line(entry))
        }
        return out
    }

    /// What the engine reads, oldest first. `RawSms.id` is the position in that order;
    /// the engine's own ids hash sender, time and body, as on Android.
    public static func messages(_ entries: [InboxEntry], senderKey: SenderKey = SenderKey()) -> [RawSms] {
        unique(entries, senderKey: senderKey)
            .enumerated()
            .sorted { ($0.element.atMillis, $0.offset) < ($1.element.atMillis, $1.offset) }
            .enumerated()
            .map { i, pair in
                RawSms(id: Int64(i), sender: pair.element.sender, body: pair.element.body, atMillis: pair.element.atMillis)
            }
    }
}
