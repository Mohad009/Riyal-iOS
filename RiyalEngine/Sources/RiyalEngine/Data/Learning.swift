import Foundation

/*
 * How Riyal learns to read a bank instead of being told how (Learning.kt).
 *
 *  1. `Skeleton` reduces a message to its template.
 *  2. `BalanceChain` proves which way money went without reading a single word.
 *  3. `TemplateInference` spreads what was proven to every message of the template.
 *  4. What the settled templates say about words is learned (`WordLearner`).
 *  5. What is still uncertain is asked, by `Tutor`, a few templates at a time.
 */

/// What a kind of message means.
public enum MessageKind: String, Hashable, Sendable, CaseIterable {
    case OUT, IN, TRANSFER, NONE

    public var direction: Direction? {
        switch self {
        case .OUT: .EXPENSE
        case .IN: .INCOME
        default: nil
        }
    }

    public static func of(_ direction: Direction) -> MessageKind { direction == .INCOME ? .IN : .OUT }
}

/// A template's meaning as the user taught it. Stored, and the strongest evidence there is.
/// `accountId` is where its money moved, when the user said.
public struct TemplateLabel: Hashable, Sendable {
    public var kind: MessageKind
    public var atMillis: Int64
    public var accountId: String?

    public init(_ kind: MessageKind, _ atMillis: Int64, accountId: String? = nil) {
        self.kind = kind; self.atMillis = atMillis; self.accountId = accountId
    }
}

/// What one scan learned about one template: what the setup questions are built from.
public struct TemplateStat: Hashable, Sendable {
    public var key: String
    public var sender: String
    public var count: Int
    public var sampleId: String
    public var sampleBody: String
    public var sampleAt: Int64
    /// The reading, or nil when nothing in the inbox suggests one.
    public var guess: MessageKind?
    public var confidence: Float
    /// Messages of this template whose direction the balances proved, each way.
    public var provenOut: Int = 0
    public var provenIn: Int = 0

    public init(key: String, sender: String, count: Int, sampleId: String, sampleBody: String, sampleAt: Int64,
                guess: MessageKind?, confidence: Float, provenOut: Int = 0, provenIn: Int = 0) {
        self.key = key; self.sender = sender; self.count = count; self.sampleId = sampleId
        self.sampleBody = sampleBody; self.sampleAt = sampleAt; self.guess = guess; self.confidence = confidence
        self.provenOut = provenOut; self.provenIn = provenIn
    }
}

public enum Skeleton {

    /// Bumped whenever what a template looks like changes (labels are keyed by it).
    /// 3: the shop after "at" is a name whatever its case.
    public static let VERSION = 3

    /// The shape before this one, whose labels `carryOver` moves to this one.
    public static let LEGACY_VERSION = 2

    private static let amountWithCurrency = JRegex(
        "(?i)(?:(?:\(SmsParser.CUR))\\s*\\d[\\d,]*(?:\\.\\d+)?|\\d[\\d,]*(?:\\.\\d+)?\\s*(?:\(SmsParser.CUR))(?![\\p{L}\\d]))"
    )

    /// Anything with a digit in it: amounts, account numbers, dates, times, references.
    private static let withDigit = JRegex("[\\p{L}\\d*•.\\-/:]*\\d[\\p{L}\\d*•.\\-/:]*")

    /// Runs of Latin-script words: in an Arabic message, these are names.
    private static let latinRun = JRegex("[A-Za-z][A-Za-z&'.\\-]*(?:\\s+[A-Za-z][A-Za-z&'.\\-]*)*")

    /// Runs of capitalised words: in a mixed-case English message, these are names.
    private static let capsRun = JRegex("\\b[A-Z][A-Z&'.\\-]+(?:\\s+[A-Z][A-Z&'.\\-]*)*\\b")

    /// Capitalised words that are part of how a bank writes rather than who was paid.
    private static let KEEP: Set<String> = ["ATM", "POS", "CDM", "ACH", "MBI", "OTP", "SMS", "IBAN", "SWIFT", "VAT", "PIN"]

