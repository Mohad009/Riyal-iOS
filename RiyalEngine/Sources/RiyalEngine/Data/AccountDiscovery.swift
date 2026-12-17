import Foundation

/// What a sender id tells us about a bank. Kept apart from the scanner because two jobs
/// need it: the scanner, to decide whether an unreadable message is worth showing, and
/// `AccountDiscovery`, to put a real bank name on a proposed account.
public enum Banks {

    /// Omani (and common regional) bank sender brands that don't say "bank", mapped to how
    /// the bank writes its own name. Order matters: the first match names the bank.
    private static let BRANDS: [(String, String)] = [
        ("bankmuscat", "Bank Muscat"),
        ("meethaq", "Meethaq Islamic"),
        ("nbo", "National Bank of Oman"),
        ("muzn", "Muzn Islamic"),
        ("soharintl", "Sohar International"),
        ("soharisl", "Sohar Islamic"),
        ("dhofar", "Bank Dhofar"),
        ("maisarah", "Maisarah Islamic"),
        ("alizz", "Alizz Islamic Bank"),
        ("izzbank", "Alizz Islamic Bank"),
        ("nizwa", "Bank Nizwa"),
        ("omanarab", "Oman Arab Bank"),
        ("oab", "Oman Arab Bank"),
        // Ahli Bank's Islamic window texts as "ahliislamic", one word, where "ahli" - a
        // short key, so only ever a whole word - cannot be found. Before "ahli", so it
        // keeps its own name when written apart ("Ahli Islamic").
        ("ahliislamic", "Ahli Islamic"),
        ("ahli", "Ahli Bank"),
        ("hsbc", "HSBC"),
        ("qnb", "QNB"),
        ("cbd", "Commercial Bank of Dubai"),
        ("sib", "Sharjah Islamic Bank"),
        ("sbi", "State Bank of India"),
        // A wallet, not a bank, but its card holds a balance and its alerts quote it.
        ("thawani", "Thawani Pay"),
        ("muscat", "Bank Muscat"),
    ]

    private static func squash(_ sender: String) -> String {
        String.ofUnits(sender.lowercased().utf16.filter { $0 != 0x20 && $0 != 0x2D && $0 != 0x5F })
    }

    private static let CAMEL_BREAK = JRegex("(?<=[a-z])(?=[A-Z])")
    private static let NON_WORD = JRegex("[^\\p{L}\\p{N}]+")
    private static let RUN_OF_SPACE = JRegex("\\s+")

    /// The sender split into words, with camelCase treated as a word break.
    private static func words(_ sender: String) -> [String] {
        NON_WORD.split(CAMEL_BREAK.replace(sender, " ").lowercased()).filter { !$0.isEmpty }
    }

    /// Whether `key` names this sender's bank. Short keys are acronyms and must be a whole
    /// word: as substrings they fire inside ordinary names ("Makasib" contains "sib").
    private static func matches(_ key: String, _ sender: String) -> Bool {
        key.kLength <= 4 ? words(sender).contains(key) : squash(sender).kContains(key)
    }

    /// Every bank this list can name, in the order a picker shows them.
    public static var KNOWN: [String] {
        BRANDS.map(\.1).kDistinct().kSortedWith { $0.kCompare($1) < 0 }
    }

    /// "BankMuscat", "Bank Dhofar", "بنك نزوى"… plus brands that omit the word "bank".
    public static func looksLikeBank(_ sender: String) -> Bool {
        let s = squash(sender)
        if s.kContains("bank") || s.kContains("بنك") || s.kContains("مصرف") { return true }
        return BRANDS.contains { matches($0.0, sender) }
    }

    /// Wallets on the list above, which neither app ever marks as one: a new account is
    /// Current until the user picks its kind. iOS only.
    private static let WALLETS = ["thawani"]

    /// Whether `name` (a bank name or a sender id) is a wallet's, not a bank's. iOS only.
    public static func isWallet(_ name: String) -> Bool {
        squash(name).kContains("wallet") || WALLETS.contains { matches($0, name) }
    }

