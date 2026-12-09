import Testing
@testable import RiyalEngine

/// TransferMatcherTest.kt: refusals tested as hard as matches.
@Suite struct TransferMatcherTests {

    let base: Int64 = 1_800_000_000_000
    func minutes(_ n: Int64) -> Int64 { n * 60_000 }

    func out(_ id: String, _ amount: Int64, _ at: Int64, account: String? = "acc_a", currency: String = "OMR") -> Txn {
        txn(id, amount, at, .EXPENSE, from: account, currency: currency)
    }

    func inc(_ id: String, _ amount: Int64, _ at: Int64, account: String? = "acc_b", currency: String = "OMR") -> Txn {
        txn(id, amount, at, .INCOME, to: account, currency: currency)
    }

    func txn(_ id: String, _ amount: Int64, _ at: Int64, _ type: TxnType, from: String? = nil, to: String? = nil,
             currency: String = "OMR") -> Txn {
        Txn(id: id, atMillis: at, amountMinor: amount, currency: currency, type: type, fromAccountId: from, toAccountId: to,
            merchant: nil, sender: "BankMuscat", body: "test", categoryId: "other", categorySource: "auto", confidence: 100)
    }

    @Test func pairsAnExpenseAndAnIncomeOfTheSameAmountMinutesApart() {
        let p = TransferMatcher.propose([out("o1", 200_000, base), inc("i1", 200_000, base + minutes(2))])
        #expect(p.count == 1)
        #expect(p[0].outTxnId == "o1")
        #expect(p[0].inTxnId == "i1")
        #expect(p[0].fromAccountId == "acc_a")
        #expect(p[0].toAccountId == "acc_b")
    }

    @Test func refusesAPairOutsideTheWindow() {
        #expect(TransferMatcher.propose([out("o1", 200_000, base), inc("i1", 200_000, base + minutes(90))]).isEmpty)
    }

    @Test func aTransferHintWidensTheWindow() {
        #expect(TransferMatcher.propose([out("o1", 200_000, base), inc("i1", 200_000, base + minutes(90))], hintedIds: ["o1"]).count == 1)
    }

