import Foundation

/// iOS only: a sender whose message says money moved, and whom Riyal doesn't read.
///
/// Android leaves such a sender out in silence, and rightly: its inbox holds everyone who
/// ever texted, and only a name like a bank's, or balances that keep moving with their
/// amounts (`MoneySenders`), tell a bank from the rest. Here the user's own Shortcut picked
/// the message out, by a word banks write, so the first one is reason enough to ask. Until
/// M22 it sat unread under Settings › Live capture, with only a line there to say why.
public struct NewSender: Hashable, Sendable, Identifiable {
    /// As the newest message has it.
    public let sender: String
    /// The newest message that says money moved: what the question shows.
    public let message: InboxEntry

    public var id: String { NewSenders.key(sender) }

    public init(sender: String, message: InboxEntry) {
        self.sender = sender
        self.message = message
    }
}

public enum NewSenders {

    /// Everyone in the inbox whose messages say money moved, the newest first, whether read
    /// or not: `unanswered` leaves the ones to ask about, and their answers change nothing
    /// here. Each sender is read from its newest message back to the first that counts, so
    /// a long history costs little; still work for off the main thread.
    public static func found(_ entries: [InboxEntry], _ parser: SmsParser) -> [NewSender] {
        var found: [NewSender] = []
        var seen: Set<String> = []
        for e in entries.kSortedWith({ $0.atMillis > $1.atMillis })
        where brought(e.route) && !e.sender.kIsBlank && !SenderLists.isAdvertSender(e.sender) {
            let k = key(e.sender)
            guard !seen.contains(k), saysMoneyMoved(e.body, parser) else { continue }
            seen.insert(k)
            found.append(NewSender(sender: e.sender.kTrim, message: e))
        }
        return found
    }

    /// Those of `found` still to ask about: not read as a bank, not added, not turned away.
    /// A phone number or an address is asked about too: a test sent from another phone is a
    /// bank's message word for word, and the answer is the user's to give.
    public static func unanswered(_ found: [NewSender], _ accounts: [Account], _ ignored: Set<String>,
                                  _ added: Set<String>) -> [NewSender] {
        found.filter {
            switch SenderLists.statusOf($0.sender, accounts, ignored, added) {
            case .LEFT_OUT, .PHONE: true
            case .BANK, .ADDED, .IGNORED, .ADVERT: false
            }
        }
    }

    /// An amount that went one way or the other; or, where the way isn't clear, an amount
    /// beside a balance, which only an account's keeper quotes. "OMR test", a price, a code
    /// or an offer says neither.
    static func saysMoneyMoved(_ body: String, _ parser: SmsParser) -> Bool {
        guard MoneySenders.mightBeMoney(body) else { return false }
        switch parser.parse(body) {
        case .parsed: return true
        case .needsReview(let r): return r.amountMinor != nil && parser.parseAs(body, .EXPENSE)?.balanceMinor != nil
        case .skipped: return false
        }
    }

    /// Messages the user chose to bring in. A backup comes with its own senders answered.
    private static func brought(_ route: InboxRoute) -> Bool {
        switch route {
        case .shortcut, .paste, .export: true
        case .androidBackup, .smsDb: false
        }
    }

    static func key(_ sender: String) -> String { sender.kTrim.lowercased() }
}

extension Prefs {
    /// The user says `sender` is theirs: read from now on, whatever its name looks like.
    ///
    /// The scan once drops added senders whose names are no bank's, left by an old Android
    /// version that added them by itself. iOS never had that version, and a yes given
    /// before the first scan, in the setup, would go with them: so that is marked done.
    public func addSender(_ sender: String) {
        let k = NewSenders.key(sender)
        excludedSenders = excludedSenders.filter { NewSenders.key($0) != k }
        senderAllowlist = senderAllowlist.union([sender.kTrim])
        allowlistCleaned = true
    }
}