    /// The bank's own name for a sender id. Falls back to the sender with camel-case split
    /// ("BankMuscat" → "Bank Muscat").
    public static func displayName(_ sender: String) -> String {
        if let brand = BRANDS.first(where: { matches($0.0, sender) }) { return brand.1 }
        let name = RUN_OF_SPACE.replace(CAMEL_BREAK.replace(sender.kTrim, " "), " ")
        return name.kIsBlank ? sender : name
    }
}

/// Turns a scanned inbox into proposed `Account`s, so first-run setup starts from what the
/// bank already said. A quoted balance is the opening figure, valid from that moment on;
/// accounts whose balance was never quoted come back with `needsBalance` set.
public enum AccountDiscovery {

    /// Bumped when the rules that tidy existing accounts change: it is in the scan's
    /// fingerprint, so the next scan reads everything.
    public static let VERSION = 7

    /// A sender as one bank, however it is spelled: case, spaces and dots set aside.
    public static func senderKey(_ sender: String) -> String {
        String.ofUnits(sender.lowercased().utf16.filter(KotlinText.isLetterOrDigit))
    }

    /// One parsed message, reduced to what account setup cares about.
    public struct Observation: Hashable, Sendable {
        public var sender: String
        public var accountTail: String?
        public var currency: String
        public var balanceMinor: Int64?
        public var atMillis: Int64
        /// Effect on the account: positive for money in, negative for money out.
        public var signedMinor: Int64
        /// The tail names a card, which is not an account number.
        public var tailIsCard: Bool
        /// The balance line it is on (`BalanceChain`); nil when it quoted no balance.
        public var line: Int?
        /// The account it already belongs to: a stored record, read back for context.
        public var accountId: String?
        /// The digits before the mask of a masked account number.
        public var head: String?
        /// The digit groups of a masked account number.
        public var groups: [String]?

        public init(_ sender: String, _ accountTail: String?, _ currency: String, _ balanceMinor: Int64?,
                    _ atMillis: Int64, _ signedMinor: Int64, tailIsCard: Bool = false, line: Int? = nil,
                    accountId: String? = nil, head: String? = nil, groups: [String]? = nil) {
            self.sender = sender; self.accountTail = accountTail; self.currency = currency
            self.balanceMinor = balanceMinor; self.atMillis = atMillis; self.signedMinor = signedMinor
            self.tailIsCard = tailIsCard; self.line = line; self.accountId = accountId
            self.head = head; self.groups = groups
        }

        /// Whether `digits` are one of this masked number's groups without being the one it
        /// was settled on: where "00210" stands in "001 ###### 00210".
        public func namesGroup(_ digits: String) -> Bool {
            head?.kEndsWith(digits) == true || groups?.contains { $0.kTakeLast(4) == digits } == true
        }

        /// The digits only when they name an account, which is what an account is keyed by.
        public var accountNumberTail: String? { tailIsCard ? nil : accountTail }
    }

    /// The number each balance line quotes most: the account that line is. Ties go to the
    /// number quoted most recently.
    public static func lineTails(_ observations: [Observation]) -> [Int: String] {
        var out: [Int: String] = [:]
        for (line, group) in groupBy(observations.filter { $0.line != nil && $0.accountNumberTail != nil }, { $0.line! }) {
            let byTail = groupBy(group) { $0.accountNumberTail! }
            var best: (String, Int, Int64)?
            for (tail, members) in byTail {
                let size = members.count
                let latest = members.map(\.atMillis).max()!
                if let b = best, (size, latest) <= (b.1, b.2) { continue }
                best = (tail, size, latest)
            }
            out[line] = best!.0
        }
        return out
    }

    /// Which of the digits one sender's messages quote are account numbers. A number is an
    /// account when some balance line mostly quotes it and it comes up more than once; a
    /// number in messages without a balance has to come up twice as well at a bank whose
    /// balances show its accounts. A bank that quotes no balance keeps every number.
    private static func accountTails(_ all: [Observation], _ tops: [Int: String]) -> [String] {
        var counts: [String: Int] = [:]
        for t in all.compactMap(\.accountNumberTail) { counts[t, default: 0] += 1 }
        let onLines = all.compactMap { o in o.line.flatMap { tops[$0] } }.kDistinct()
        let unlined = all.filter { $0.line == nil }.compactMap(\.accountNumberTail).kDistinct()
        let unlinedAccounts = onLines.isEmpty ? unlined : unlined.filter { (counts[$0] ?? 0) >= 2 }
        let tails = (onLines.filter { (counts[$0] ?? 0) >= 2 } + unlinedAccounts).kDistinct()
        if !tails.isEmpty || onLines.isEmpty { return tails }
        return [onLines.kMaxBy { counts[$0] ?? 0 }!]
    }

