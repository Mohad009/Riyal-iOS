import Testing
@testable import RiyalEngine

/// LearningTest.kt: the parts of reading a bank that are learned rather than listed.
@Suite struct LearningTests {

    // ── templates ──

    let fatah = "تم خصم 3.400 OMR من حسابك رقم 0630XXXXXXXX0001 بإستخدام بطاقة الخصم " +
        "المباشر في 5842-Al Fatah Food Com LLC B بتاريخ 12/08/2026 19:02:41. رصيدك الحالي هو 45.200 OMR."
    let twin = "تم خصم 2.000 OMR من حسابك رقم 0630XXXXXXXX0001 بإستخدام بطاقة الخصم " +
        "المباشر في 655185-OMAN OIL KUMAILIA TWIN MUSC بتاريخ 2026/10/06 13:45:56. رصيدك الحالي هو 1.015 OMR."

    @Test func twoPurchasesAtDifferentShopsAreOneTemplate() {
        #expect(Skeleton.of("BankMuscat", fatah) == Skeleton.of("BankMuscat", twin))
    }

    @Test func theTemplateKeepsTheWordsAndDropsWhatTheBankFilledIn() {
        let key = Skeleton.of("BankMuscat", fatah)
        #expect(key.hasPrefix("bankmuscat|"), "\(key)")
        #expect(key.kContains("خصم"), "\(key)")
        #expect(!(key.kContains("Fatah") || key.kContains("fatah")), "\(key)")
        #expect(!(key.kContains("5842") || key.kContains("3.400")), "\(key)")
    }

    @Test func moneyOutAndMoneyInAreDifferentTemplates() {
        let out = "OMR 12.500 is debited from your a/c 0427XXXXXXXX0019 on 28/08/2026 14:05:11. " +
            "New Available Balance is OMR 340.750."
        let inn = "OMR 12.500 is credited to your a/c 0427XXXXXXXX0019 on 28/08/2026 14:05:11. " +
            "New Available Balance is OMR 353.250."
        #expect(Skeleton.of("BankMuscat", out) != Skeleton.of("BankMuscat", inn))
    }

