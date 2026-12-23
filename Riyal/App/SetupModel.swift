import Foundation
import Observation
import RiyalEngine

/// The setup while it runs, Android's setup half of `MainViewModel`: read everything,
/// check the banks and accounts found, answer a few questions about how their messages
/// were read, done. The questions' state is the engine's `SetupFlow`; this class runs the
/// steps and applies each answer to the store.
@MainActor
@Observable
final class SetupModel {

    enum Step: Int, CaseIterable {
        case history, capture, reading, accounts, questions, done

        /// "Step n of 5": reading and accounts are one, as Android counts them; bringing in
        /// history and turning on live capture are iOS's own steps before them.
        var number: Int {
            switch self {
            case .history: 1
            case .capture: 2
            case .reading, .accounts: 3
            case .questions: 4
            case .done: 5
            }
        }

        static let count = 5
    }

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var job: Task<Void, Never>?

    private(set) var step: Step = .history
    /// The questions, once the accounts are confirmed.
    private(set) var flow: SetupFlow?
    /// Bumped whenever `flow` changes, since the flow itself is not observed.
    private(set) var revision = 0
    /// How many kinds were taught.
    private(set) var taught = 0

    init(app: AppModel) {
        self.app = app
    }

    /// From the top: the history is brought in first, since iPhone has no inbox to read.
    func start() {
        job?.cancel()
        flow = nil
        taught = 0
        step = AppModel.demoSetupStep ?? .history
        // The questions need what was read; the rest open as they are.
        if AppModel.demoSetupStep == .questions { read() }
    }

    /// Stops a read in progress, for a setup being thrown away (Delete everything).
    func cancel() {
        job?.cancel()
        job = nil
    }

    /// History is in (or there is none to bring): live capture next.
    func continueFromHistory() { step = .capture }

    /// Live capture is on (or left for later): a full read, so the accounts and the
    /// questions are about everything, test message included, not only what arrived since
    /// the last scan.
    func continueFromCapture() { read() }

    /// The accounts step after a sender was added: read again, then back to the accounts.
    func reread() { read() }

    private func read() {
        job?.cancel()
        step = .reading
        job = Task {
            // The records are read from disk first (the splash is usually still up).
            while !app.storeReady {
                try? await Task.sleep(for: .milliseconds(50))
            }
            // Whatever scan is running finishes first; then the full one.
            await app.scanFinished()
            app.startScan(showSheet: false, full: true)
            await app.scanFinished()
            // Whoever wrote that Riyal doesn't know, asked about on the accounts' page.
            await app.refreshCaptureHealth()
            guard !Task.isCancelled else { return }
            if nothingToCheck {
                // Straight to the end, and not by `confirmAccounts`: the accounts found
                // later are still to be checked, and Home asks then.
                finish()
            } else {
                step = .accounts
                if AppModel.demoSetupStep == .questions { confirmAccounts() }
            }
        }
    }

    /// The accounts step would be an empty page: no account was found, no new sender is to
    /// be asked about, and nothing brought in has a sender that could be a bank (M21).
    /// Asked of the store, since what the screens follow comes a moment after the scan ends.
    private var nothingToCheck: Bool {
        guard let store = app.store else { return false }
        let ignored = Set(app.ignoredSenders.map { $0.kTrim.lowercased() })
        return store.accounts.allSatisfy(\.archived) && app.newSenders.isEmpty
            && !store.senders.contains { Self.couldBeBank($0) && !ignored.contains($0.kTrim.lowercased()) }
    }

    /// The accounts step's "Add" on a new sender: read again, then back with its accounts.
    func add(_ sender: String) {
        app.includeSender(sender)
        reread()
    }

    /// Its "Not my bank". With nothing left on the page to check, the setup ends.
    func turnAway(_ sender: String) {
        app.excludeSender(sender)
        if nothingToCheck { finish() }
    }

    /// A sender the first read may have missed: a name, not a phone number or an advertiser.
    nonisolated static func couldBeBank(_ sender: String) -> Bool {
        sender.contains(where: \.isLetter) && !SenderLists.isAdvertSender(sender) && !SenderLists.isPhoneNumber(sender)
    }

    /// The accounts step's "this is right": the questions come next.
    func confirmAccounts() {
        app.confirmAccounts()
        let f = SetupFlow(templates: app.templates, labels: app.labels, txns: app.txns, reviews: app.reviews,
                          right: app.prefs.teachRight, wrong: app.prefs.teachWrong)
        flow = f
        revision += 1
        step = .questions
        if f.finished { finish() }
    }

    func answer(right: Bool, kind: MessageKind? = nil, categoryId: String? = nil) {
        guard let f = flow, let effect = f.answer(right: right, kind: kind, categoryId: categoryId) else { return }
        app.prefs.teachRight = f.right
        app.prefs.teachWrong = f.wrong
        taught = f.taught
        app.apply(effect)
        revision += 1
        if f.finished { finish() }
    }

    func stepBack() {
        flow?.stepBack()
        revision += 1
    }

    /// Ends the setup, early or not. What was taught applies from the next full read, so
    /// one is started now rather than left for the next launch.
    func finish() {
        flow?.finish()
        revision += 1
        app.prefs.setupDone = true
        step = .done
        if taught > 0 {
            Task {
                await app.scanFinished()
                app.startScan(showSheet: false, full: true)
            }
        }
    }
}
