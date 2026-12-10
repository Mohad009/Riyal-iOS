import Foundation
import RiyalEngine

/// Settings' Data rows (Android's `exportCsv`, `backup` and the log dialog): the file is
/// made here off the main thread, and the system's save sheet writes it where the user
/// chooses. Each outcome is said in the activity log, as on Android.
extension AppModel {

    /// Every record, archived ones too, as one CSV file (Android exports `txns`, not the
    /// counted ones).
    func exportCsv() async -> String {
        let txns = self.txns
        let accounts = self.accounts
        return await Task.detached(priority: .userInitiated) {
            RecordsCsv.write(txns, accounts: accounts)
        }.value
    }

    func noteExported(_ result: Result<URL, Error>, count: Int) {
        switch result {
        case .success:
            Verbose.shared.ok(key: "log_exported", Verbose.shared.count("count_transactions", count))
        case .failure(let error):
            Verbose.shared.fail(key: "log_export_failed", error.localizedDescription)
        }
        Verbose.shared.flush()
    }

    /// What the last backup saved, offered again the next time (Android keeps the parts
    /// for the process and the message-text switch in Prefs).
    var backupIncludeMessages: Bool { prefs.backupIncludeMessages }

    /// The backup file for `parts`, as Android writes it, so either app imports it.
    func backupJson(_ parts: Set<Backup.Part>, withMessages: Bool) async -> String? {
        prefs.backupIncludeMessages = withMessages
        lastBackupParts = parts
        guard let store else { return nil }
        let settings = BackupImport.settings(prefs)
        return await Task.detached(priority: .userInitiated) {
            do {
                return try Backup.write(store.fileJson(), settings, parts, includeMessages: withMessages)
            } catch {
                Verbose.shared.fail(key: "log_backup_failed", "\(error)")
                Verbose.shared.flush()
                return nil
            }
        }.value
    }

    func noteBackup(_ result: Result<URL, Error>, parts: Set<Backup.Part>, withMessages: Bool) {
        switch result {
        case .success:
            let names = Backup.Part.allCases.filter(parts.contains).map { Verbose.shared.str($0.label) }
            Verbose.shared.ok(key: withMessages ? "log_backup_saved" : "log_backup_saved_bare",
                              names.joined(separator: ", "))
        case .failure(let error):
            Verbose.shared.fail(key: "log_backup_failed", error.localizedDescription)
        }
        Verbose.shared.flush()
    }

    func noteBackupCancelled() {
        Verbose.shared.info(key: "log_backup_cancelled")
        Verbose.shared.flush()
    }

    /// The whole log as text, for the clipboard.
    func logText() -> String { Verbose.shared.dump() }

    func clearLog() {
        Verbose.shared.clear()
        Verbose.shared.info(key: "log_note_log_cleared")
        Verbose.shared.flush()
    }
}
