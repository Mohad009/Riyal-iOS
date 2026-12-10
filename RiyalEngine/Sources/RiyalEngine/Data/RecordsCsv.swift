import Foundation

/// Settings' "Export transactions": every record as one CSV file. Ported from the writing
/// half of Android's `MainViewModel.exportCsv` (the file itself is the app's), so a file
/// exported on iPhone has the same columns, quoting and figures as one from Android.
public enum RecordsCsv {

    public static let HEADER = "id,datetime,type,amount,currency,from_account,to_account,merchant," +
        "category,sender,description,confidence,manual,charged_amount,charged_currency"

    /// The whole file: the header, then one line per record in the order given, each line
    /// ended by "\n" as Kotlin's `appendLine` does. Times are local to `zone`.
    public static func write(_ txns: [Txn], accounts: [Account], zone: TimeZone = .current) -> String {
        var byId: [String: Account] = [:]
        for a in accounts { byId[a.id] = a }
        func accountName(_ id: String?) -> String {
            guard let id else { return "" }
            return byId[id]?.displayName ?? id
        }
        var out = HEADER + "\n"
        for t in txns {
            let charged: String
            if let minor = t.originalAmountMinor, let currency = t.originalCurrency {
                charged = Money.toMajorPlain(minor, currency)
            } else {
                charged = ""
            }
            let fields: [String] = [
                t.id, localDateTime(t.atMillis, zone), t.type.rawValue,
                Money.toMajorPlain(t.amountMinor, t.currency), t.currency,
                csv(accountName(t.fromAccountId)), csv(accountName(t.toAccountId)),
                csv(t.merchant ?? ""), csv(Categories.byId(t.categoryId).name),
                csv(t.sender), csv(t.body), String(t.confidence), String(t.manual),
                charged, t.originalCurrency ?? "",
            ]
            out += fields.joined(separator: ",") + "\n"
        }
        return out
    }

    /// A text field in quotes, its quotes doubled.
    static func csv(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    /// Java's `ISO_LOCAL_DATE_TIME`: "2026-03-05T09:04:07", with the milliseconds after a
    /// point only when there are any, and their trailing zeros left off (".12", not ".120").
    static func localDateTime(_ millis: Int64, _ zone: TimeZone) -> String {
        let seconds = millis >= 0 ? millis / 1000 : (millis - 999) / 1000
        let fraction = Int(millis - seconds * 1000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                        from: Date(timeIntervalSince1970: TimeInterval(seconds)))
        func two(_ n: Int?) -> String { n.map { $0 < 10 ? "0\($0)" : "\($0)" } ?? "00" }
        let year = c.year ?? 1970
        var text = (year < 1000 ? String(repeating: "0", count: 4 - String(year).count) : "") + "\(year)" +
            "-" + two(c.month) + "-" + two(c.day) + "T" + two(c.hour) + ":" + two(c.minute) + ":" + two(c.second)
        if fraction > 0 {
            var digits = String(fraction)
            digits = String(repeating: "0", count: 3 - digits.count) + digits
            while digits.hasSuffix("0") { digits.removeLast() }
            text += "." + digits
        }
        return text
    }
}