    /// Where a message names the shop: "at" and the words after it, up to where the
    /// sentence carries on.
    private static let shopAfterAt = JRegex(
        "(?i)\\bat\\s+((?:(?!(?:on|dated|date|ref|reference|txn|trx|transaction|no|number|a/c|acc|account|" +
            "avl|available|bal|balance|ur|your|card|ending|has|was|is|from|using)\\b)[^\\s.,;¤#@]+\\s*)+)"
    )

    private static let separators = JRegex("[^\\p{L}¤#@]+")

    private static let space = JRegex("\\s+")

    /// Hashes a bank writes over what it hides, dropped before anything else.
    private static let hashMask = JRegex("#{2,}")

    /// The card network's own field, pasted in whole: name\city\country\terminal.
    private static let cardField = JRegex(#"[A-Za-z0-9&'.\- ]*[A-Za-z][A-Za-z0-9&'.\- ]*(?:\\+[A-Za-z0-9&'.\- ]*)+"#)

    /// A run of name-like words with the template's own words left in place, word by word.
    private static func maskNames(_ run: String) -> String {
        " " + space.split(run).map { KEEP.contains($0) ? $0 : "@" }.joined(separator: " ") + " "
    }

    private static func isArabicLetter(_ c: UInt16) -> Bool {
        (c >= 0x0600 && c <= 0x06FF) || (c >= 0x0750 && c <= 0x077F)
    }

    /// The template `body` was written from, prefixed by who sent it. Deterministic from
    /// the message alone, so a label taught once keeps applying.
    public static func of(_ sender: String, _ body: String) -> String { build(sender, body, shops: true) }

    /// The fingerprint as `LEGACY_VERSION` made it. Only for carrying labels over.
    public static func legacyOf(_ sender: String, _ body: String) -> String { build(sender, body, shops: false) }

    /// Labels taught under `LEGACY_VERSION`, moved to this fingerprint through the messages
    /// they apply to. Where several shops' labels disagree, the one taught last wins.
    public static func carryOver<S: Sequence>(_ labels: [String: TemplateLabel], _ messages: S) -> [String: TemplateLabel]
    where S.Element == (String, String) {
        if labels.isEmpty { return [:] }
        var out: [String: TemplateLabel] = [:]
        for (sender, body) in messages {
            if body.kIsBlank { continue }
            guard let label = labels[legacyOf(sender, body)] else { continue }
            let key = of(sender, body)
            if let held = out[key], label.atMillis <= held.atMillis { continue }
            out[key] = label
        }
        return out
    }

    private static func build(_ sender: String, _ body: String, shops: Bool) -> String {
        var s = hashMask.replace(Numerals.latin(body), "")
        s = amountWithCurrency.replace(s, " ¤ ")
        s = cardField.replace(s, " @ ")
        s = withDigit.replace(s, " # ")
        let arabic = s.kAny(isArabicLetter)
        // Counted before the shop is masked.
        let letters = s.utf16.filter(KotlinText.isLetter).count
        let upper = s.utf16.filter(KotlinText.isUpperCase).count
        if shops && !arabic {
            s = shopAfterAt.replace(s) { m in m.value.kTake(2) + maskNames(m.groupValues[1].kTrim) }
        }
        if arabic {
            s = latinRun.replace(s) { m in maskNames(m.value) }
        } else if letters > 0 && Float(upper) / Float(letters) < 0.6 {
            s = capsRun.replace(s) { m in maskNames(m.value) }
        }
        // A message written entirely in capitals keeps its words.
        let tokens = separators.split(s.lowercased()).filter { !$0.isEmpty }
        var collapsed: [String] = []
        collapsed.reserveCapacity(tokens.count)
        for t in tokens {
            if t.kLength == 1 && "¤#@".kContains(t) && collapsed.last == t { continue }
            collapsed.append(t)
        }
        return sender.kTrim.lowercased() + "|" + collapsed.joined(separator: " ")
    }
}

/// What an account's balance proves, by arithmetic alone. Each message is joined to the
/// latest earlier message from the same bank whose balance it continues, exactly; the
/// joins make lines, and a line is one account.
public enum BalanceChain {

