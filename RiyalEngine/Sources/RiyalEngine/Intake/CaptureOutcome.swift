import Foundation

/// iOS only: what became of a message the Shortcut handed over, for the list of captured
/// messages to say beside each one. Before (M21) a message that made no record sat there
/// with no word of why, and a test sent from a friend's phone, which is never read, looked
/// like a fault.
public enum CaptureOutcome: Hashable, Sendable {
    /// It is in the records, or waits for an answer.
    case read(CaptureNotice)
    /// Read, and there was nothing to record: a code, an offer, a copy, a kind dismissed.
    case nothing
    /// Its sender isn't read (never `BANK` or `ADDED`).
    case notRead(SenderLists.Status)
    /// It came with no sender: the Shortcut's Sender field holds nothing.
    case noSender
    /// No scan has reached it yet.
    case waiting

    /// - Parameters:
    ///   - notice: what the store says `entry` became (`CaptureNotice.of`).
    ///   - readUpTo: the date of the newest message a scan has read (`Prefs.scanHighWaterMillis`).
    public static func of(_ entry: InboxEntry, notice: CaptureNotice?, accounts: [Account], ignored: Set<String>,
                          added: Set<String>, readUpTo: Int64) -> CaptureOutcome {
        if let notice { return .read(notice) }
        guard !entry.sender.kIsBlank else { return .noSender }
        let status = SenderLists.statusOf(entry.sender, accounts, ignored, added)
        guard status == .BANK || status == .ADDED else { return .notRead(status) }
        return entry.atMillis > readUpTo ? .waiting : .nothing
    }
}
