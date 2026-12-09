import Foundation

/// Which way money went, learned from this phone's own messages rather than a word list.
///
/// The words of the settled kinds (proven by balances, or taught) are counted each way,
/// and a kind nothing settles is read from its words: naive Bayes over the words of its
/// template and the pairs side by side. It decides only when nine-in-ten sure with one
/// firm word. Nothing is stored: rebuilt every scan.
public final class WordLearner: @unchecked Sendable {

    private let outWeight: [String: Float]
    private let inWeight: [String: Float]
    private let outTotal: Float
    private let inTotal: Float

    private init(_ outWeight: [String: Float], _ inWeight: [String: Float], _ outTotal: Float, _ inTotal: Float) {
        self.outWeight = outWeight; self.inWeight = inWeight; self.outTotal = outTotal; self.inTotal = inTotal
    }

    /// A reading from words: which way, how sure, and the word that weighed most.
    public struct Guess: Hashable, Sendable {
        public var direction: Direction
        public var probability: Float
        public var word: String
    }

    /// How many words it learned something about.
    public var size: Int { Set(outWeight.keys).union(inWeight.keys).count }

    /// The reading of the kind of message `key` is, or nil when the words do not settle it.
    public func guess(_ key: String) -> Guess? {
        // With only one way ever seen, every word seems to point that way.
        if outTotal < WordLearner.MIN_SIDE || inTotal < WordLearner.MIN_SIDE { return nil }
        let smooth = WordLearner.SMOOTH
        var score = 0.0
        var strongest: String?
        var strongestWeight = 0.0
        for w in WordLearner.wordList(key) {
            let o = outWeight[w] ?? 0
            let i = inWeight[w] ?? 0
            if o + i < WordLearner.MIN_SUPPORT { continue }
            let weight = log(Double((o + smooth) / (outTotal + 2 * smooth))) -
                log(Double((i + smooth) / (inTotal + 2 * smooth)))
            score += weight
            if abs(weight) > abs(strongestWeight) {
                strongest = w
                strongestWeight = weight
            }
        }
        guard let word = strongest else { return nil }
        let out = score > 0
        // The firmest word must point the way the whole does, firmly, on its own.
        if (strongestWeight > 0) != out || abs(strongestWeight) < log(WordLearner.FIRM) { return nil }
        let p = 1.0 / (1.0 + exp(-abs(score)))
        if p < WordLearner.SURE { return nil }
        return Guess(direction: out ? .EXPENSE : .INCOME, probability: Float(p), word: word)
    }

    /// Each side needs this much evidence before either is believed.
    public static let MIN_SIDE: Float = 2
    /// A word seen fewer times than this says nothing yet.
    public static let MIN_SUPPORT: Float = 2
    /// The odds one word on its own must give: three to one.
    public static let FIRM = 3.0
    /// How sure the whole reading must be to decide.
    public static let SURE = 0.9
    /// What one answer by the user weighs, against one proof by a balance.
    public static let ANSWER_WEIGHT: Float = 3
    /// The most a kind's proofs weigh, however many it has: one kind is one wording.
    public static let MOST_PROOFS: Float = 3

    private static let SMOOTH: Float = 0.5

    private static let masks: Set<String> = ["¤", "#", "@"]

    /// The words of a template key: its own words (not the sender's name or what was
    /// masked), and each pair of them side by side.
    public static func wordsOf(_ key: String) -> Set<String> { Set(wordList(key)) }

    /// `wordsOf` in the order the key gives them. Kotlin iterates a HashSet here; a
    /// fixed order keeps the reading the same from run to run.
    static func wordList(_ key: String) -> [String] {
        let tokens = key.kSubstringAfter("|").components(separatedBy: " ").filter { !$0.isEmpty }
        var out: [String] = []
        var seen = Set<String>()
        func add(_ w: String) { if seen.insert(w).inserted { out.append(w) } }
        var previous: String?
        for t in tokens {
            let word: String? = !masks.contains(t) && t.kLength >= 2 && t.kAny(KotlinText.isLetter) ? t : nil
            if let word {
                add(word)
                if let previous { add(previous + " " + word) }
            }
            previous = word
        }
        return out
    }

    /// Learns from the kinds of message already settled: `templates` whose balances proved
    /// them one way only, and the kinds the user taught (`labels`), which win over a proof.
    public static func train<C: Collection>(_ templates: C, _ labels: [String: TemplateLabel]) -> WordLearner
    where C.Element == TemplateStat {
        var outWeight: [String: Float] = [:]
        var inWeight: [String: Float] = [:]
        var outTotal: Float = 0
        var inTotal: Float = 0
        func learn(_ key: String, _ out: Bool, _ weight: Float) {
            for w in wordList(key) {
                if out { outWeight[w, default: 0] += weight } else { inWeight[w, default: 0] += weight }
            }
            if out { outTotal += weight } else { inTotal += weight }
        }
        for (key, label) in labels {
            switch label.kind {
            case .OUT: learn(key, true, ANSWER_WEIGHT)
            case .IN: learn(key, false, ANSWER_WEIGHT)
            default: break
            }
        }
        for t in templates where labels[t.key] == nil {
            if t.provenOut > 0 && t.provenIn == 0 {
                learn(t.key, true, min(Float(t.provenOut), MOST_PROOFS))
            } else if t.provenIn > 0 && t.provenOut == 0 {
                learn(t.key, false, min(Float(t.provenIn), MOST_PROOFS))
            }
        }
        return WordLearner(outWeight, inWeight, outTotal, inTotal)
    }

    /// Knows nothing, and so never decides.
    public static let EMPTY = WordLearner([:], [:], 0, 0)
}