    public struct Point: Hashable, Sendable {
        public var id: String
        /// Who sent it. One bank's balance never continues another's.
        public var sender: String
        /// The account digits the message quoted, if any.
        public var tail: String?
        public var atMillis: Int64
        public var amountMinor: Int64
        public var currency: String
        public var balanceMinor: Int64
        public var balanceCurrency: String

        public init(_ id: String, _ sender: String, _ tail: String?, _ atMillis: Int64, _ amountMinor: Int64,
                    _ currency: String, _ balanceMinor: Int64, _ balanceCurrency: String) {
            self.id = id; self.sender = sender; self.tail = tail; self.atMillis = atMillis
            self.amountMinor = amountMinor; self.currency = currency
            self.balanceMinor = balanceMinor; self.balanceCurrency = balanceCurrency
        }
    }

    public struct Chains: Sendable {
        /// Which way each joined message moved money.
        public var directions: [String: Direction]
        /// Message id to its line. Messages on one line are one account.
        public var lineOf: [String: Int]
    }

    /// How many earlier messages a message is tried against, newest first.
    private static let LOOKBACK = 12

    public static func directions(_ points: [Point]) -> [String: Direction] { chain(points).directions }

    public static func chain(_ points: [Point]) -> Chains {
        var directions: [String: Direction] = [:]
        var index: [String: Int] = [:]
        for (i, p) in points.enumerated() { index[p.id] = i } // associate: the last wins
        var parent = Array(points.indices)
        func root(_ i: Int) -> Int {
            var r = i
            while parent[r] != r {
                parent[r] = parent[parent[r]]
                r = parent[r]
            }
            return r
        }

        struct Group: Hashable { let sender: String; let currency: String }
        for (_, list) in groupBy(points, { Group(sender: $0.sender.kTrim.lowercased(), currency: $0.balanceCurrency) }) {
            let ordered = list.kSortedWith { a, b in
                a.atMillis != b.atMillis ? a.atMillis < b.atMillis : a.id.kCompare(b.id) < 0
            }
            // A balance is continued once: two messages cannot both be the next one.
            var continued = Set<Int>()
            for i in ordered.indices {
                let now = ordered[i]
                // Bought abroad: the balance moved by the converted figure.
                if now.currency != now.balanceCurrency || now.amountMinor <= 0 { continue }
                var j = i - 1
                while j >= 0 && j >= i - LOOKBACK {
                    let before = ordered[j]
                    let moved = now.balanceMinor - before.balanceMinor
                    let direction: Direction? = moved == -now.amountMinor ? .EXPENSE : moved == now.amountMinor ? .INCOME : nil
                    if let direction, !continued.contains(j), !transferBetween(before, now) {
                        directions[now.id] = direction
                        continued.insert(j)
                        let a = root(index[before.id]!)
                        let b = root(index[now.id]!)
                        if a != b { parent[b] = a }
                        break
                    }
                    j -= 1
                }
            }
        }
        var lineOf: [String: Int] = [:]
        for p in points { lineOf[p.id] = root(index[p.id]!) }
        return Chains(directions: directions, lineOf: lineOf)
    }

    /// Two of the user's accounts, one paying the other: both quote the same amount and
    /// name different accounts, which an account's own consecutive messages almost never do.
    private static func transferBetween(_ before: Point, _ now: Point) -> Bool {
        before.tail != nil && now.tail != nil && before.tail != now.tail && before.amountMinor == now.amountMinor
    }
}

/// What the messages of one template add up to. Proven directions outweigh read ones.
public enum TemplateInference {

    public struct Observation: Hashable, Sendable {
        public var key: String
        public var sender: String
        public var messageId: String
        public var atMillis: Int64
        public var body: String
        /// What the words suggested, when they suggested anything.
        public var read: Direction?
        /// What the balances proved, when they could.
        public var proven: Direction?
        /// The message named both of the user's own accounts.
        public var selfTransfer: Bool
        /// The reader found nothing worth recording.
        public var skipped: Bool
        public var hasAmount: Bool

