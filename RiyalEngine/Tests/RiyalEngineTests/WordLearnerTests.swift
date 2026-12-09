import Testing
@testable import RiyalEngine

/// WordLearnerTest.kt: words learned from the kinds already settled, read into new ones.
@Suite struct WordLearnerTests {

    static func stat(_ sender: String, _ body: String, out: Int = 0, inn: Int = 0) -> TemplateStat {
        TemplateStat(key: Skeleton.of(sender, body), sender: sender, count: out + inn,
                     sampleId: String(body.kHashCode), sampleBody: body, sampleAt: 0,
                     guess: nil, confidence: 0, provenOut: out, provenIn: inn)
    }

    /// One bank's kinds of message, each proven by its balances.
    static let settled = [
        stat("ExampleBank", "Your card ending 1234 was charged OMR 5.000 at EXAMPLE CAFE. Avl Bal OMR 100.000", out: 3),
        stat("ExampleBank", "OMR 20.000 was debited from your a/c 0019. Avl Bal OMR 80.000", out: 2),
        stat("ExampleBank", "OMR 500.000 was credited to your a/c 0019. Avl Bal OMR 580.000", inn: 3),
        stat("ExampleBank", "Salary of OMR 800.000 has been credited to your a/c 0019", inn: 2),
    ]

    let settled = WordLearnerTests.settled
    let learner = WordLearner.train(WordLearnerTests.settled, [:])

    @Test func aNewSendersChargeReadsAsMoneyOutFromWhatAnotherBankProved() throws {
        let g = try #require(learner.guess(Skeleton.of("ExamplePay", "Dear Customer, your Example card XX1234 was charged OMR 2.000 for annual fees")))
        #expect(g.direction == .EXPENSE)
        #expect(Double(g.probability) >= WordLearner.SURE)
    }

    @Test func aNewSendersCreditReadsAsMoneyIn() throws {
        let g = try #require(learner.guess(Skeleton.of("ExamplePay", "OMR 5.000 was credited to your Example card")))
        #expect(g.direction == .INCOME)
    }

    @Test func wordsItNeverLearnedDecideNothing() {
        #expect(learner.guess(Skeleton.of("ExamplePay", "Thank you for choosing us. OMR 1.000 reference 4411")) == nil)
    }

    @Test func withOnlyOneWayEverSeenItDoesNotGuess() {
        let oneWay = WordLearner.train(settled.filter { $0.provenOut > 0 }, [:])
        #expect(oneWay.guess(Skeleton.of("ExamplePay", "your card was charged OMR 2.000")) == nil)
    }

    @Test func anAnswerCountsAndOverAProofOfTheSameKind() {
        let body = "Your card ending 1234 was charged OMR 5.000 at EXAMPLE CAFE. Avl Bal OMR 100.000"
        let labels = [Skeleton.of("ExampleBank", body): TemplateLabel(.IN, 0)]
        let taught = WordLearner.train(settled, labels)
        let g = taught.guess(Skeleton.of("ExamplePay", "your card was charged OMR 2.000 at EXAMPLE SHOP"))
        #expect(g == nil || g?.direction == .INCOME)
    }

    @Test func theWordsOfAKeyAreItsOwnWordsAndTheirPairsNotItsMasksOrSender() {
        let words = WordLearner.wordsOf("examplebank|your card # was charged ¤ at @")
        #expect(words.contains("was charged"))
        #expect(words.contains("charged"))
        #expect(!words.contains("examplebank"))
        #expect(!words.contains("¤"))
        #expect(!words.contains("card was"))
    }

    @Test func aTemplateNothingSettlesTakesTheLearnedReadingToBeAskedAbout() throws {
        let body = "Dear Customer, your Example card XX1234 was charged OMR 2.000 for annual fees"
        let key = Skeleton.of("ExamplePay", body)
        let stats = TemplateInference.infer([
            TemplateInference.Observation(key: key, sender: "ExamplePay", messageId: "m1", atMillis: 0, body: body,
                                          read: nil, proven: nil, selfTransfer: false, skipped: false, hasAmount: true),
        ], learner.guess)
        let t = try #require(stats[key])
        #expect(t.guess == .OUT)
        #expect(t.confidence > 0.3 && t.confidence < 0.8)
    }

    @Test func aShortScanKeepsTheProofsAFullOneFound() {
        var old = settled[0]; old.provenOut = 10; old.count = 40
        var fresh = settled[0]; fresh.provenOut = 1; fresh.count = 2; fresh.guess = .OUT; fresh.confidence = 0.6
        let merged = TemplateInference.merge(old, fresh)
        #expect(merged.provenOut == 10)
        #expect(merged.count == 40)
        #expect(TemplateInference.isProven(merged))
    }

    @Test func oneProofTheOtherWayUnsettlesATemplate() {
        var old = settled[0]; old.provenOut = 10
        var fresh = settled[0]; fresh.provenOut = 0; fresh.provenIn = 1
        let merged = TemplateInference.merge(old, fresh)
        #expect(merged.provenOut == 10)
        #expect(merged.provenIn == 1)
        #expect(!TemplateInference.isProven(merged))
        #expect(merged.guess == .OUT)
    }
}