    @Test func refusesDifferentAmountsAndDifferentCurrencies() {
        #expect(TransferMatcher.propose([out("o1", 200_000, base), inc("i1", 200_001, base + minutes(1))]).isEmpty)
        #expect(TransferMatcher.propose([out("o1", 200_000, base, currency: "OMR"),
                                         inc("i1", 200_000, base + minutes(1), currency: "AED")]).isEmpty)
    }

    @Test func moneyCannotMoveFromAnAccountToItself() {
        #expect(TransferMatcher.propose([out("o1", 200_000, base, account: "acc_a"),
                                         inc("i1", 200_000, base + minutes(1), account: "acc_a")]).isEmpty)
    }

    @Test func twoUnassignedLegsAreNotPaired() {
        #expect(TransferMatcher.propose([out("o1", 200_000, base, account: nil),
                                         inc("i1", 200_000, base + minutes(1), account: nil)]).isEmpty)
    }

    @Test func eachTransactionIsConsumedAtMostOnceClosestPairWinning() {
        let p = TransferMatcher.propose([out("o1", 200_000, base), inc("i1", 200_000, base + minutes(10)),
                                         inc("i2", 200_000, base + minutes(1))])
        #expect(p.count == 1)
        #expect(p[0].inTxnId == "i2")
    }

    @Test func mergingKeepsBothSourceIdsSoARescanCanReplayTheDecision() throws {
        let expense = out("o1", 200_000, base)
        let income = inc("i1", 200_000, base + minutes(2))
        let proposal = try #require(TransferMatcher.propose([expense, income]).first)
        let merged = TransferMatcher.merge(proposal, expense, income)
        #expect(merged.type == .TRANSFER)
        #expect(merged.fromAccountId == "acc_a")
        #expect(merged.toAccountId == "acc_b")
        #expect(merged.legIds == ["o1", "i1"])
        #expect(merged.atMillis == base)
        #expect(merged.id == "trf-o1|i1")
    }

    @Test func proposalIdsAreStableSoAnAnswerSurvivesARescan() {
        let first = TransferMatcher.propose([out("o1", 200_000, base), inc("i1", 200_000, base + minutes(2))])
        let second = TransferMatcher.propose([inc("i1", 200_000, base + minutes(2)), out("o1", 200_000, base)])
        #expect(first.count == 1 && second.count == 1 && first[0].id == second[0].id)
    }

    @Test func aMergedTransferCarriesBothLegsAMarkedOneCarriesTheRecordItCameFrom() throws {
        let expense = out("o1", 200_000, base)
        let income = inc("i1", 200_000, base + minutes(2))
        let proposal = try #require(TransferMatcher.propose([expense, income]).first)
        #expect(TransferMatcher.merge(proposal, expense, income).legIds.count == 2)
        #expect(expense.type == .EXPENSE)
        #expect(expense.legIds.isEmpty)
    }

    func account(_ id: String, _ bank: String) -> Account {
        Account(id: id, name: "", bankName: bank, last4: nil, currency: "OMR", openingBalanceMinor: 0, openingAtMillis: 0)
    }

    @Test func twoBanksGetAWiderWindowThanTwoAccountsAtOneBank() {
        let accounts = [account("acc_a", "Bank Dhofar"), account("acc_b", "Bank Muscat")]
        let pair = [out("o", 250_000, base), inc("i", 250_000, base + minutes(16))]
        #expect(TransferMatcher.propose(pair).isEmpty)
        #expect(TransferMatcher.propose(pair, accounts: accounts).count == 1)
    }

    @Test func theWiderWindowDoesNotApplyWithinOneBank() {
        let accounts = [account("acc_a", "Bank Muscat"), account("acc_b", "Bank Muscat")]
        #expect(TransferMatcher.propose([out("o", 5_000, base), inc("i", 5_000, base + minutes(90))], accounts: accounts).isEmpty)
    }

    @Test func anUnknownBankGetsTheStrictWindow() {
        let accounts = [account("acc_a", "Bank Dhofar"), account("acc_b", "")]
        #expect(TransferMatcher.propose([out("o", 5_000, base), inc("i", 5_000, base + minutes(20))], accounts: accounts).isEmpty)
    }

    @Test func evenBetweenBanksACoincidenceHoursLaterIsNotProposed() {
        let accounts = [account("acc_a", "Bank Dhofar"), account("acc_b", "Bank Muscat")]
        #expect(TransferMatcher.propose([out("o", 5_000, base), inc("i", 5_000, base + minutes(300))], accounts: accounts).isEmpty)
    }

    @Test func oneBankTimestampOnBothHalvesPairsThemHoweverLateTheTextWas() {
        let stamp = "examplebank|2026/07/23 10:21:53"
        let pair = [out("o", 500_000, base + minutes(53)), inc("i", 500_000, base)]
        #expect(TransferMatcher.propose(pair).isEmpty)
        #expect(TransferMatcher.propose(pair, bankStamps: ["o": stamp, "i": stamp]).count == 1)
    }

    @Test func differentBankTimestampsAreNotPairedJustBecauseBothHaveOne() {
        let pair = [out("o", 500_000, base + minutes(53)), inc("i", 500_000, base)]
        #expect(TransferMatcher.propose(pair, bankStamps: ["o": "examplebank|2026/07/23 10:21:53",
                                                           "i": "examplebank|2026/07/23 09:02:11"]).isEmpty)
    }

    @Test func aSharedTimestampStillCannotPairAnAccountWithItself() {
        let stamp = "examplebank|2026/07/23 10:21:53"
        #expect(TransferMatcher.propose([out("o", 500_000, base, account: "acc_a"), inc("i", 500_000, base, account: "acc_a")],
                                        bankStamps: ["o": stamp, "i": stamp]).isEmpty)
    }
}