    public static func propose(_ observations: [Observation], colorOffset: Int = 0) -> [Account] {
        if observations.isEmpty { return [] }

        // The same bank arrives as "BankMuscat", "BANKMUSCAT" and "Bank Muscat"; one group
        // per bank, or every spelling became an account and they all claimed one id.
        let bySender = groupBy(observations) { senderKey($0.sender) }.filter { !$0.0.kIsBlank }
        let tops = lineTails(observations)
        var out: [Account] = []

        for (_, all) in bySender {
            // The spelling the bank used most often speaks for the group.
            guard let sender = all.kEachCount({ $0.sender.kTrim }).kMaxBy({ $0.1 })?.0 else { continue }
            if !holdsAnAccount(sender, all) { continue }
            // Card digits never define an account.
            let tails = accountTails(all, tops)
            // No number anywhere → one account; one → they belong to it; several → a
            // message goes where its number or its balance line says, else unassigned.
            let groups: [(String?, [Observation])]
            switch tails.count {
            case 0: groups = [(nil, all)]
            case 1: groups = [(tails[0], all)]
            default:
                let placed: [(String, Observation)] = all.compactMap { o in
                    let own = o.accountNumberTail.flatMap { tails.contains($0) ? $0 : nil }
                    let byLine = o.line.flatMap { tops[$0] }.flatMap { tails.contains($0) ? $0 : nil }
                    return (own ?? byLine).map { ($0, o) }
                }
                groups = groupBy(placed) { $0.0 }.map { ($0.0 as String?, $0.1.map(\.1)) }
            }
            for (tail, group) in groups {
                out.append(accountFor(sender, tail, group, indexHint: out.count + colorOffset))
            }
        }
        return out.kSortedWith { a, b in
            let byBank = a.bankName.kCompare(b.bankName)
            return byBank != 0 ? byBank < 0 : (a.last4 ?? "").kCompare(b.last4 ?? "") < 0
        }
    }

    /// The account each balance line belongs to, where something says: a stored record on
    /// the line, or the number the line quotes most being one an account answers to. Lines
    /// whose evidence points two ways are left out.
    public static func lineAccounts(_ accounts: [Account], _ observations: [Observation]) -> [Int: String] {
        let tops = lineTails(observations)
        var out: [Int: String] = [:]
        for (line, group) in groupBy(observations.filter { $0.line != nil }, { $0.line! }) {
            let sender = group[0].sender
            let byTail = tops[line].flatMap { ownerOf(accounts, sender, $0) }
            let stored = group.compactMap(\.accountId).kDistinct()
            let id: String?
            if let byTail, stored.isEmpty || stored == [byTail] { id = byTail }
            else if byTail == nil, stored.count == 1 { id = stored[0] }
            else { id = nil }
            if let id { out[line] = id }
        }
        return out
    }

    /// The account of `sender` that answers to `tail`, by its own number or an alias.
    public static func ownerOf(_ accounts: [Account], _ sender: String, _ tail: String) -> String? {
        let s = senderKey(sender)
        return accounts.first { a in a.answersTo(tail) && a.senderIds.contains { senderKey($0) == s } }?.id
    }

    private static func messages(of account: Account, _ observations: [Observation]) -> [Observation] {
        let senders = Set(account.senderIds.map(senderKey))
        return observations.filter { senders.contains(senderKey($0.sender)) }
    }

