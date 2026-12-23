import Foundation
import RiyalEngine

extension CaptureHealth {
    /// Something to look at in Shortcuts: what came has stopped, or came with no text.
    /// Never made, or waiting for its first message, is nothing wrong.
    var needsLooking: Bool {
        switch self {
        case .quiet, .empty: true
        case .fine, .never, .waiting: false
        }
    }
}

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

    /// Home's "Is the Shortcut still on?", and who has written that Riyal doesn't know. The
    /// inbox is read again only when its file changed; the answer is worked out every
    /// time, since quiet grows with the clock. Asked while a read is going, it waits for
    /// that one: a message arriving as the app opened found nobody new, and said nothing.
    func refreshCaptureHealth(now: Int64 = Prefs.nowMillis()) async {
        let stamp = inboxStamp
        if stamp != captureStamp {
            captureStamp = stamp
            let before = captureRead
            let inbox = self.inbox
            let parser = SmsParser(expenseKeywords: prefs.expenseKeywords, incomeKeywords: prefs.incomeKeywords,
                                   defaultCurrency: prefs.defaultCurrency)
            captureRead = Task {
                // In turn, so an older read never ends up over a newer one.
                await before?.value
                let (times, found) = await Task.detached(priority: .userInitiated) {
                    let entries = inbox.load().entries
                    return (entries.filter { $0.route == .shortcut }.map(\.capturedAtMillis),
                            NewSenders.found(entries, parser))
                }.value
                captureTimes = times
                if found != foundSenders { foundSenders = found }
            }
        }
        await captureRead?.value
        let health = CaptureHealth.of(captureTimes, madeAt: prefs.captureMadeAt, emptyAt: prefs.captureEmptyAt, now: now)
        if health != captureHealth { captureHealth = health }
    }

    /// The user says the Shortcut is made, or looked at and on (M21). iOS tells no app
    /// whether an automation exists, so their word stands until a message comes, or a week
    /// has gone by without one.
    func captureMade(now: Int64 = Prefs.nowMillis()) {
        prefs.captureMadeAt = now
        Task { await refreshCaptureHealth(now: now) }
    }

    /// The Shortcut ran Riyal's action with nothing in Text: run by hand with ▶, when there
    /// is no message to hand over, or its Text was never set. Either way it exists, and the
    /// user is told, since a real message that came this way is lost.
    func capturedNothing(now: Int64 = Prefs.nowMillis()) async {
        if prefs.captureMadeAt == 0 { prefs.captureMadeAt = now }
        prefs.captureEmptyAt = now
        await refreshCaptureHealth(now: now)
        guard captureNotices else { return }
        await CaptureNotifier.shared.postNothing()
    }

    // MARK: - A new sender

    /// The senders Riyal doesn't know whose message says money moved, the newest first: Home,
    /// the setup and Live capture ask whether each is the user's bank.
    var newSenders: [NewSender] {
        NewSenders.unanswered(foundSenders, accounts, ignoredSenders, addedSenders)
    }

    /// "Add": it is the user's bank. Its messages are read at once, not a moment later as
    /// after a change in Lists: the record is what the tap was for.
    func addNewSender(_ sender: String) {
        includeSender(sender)
        notices.show(Words.string("new_sender_added", sender))
        Task {
            await scanFinished()
            startScan(showSheet: false)
        }
    }

    /// "Not my bank": never asked about again, a tap from being taken back.
    func turnAwaySender(_ sender: String) {
        excludeSender(sender)
        notices.show(Words.string("new_sender_refused", sender), action: Words.string("action_undo")) { [weak self] in
            self?.restoreSender(sender)
        }
    }

    // MARK: - Reading a message as it arrives (M11)

    /// Once the store has been read from disk, whoever started reading it.
    func ready() async {
        await load()
        while !storeReady {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// The Shortcut has just saved `entry` (`SaveBankMessageIntent`): read it now, while the
    /// action runs, and say in a notification what it was.
    ///
    /// The message is already in the inbox, so whatever happens here, the next scan reads
    /// it: this only reads sooner. A pass that must read everything (nothing read yet, an
    /// update, new history) is done now only when that is little enough for the time iOS
    /// gives; else the notification says the message waits for the app. Never during the
    /// setup or a repair, and after any scan already running, which may have started before
    /// the message was saved.
    func readCaptured(_ entry: InboxEntry) async {
        guard onboardingDone, setupDone else { return }
        await ready()
        guard let store else { return }
        await scanFinished()
        // From someone Riyal doesn't read: nothing to scan for, only to ask who it is.
        guard SenderLists.reads(entry.sender, store.accounts, prefs.excludedSenders, prefs.senderAllowlist) else {
            await refreshCaptureHealth()
            if captureNotices, let new = newSenders.first(where: { $0.message == entry }) {
                await CaptureNotifier.shared.postNewSender(new)
            }
            return
        }
        guard repair == .idle, !repairReading else { return }
        if CaptureNotice.of(entry, in: store) == nil {
            let prefs = self.prefs
            let plan = await Task.detached(priority: .userInitiated) {
                ScanEngine(prefs: prefs, store: store, appBuild: AppModel.build) { _ in [] }.plan()
            }.value
            // The first message after a setup with nothing brought in is one of these: it
            // must not wait for the app (M21).
            if plan.readEverything {
                let inbox = self.inbox
                let count = await Task.detached(priority: .userInitiated) { inbox.load().entries.count }.value
                guard count <= Self.READ_ALL_UP_TO else {
                    if captureNotices { await CaptureNotifier.shared.postWaiting(entry) }
                    return
                }
            }
            // Another may have started while the plan was worked out.
            await scanFinished()
            // An open scan sheet stays open and shows this read; none opens otherwise.
            startScan(showSheet: scanSheetVisible)
            await scanFinished()
        }
        // Before the action ends, so the widget shows the new record without the app.
        await publishWidget()
        guard captureNotices, let notice = CaptureNotice.of(entry, in: store) else { return }
        await CaptureNotifier.shared.post(notice, messageId: CaptureNotice.messageId(entry))
    }

    /// The most messages read again from the start while the Shortcut's action runs.
    nonisolated static let READ_ALL_UP_TO = 500

    /// What became of a message the Shortcut handed over, for the list of them (M21).
    func outcome(of entry: InboxEntry) -> CaptureOutcome {
        let notice = CaptureNotice.of(CaptureNotice.messageId(entry), txns: txns, reviews: reviews,
                                      transfers: transfers, reversed: reversed, archived: archivedIds,
                                      deferred: deferredIds)
        return CaptureOutcome.of(entry, notice: notice, accounts: accounts, ignored: ignoredSenders,
                                 added: addedSenders, readUpTo: prefs.scanHighWaterMillis)
    }

    /// A tapped capture notification: Home, with Review or Needs a category open on it when
    /// the record waits there.
    func open(_ opens: CaptureNotice.Opens) {
        guard onboardingDone, setupDone else { return }
        tab = .home
        switch opens {
        case .home: homeOpens = nil
        case .review: homeOpens = .review
        case .needsCategory: homeOpens = .needsCategory
        case .guide: homeOpens = .liveCapture
        case .scan:
            homeOpens = nil
            Task {
                await ready()
                startScan()
            }
        }
    }

    nonisolated static func newestFromShortcut(_ entries: [InboxEntry]) -> InboxEntry? {
        entries.filter { $0.route == .shortcut }.max { $0.capturedAtMillis < $1.capturedAtMillis }
    }
}
