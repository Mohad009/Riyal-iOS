import Foundation
import RiyalEngine

/// Settings' Repair (Android 1.8.7's `checkRepair`, `applyRepair`, `cancelRepair`): every
/// message in Riyal's inbox read again into a copy of the store, from a clean start with
/// only what the user decided in it, and compared with the store. Nothing changes until
/// the user says yes: an update that changed how messages are read left the records read
/// the old way, and this is how they are read again, accounts and all.
extension AppModel {

    /// Where the repair is: reading into its copy, showing what it would change, or putting
    /// the copy in place.
    enum RepairState: Equatable {
        case idle
        /// `noun` is a string key, as a scan's.
        case checking(processed: Int, total: Int, noun: String)
        case ready(RepairChanges)
        case applying
    }

    /// A copy read and compared, waiting for the user's yes. `writes` is the store's count
    /// of writes when the reading began: if it moved, the copy is out of date.
    struct RepairCopy: Sendable {
        let json: String
        let readUpTo: Int64
        let startedAt: Int64
        let writes: Int64
    }

    /// Starts a repair, unless a scan or another repair is reading.
    func checkRepair() {
        guard repair == .idle, !isScanning, !repairReading, store != nil else { return }
        readForRepair()
    }

    private func readForRepair() {
        guard let store else {
            repair = .idle
            return
        }
        // A cancelled reading cannot be stopped mid-pass; its result is dropped by its number.
        repairRun += 1
        let run = repairRun
        repair = .checking(processed: 0, total: 0, noun: "scan_noun_messages")
        repairReading = true
        let prefs = self.prefs
        let inbox = self.inbox
        let copyFile = storeFile.deletingLastPathComponent().appending(path: Repair.FILE_NAME)
        Task.detached(priority: .userInitiated) {
            let log = Verbose.shared
            log.info(key: "log_repair_started")
            log.flush()
            let writes = store.writes
            let accounts = store.accounts
            var outcome: (changes: RepairChanges, copy: RepairCopy)?
            do {
                try Data(store.repairSeed().utf8).write(to: copyFile, options: .atomic)
                let into = Store(file: copyFile, autoConfirmTransfers: prefs.autoConfirmTransfers)
                defer { into.deleteFile() }
                let engine = ScanEngine(prefs: prefs, store: into, appBuild: AppModel.build) { since in
                    Array(Inbox.messages(inbox.entries()).filter { $0.atMillis >= since }.reversed())
                }
                var shownAt: Int64 = 0
                engine.run(full: true, commit: false) { p in
                    let now = Prefs.nowMillis()
                    guard p.processed >= p.total || now - shownAt >= AppModel.PROGRESS_EVERY_MS else { return }
                    shownAt = now
                    Task { @MainActor in
                        guard self.repairRun == run, case .checking = self.repair else { return }
                        self.repair = .checking(processed: p.processed, total: p.total, noun: p.noun)
                    }
                }
                into.adoptAccounts(accounts, deletedIds: Set(store.binAccounts.map(\.account.id)))
                let changes = Repair.compare(store.txns, into.txns,
                                             accountsBefore: accounts, accountsAfter: into.accounts,
                                             reversedBefore: Set(store.reversed.keys),
                                             reversedAfter: Set(into.reversed.keys))
                log.info(key: "log_repair_ready", changes.added, changes.removed, changes.changed,
                         changes.accountsRemoved.count, changes.accountsAdded.count)
                outcome = (changes, RepairCopy(json: into.exportJson(), readUpTo: engine.readUpTo,
                                               startedAt: engine.startedAt, writes: writes))
            } catch {
                log.fail(key: "log_repair_failed", "\(error)")
                try? FileManager.default.removeItem(at: copyFile)
            }
            log.flush()
            let result = outcome
            await MainActor.run {
                self.repairReading = false
                // Cancelled while it read: nothing to show.
                guard self.repairRun == run else { return }
                if let result {
                    self.repairCopy = result.copy
                    self.repair = .ready(result.changes)
                } else {
                    self.repairCopy = nil
                    self.repair = .idle
                }
            }
        }
    }

    /// The copy takes the store's place, unless the store was written since it was read.
    func applyRepair() {
        guard let ready = repairCopy, let store, case .ready = repair else { return }
        repairCopy = nil
        repair = .applying
        let prefs = self.prefs
        Task.detached(priority: .userInitiated) {
            let log = Verbose.shared
            if store.writes != ready.writes {
                // An edit or a scan landed while the copy was read: it is out of date, so it
                // is read again rather than put over what changed.
                log.info(key: "log_repair_stale")
                log.flush()
                await MainActor.run {
                    self.repair = .idle
                    self.readForRepair()
                }
                return
            }
            if store.replaceWith(ready.json) {
                prefs.scanHighWaterMillis = max(prefs.scanHighWaterMillis, ready.readUpTo)
                prefs.scanFingerprint = ScanEngine(prefs: prefs, store: store, appBuild: AppModel.build) { _ in [] }
                    .fingerprint()
                // The reading was a full one: history put in before it began is in.
                if prefs.scanHistoryAddedAt <= ready.startedAt { prefs.scanHistoryAddedAt = 0 }
                log.ok(key: "log_repair_applied")
            } else {
                log.fail(key: "log_repair_failed", "store not written")
            }
            log.flush()
            await MainActor.run {
                self.repair = .idle
                self.refreshSenderLists()
                self.countNewMessages()
                Rolls.shared.replay()
            }
        }
    }

    /// Stops a repair, or turns down what it found. Nothing has changed either way. A copy
    /// being put in place is not stopped.
    func cancelRepair() {
        guard repair != .idle, repair != .applying else { return }
        repairRun += 1
        repairCopy = nil
        repair = .idle
        Verbose.shared.info(key: "log_repair_cancelled")
        Verbose.shared.flush()
    }
}
