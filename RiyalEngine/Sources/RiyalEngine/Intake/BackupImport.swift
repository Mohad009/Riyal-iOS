import Foundation

/// Bringing in a backup made by Riyal on Android (or on iPhone: the file is the same).
/// Ported from `MainViewModel`'s open and import steps, with one thing Android never
/// needed: the messages.
///
/// On Android the phone's inbox still holds every message after an import, so a rescan
/// re-derives the imported records. iPhone has no inbox to re-read, only Riyal's own, and a
/// full rescan keeps only records whose message it finds there. So the message under each
/// imported record goes into the inbox with it; without that, the first "Rescan
/// everything" would drop the history that was just brought in. A message goes in only when
/// its text hashes to its record's id: then it is exactly the message, and a rescan makes
/// the same record, under the same id, with the user's edits still attached.
public enum BackupImport {

    /// A backup that was read, and what is in it, waiting for the user to choose parts.
    public struct Offer: Sendable {
        public let json: String
        public let contents: [Backup.Part: Int]
        /// The messages under its records and Review items, oldest first.
        public let messages: [InboxEntry]
        /// Records read from messages (not typed by hand).
        public let records: Int
        /// Of those, the ones whose message text came with them.
        public let recordsWithText: Int

        /// The records whose message came with them; the others come in kept as if typed.
        let withTextIds: Set<String>

        /// Saved without message text: its records come in, but nothing can read them
        /// again (no "Read wrong?", no new reading after a rule changes). The screen says so
        /// before the user chooses.
        public var textMissing: Bool { recordsWithText < records }
    }

    /// The settings that travel with a backup's parts.
    public static func settings(_ prefs: Prefs) -> JSONObject {
        JSONObject()
            .put(Backup.IGNORED_SENDERS, JSONArray(strings: prefs.excludedSenders.kSortedWith { $0.kCompare($1) < 0 }))
            .put(Backup.ADDED_SENDERS, JSONArray(strings: prefs.senderAllowlist.kSortedWith { $0.kCompare($1) < 0 }))
            .put(Backup.BUDGETS_ON, prefs.budgetsEnabled)
            .put(Backup.GOALS_ON, prefs.goalsEnabled)
    }

    /// Reads a backup and offers what is in it; nothing changes. Nil, with the reason in
    /// the log, when there is nothing to offer.
    public static func open(_ json: String?, store: Store, log: VerboseLog = Verbose.shared, now: Int64 = Prefs.nowMillis()) -> Offer? {
        defer { log.flush() }
        guard let json, !json.kIsBlank else {
            log.fail(key: "log_restore_empty")
            return nil
        }
        guard store.canImport(json) else { return nil }
        do {
            let contents = try Backup.contents(json)
            if contents.isEmpty {
                log.fail(key: "log_import_nothing")
                return nil
            }
            let root = try JSONObject(json)
            let txns = root.optJSONArray("txns")?.objects.filter { !$0.optBoolean("man", false) } ?? []
            let messages = messagesOf(root, capturedAt: now)
            let withText = Set(messages.map(ScanEngine.hashOf))
            return Offer(json: json, contents: contents,
                         messages: messages.map { InboxEntry(sender: $0.sender, body: $0.body, atMillis: $0.atMillis,
                                                             route: .androidBackup, capturedAtMillis: now) },
                         records: txns.count, recordsWithText: txns.filter { withText.contains($0.optString("id")) }.count,
                         withTextIds: withText)
        } catch {
            log.fail(key: "log_restore_unreadable", "\(error)")
            return nil
        }
    }

    /// Brings the chosen `parts` of `offer` in. With the records, their messages are handed
    /// to `addToInbox` first, so a failure there changes nothing. Returns whether it worked.
    @discardableResult
    public static func apply(_ offer: Offer, _ parts: Set<Backup.Part>, store: Store, prefs: Prefs,
                             log: VerboseLog = Verbose.shared, addToInbox: ([InboxEntry]) throws -> Void) -> Bool {
        defer { log.flush() }
        if parts.contains(.RECORDS) && !offer.messages.isEmpty {
            do {
                try addToInbox(offer.messages)
            } catch {
                log.fail(key: "log_restore_unreadable", "\(error)")
                return false
            }
            // iOS only: needs its string in IOS.xcstrings.
            log.ok(key: "log_import_messages", log.count("count_messages", offer.messages.count))
        }
        guard let after = store.importFrom(keptWithoutText(offer, parts), parts, settings(prefs)) else { return false }
        func strings(_ key: String) -> Set<String>? {
            after.optJSONArray(key).map { a in Set((0..<a.length).map { a.optString($0) }.filter { !$0.kIsBlank }) }
        }
        if let s = strings(Backup.IGNORED_SENDERS) { prefs.excludedSenders = s }
        if let s = strings(Backup.ADDED_SENDERS) {
            prefs.senderAllowlist = s
            // The user's own answers: the first scan here is not to drop them (`addSender`).
            prefs.allowlistCleaned = true
        }
        if after.has(Backup.BUDGETS_ON) { prefs.budgetsEnabled = after.optBoolean(Backup.BUDGETS_ON) }
        if after.has(Backup.GOALS_ON) { prefs.goalsEnabled = after.optBoolean(Backup.GOALS_ON) }
        log.ok(key: "log_import_done", Backup.Part.allCases.filter(parts.contains).map { log.str($0.label) }.joined(separator: ", "))
        return true
    }

    /// iOS only: a record whose message didn't come with the backup is brought in as one
    /// typed by hand, so a full read (after an update, Teach Riyal, Rescan everything)
    /// keeps it. A full read keeps only records whose message is in Riyal's inbox, and on
    /// iPhone that inbox never held these; on Android the phone's inbox still would.
    static func keptWithoutText(_ offer: Offer, _ parts: Set<Backup.Part>) -> String {
        guard parts.contains(.RECORDS), offer.textMissing, let root = try? JSONObject(offer.json) else { return offer.json }
        for t in root.optJSONArray("txns")?.objects ?? [] where !offer.withTextIds.contains(t.optString("id")) {
            t.put("man", true)
        }
        return root.description
    }

    /// The messages a backup holds, as the inbox would have had them: every record, Review
    /// item and kind's sample whose text hashes to its id, once each, oldest first.
    static func messagesOf(_ root: JSONObject, capturedAt: Int64) -> [RawSms] {
        var seen = Set<String>()
        var out: [RawSms] = []
        for (array, idKey) in [("txns", "id"), ("reviews", "id"), ("templates", "sid")] {
            for o in root.optJSONArray(array)?.objects ?? [] {
                let body = o.optString("body"), sender = o.optString("sen"), id = o.optString(idKey)
                guard !body.isEmpty, !sender.isEmpty, !o.optBoolean("man", false), !seen.contains(id) else { continue }
                let m = RawSms(id: 0, sender: sender, body: body, atMillis: o.optLong("at"))
                guard ScanEngine.hashOf(m) == id else { continue }
                seen.insert(id)
                out.append(m)
            }
        }
        return out.kSortedBy(\.atMillis)
    }
}
