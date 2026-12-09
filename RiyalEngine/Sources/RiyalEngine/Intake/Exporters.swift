import Foundation

/// Files written by message exporters from an iPhone backup: `imessage-exporter`'s TXT
/// (one file per conversation) and a CSV such as iMazing's. Either way the user picks the
/// file of one bank's conversation and names the sender once, as for a paste; only
/// messages received are kept.
///
/// The TXT layout follows imessage-exporter's own templates: a timestamp line ("Mar 01,
/// 2027  8:00:00 AM", maybe a read receipt after it), the sender, then the body. The CSV
/// columns are found by their headers, and its date format is the one that reads every
/// row, because iMazing's exact columns are not documented anywhere reachable.
public enum Exporters {

    public struct Message: Hashable, Sendable {
        public var body: String
        public var atMillis: Int64
    }

    // ── imessage-exporter TXT ──

    /// "May 20, 2020  3:04:05 PM", then maybe " (Read by you after 1 hour, 49 seconds)".
    static let TXT_STAMP = JRegex(#"^(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (\d{1,2}), (\d{4})\s+(\d{1,2}):(\d{2}):(\d{2}) (AM|PM)(?:\s+\(.*\))?\s*$"#)
    static let MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The messages received in an imessage-exporter TXT file; what "Me" sent is left out.
    public static func readTXT(_ text: String, zone: TimeZone = .current) -> [Message] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var out: [Message] = []
        var at: Int64?
        var sender: String?
        var body: [String] = []
        func close() {
            if let at, let sender, sender != "Me" {
                let text = body.joined(separator: "\n").kTrim
                if !text.isEmpty { out.append(Message(body: text, atMillis: at)) }
            }
            at = nil; sender = nil; body = []
        }
        for line in lines {
            if let m = TXT_STAMP.find(line) {
                close()
                let g = m.groupValues
                var hour = Int(g[4])! % 12
                if g[7] == "PM" { hour += 12 }
                let parts = DateComponents(year: Int(g[3]), month: MONTHS.firstIndex(of: g[1])! + 1, day: Int(g[2]),
                                           hour: hour, minute: Int(g[5]), second: Int(g[6]))
                at = calendar.date(from: parts).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
            } else if at != nil && sender == nil {
                if !line.kIsBlank { sender = line.kTrim }
            } else if at != nil {
                body.append(line)
            }
        }
        close()
        return out
    }

    // ── CSV ──

    /// RFC 4180: commas (or semicolons, as a European Excel writes), quotes doubled inside
    /// quoted fields, line breaks inside them kept.
    static func csvRows(_ text: String) -> [[String]] {
        let chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: ""))
        let firstLine = chars.prefix { $0 != "\n" }
        let sep: Character = firstLine.filter { $0 == ";" }.count > firstLine.filter { $0 == "," }.count ? ";" : ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == sep {
                row.append(field); field = ""
            } else if c == "\n" {
                row.append(field); field = ""
                rows.append(row); row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { !$0.allSatisfy(\.kIsBlank) }
    }

    /// Why a CSV could not be read.
    public enum CSVProblem: Error, Equatable, Sendable {
        /// No column holds the message text, or none holds its date.
        case noColumns
        /// The dates are in a format not known here.
        case unknownDates(sample: String)
    }

    /// Header words, lower-cased, best first.
    static let TEXT_HEADERS = ["text", "message", "body", "content"]
    static let DATE_HEADERS = ["message date", "date", "sent", "received", "timestamp", "time"]
    static let TYPE_HEADERS = ["type", "direction", "is from me", "from me"]

    static let DATE_FORMATS = [
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm:ss",
        "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "MM/dd/yyyy HH:mm:ss", "MM/dd/yyyy HH:mm",
        "dd/MM/yyyy h:mm:ss a", "MM/dd/yyyy h:mm:ss a", "dd/MM/yyyy h:mm a", "MM/dd/yyyy h:mm a",
        "dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "MMM d, yyyy h:mm:ss a", "MMM d, yyyy 'at' h:mm:ss a",
    ]

    /// The messages received in a CSV export.
    public static func readCSV(_ text: String, zone: TimeZone = .current) throws -> [Message] {
        let rows = csvRows(text)
        guard let header = rows.first?.map({ $0.kTrim.lowercased() }) else { return [] }
        func column(_ names: [String], not taken: Int? = nil) -> Int? {
            let free = header.indices.filter { $0 != taken }
            for name in names { if let i = free.first(where: { header[$0] == name }) { return i } }
            for name in names { if let i = free.first(where: { header[$0].contains(name) }) { return i } }
            return nil
        }
        // The date first: "Message Date" must not be taken for the message's text.
        guard let dateAt = column(DATE_HEADERS), let textAt = column(TEXT_HEADERS, not: dateAt) else { throw CSVProblem.noColumns }
        let typeAt = column(TYPE_HEADERS)
        let body = rows.dropFirst().filter { $0.count > max(textAt, dateAt) }

        // What was sent is left out: "Outgoing", "Sent", "From me", or a from-me flag set.
        func sentByMe(_ row: [String]) -> Bool {
            guard let typeAt, typeAt < row.count else { return false }
            let v = row[typeAt].kTrim.lowercased()
            if header[typeAt].contains("from me") { return ["1", "true", "yes"].contains(v) }
            return v.hasPrefix("out") || v == "sent" || v.contains("from me")
        }
        let kept = body.filter { !sentByMe($0) && !$0[textAt].kIsBlank }
        let dates = kept.map { $0[dateAt].kTrim }
        guard let format = DATE_FORMATS.first(where: { f in
            let p = formatter(f, zone)
            return dates.allSatisfy { p.date(from: $0) != nil }
        }) else { throw CSVProblem.unknownDates(sample: dates.first { formatterAll($0, zone) == nil } ?? "") }
        let p = formatter(format, zone)
        return kept.map { row in
            Message(body: row[textAt].kTrim, atMillis: Int64((p.date(from: row[dateAt].kTrim)!.timeIntervalSince1970 * 1000).rounded()))
        }
    }

    private static func formatter(_ format: String, _ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = format
        f.isLenient = false
        return f
    }

    private static func formatterAll(_ value: String, _ zone: TimeZone) -> Date? {
        for f in DATE_FORMATS { if let d = formatter(f, zone).date(from: value) { return d } }
        return nil
    }

    /// Inbox lines for `messages`, as from `sender`.
    public static func entries(_ messages: [Message], sender: String, capturedAt: Int64) -> [InboxEntry] {
        messages.map { InboxEntry(sender: sender.kTrim, body: $0.body, atMillis: $0.atMillis, route: .export, capturedAtMillis: capturedAt) }
    }
}