    /// Accounts that the balances show were never accounts: every message quoting their
    /// number sits on a line another of the sender's accounts is mostly quoted on. Each
    /// comes back with the account it really is. One the user named is left alone.
    public static func foreignAccounts(_ accounts: [Account], _ observations: [Observation]) -> [String: String] {
        let tops = lineTails(observations)
        let lines = lineAccounts(accounts, observations)
        var out = minorityFolds(accounts, observations)
        for account in accounts {
            if out[account.id] != nil { continue }
            guard let tail = account.last4 else { continue }
            let mine = messages(of: account, observations)
            let quoting = mine.filter { $0.accountNumberTail == tail }
            if let fold = headFoldOf(account, accounts, mine) {
                out[account.id] = fold
                continue
            }
            if !account.name.kIsBlank { continue }
            let owner: String
            if quoting.isEmpty {
                // Nothing quotes its number any more: the message it was opened from says
                // which account that really was.
                if account.needsBalance { continue }
                guard let founding = mine.first(where: {
                    $0.atMillis + 1 == account.openingAtMillis && $0.balanceMinor == account.openingBalanceMinor
                }) else { continue }
                guard let o = founding.accountNumberTail.flatMap({ ownerOf(accounts, founding.sender, $0) })
                    ?? founding.line.flatMap({ lines[$0] }) else { continue }
                owner = o
            } else {
                if quoting.contains(where: { $0.line == nil }) { continue }
                let owners: [String?] = quoting.map { o in
                    o.line.flatMap { tops[$0] }.flatMap { $0 != tail ? $0 : nil }.flatMap { ownerOf(accounts, o.sender, $0) }
                }
                let distinct = owners.kDistinct()
                guard distinct.count == 1, let o = distinct[0] else { continue }
                owner = o
            }
            if owner != account.id { out[account.id] = owner }
        }
        return out
    }

    /// Which group of a masked account number is the account, decided by the bank's
    /// messages rather than by the order the digits happen to be written in. Numbers on one
    /// balance line are one account, and so are two runs sharing a group that never overlap
    /// in time (the account renumbered). An account is known by the group all its numbers
    /// share; where two do, by the one no other account has; failing that, the shorter.
    public static func resolveMaskedTails(_ observations: [Observation]) -> [Observation] {
        var out = observations
        func last4(_ g: String) -> String { g.kTakeLast(4) }
        let masked = observations.indices.filter { i in
            let o = observations[i]
            return !o.tailIsCard && (o.groups?.map(last4).kDistinct().count ?? 0) >= 2
        }
        for (_, idx) in groupBy(masked, { senderKey(observations[$0].sender) }) {
            var keyOf: [Int: String] = [:]
            for i in idx {
                keyOf[i] = observations[i].groups!.map(last4).kDistinct()
                    .kSortedWith { $0.kCompare($1) < 0 }.joined(separator: "|")
            }
            var parent: [String: String] = [:]
            func find(_ x: String) -> String {
                var r = x
                while let p = parent[r], p != r { r = p }
                return r
            }
            func union(_ a: String, _ b: String) {
                let ra = find(a), rb = find(b)
                if ra != rb { parent[ra] = rb }
            }
            for i in idx where parent[keyOf[i]!] == nil { parent[keyOf[i]!] = keyOf[i]! }
            // One balance line is one account - though a number sharing no group with the
            // one the line quotes most is someone else's, and is left to itself.
            for (_, members) in groupBy(idx.filter { observations[$0].line != nil }, { observations[$0].line! }) {
                let keys = members.map { keyOf[$0]! }
                let top = keys.kEachCount { $0 }.kMaxBy { $0.1 }!.0
                let topGroups = top.components(separatedBy: "|")
                for k in keys.kDistinct() where k != top && k.components(separatedBy: "|").contains(where: topGroups.contains) {
                    union(k, top)
                }
            }

            let allKeys = idx.map { keyOf[$0]! }.kDistinct()
            func clusters() -> [(String, [String])] { groupBy(allKeys, find) }
            func common(_ keys: [String]) -> Set<String> {
                let sets = keys.map { Set($0.components(separatedBy: "|")) }
                return sets.dropFirst().reduce(sets[0]) { $0.intersection($1) }
            }
            func span(_ keys: [String]) -> (Int64, Int64) {
                let times = idx.filter { keys.contains(keyOf[$0]!) }.map { observations[$0].atMillis }
                return (times.min()!, times.max()!)
            }
            // Renumbered: two runs sharing a group whose times never overlap.
            var merged = true
            while merged {
                merged = false
                let list = clusters().map(\.1)
                search: for a in list.indices {
                    for b in (a + 1)..<max(a + 1, list.count) {
                        let ka = list[a], kb = list[b]
                        if common(ka).isDisjoint(with: common(kb)) { continue }
                        let sa = span(ka), sb = span(kb)
                        if sa.1 < sb.0 || sb.1 < sa.0 {
                            union(ka[0], kb[0])
                            merged = true
                            break search
                        }
                    }
                }
            }

            let groups = clusters()
            let commons = groups.map { ($0.0, common($0.1)) }
            var rawLength: [String: Int] = [:]
            for i in idx {
                for g in observations[i].groups! { rawLength[last4(g)] = max(rawLength[last4(g)] ?? g.kLength, g.kLength) }
            }
            var identity: [String: String] = [:]
            for (root, shared) in commons {
                let own = shared.filter { g in !commons.contains { $0.0 != root && $0.1.contains(g) } }
                let id: String?
                if shared.isEmpty { id = nil } // joined by their balance, sharing no group
                else if shared.count == 1 { id = shared.first }
                else if own.count == 1 { id = own.first }
                else {
                    let candidates = own.isEmpty ? Array(shared) : Array(own)
                    let shortest = candidates.map { rawLength[$0] ?? 4 }.min()!
                    let at = candidates.filter { (rawLength[$0] ?? 4) == shortest }
                    id = at.count == 1 ? at[0] : nil
                }
                if let id { identity[root] = id }
            }
            for i in idx {
                guard let tail = identity[find(keyOf[i]!)] else { continue }
                out[i].accountTail = tail
            }
        }
        return out
    }

