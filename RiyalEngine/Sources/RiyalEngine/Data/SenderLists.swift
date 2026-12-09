import Foundation

/// Whether each sender in the inbox is read, the way the scan's sender gate decides it,
/// for Settings › Lists to show and change.
public enum SenderLists {

    public enum Status: String, Sendable {
        /// Ignored by the user: nothing it sends is read.
        case IGNORED
        /// A bank by its name, or the sender of one of the user's accounts. Read.
        case BANK
        /// Not a bank, but the user asked for it to be read.
        case ADDED
        /// A phone number: a person, never read unless added.
        case PHONE
        /// An advertiser ("AD-..."): offers and draws, never read unless added.
        case ADVERT
        /// Not a bank and not added, so the gate leaves it out.
        case LEFT_OUT
    }

    public struct Row: Hashable, Sendable {
        public var sender: String
        public var status: Status
        /// A bank by name or by account: read unless ignored, so never merely left out.
        public var bank: Bool

        public var read: Bool { status == .BANK || status == .ADDED }
    }

    /// "+96891234567", "9123 4567"… anything that is just a phone number.
    public static func isPhoneNumber(_ sender: String) -> Bool {
        !sender.kIsBlank && sender.kAll { KotlinText.isDigit($0) || "+ -()".utf16.contains($0) }
    }

    /// "AD-Example": advertising sender names begin "AD-", and what they send is offers and
    /// prize draws, never an account's money - even under a bank's name. "ADCB" is a bank.
    public static func isAdvertSender(_ sender: String) -> Bool { advertPrefix.containsMatch(in: sender.kTrim) }

    private static let advertPrefix = JRegex("^AD[-_.]", ignoreCase: true)

    private static func key(_ sender: String) -> String { sender.kTrim.lowercased() }

    public static func statusOf(_ sender: String, _ accounts: [Account], _ ignored: Set<String>, _ added: Set<String>) -> Status {
        let k = key(sender)
        if ignored.contains(where: { key($0) == k }) { return .IGNORED }
        if added.contains(where: { key($0) == k }) { return isBank(sender, accounts) ? .BANK : .ADDED }
        if isAdvertSender(sender) { return .ADVERT }
        if isPhoneNumber(sender) { return .PHONE }
        if isBank(sender, accounts) { return .BANK }
        return .LEFT_OUT
    }

    /// Whether the scan reads what `sender` sends: a bank, or a sender the user added.
    public static func reads(_ sender: String, _ accounts: [Account], _ ignored: Set<String>, _ added: Set<String>) -> Bool {
        let s = statusOf(sender, accounts, ignored, added)
        return s == .BANK || s == .ADDED
    }

    public static func isBank(_ sender: String, _ accounts: [Account]) -> Bool {
        Banks.looksLikeBank(sender) || AccountDiscovery.isKnownSender(accounts, sender)
    }

    /// Every sender once, however its case and spacing varied, with what is read first, then
    /// what is left out, then what is ignored; by name within each. A sender only in the
    /// user's lists is spelled as the list's first by name (the lists are sets).
    public static func rows(_ senders: [String], _ accounts: [Account], _ ignored: Set<String>, _ added: Set<String>) -> [Row] {
        let byName: (String, String) -> Bool = { $0.kCompare($1) < 0 }
        func rank(_ s: Status) -> Int {
            switch s {
            case .BANK, .ADDED: return 0
            case .LEFT_OUT, .PHONE, .ADVERT: return 1
            case .IGNORED: return 2
            }
        }
        return (senders + ignored.kSortedWith(byName) + added.kSortedWith(byName))
            .filter { !$0.kIsBlank }
            .kDistinctBy(key)
            .map { Row(sender: $0.kTrim, status: statusOf($0, accounts, ignored, added),
                       bank: isBank($0, accounts) && !isAdvertSender($0)) }
            .kSortedWith { a, b in
                let ra = rank(a.status), rb = rank(b.status)
                return ra != rb ? ra < rb : a.sender.lowercased().kCompare(b.sender.lowercased()) < 0
            }
    }
}
