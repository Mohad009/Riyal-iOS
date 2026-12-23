import Foundation
import SwiftUI
import RiyalEngine

/// The made-up store the screenshots are taken on (M16). Opened only with the `-RiyalDemo`
/// launch argument, which only Xcode or CI can pass: its store, inbox and settings live in
/// a folder of their own, made afresh at each launch, so a demo never touches the user's
/// data, and nothing the user has can reach a screenshot.
extension AppModel {

    static let isDemo = ProcessInfo.processInfo.arguments.contains("-RiyalDemo")

    /// `-RiyalFresh` with `-RiyalDemo`: a first launch (the welcome, then the setup) with an
    /// empty store and the demo's made-up messages in the inbox for the setup to read (M18).
    static let isFreshDemo = isDemo && ProcessInfo.processInfo.arguments.contains("-RiyalFresh")

    /// `-RiyalEmpty` with `-RiyalDemo`: nothing in the store and nothing in the inbox, as on
    /// the phone of someone who has just installed Riyal; with `-RiyalFresh` too, from the
    /// welcome on (M21: the empty pages had never been shot, and a button on one was broken).
    static let isEmptyDemo = isDemo && ProcessInfo.processInfo.arguments.contains("-RiyalEmpty")

    /// `-RiyalSetup capture` with `-RiyalDemo`: the setup, opened on that step and staying on
    /// it, for its screenshots (M21).
    static var demoSetupStep: SetupModel.Step? {
        guard isDemo else { return nil }
        switch UserDefaults.standard.string(forKey: "RiyalSetup") {
        case "history": return .history
        case "capture": return .capture
        case "accounts": return .accounts
        // The first question, reached by reading the made-up messages (`-RiyalFresh`).
        case "questions": return .questions
        case "done": return .done
        default: return nil
        }
    }