    /// The majority decides. Within one bank, the account most messages name is the main
    /// one, and any other folds into it unless it is plainly a second account in use beside
    /// it: a balance line of its own, over the same months the main account was in use.
    public static func minorityFolds(_ accounts: [Account], _ observations: [Observation]) -> [String: String] {
        let tops = lineTails(observations)
        var out: [String: String] = [:]
        let byBank = groupBy(accounts.filter { $0.last4 != nil && !$0.archived }) { a in
            a.senderIds.map(senderKey).min { $0.kCompare($1) < 0 } ?? senderKey(a.bankName)
        }
        for (_, group) in byBank {
            if group.count < 2 { continue }
            let senders = Set(group.flatMap(\.senderIds).map(senderKey))
            let mine = observations.filter { senders.contains(senderKey($0.sender)) }
            func names(_ o: Observation, _ a: Account) -> Bool { o.accountNumberTail.map(a.answersTo) == true }
            let counts = group.map { a in (a, mine.count(where: { names($0, a) })) }
            guard let main = counts.kMaxBy({ $0.1 }), main.1 > 0 else { continue }
            let mainAccount = main.0
            let mainTimes = mine.filter { names($0, mainAccount) }.map(\.atMillis)
            let mainFrom = mainTimes.min()!, mainUntil = mainTimes.max()!
            let linesWithMain = Set(mine.filter { $0.line != nil && names($0, mainAccount) }.map { $0.line! })
            for (account, q) in counts {
                if account.id == mainAccount.id || q == 0 || q > main.1 { continue }
                // Its own balance: lines it tops that the main account is never quoted on,
                // with messages from while the main account was in use too.
                let own = mine.filter { o in
                    guard let line = o.line, !linesWithMain.contains(line) else { return false }
                    return names(o, account) && tops[line].map(account.answersTo) == true
                }
                let alongside = own.contains { $0.atMillis >= mainFrom && $0.atMillis <= mainUntil }
                if !alongside { out[account.id] = mainAccount.id }
            }
        }
        return out
    }

    /// The head folds of `foreignAccounts` alone. They need only one message showing the
    /// account's digits where a masked number starts, so every scan runs them.
    public static func headFolds(_ accounts: [Account], _ observations: [Observation]) -> [String: String] {
        var out: [String: String] = [:]
        for account in accounts {
            if let fold = headFoldOf(account, accounts, messages(of: account, observations)) { out[account.id] = fold }
        }
        return out
    }