        public init(key: String, sender: String, messageId: String, atMillis: Int64, body: String,
                    read: Direction?, proven: Direction?, selfTransfer: Bool, skipped: Bool, hasAmount: Bool) {
            self.key = key; self.sender = sender; self.messageId = messageId; self.atMillis = atMillis
            self.body = body; self.read = read; self.proven = proven; self.selfTransfer = selfTransfer
            self.skipped = skipped; self.hasAmount = hasAmount
        }
    }

    /// How many agreeing proofs, and none against, make a template proven.
    public static let PROVEN_AT = 2

    /// `learned` reads a template from its words, for the ones nothing else settles.
    public static func infer(_ observations: [Observation],
                             _ learned: ((String) -> WordLearner.Guess?)? = nil) -> [String: TemplateStat] {
        var out: [String: TemplateStat] = [:]
        for (key, group) in groupBy(observations, \.key) { out[key] = statOf(key, group, learned) }
        return out
    }

    /// How sure a template read from learned words is: under words of its own, over nothing.
    private static let LEARNED_FLOOR: Float = 0.45
    private static let LEARNED_SPAN: Float = 0.3

    private static func statOf(_ key: String, _ group: [Observation],
                               _ learned: ((String) -> WordLearner.Guess?)?) -> TemplateStat {
        let provenOut = group.count { $0.proven == .EXPENSE }
        let provenIn = group.count { $0.proven == .INCOME }
        let readOut = group.count { $0.read == .EXPENSE }
        let readIn = group.count { $0.read == .INCOME }
        let transfers = group.count { $0.selfTransfer }
        let skipped = group.count { $0.skipped }

        let guess: MessageKind?
        let confidence: Float
        if transfers * 2 > group.count {
            (guess, confidence) = (.TRANSFER, 0.8)
        } else if provenOut + provenIn > 0 {
            let out = provenOut >= provenIn
            let agree = Float(max(provenOut, provenIn))
            let against = Float(min(provenOut, provenIn))
            var c = (agree + 1) / (agree + against + 2)
            // The words agreeing with the arithmetic is worth a little more trust.
            let readAgrees = out ? readOut > readIn : readIn > readOut
            if readAgrees { c += 0.1 }
            (guess, confidence) = (out ? .OUT : .IN, min(c, 0.99))
        } else if readOut + readIn > 0 {
            let out = readOut >= readIn
            let share = Float(max(readOut, readIn)) / Float(readOut + readIn)
            (guess, confidence) = (out ? .OUT : .IN, 0.5 + 0.35 * share)
        } else if skipped == group.count {
            (guess, confidence) = (.NONE, 0.6)
        } else if group.contains(where: \.hasAmount) {
            if let g = learned?(key) {
                (guess, confidence) = (MessageKind.of(g.direction), LEARNED_FLOOR + LEARNED_SPAN * (g.probability - 0.5) * 2)
            } else {
                (guess, confidence) = (.OUT, 0.3)
            }
        } else {
            (guess, confidence) = (nil, 0)
        }
        let sample = group.filter(\.hasAmount).kMaxBy(\.atMillis) ?? group.kMaxBy(\.atMillis)!
        return TemplateStat(key: key, sender: group[0].sender, count: group.count, sampleId: sample.messageId,
                            sampleBody: sample.body, sampleAt: sample.atMillis, guess: guess, confidence: confidence,
                            provenOut: provenOut, provenIn: provenIn)
    }

    /// Whether the balances settled this template on their own: at least `PROVEN_AT`
    /// proofs one way and none the other.
    public static func isProven(_ stat: TemplateStat) -> Bool {
        (stat.provenOut >= PROVEN_AT && stat.provenIn == 0) || (stat.provenIn >= PROVEN_AT && stat.provenOut == 0)
    }

    /// A template as a short scan saw it, `fresh`, over what earlier scans knew, `old`:
    /// the proofs each way are the most either scan found.
    public static func merge(_ old: TemplateStat, _ fresh: TemplateStat) -> TemplateStat {
        let out = max(old.provenOut, fresh.provenOut)
        let inn = max(old.provenIn, fresh.provenIn)
        var merged = fresh
        merged.count = max(old.count, fresh.count)
        merged.provenOut = out
        merged.provenIn = inn
        // The fresh reading stands when it had every proof itself, or is about transfers.
        if fresh.guess == .TRANSFER || (out == fresh.provenOut && inn == fresh.provenIn) { return merged }
        let agree = Float(max(out, inn))
        let against = Float(min(out, inn))
        merged.guess = out >= inn ? .OUT : .IN
        merged.confidence = min((agree + 1) / (agree + against + 2), 0.99)
        return merged
    }
}

/// The setup's questions: which template to ask about next, and when to stop. Keeps a
/// beta estimate of how often the app's reading is right and asks where the most expected
/// error is, until it falls under `TARGET`.
public final class Tutor {