    @Test func aCapitalisedShopInAnEnglishMessageIsMasked() {
        #expect(Skeleton.of("NBO", "Purchase of OMR 2.500 at TALABAT with card ending 9876") ==
            Skeleton.of("NBO", "Purchase of OMR 4.100 at LULU HYPERMARKET with card ending 1234"))
    }

    @Test func anAtmIsAWordOfTheTemplateNotAShop() {
        #expect(Skeleton.of("NBO", "Cash withdrawal of OMR 20.000 at ATM SEEB") !=
            Skeleton.of("NBO", "Cash withdrawal of OMR 20.000 at LULU SEEB"))
    }

    @Test func theSameWordsFromAnotherBankAreAnotherTemplate() {
        #expect(Skeleton.of("BankMuscat", fatah) != Skeleton.of("BankDhofar", fatah))
    }

    // ── balances ──

    func point(_ id: String, _ at: Int64, _ amount: Int64, _ balance: Int64,
               tail: String? = "0001", sender: String = "BankNizwa") -> BalanceChain.Point {
        BalanceChain.Point(id, sender, tail, at, amount, "OMR", balance, "OMR")
    }

    @Test func aBalanceThatFallsByExactlyTheAmountProvesMoneyOutAndRisesProvesMoneyIn() {
        let proven = BalanceChain.directions([
            point("a", 1, 1_000, 100_000),
            point("b", 2, 5_000, 95_000),
            point("c", 3, 10_000, 105_000),
        ])
        #expect(proven["a"] == nil)
        #expect(proven["b"] == .EXPENSE)
        #expect(proven["c"] == .INCOME)
    }

    @Test func aGapInTheMessagesProvesNothing() {
        #expect(BalanceChain.directions([point("a", 1, 1_000, 95_000), point("b", 2, 5_000, 80_000)]).isEmpty)
    }

    @Test func twoAccountsAreTwoBalances() {
        let chains = BalanceChain.chain([point("a", 1, 1_000, 100_000, tail: "0001"), point("b", 2, 5_000, 495_000, tail: "0022")])
        #expect(chains.directions.isEmpty)
        #expect(chains.lineOf["a"] != chains.lineOf["b"])
    }

    @Test func aNumberThatContinuesAnothersBalanceIsTheSameAccount() {
        let chains = BalanceChain.chain([
            point("pos", 1, 2_750, 310_420, tail: nil),
            point("atm", 2, 4_000, 306_420, tail: "005"),
            point("pos2", 3, 1_600, 304_820, tail: nil),
            point("other", 4, 2_990, 301_830, tail: "4410"),
        ])
        #expect(chains.directions["other"] == .EXPENSE)
        #expect(Set(["pos", "atm", "pos2", "other"].map { chains.lineOf[$0] }).count == 1)
    }

    @Test func aBalanceIsContinuedFromFurtherBackWhenAnotherAccountTextedInBetween() {
        let chains = BalanceChain.chain([
            point("a1", 1, 1_000, 100_000, tail: "0001"),
            point("b1", 2, 2_000, 50_000, tail: "0022"),
            point("a2", 3, 5_000, 95_000, tail: "0001"),
        ])
        #expect(chains.directions["a2"] == .EXPENSE)
        #expect(chains.lineOf["a1"] == chains.lineOf["a2"])
        #expect(chains.lineOf["a1"] != chains.lineOf["b1"])
    }

    @Test func movingMoneyBetweenTwoAccountsDoesNotMakeThemOneBalance() {
        let chains = BalanceChain.chain([point("out", 1, 100_000, 0, tail: "0001"), point("in", 2, 100_000, 100_000, tail: "0022")])
        #expect(chains.directions.isEmpty)
        #expect(chains.lineOf["out"] != chains.lineOf["in"])
    }

    @Test func oneBanksBalanceNeverContinuesAnothers() {
        let chains = BalanceChain.chain([
            point("a", 1, 1_000, 100_000, sender: "BankMuscat"),
            point("b", 2, 5_000, 95_000, sender: "BankDhofar"),
        ])
        #expect(chains.directions.isEmpty)
    }

    @Test func orderIsByTimeNotByTheOrderTheMessagesWereReadIn() {
        #expect(BalanceChain.directions([point("b", 2, 5_000, 95_000), point("a", 1, 1_000, 100_000)])["b"] == .EXPENSE)
    }

    // ── what a template adds up to ──

    func obs(_ id: String, read: Direction? = nil, proven: Direction? = nil, skipped: Bool = false,
             key: String = "bm|t") -> TemplateInference.Observation {
        TemplateInference.Observation(key: key, sender: "BankMuscat", messageId: id, atMillis: Int64(id.kHashCode),
                                      body: "", read: read, proven: proven, selfTransfer: false, skipped: skipped,
                                      hasAmount: !skipped)
    }

    @Test func balancesBeatTheWords() throws {
        let stat = try #require(TemplateInference.infer([
            obs("1", read: .EXPENSE, proven: .INCOME),
            obs("2", read: .EXPENSE, proven: .INCOME),
            obs("3", read: .EXPENSE),
        ])["bm|t"])
        #expect(stat.guess == .IN)
        #expect(TemplateInference.isProven(stat))
    }

    @Test func aPurchaseTheAdvertFilterDroppedBelongsToAProvenTemplate() throws {
        let stat = try #require(TemplateInference.infer([
            obs("1", read: .EXPENSE, proven: .EXPENSE),
            obs("2", read: .EXPENSE, proven: .EXPENSE),
            obs("twin", skipped: true),
        ])["bm|t"])
        #expect(TemplateInference.isProven(stat))
        #expect(stat.guess?.direction == .EXPENSE)
    }

    @Test func oneProofIsNotEnoughToOverruleAnything() throws {
        let stat = try #require(TemplateInference.infer([obs("1", proven: .EXPENSE), obs("2")])["bm|t"])
        #expect(!TemplateInference.isProven(stat))
    }

    @Test func wordsAloneAreBelievedButNotFully() throws {
        let stat = try #require(TemplateInference.infer([obs("1", read: .EXPENSE), obs("2", read: .EXPENSE)])["bm|t"])
        #expect(stat.guess == .OUT)
        #expect(stat.confidence < 0.9)
        #expect(!TemplateInference.isProven(stat))
    }

    @Test func aTemplateThatIsOnlyEverSkippedIsGuessedToBeNothing() throws {
        let stat = try #require(TemplateInference.infer([obs("1", skipped: true), obs("2", skipped: true)])["bm|t"])
        #expect(stat.guess == MessageKind.NONE)
    }

    // ── reading a message as a kind already known ──

    @Test func aMessageWithNoDirectionWordReadsFullyOnceItsKindIsKnown() throws {
        let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                               incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")
        let body = "Your card ending XXXX7777 was used for OMR 5.500 at LULU HYPERMARKET on 02/09/26"
        #expect(parser.parse(body).needsReview != nil)
        let read = try #require(parser.parseAs(body, .EXPENSE))
        #expect(read.amountMinor == 5_500)
        #expect(read.direction == .EXPENSE)
        #expect(read.merchant?.hasPrefix("LULU HYPERMARKET") == true)
    }

    // ── the questions ──

    func tutor() -> Tutor {
        Tutor([
            Tutor.Candidate("a", "BankMuscat", 500, 0.9),
            Tutor.Candidate("b", "BankMuscat", 200, 0.9),
            Tutor.Candidate("c", "NBO", 100, 0.9),
            Tutor.Candidate("d", "NBO", 50, 0.9),
            Tutor.Candidate("e", "NBO", 30, 0.9),
            Tutor.Candidate("f", "BankMuscat", 20, 0.9),
        ])
    }

    func run(_ t: Tutor, _ answers: (Int) -> Bool) -> Int {
        var i = 0
        while let q = t.next() {
            t.answer(q.key, wasRight: answers(i))
            i += 1
        }
        return i
    }

    @Test func theBiggestKindOfMessageIsAskedAboutFirst() {
        #expect(tutor().next()?.key == "a")
    }

    @Test func rightAnswersEndTheQuestionsSoonerThanWrongOnes() {
        let allRight = run(tutor()) { _ in true }
        let twoWrong = run(tutor()) { $0 < 2 } // as in Kotlin: right twice, then wrong
        #expect(twoWrong > allRight, "all right took \(allRight), two wrong took \(twoWrong)")
    }

    @Test func atLeastAFewQuestionsAreAskedEvenWhenTheAppIsSure() {
        #expect(run(tutor()) { _ in true } >= Tutor.MIN_QUESTIONS)
    }

    @Test func theEstimateOfQuestionsLeftMatchesWhatConfirmingEveryOneTakes() {
        let t = tutor()
        let estimate = t.questionsLeft()
        #expect(estimate == run(t) { _ in true })
    }

    @Test func nothingToAskAboutIsDoneAtOnce() {
        let t = Tutor([])
        #expect(t.done)
        #expect(t.next() == nil)
        #expect(t.progress == 1)
    }
}