    /// Its digits are where a masked number starts, not where it ends: "0210" from
    /// "00210 ###### 001". The account is whichever the number's end names. Nothing may
    /// quote it as an end of its own.
    private static func headFoldOf(_ account: Account, _ accounts: [Account], _ mine: [Observation]) -> String? {
        guard let tail = account.last4 else { return nil }
        if mine.contains(where: { $0.accountNumberTail == tail }) { return nil }
        for o in mine {
            guard let end = o.accountNumberTail, end != tail, o.namesGroup(tail),
                  let owner = ownerOf(accounts, o.sender, end), owner != account.id else { continue }
            return owner
        }
        return nil
    }

    /// Accounts known by digits no message ends with, though one of their aliases is (a
    /// merge kept the wrong number on top). Each comes back with the digits its bank does
    /// quote; the old digits become an alias, so nothing routes differently.
    public static func renumbered(_ accounts: [Account], _ observations: [Observation], full: Bool = true) -> [String: String] {
        var out: [String: String] = [:]
        for account in accounts {
            guard let tail = account.last4 else { continue }
            let mine = messages(of: account, observations)
            let quotedList = mine.compactMap(\.accountNumberTail).kEachCount { $0 }
            let quoted = Dictionary(uniqueKeysWithValues: quotedList)
            if (quoted[tail] ?? 0) > 0 { continue }
            // An alias quoted while its own number is not says something only of every
            // message. Aliases are a set: equal counts go by digits, for a fixed answer.
            let alias = !full ? nil : account.aliases.kSortedWith { $0.kCompare($1) < 0 }
                .filter { (quoted[$0] ?? 0) > 0 }.kMaxBy { quoted[$0]! }
            // Or the only account of its bank was made from where a masked number starts:
            // it takes the number's end, where no other account has it.
            let end = mine.filter { $0.namesGroup(tail) }.compactMap(\.accountNumberTail)
                .kEachCount { $0 }.kSortedBy { -$0.1 }.map(\.0)
                .first { end in !accounts.contains { $0.id != account.id && $0.answersTo(end) } }
            guard let renamed = alias ?? end else { continue }
            out[account.id] = renamed
        }
        return out
    }

    /// The accounts these messages describe that `existing` does not cover yet, so an
    /// account can appear the day its bank first texts. A known sender only earns another
    /// account when the bank quoted its number at least twice.
    public static func proposeMissing(_ existing: [Account], _ observations: [Observation]) -> [Account] {
        if observations.isEmpty { return [] }
        if existing.isEmpty { return propose(observations) }

        // A message on a balance line that already belongs to an account describes it,
        // whatever digits it quotes.
        let placedLines = Set(lineAccounts(existing, observations).keys)
        let unplaced = observations.filter {
            $0.accountId == nil && ($0.line == nil || !placedLines.contains($0.line!)) &&
                routeTo(existing, $0.sender, $0.accountTail, tailIsCard: $0.tailIsCard) == nil
        }
        if unplaced.isEmpty { return [] }

        let knownSenders = Set(existing.flatMap(\.senderIds).map(senderKey))
        let existingIds = Set(existing.map(\.id))
        struct Quote: Hashable { let sender: String; let tail: String }
        var quoted: [Quote: Int] = [:]
        for o in observations {
            if let t = o.accountNumberTail { quoted[Quote(sender: senderKey(o.sender), tail: t), default: 0] += 1 }
        }
        return propose(unplaced, colorOffset: existing.count).filter { candidate in
            let known = candidate.senderIds.filter { knownSenders.contains(senderKey($0)) }
            guard !existingIds.contains(candidate.id) else { return false }
            if known.isEmpty { return true }
            guard let last4 = candidate.last4 else { return false }
            return known.contains { (quoted[Quote(sender: senderKey($0), tail: last4)] ?? 0) >= 2 }
        }
    }

    /// Whether this sender's messages describe an account at all: a recognisable bank name
    /// or the bank-like habit of quoting a balance.
    private static func holdsAnAccount(_ sender: String, _ group: [Observation]) -> Bool {
        Banks.looksLikeBank(sender) || group.contains { $0.balanceMinor != nil }
    }

