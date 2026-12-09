/// The setup's questions, from Android's `MainViewModel` (its setup half): one real message
/// at a time, with what the app made of it, until the `Tutor` says the readings are good
/// enough. Answers can be stepped back to and changed; the tutor is then rebuilt by
/// replaying the answers as they now stand, which gives exactly the state they would have
/// produced.
///
/// Pure state: the app applies each answer to the store (`Effect`) and shows `question`.
public final class SetupFlow {

    /// One question: a real message, and what the app made of it.
    public struct Question: Hashable, Sendable {
        public let key: String
        public let sender: String
        public let body: String
        public let atMillis: Int64
        public let guess: MessageKind
        /// The record the message became, when it became one.
        public let txn: Txn?
        public let amountMinor: Int64?
        public let currency: String?
        /// Other messages of the same kind, which the answer decides as well.
        public let similar: Int
    }

    /// One answered question, kept so the user can step back to it and change it.
    public struct Answer: Hashable, Sendable {
        public let question: Question
        public let kind: MessageKind
        /// The category the record was filed under, for money in or out.
        public let categoryId: String?
        /// "Yes", as asked.
        public let confirmed: Bool
    }

    /// What an answer does to the store.
    public struct Effect: Hashable, Sendable {
        /// Every message of this kind is read as `kind` from now on.
        public let key: String
        public let kind: MessageKind
        public let sender: String
        public let similar: Int
        /// The record to file, and the category to file it under, when the answer settled
        /// one that is not simply the default for its direction.
        public let fileTxn: Txn?
        public let fileCategory: String?
        /// The shop to remember that category for, when it has a name.
        public let merchant: String?
    }

    private let candidates: [Tutor.Candidate]
    private let startRight: Int
    private let startWrong: Int
    private let templates: [String: TemplateStat]
    private let txns: [Txn]
    private let reviews: [ReviewItem]

    private var tutor: Tutor
    private var answers: [Answer] = []
    /// Which answer is on screen; `answers.count` when it is a question not yet asked.
    private var cursor = 0

    /// The question on screen; nil once the questions are over.
    public private(set) var question: Question?
    /// What was answered for the question on screen, when the user stepped back to it.
    public private(set) var previous: Answer?
    /// The questions ran out (or the tutor is satisfied).
    public private(set) var finished = false

    /// - Parameters:
    ///   - templates: the kinds of message the scans found (`Store.templates`).
    ///   - labels: what was already taught; those kinds are not asked again.
    ///   - right/wrong: earlier answers' tally (`Prefs.teachRight`/`teachWrong`).
    public init(templates: [TemplateStat], labels: [String: TemplateLabel], txns: [Txn], reviews: [ReviewItem],
                right: Int, wrong: Int) {
        candidates = templates
            .filter { labels[$0.key] == nil && $0.guess != nil && $0.count > 0 }
            .map {
                // A bank's codes and offers are often its most frequent message, but a
                // misreading there costs no money; the questions start with what does.
                let weight = $0.guess == .NONE ? max($0.count / 4, 1) : $0.count
                return Tutor.Candidate($0.key, $0.sender, weight, $0.confidence)
            }
        startRight = right
        startWrong = wrong
        self.templates = Dictionary(templates.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        self.txns = txns
        self.reviews = reviews
        tutor = Tutor(candidates, right: right, wrong: wrong)
        show()
    }

    /// How far through, 0 to 1.
    public var progress: Float { tutor.progress }
    /// Questions already answered before the one on screen.
    public var asked: Int { cursor }
    public var canStepBack: Bool { cursor > 0 }
    /// Questions still to come, if every answer from here confirms the app.
    public var questionsLeft: Int {
        finished ? 0 : tutor.questionsLeft() + (answers.count - cursor)
    }
    /// How many kinds were taught.
    public var taught: Int { answers.count }
    /// The running tally, for `Prefs.teachRight`/`teachWrong`.
    public var right: Int { tutor.right }
    public var wrong: Int { tutor.wrong }

    /// Back to the question before the one on screen, with its answer, to change it.
    public func stepBack() {
        guard cursor > 0, !finished else { return }
        cursor -= 1
        show()
    }

    /// An answer. "Right" confirms the reading, and the category, which is then remembered
    /// for the shop. "Wrong" carries what it actually was: usually the same kind in another
    /// category, sometimes another kind altogether. Either way the answer is about the whole
    /// kind of message.
    ///
    /// Only a wrong kind counts against the reading: a category is about the shop, not how
    /// the bank's message was read, so fixing one confirms the reading as a "yes" does.
    ///
    /// Answering a question stepped back to replaces its answer and moves on.
    ///
    /// - Returns: what to apply to the store, or nil with no question on screen.
    @discardableResult
    public func answer(right: Bool, kind: MessageKind? = nil, categoryId: String? = nil) -> Effect? {
        guard let q = question else { return nil }
        let taughtKind = right ? q.guess : (kind ?? q.guess)
        let answer = Answer(question: q, kind: taughtKind,
                            categoryId: right ? q.txn?.categoryId : categoryId, confirmed: right)
        if cursor < answers.count { answers[cursor] = answer } else { answers.append(answer) }
        cursor += 1
        let t = Tutor(candidates, right: startRight, wrong: startWrong)
        for a in answers { t.answer(a.question.key, wasRight: a.kind == a.question.guess) }
        tutor = t
        show()

        var fileTxn: Txn?, fileCategory: String?, merchant: String?
        if let txn = q.txn, let chosen = answer.categoryId, taughtKind.direction != nil,
           !(right && chosen == Categories.defaultFor(txn.type)) {
            fileTxn = txn
            fileCategory = chosen
            merchant = txn.merchant.flatMap { $0.kIsBlank ? nil : $0 }
        }
        return Effect(key: q.key, kind: taughtKind, sender: q.sender, similar: q.similar,
                      fileTxn: fileTxn, fileCategory: fileCategory, merchant: merchant)
    }

    /// Ends the questions early.
    public func finish() {
        finished = true
        question = nil
        previous = nil
    }

    private func show() {
        if cursor < answers.count {
            previous = answers[cursor]
            question = answers[cursor].question
            return
        }
        previous = nil
        guard !finished, let next = tutor.next(), let stat = templates[next.key] else {
            finish()
            return
        }
        let txn = txns.first { $0.id == stat.sampleId || $0.legIds.contains(stat.sampleId) }
        let review = reviews.first { $0.id == stat.sampleId }
        question = Question(
            key: stat.key, sender: stat.sender, body: stat.sampleBody, atMillis: stat.sampleAt,
            guess: stat.guess ?? .OUT, txn: txn,
            amountMinor: txn?.amountMinor ?? review?.amountMinor,
            currency: txn?.currency ?? review?.currency,
            similar: max(stat.count - 1, 0)
        )
    }
}