    /// `-RiyalAppearance dark` with `-RiyalDemo`: the demo in dark mode whatever the
    /// simulator's setting, for the UI tests (M18).
    static var demoScheme: ColorScheme? {
        guard isDemo else { return nil }
        switch UserDefaults.standard.string(forKey: "RiyalAppearance") {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    /// `-RiyalOpen <page>`: the page or sheet the demo opens on.
    static var demoOpens: String? {
        isDemo ? UserDefaults.standard.string(forKey: "RiyalOpen") : nil
    }

    /// `-RiyalOpen addExpense`, `addIncome` or `addTransfer`: Add as it stands once that kind and
    /// an amount are in it, for the colours each takes (M22).
    static var demoAdd: (amount: Int64, type: TxnType)? {
        switch demoOpens {
        case "addExpense": (12_500, .EXPENSE)
        case "addIncome": (480_000, .INCOME)
        case "addTransfer": (50_000, .TRANSFER)
        default: nil
        }
    }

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
        prefs.onboardingDone = !isFreshDemo || demoSetupStep != nil
        prefs.setupDone = !isFreshDemo && demoSetupStep == nil
        prefs.accountsConfirmed = !isFreshDemo
        prefs.scanOnLaunch = false
        prefs.budgetsEnabled = true
        prefs.goalsEnabled = true

        let file = folder.appending(path: "riyal_store.json")
        // `-RiyalDemoMonths 120`: a long history, to time the screens on (M17).
        let months = UserDefaults.standard.integer(forKey: "RiyalDemoMonths")
        let contents = DemoData.build(now: Prefs.nowMillis(), months: months > 0 ? months : 3)
        let inbox = InboxStore(url: folder.appending(path: "Inbox.jsonl"))
        if isEmptyDemo {
            // Nothing at all: no records, no messages.
        } else if isFreshDemo {
            // Nothing read yet: only the messages, as the Shortcut would have handed them over.
            try? inbox.append(contentsOf: contents.txns.map {
                InboxEntry(sender: $0.sender, body: $0.body, atMillis: $0.atMillis, route: .shortcut,
                           capturedAtMillis: $0.atMillis)
            })
        } else {
            let store = Store(file: file, autoConfirmTransfers: true)
            store.replaceAccounts(contents.accounts)
            store.addManual(contents.txns)
            // Named as the app names a plan, after its period ("December 2026"), in the
            // app's language: the engine's demo can't word it.
            var budget = contents.budget
            budget.label = TimeSlice.thisMonth().title
            _ = store.addBudget(budget)
            store.saveGoal(contents.goal)
            store.saveSubscription(contents.subscription)
            store.addReviews(contents.reviews)
            // The messages behind Review's cards, as the Shortcut would have kept them: an
            // answer reads the messages again, and without them the cards would just go.
            try? inbox.append(contentsOf: contents.reviews.map {
                InboxEntry(sender: $0.sender, body: $0.body, atMillis: $0.atMillis, route: .shortcut,
                           capturedAtMillis: $0.atMillis)
            })
            // And two that aren't read: a friend's test, and a shop's.
            let hour: Int64 = 3_600_000
            let now = Prefs.nowMillis()
            try? inbox.append(contentsOf: [
                InboxEntry(sender: "ExampleShop", body: "Your order is ready. Total OMR 4.500.",
                           atMillis: now - 5 * hour, route: .shortcut, capturedAtMillis: now - 5 * hour),
                InboxEntry(sender: "+968 9000 0000", body: "OMR test", atMillis: now - 2 * hour, route: .shortcut,
                           capturedAtMillis: now - 2 * hour),
            ])
        }

        // Someone Riyal doesn't know, asked about on Home, under Live capture and, with
        // `-RiyalSetup accounts`, in the setup.
        if ["newSender", "captured"].contains(demoOpens) {
            try? inbox.append(DemoData.newSender(now: Prefs.nowMillis()))
        }

        let model = AppModel(prefs: prefs, inbox: inbox, storeFile: file)
        // `-RiyalTab analysis`: the tab to open on, so each tab can be shot from a launch.
        if let name = UserDefaults.standard.string(forKey: "RiyalTab"), let tab = MainTab(rawValue: name) {
            model.tab = tab
        }
        // `-RiyalOpen review`: a page or sheet to open on, for its screenshots (M17).
        switch demoOpens {
        case "review": model.homeOpens = .review
        case "needsCategory": model.homeOpens = .needsCategory
        case "add", "addExpense", "addIncome", "addTransfer": model.manualAddVisible = true
        case "liveCapture": model.homeOpens = .liveCapture
        case "captured": model.homeOpens = .captured
        case "subscriptions": model.homeOpens = .subscriptions
        case "lists": model.homeOpens = .lists
        case "categories": model.homeOpens = .categories
        case "deleted": model.homeOpens = .deleted
        case "category": model.homeOpens = .category("groceries", model.slice, nil)
        // What a screen looks like with something on: the filter, and a notice over the tabs.
        case "filtered": model.toggleFilterCategory("groceries")
        case "notice": model.notices.show(Words.string("row_archived"), action: Words.string("action_undo"))
        default: break
        }
        return model
    }

    /// A made-up backup file, as Settings › Restore would be handed one, for `-RiyalOpen
    /// restore` (M18): two months of the demo's records from three years back, under ids of
    /// their own, saved without message text (so the restore shows its warning). iOS's file
    /// picker itself can't be driven by a test, so the walk starts from what it returns.
    static func demoBackupFile() -> URL? {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "RiyalDemoBackup", directoryHint: .isDirectory)
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let then = Prefs.nowMillis() - 3 * 365 * 86_400_000
        let contents = DemoData.build(now: then, months: 2)
        let store = Store(file: folder.appending(path: "riyal_store.json"), autoConfirmTransfers: true)
        store.replaceAccounts(contents.accounts)
        store.addManual(contents.txns.map { txn in
            var copy = txn
            copy.id = "backup_" + txn.id
            return copy
        })
        let defaults = UserDefaults(suiteName: "riyal_demo_backup_prefs") ?? .standard
        guard let json = try? Backup.write(store.fileJson(), BackupImport.settings(Prefs(defaults)),
                                           Set(Backup.Part.allCases), includeMessages: false) else { return nil }
        let file = folder.appending(path: "riyal-backup-demo.json")
        do {
            try json.write(to: file, atomically: true, encoding: .utf8)
            return file
        } catch {
            return nil
        }
    }
}

/// `-RiyalOpen insights`: the list scrolled to the row with that id, for the screenshots of
/// what lies past the first screen (M22). Outside such a demo it adds nothing.
struct DemoScroll: ViewModifier {
    /// The ids this list has.
    let to: [String]

    func body(content: Content) -> some View {
        if let id = AppModel.demoOpens, to.contains(id) {
            ScrollViewReader { list in
                content.task {
                    // Once the splash has gone and the rows are in; again for a list that
                    // only then knew how tall the rows above were.
                    for wait in [2.5, 0.8] {
                        try? await Task.sleep(for: .seconds(wait))
                        list.scrollTo(id, anchor: .top)
                    }
                }
            }
        } else {
            content
        }
    }
}