    public struct Candidate: Hashable, Sendable {
        public var key: String
        public var sender: String
        public var volume: Int
        public var confidence: Float

        public init(_ key: String, _ sender: String, _ volume: Int, _ confidence: Float) {
            self.key = key; self.sender = sender; self.volume = volume; self.confidence = confidence
        }
    }

    private var confidence: [String: Float]
    private let all: [Candidate]
    private let total: Float
    private var answered: [String] = []
    private var answeredSet: Set<String> = []

    public private(set) var right: Int
    public private(set) var wrong: Int
    private var startError: Float = 0

    public init(_ candidates: [Candidate], right: Int = 0, wrong: Int = 0) {
        var conf: [String: Float] = [:]
        for c in candidates { conf[c.key] = c.confidence }
        confidence = conf
        all = candidates.filter { $0.volume > 0 }.kSortedBy { -$0.volume }
        total = Float(all.reduce(0) { $0 + $1.volume })
        self.right = right
        self.wrong = wrong
        startError = expectedError()
    }

    public static let PRIOR_RIGHT: Float = 3
    public static let PRIOR_WRONG: Float = 1
    public static let TARGET: Float = 0.05
    public static let MIN_QUESTIONS = 3
    public static let MAX_QUESTIONS = 30
    public static let SIBLING_DOUBT: Float = 0.7

    public var accuracy: Float {
        (Tutor.PRIOR_RIGHT + Float(right)) / (Tutor.PRIOR_RIGHT + Tutor.PRIOR_WRONG + Float(right) + Float(wrong))
    }

    private func risk(_ c: Candidate) -> Float { Float(c.volume) * (1 - accuracy * (confidence[c.key] ?? 0)) }

    private var remaining: [Candidate] { all.filter { !answeredSet.contains($0.key) } }

    public func expectedError() -> Float {
        if total <= 0 { return 0 }
        return Float(remaining.reduce(0.0) { $0 + Double(risk($1)) }) / total
    }

    public var asked: Int { answered.count }

    public var done: Bool {
        remaining.isEmpty || answered.count >= Tutor.MAX_QUESTIONS ||
            (answered.count >= Tutor.MIN_QUESTIONS && expectedError() <= Tutor.TARGET)
    }

    /// The template to ask about now, or nil when the questions are over.
    public func next() -> Candidate? { done ? nil : remaining.kMaxBy { risk($0) } }

    public func answer(_ key: String, wasRight: Bool) {
        if !answeredSet.insert(key).inserted { return }
        answered.append(key)
        if wasRight {
            right += 1
        } else {
            wrong += 1
            // One wrong reading from a bank makes its other readings worth less.
            let sender = all.first { $0.key == key }?.sender
            for c in all where c.sender == sender && !answeredSet.contains(c.key) {
                confidence[c.key] = (confidence[c.key] ?? 0) * Tutor.SIBLING_DOUBT
            }
        }
    }

    /// How far through: the share of the starting expected error that is gone.
    public var progress: Float {
        if done || startError <= 0 { return 1 }
        return min(max(1 - expectedError() / startError, 0), 0.99)
    }

    /// Questions still to come if every answer from here confirms the app.
    public func questionsLeft() -> Int {
        if done { return 0 }
        let copy = Tutor(all.map { var c = $0; c.confidence = confidence[$0.key] ?? 0; return c }, right: right, wrong: wrong)
        for key in answered {
            copy.answered.append(key)
            copy.answeredSet.insert(key)
        }
        var n = 0
        while let c = copy.next() {
            copy.answer(c.key, wasRight: true)
            n += 1
        }
        return n
    }
}