/// SimilarMessageTest.kt: "remember for similar" uses the same fingerprint as teaching.
@Suite struct SimilarMessageTests {

    @Test func sameMessageKindWithDifferentNumbersMatches() {
        #expect(Skeleton.of("BankMuscat", "Your account balance as of 12/05/2026 10:30 is OMR 154.320") ==
            Skeleton.of("BankMuscat", "Your account balance as of 03/06/2026 08:15 is OMR 89.100"))
    }

    @Test func senderIsPartOfTheFingerprint() {
        #expect(Skeleton.of("BankMuscat", "Balance is OMR 10.000") != Skeleton.of("NBO", "Balance is OMR 10.000"))
    }

    @Test func differentWordingDoesNotMatch() {
        #expect(Skeleton.of("BankMuscat", "Your card was charged OMR 5.000") !=
            Skeleton.of("BankMuscat", "Loan installment of OMR 5.000 is due"))
    }

    @Test func caseSpacingAndArabicDigitsAreNormalized() {
        #expect(Skeleton.of("bankmuscat ", "RASEED  DAILY LIMIT ٥٠ REACHED") ==
            Skeleton.of("BankMuscat", "Raseed daily limit 99 reached"))
    }

    @Test func paymentsToTwoPeopleAreOneKindOfMessage() {
        #expect(Skeleton.of("BANK NIZWA", "Your mobile payment was accepted for SALI##########AHMD OMR on 0.5") ==
            Skeleton.of("BANK NIZWA", "Your mobile payment was accepted for MOHA#############KHAL OMR on 0.5"))
    }
}

