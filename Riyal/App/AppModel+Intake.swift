import Foundation
import RiyalEngine

/// Bringing history in: an Android Riyal backup, an export file of one bank's chat, or
/// messages pasted. Each puts its messages into Riyal's inbox file and tells the scan
/// window, so the next scan reads everything rather than only what is newer than the
/// last message it read (`ScanWindow.noteAdded`).
extension AppModel {

    /// What came of putting messages in.
    struct Added: Equatable {
        var added: Int
        /// Already in the inbox, so left out.
        var skipped: Int = 0
    }

    enum IntakeProblem: Error, Equatable {
        case unreadable
        case csv(Exporters.CSVProblem)
    }

    /// A file the user picked, read as text (security-scoped, as the file picker hands it).
    /// The read is coordinated, so a file in iCloud Drive not yet on the device is
    /// downloaded first rather than read as nothing.
    nonisolated static func text(of url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var read: Result<Data, Error> = .failure(IntakeProblem.unreadable)
        var coordination: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { at in
            read = Result { try Data(contentsOf: at) }
        }
        if let coordination { throw coordination }
        let data = try read.get()
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw IntakeProblem.unreadable
        }
        return text
    }

    /// Reads a backup file and says what is in it, for the user to choose parts.
    func openBackup(_ url: URL) async -> BackupImport.Offer? {
        guard let store else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let json = try? AppModel.text(of: url)
            return BackupImport.open(json, store: store)
        }.value
    }

    /// Brings the chosen parts of a backup in; with the records, their messages go into the
    /// inbox first.
    func importBackup(_ offer: BackupImport.Offer, parts: Set<Backup.Part>) async -> Bool {
        guard let store else { return false }
        let prefs = self.prefs
        let inbox = self.inbox
        let done = await Task.detached(priority: .userInitiated) {
            BackupImport.apply(offer, parts, store: store, prefs: prefs) { entries in
                try inbox.append(contentsOf: entries)
                ScanWindow.noteAdded(entries, prefs: prefs)
            }
        }.value
        // A backup's lists and plans carry settings (ignored and added senders, budgets
        // and goals on), which the screens follow through the model's copies.
        if done { readSettings() }
        return done
    }

    /// An export file of one bank's chat (iMazing's CSV, imessage-exporter's TXT), its
    /// messages as from `sender`.
    func importExport(_ url: URL, sender: String) async -> Result<Added, IntakeProblem> {
        let prefs = self.prefs
        let inbox = self.inbox
        return await Task.detached(priority: .userInitiated) { () -> Result<Added, IntakeProblem> in
            do {
                let text = try AppModel.text(of: url)
                let messages = url.pathExtension.lowercased() == "csv"
                    ? try Exporters.readCSV(text)
                    : Exporters.readTXT(text)
                let entries = Exporters.entries(messages, sender: sender, capturedAt: Prefs.nowMillis())
                try inbox.append(contentsOf: entries)
                ScanWindow.noteAdded(entries, prefs: prefs)
                Verbose.shared.ok(key: "log_import_messages", AppStrings().plural("count_messages", entries.count))
                Verbose.shared.flush()
                return .success(Added(added: entries.count))
            } catch let problem as Exporters.CSVProblem {
                return .failure(.csv(problem))
            } catch {
                return .failure(.unreadable)
            }
        }.value
    }

    /// The messages a paste holds, read as Riyal would put them in, and how many are new.
    nonisolated static func pasted(_ text: String, sender: String, date: Date, inbox: [InboxEntry]) -> (all: [Paste.Message], fresh: [Paste.Message]) {
        let all = Paste.read(text, fallbackAt: Int64(date.timeIntervalSince1970 * 1000))
        return (all, Paste.fresh(all, sender: sender, inbox: inbox))
    }

    /// Pasted messages from `sender`; those already in the inbox are left out.
    func paste(_ text: String, sender: String, date: Date) async -> Added {
        let prefs = self.prefs
        let inbox = self.inbox
        return await Task.detached(priority: .userInitiated) {
            let (all, fresh) = AppModel.pasted(text, sender: sender, date: date, inbox: inbox.load().entries)
            let entries = Paste.entries(fresh, sender: sender, capturedAt: Prefs.nowMillis())
            do {
                try inbox.append(contentsOf: entries)
            } catch {
                return Added(added: 0, skipped: all.count - fresh.count)
            }
            ScanWindow.noteAdded(entries, prefs: prefs)
            Verbose.shared.ok(key: "log_import_messages", AppStrings().plural("count_messages", entries.count))
            Verbose.shared.flush()
            return Added(added: entries.count, skipped: all.count - fresh.count)
        }.value
    }
}
