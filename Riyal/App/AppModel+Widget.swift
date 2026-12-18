import Foundation
import RiyalEngine
import WidgetKit

/// The Home Screen widget's snapshot (M12): written after every change to the store and to
/// the settings it shows, so the widget, which never opens the store, keeps up. Written
/// only when it differs from the last one, and only then is the widget reloaded: iOS
/// rations a widget's reloads.
extension AppModel {

    /// Writes the snapshot of what the store holds now, off the main thread, and reloads
    /// the widget if it changed. Before the setup is done there is nothing to show: the
    /// file goes, and the widget asks for Riyal to be opened.
    func publishWidget() async {
        // A demo's figures never reach the user's widget.
        guard !AppModel.isDemo else { return }
        WidgetFile.logReachOnce()
        guard let store, let file = WidgetShare.snapshotFile else { return }
        let ready = onboardingDone && setupDone
        let budgetsOn = self.budgetsOn
        let currency = defaultCurrency
        let changed = await Task.detached(priority: .utility) { () -> Bool in
            // Scoped: a bare lock()/unlock() pair is not allowed in an async context.
            WidgetFile.lock.withLock { () -> Bool in
                guard ready else {
                    guard FileManager.default.fileExists(atPath: file.path) else { return false }
                    try? FileManager.default.removeItem(at: file)
                    return true
                }
                let data = WidgetSnapshot.make(counted: store.countedTxns, budgets: store.budgets, budgetsOn: budgetsOn,
                                               defaultCurrency: currency).encoded()
                // The time it was made is in the file, so compare the figures, not the bytes.
                let old = WidgetSnapshot.decode(try? Data(contentsOf: file))
                let new = WidgetSnapshot.decode(data)
                if var old, var new {
                    old.madeAtMillis = 0
                    new.madeAtMillis = 0
                    if old == new { return false }
                }
                do {
                    try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                } catch {
                    return false
                }
                return true
            }
        }.value
        if changed {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetShare.kind)
        }
    }
}

/// One snapshot written at a time: the window's re-read and the Shortcut's read can both
/// finish at once.
private enum WidgetFile {
    static let lock = NSLock()

    /// The log says once a launch whether the shared folder was found, and which groups
    /// were tried when it wasn't: what to look at when the widget only says to open Riyal.
    /// A static's first use runs once, whichever thread asks.
    private static let reachLogged: Void = {
        if WidgetShare.folder != nil {
            Verbose.shared.info(key: "log_widget_reach_ok", WidgetShare.group)
        } else {
            Verbose.shared.fail(key: "log_widget_reach_none", WidgetShare.candidates.joined(separator: ", "))
        }
    }()

    static func logReachOnce() {
        _ = reachLogged
    }
}
