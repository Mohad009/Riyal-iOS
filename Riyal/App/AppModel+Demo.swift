import Foundation
import RiyalEngine

/// The made-up store the screenshots are taken on (M16). Opened only with the `-RiyalDemo`
/// launch argument, which only Xcode or CI can pass: its store, inbox and settings live in
/// a folder of their own, made afresh at each launch, so a demo never touches the user's
/// data, and nothing the user has can reach a screenshot.
extension AppModel {

    static let isDemo = ProcessInfo.processInfo.arguments.contains("-RiyalDemo")

    /// A model on `DemoData`, past the welcome and the setup, with budgets and goals on and
    /// no scan on launch (an empty inbox has nothing to read).
    static func demo() -> AppModel {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "RiyalDemo", directoryHint: .isDirectory)
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let suite = "riyal_demo_prefs"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let prefs = Prefs(defaults)
        prefs.onboardingDone = true
        prefs.setupDone = true
        prefs.accountsConfirmed = true
        prefs.scanOnLaunch = false
        prefs.budgetsEnabled = true
        prefs.goalsEnabled = true

        let file = folder.appending(path: "riyal_store.json")
        // `-RiyalDemoMonths 120`: a long history, to time the screens on (M17).
        let months = UserDefaults.standard.integer(forKey: "RiyalDemoMonths")
        let contents = DemoData.build(now: Prefs.nowMillis(), months: months > 0 ? months : 3)
        let store = Store(file: file, autoConfirmTransfers: true)
        store.replaceAccounts(contents.accounts)
        store.addManual(contents.txns)
        _ = store.addBudget(contents.budget)
        store.saveGoal(contents.goal)
        store.saveSubscription(contents.subscription)
        store.addReviews(contents.reviews)

        let model = AppModel(prefs: prefs, inbox: InboxStore(url: folder.appending(path: "Inbox.jsonl")),
                             storeFile: file)
        // `-RiyalTab analysis`: the tab to open on, so each tab can be shot from a launch.
        if let name = UserDefaults.standard.string(forKey: "RiyalTab"), let tab = MainTab(rawValue: name) {
            model.tab = tab
        }
        // `-RiyalOpen review`: a page or sheet to open on, for its screenshots (M17).
        switch UserDefaults.standard.string(forKey: "RiyalOpen") {
        case "review": model.homeOpens = .review
        case "needsCategory": model.homeOpens = .needsCategory
        case "add": model.manualAddVisible = true
        default: break
        }
        return model
    }
}