    /// Android's account id: `Integer.toHexString((sender.lowercase() + "|" + tail).hashCode())`,
    /// with a missing tail written "null" as Kotlin writes it.
    static func accountId(_ sender: String, _ tail: String?) -> String {
        let hash = (sender.lowercased() + "|" + (tail ?? "null")).kHashCode
        return Account.ID_PREFIX + String(UInt32(bitPattern: hash), radix: 16)
    }

    private static func accountFor(_ sender: String, _ tail: String?, _ group: [Observation], indexHint: Int) -> Account {
        let currency = group.kEachCount(\.currency).kMaxBy { $0.1 }?.0 ?? "OMR"
        let quoted = group.filter { $0.balanceMinor != nil && $0.currency == currency }.kMaxBy(\.atMillis)

        // A quoted balance already includes its own message's amount, so the opening
        // moment starts just after it and only later messages move the number.
        let openingBalance = quoted?.balanceMinor ?? 0
        let openingAt = quoted.map { $0.atMillis + 1 } ?? group.map(\.atMillis).min() ?? Prefs.nowMillis()

        return Account(
            id: accountId(sender, tail),
            // No nickname: the account names itself from the bank and its digits.
            name: "",
            bankName: Banks.displayName(sender),
            last4: tail,
            currency: currency,
            openingBalanceMinor: openingBalance,
            openingAtMillis: openingAt,
            senderIds: [sender],
            color: Categories.PALETTE[indexHint % Categories.PALETTE.count],
            needsBalance: quoted == nil
        )
    }

    /// Whether this sender is one of the user's banks at all. A telecom or a shop can text
    /// about money but never moves money in an account.
    public static func isKnownSender(_ accounts: [Account], _ sender: String) -> Bool {
        let s = senderKey(sender)
        if s.isEmpty { return false }
        return accounts.contains { account in
            account.senderIds.contains { senderKey($0) == s } ||
                { let b = account.bankName.kTrim.lowercased(); return !b.isEmpty && b == s }()
        }
    }

    /// Which account a message belongs to, strongest signal first: the tail the bank quoted,
    /// then the sender's only account, then the sender's one untailed account. A sender
    /// with several tailed accounts and no untailed one stays unrouted.
    public static func routeTo(_ accounts: [Account], _ sender: String, _ tail: String?, tailIsCard: Bool = false) -> String? {
        if accounts.isEmpty { return nil }
        let s = senderKey(sender)
        func ownsSender(_ a: Account) -> Bool { a.senderIds.contains { senderKey($0) == s } }

        if let tail {
            if let a = accounts.first(where: { $0.answersTo(tail) && ownsSender($0) }) { return a.id }
            if let a = accounts.first(where: { $0.answersTo(tail) }) { return a.id }
        }
        let bySender = accounts.filter(ownsSender)
        // The bank named a number none of ours carries: only an account whose number we
        // never learned may take it. A card's digits carry no such claim.
        if tail != nil, !tailIsCard, bySender.contains(where: { $0.last4 != nil }) {
            let untailed = bySender.filter { $0.last4 == nil }
            return untailed.count == 1 ? untailed[0].id : nil
        }
        if bySender.count == 1 { return bySender[0].id }
        let untailed = bySender.filter { $0.last4 == nil }
        return untailed.count == 1 ? untailed[0].id : nil
    }

    /// Live balance of `account`: what it opened with, plus everything that touched it from
    /// that moment on. Records before the opening moment are already in the opening figure.
    public static func balanceOf(_ account: Account, _ txns: [Txn]) -> Int64 {
        var balance = account.openingBalanceMinor
        for t in txns where t.atMillis >= account.openingAtMillis && t.currency == account.currency {
            balance += t.signedFor(account.id)
        }
        return balance
    }
}

extension Account {
    /// The kind to show and to start the editor on. An account never given a kind is
    /// Current, which a wallet's is not: on the iPhone a Thawani Pay account read "Current"
    /// (owner, 2026-12-17). A wallet's bank or sender left at Current shows as a wallet;
    /// a kind the user chose shows as it is. iOS only.
    public var shownKind: AccountKind {
        guard kind == .CURRENT else { return kind }
        return Banks.isWallet(bankName) || senderIds.contains(where: Banks.isWallet) ? .WALLET : kind
    }
}
