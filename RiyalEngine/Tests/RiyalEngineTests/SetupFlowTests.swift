import Testing
@testable import RiyalEngine

/// `SetupFlow`, the setup's questions from Android's `MainViewModel`. Android has no tests
/// for it (it lives in the view model); these are our own, on made-up kinds of message.
struct SetupFlowTests {

    func stat(_ key: String, sender: String = "BankA", count: Int, guess: MessageKind?, confidence: Float = 0.5,
              sample: String? = nil) -> TemplateStat {
        TemplateStat(key: key, sender: sender, count: count, sampleId: sample ?? "s-\(key)",
                     sampleBody: "Example message \(key)", sampleAt: 1_800_000_000_000,
                     guess: guess, confidence: confidence)
    }

    func txn(_ id: String, category: String = "food", merchant: String? = "Example Cafe",
             type: TxnType = .EXPENSE) -> Txn {
        Txn(id: id, atMillis: 1_800_000_000_000, amountMinor: 2_500, currency: "OMR", type: type,
            fromAccountId: "acc_a", merchant: merchant, sender: "BankA", body: "b",
            categoryId: category, categorySource: "auto", confidence: 60)
    }

    func flow(_ stats: [TemplateStat], labels: [String: TemplateLabel] = [:], txns: [Txn] = [],
              reviews: [ReviewItem] = []) -> SetupFlow {
        SetupFlow(templates: stats, labels: labels, txns: txns, reviews: reviews, right: 0, wrong: 0)
    }

    @Test func nothingIsAskedOfTaughtOrUnreadKinds() {
        let f = flow([
            stat("taught", count: 50, guess: .OUT),
            stat("unknown", count: 50, guess: nil),
            stat("empty", count: 0, guess: .OUT),
        ], labels: ["taught": TemplateLabel(.OUT, 0)])
        // Nothing left to ask about.
        #expect(f.question == nil)
        #expect(f.finished)
        #expect(f.questionsLeft == 0)
    }

    @Test func theRiskiestKindIsAskedFirstAndCodesCountLess() {
        // Offers and codes are frequent, but a misreading there costs no money.
        let f = flow([
            stat("codes", count: 100, guess: .NONE),
            stat("purchases", count: 40, guess: .OUT),
        ])
        #expect(f.question?.key == "purchases")
        #expect(f.question?.similar == 39)
        #expect(f.question?.guess == .OUT)
        #expect(!f.canStepBack)
    }

    @Test func aQuestionCarriesItsRecordOrItsReviewsAmount() {
        let paid = txn("t1")
        let f = flow([stat("k", count: 5, guess: .OUT, sample: "t1")], txns: [paid])
        #expect(f.question?.txn == paid)
        #expect(f.question?.amountMinor == 2_500)
        #expect(f.question?.currency == "OMR")

        // A transfer's record holds both legs; the sample is one of them.
        var pair = txn("trf-1")
        pair.legIds = ["leg-a", "leg-b"]
        let g = flow([stat("k", count: 5, guess: .TRANSFER, sample: "leg-b")], txns: [pair])
        #expect(g.question?.txn?.id == "trf-1")

        var review = ReviewItem(id: "r1", atMillis: 0, sender: "BankA", body: "b", reason: "no_direction")
        review.amountMinor = 7_000
        review.currency = "OMR"
        let h = flow([stat("k", count: 5, guess: .IN, sample: "r1")], reviews: [review])
        #expect(h.question?.txn == nil)
        #expect(h.question?.amountMinor == 7_000)
    }

    @Test func aYesTeachesTheGuessAndFilesOnlyANonDefaultCategory() throws {
        let f = flow([stat("a", count: 30, guess: .OUT, sample: "t1"), stat("b", count: 20, guess: .OUT, sample: "t2")],
                     txns: [txn("t1", category: "food"), txn("t2", category: Categories.defaultFor(.EXPENSE))])
        let first = try #require(f.answer(right: true))
        #expect(first.key == "a")
        #expect(first.kind == .OUT)
        // A yes to a real category remembers it for the shop.
        #expect(first.fileTxn?.id == "t1")
        #expect(first.fileCategory == "food")
        #expect(first.merchant == "Example Cafe")
        #expect(f.taught == 1)
        #expect(f.right == 1)
        let second = try #require(f.answer(right: true))
        // A yes to the default category files nothing.
        #expect(second.fileTxn == nil)
        #expect(second.fileCategory == nil)
    }

    @Test func aWrongCategoryIsNotAWrongReading() throws {
        let f = flow([stat("a", count: 30, guess: .OUT, sample: "t1"), stat("b", count: 20, guess: .OUT)],
                     txns: [txn("t1", merchant: "  ")])
        let effect = try #require(f.answer(right: false, kind: .OUT, categoryId: "groceries"))
        #expect(effect.kind == .OUT)
        #expect(effect.fileCategory == "groceries")
        // A blank shop name is no shop to remember.
        #expect(effect.merchant == nil)
        #expect(f.right == 1)
        #expect(f.wrong == 0)
    }

    @Test func aWrongKindCountsAgainstTheReading() throws {
        let f = flow([stat("a", count: 30, guess: .OUT, sample: "t1"), stat("b", count: 20, guess: .OUT)],
                     txns: [txn("t1")])
        let effect = try #require(f.answer(right: false, kind: .NONE))
        #expect(effect.kind == .NONE)
        // Not money: nothing to file.
        #expect(effect.fileTxn == nil)
        #expect(f.wrong == 1)
    }

    @Test func steppingBackShowsTheAnswerAndAChangedAnswerReplacesIt() throws {
        let f = flow([
            stat("a", count: 40, guess: .OUT), stat("b", count: 30, guess: .OUT),
            stat("c", count: 20, guess: .OUT), stat("d", count: 10, guess: .OUT),
        ])
        let firstKey = try #require(f.question?.key)
        f.answer(right: true)
        let secondKey = try #require(f.question?.key)
        #expect(secondKey != firstKey)
        #expect(f.canStepBack)
        #expect(f.asked == 1)

        f.stepBack()
        #expect(f.question?.key == firstKey)
        #expect(f.previous?.confirmed == true)
        #expect(f.asked == 0)
        // Answered again, the other way: replaced, not added, and the tally replayed.
        f.answer(right: false, kind: .IN)
        #expect(f.taught == 1)
        #expect(f.right == 0)
        #expect(f.wrong == 1)
        #expect(f.question?.key == secondKey)
        #expect(f.previous == nil)
    }

    @Test func theQuestionsStopWhenTheTutorIsSatisfied() {
        // Three sure kinds: the minimum is asked, and every yes keeps the error down.
        let f = flow((1...10).map { stat("k\($0)", count: 10, guess: .OUT, confidence: 0.99) })
        var asked = 0
        while f.question != nil && asked < 40 {
            f.answer(right: true)
            asked += 1
        }
        #expect(f.finished)
        #expect(asked >= Tutor.MIN_QUESTIONS)
        #expect(asked < 10)
        #expect(f.progress == 1)
        #expect(f.answer(right: true) == nil)
    }

    @Test func finishingEarlyEndsTheQuestions() {
        let f = flow([stat("a", count: 40, guess: .OUT), stat("b", count: 30, guess: .IN)])
        #expect(f.questionsLeft > 0)
        f.finish()
        #expect(f.question == nil)
        #expect(f.finished)
        #expect(f.questionsLeft == 0)
        f.stepBack()
        #expect(f.question == nil)
    }
}
