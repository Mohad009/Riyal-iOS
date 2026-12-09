import Foundation
import RiyalEngine

/// Whether live capture works: what the Shortcut has handed over, read straight from the
/// inbox file (the Shortcut writes it while Riyal is away, and no scan is needed to see it).
extension AppModel {

    /// When the inbox file last changed, to skip reading it when nothing was written.
    var inboxStamp: Date? {
        (try? FileManager.default.attributesOfItem(atPath: inbox.url.path))?[.modificationDate] as? Date
    }

    /// The newest message the Shortcut handed over, if any has.
    func lastShortcutMessage() async -> InboxEntry? {
        let inbox = self.inbox
        return await Task.detached(priority: .utility) {
            AppModel.newestFromShortcut(inbox.load().entries)
        }.value
    }

    /// Home's "Is the Shortcut still on?". The inbox is read again only when its file
    /// changed; the answer is worked out every time, since quiet grows with the clock.
    func refreshCaptureHealth(now: Int64 = Prefs.nowMillis()) async {
        let stamp = inboxStamp
        if stamp != captureStamp {
            captureStamp = stamp
            let inbox = self.inbox
            captureTimes = await Task.detached(priority: .utility) {
                inbox.load().entries.filter { $0.route == .shortcut }.map(\.capturedAtMillis)
            }.value
        }
        let health = CaptureHealth.of(captureTimes, now: now)
        if health != captureHealth { captureHealth = health }
    }

    nonisolated static func newestFromShortcut(_ entries: [InboxEntry]) -> InboxEntry? {
        entries.filter { $0.route == .shortcut }.max { $0.capturedAtMillis < $1.capturedAtMillis }
    }
}