/// ShopTemplateTest.kt: the shop after "at" is a name whatever its case.
@Suite struct ShopTemplateTests {

    func card(_ amount: String, _ shop: String, _ balance: String) -> String {
        "Card of a/c 0123XXXXXXXX0045 used for OMR \(amount) at \(shop) on 05 MAY 2026 10:15. Avl Bal OMR \(balance)."
    }

    var game: String { card("1.250", "GOOGLE *Some Game Studio", "20.500") }
    var video: String { card("0.990", "GOOGLE *VIDEO PREM g.", "19.510") }
    var grocer: String { card("3.000", "LULU HYPERMARKET", "16.510") }
    var delivery: String { card("2.100", "Talabat Oman LLC", "14.410") }

    @Test func purchasesAtShopsWrittenInAnyCaseAreOneKindOfMessage() {
        let keys = [game, video, grocer, delivery].map { Skeleton.of("bank muscat", $0) }
        #expect(Set(keys).count == 1, "\(keys)")
    }

    @Test func aWithdrawalAtAnAtmStaysAKindOfItsOwn() {
        #expect(Skeleton.of("bank muscat", grocer) != Skeleton.of("bank muscat", card("20.000", "ATM SEEB", "0.500")))
    }

    @Test func aMessageInCapitalsSetsItsShopAsideToo() {
        #expect(Skeleton.of("NBO", "PURCHASE OF OMR 5.000 AT LULU HYPERMARKET ON 05MAY26 FROM A/C XX0045") ==
            Skeleton.of("NBO", "PURCHASE OF OMR 7.250 AT CITY CENTRE FOOD COURT ON 06MAY26 FROM A/C XX0045"))
    }

    @Test func onlyANameAfterAtIsSetAside() {
        #expect(Skeleton.of("NBO", "Your balance at 10:15 is OMR 5.000").kContains("balance at #"))
        #expect(Skeleton.of("NBO", "Your new card is ready at your branch").kContains("at your branch"))
    }

    @Test func theOldFingerprintKeptTheShopsWords() {
        #expect(Skeleton.legacyOf("bank muscat", game).kContains("some game studio"))
        #expect(Skeleton.legacyOf("bank muscat", game) != Skeleton.legacyOf("bank muscat", delivery))
    }

    @Test func whatWasTaughtAboutOneShopCarriesOverToEveryShop() {
        let taught = [Skeleton.legacyOf("bank muscat", game): TemplateLabel(.OUT, 100)]
        let carried = Skeleton.carryOver(taught, [("bank muscat", game), ("bank muscat", delivery), ("bank muscat", "")])
        #expect(carried == [Skeleton.of("bank muscat", delivery): TemplateLabel(.OUT, 100)])
    }

    @Test func whereTwoShopsWereTaughtDifferentlyTheNewerAnswerWins() {
        let taught = [
            Skeleton.legacyOf("bank muscat", game): TemplateLabel(.NONE, 100),
            Skeleton.legacyOf("bank muscat", delivery): TemplateLabel(.OUT, 200),
        ]
        let carried = Skeleton.carryOver(taught, [("bank muscat", game), ("bank muscat", delivery)])
        #expect(carried[Skeleton.of("bank muscat", game)] == TemplateLabel(.OUT, 200))
    }
}
