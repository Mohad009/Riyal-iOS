import Testing
import Foundation
@testable import RiyalEngine

/// Kotlin's `data class copy`, for a struct.
func with<T>(_ value: T, _ change: (inout T) -> Void) -> T {
    var copy = value
    change(&copy)
    return copy
}

/// AccountDiscoveryTest.kt, translated.
@Suite struct AccountDiscoveryTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")
    let base: Int64 = 1_800_000_000_000
    func hours(_ n: Int64) -> Int64 { n * 3_600_000 }

    func parsed(_ body: String) throws -> SmsParser.Parsed {
        try #require(parser.parse(body).parsed)
    }

    // ── what the parser now has to hand back ──

    @Test func theQuotedBalanceIsCapturedInsteadOfThrownAway() throws {
        let r = try parsed("Withdrawal of RO 12.500 from a/c XXXX1234 at LULU. Avl Bal RO 350.250")
        #expect(r.amountMinor == 12_500)
        #expect(r.balanceMinor == 350_250)
    }

    @Test func accountTailsAreReadFromTheShapesBanksActuallyUse() throws {
        #expect(try parsed("Withdrawal of RO 1.000 from a/c XXXX1234 at X").accountTail == "1234")
        #expect(try parsed("Withdrawal of RO 1.000 from a/c ...1234 at X").accountTail == "1234")
        #expect(try parsed("Deposit of OMR 1.000 to account ending 5678").accountTail == "5678")
        #expect(try parsed("Purchase of OMR 2.000 on card *4321 at X").accountTail == "4321")
    }

    @Test func aCardsDigitsAreToldApartFromAnAccountNumber() throws {
        let card = try parsed("Purchase of OMR 2.000 on card *4321 at LULU")
        #expect(card.accountTail == "4321")
        #expect(card.tailIsCard)
        let both = try parsed("Purchase of OMR 2.000 on card *4321 from a/c XXXX0019. Avl Bal OMR 10.000")
        #expect(both.accountTail == "0019")
        #expect(!both.tailIsCard)
    }

    @Test func theBankMuscatFormatMaskedInTheMiddleYieldsItsTail() throws {
        let r = try parsed("OMR 12.500 is debited from your a/c 0427XXXXXXXX0019 on 23/08/2026 13:41:05. " +
            "New Available Balance is OMR 340.750.")
        #expect(r.accountTail == "0019")
        #expect(r.amountMinor == 12_500)
        #expect(r.balanceMinor == 340_750)
    }

    @Test func theMeethaqArabicFormatYieldsItsTail() throws {
        #expect(try parsed("تم خصم 2.500 OMR من حسابك رقم 0630XXXXXXXX0001 بتاريخ 2026/08/25").accountTail == "0001")
        #expect(try parsed("تم إيداع 5.000 OMR إلى حسابك رقم  0630XXXXXXXX0002بتاريخ 2026/08/25").accountTail == "0002")
        #expect(try parsed("لقد قمت بإرسال 1.000 OMR إلى ABU MOHAMMED من حسابك 0630XXXXXXXX0003 " +
            "باستخدام خدمات الدفع عبر الهاتف النقال").accountTail == "0003")
    }

    @Test func theArabicAccountEndingInPhrasingYieldsItsTail() throws {
        #expect(try parsed("تم خصم 1.000 OMR من الحساب المنتهي ب 0019 بتاريخ 2026/08/25").accountTail == "0019")
    }

    @Test func aBalanceIsNeverMistakenForAnAccountNumber() throws {
        #expect(try parsed("تم خصم 2.500 OMR رصيدك في الحساب 12.500").accountTail == nil)
    }

    @Test func aFullyMaskedAccountNumberYieldsNoTail() throws {
        #expect(try parsed("Withdrawal of RO 1.000 from a/c XXXXXXXX at X").accountTail == nil)
    }

    @Test func aReferenceNumberIsNotMistakenForAnAccountTail() throws {
        #expect(try parsed("Withdrawal of RO 1.000 at LULU ref 998877").accountTail == nil)
    }

    @Test func transferWordingIsFlagged() throws {
        #expect(try parsed("Transfer of OMR 100.000 debited from a/c XXXX1234").transferHint)
        #expect(try !parsed("Purchase of OMR 100.000 at LULU").transferHint)
    }

    // ── turning those into accounts ──

    func obs(_ sender: String, _ tail: String?, _ balance: Int64?, _ at: Int64, _ signed: Int64,
             currency: String = "OMR") -> AccountDiscovery.Observation {
        AccountDiscovery.Observation(sender, tail, currency, balance, at, signed)
    }

    @Test func oneAccountPerSenderAndTailNamedByTheBank() {
        let accounts = AccountDiscovery.propose([
            obs("BankMuscat", "1234", 350_250, base, -12_500),
            obs("BankMuscat", "5678", 900_000, base, -1_000),
            obs("NBO", "1111", 40_000, base, -500),
        ])
        #expect(accounts.count == 3)
        #expect(accounts.contains { $0.bankName == "Bank Muscat" && $0.last4 == "1234" })
        #expect(accounts.contains { $0.bankName == "National Bank of Oman" && $0.last4 == "1111" })
    }

    @Test func aSenderWithSeveralAccountsGetsNoExtraAccountForItsUntailedMessages() {
        let accounts = AccountDiscovery.propose([
            obs("BankMuscat", "0019", 350_250, base, -12_500),
            obs("BankMuscat", "0022", 100_000, base, -1_000),
            obs("BankMuscat", "0038", 5_000, base, -500),
            obs("BankMuscat", nil, 900_000, base + hours(1), -2_000),
        ])
        #expect(accounts.count == 3)
        #expect(Set(accounts.compactMap(\.last4)) == ["0019", "0022", "0038"])
        #expect(!accounts.contains { $0.last4 == nil })
    }

    @Test func untailedMessagesJoinTheSendersOnlyAccount() {
        let accounts = AccountDiscovery.propose([
            obs("BankMuscat", "1234", 350_250, base, -12_500),
            obs("BankMuscat", nil, nil, base + hours(1), -1_000),
        ])
        #expect(accounts.count == 1)
        #expect(accounts.first?.last4 == "1234")
    }

    @Test func theOpeningBalanceIsTheNewestQuotedOneValidFromJustAfterIt() throws {
        let accounts = AccountDiscovery.propose([
            obs("BankMuscat", "1234", 500_000, base, -10_000),
            obs("BankMuscat", "1234", 350_250, base + hours(5), -12_500),
            obs("BankMuscat", "1234", nil, base + hours(9), -1_000),
        ])
        let account = try #require(accounts.count == 1 ? accounts[0] : nil)
        #expect(account.openingBalanceMinor == 350_250)
        #expect(account.openingAtMillis == base + hours(5) + 1)
        #expect(!account.needsBalance)
    }

    @Test func anAccountWhoseBalanceWasNeverQuotedAsksTheUserForOne() {
        let accounts = AccountDiscovery.propose([obs("SomeBank", "1234", nil, base, -1_000)])
        #expect(accounts.count == 1)
        #expect(accounts[0].openingBalanceMinor == 0)
        #expect(accounts[0].needsBalance)
    }

    /// Android's ids, so an Android backup's accounts are the same accounts here.
    @Test func accountIdsMatchAndroid() {
        // Integer.toHexString(("bankmuscat" + "|" + tail).hashCode()), worked out apart from
        // the engine; a missing tail is written "null", as Kotlin's string template does.
        #expect(AccountDiscovery.accountId("BankMuscat", "1234") == "acc_587109b7")
        #expect(AccountDiscovery.accountId("BankMuscat", nil) == "acc_588dc6fc")
        #expect(AccountDiscovery.propose([obs("BANK NIZWA", "005", 1_000, base, -1)]).map(\.id) == ["acc_40c297fe"])
    }

    @Test func theNameFollowsTheBankAndDigitsAndANicknameWinsOverBoth() {
        let account = Account(id: "acc_a", name: "", bankName: "Bank Muscat", last4: "0019", currency: "OMR",
                              openingBalanceMinor: 0, openingAtMillis: base)
        #expect(account.displayName == "Bank Muscat · 0019")
        #expect(with(account) { $0.last4 = "0021" }.displayName == "Bank Muscat · 0021")
        #expect(with(account) { $0.last4 = nil }.displayName == "Bank Muscat")
        #expect(with(account) { $0.bankName = "" }.displayName == "Account · 0019")
        #expect(with(account) { $0.bankName = ""; $0.last4 = nil }.displayName == "Account")
        #expect(with(account) { $0.name = "Salary" }.displayName == "Salary")
    }

    // ── accounts that appear later, one bank at a time ──

    @Test func aBankThatNeverTextedBeforeGetsAnAccountOnTheScanThatHearsFromIt() {
        let muscat = AccountDiscovery.propose([obs("BankMuscat", "0019", 350_250, base, -12_500)])
        let added = AccountDiscovery.proposeMissing(muscat, [
            obs("BankMuscat", "0019", 340_000, base + hours(2), -10_250),
            obs("NBO", "1111", 40_000, base + hours(3), -500),
        ])
        #expect(added.count == 1)
        #expect(added.first?.bankName == "National Bank of Oman")
        #expect(added.first?.last4 == "1111")
    }

    @Test func aBanksMessagePlacedInAnotherBanksAccountFoundsNoAccountOfItsOwn() {
        let existing = AccountDiscovery.propose([obs("BANK NIZWA", "0019", 350_250, base, -12_500)])
        let released = obs("NBO", nil, nil, base + hours(3), 10_000)
        #expect(AccountDiscovery.proposeMissing(existing, [released]).count == 1)
        #expect(AccountDiscovery.proposeMissing(existing, [with(released) { $0.accountId = existing[0].id }]).isEmpty)
    }

    @Test func messagesThatLandInAnAccountWeAlreadyHaveAddNothing() {
        let existing = AccountDiscovery.propose([obs("BankMuscat", "0019", 350_250, base, -12_500)])
        let added = AccountDiscovery.proposeMissing(existing, [
            obs("BankMuscat", "0019", 340_000, base + hours(2), -10_250),
            obs("BankMuscat", nil, nil, base + hours(3), -1_000),
        ])
        #expect(added.isEmpty)
    }

    @Test func aKnownBanksUntailedMessageNeverMintsASecondAccountForIt() {
        let existing = AccountDiscovery.propose([
            obs("BankMuscat", "0019", 350_250, base, -12_500),
            obs("BankMuscat", "0022", 100_000, base, -1_000),
        ])
        #expect(existing.count == 2)
        #expect(AccountDiscovery.proposeMissing(existing, [obs("BankMuscat", nil, 900_000, base + hours(4), -2_000)]).isEmpty)
    }

    @Test func aNewAccountNumberAtABankWeKnowIsStillANewAccount() {
        let existing = AccountDiscovery.propose([obs("BankMuscat", "0019", 350_250, base, -12_500)])
        let added = AccountDiscovery.proposeMissing(existing, [
            obs("BankMuscat", "0038", 5_000, base + hours(6), -500),
            obs("BankMuscat", "0038", 4_500, base + hours(7), -500),
        ])
        #expect(added.map(\.last4) == ["0038"])
    }

    @Test func aNumberABankWeKnowQuotesOnceIsNotAnAccountYet() {
        let existing = AccountDiscovery.propose([obs("BankMuscat", "0019", 350_250, base, -12_500)])
        let one = obs("BankMuscat", "0038", 5_000, base + hours(6), -500)
        #expect(AccountDiscovery.proposeMissing(existing, [one]).isEmpty)
        #expect(AccountDiscovery.routeTo(existing, "BankMuscat", "0038") == nil)
    }

    // ── the digits that are not an account ──

    func seen(_ tail: String?, _ balance: Int64, _ at: Int64, _ signed: Int64, line: Int?,
              accountId: String? = nil) -> AccountDiscovery.Observation {
        AccountDiscovery.Observation("BANK NIZWA", tail, "OMR", balance, base + hours(at), signed,
                                     line: line, accountId: accountId)
    }

    /// One account's balance line: purchases naming nothing, withdrawals naming the account, a reference.
    var oneLine: [AccountDiscovery.Observation] {
        [
            seen(nil, 310_420, 1, -2_750, line: 1),
            seen("005", 306_420, 2, -4_000, line: 1),
            seen(nil, 304_820, 3, -1_600, line: 1),
            seen("4410", 301_830, 4, -2_990, line: 1),
            seen("005", 299_830, 5, -2_000, line: 1),
            seen("7716", 298_730, 6, -1_100, line: 1),
        ]
    }

    func single(_ accounts: [Account]) throws -> Account {
        try #require(accounts.count == 1 ? accounts[0] : nil, "expected one account, got \(accounts.count)")
    }

    @Test func numbersOnOneBalanceLineOtherThanTheAccountsAreNotAccounts() throws {
        let account = try single(AccountDiscovery.propose(oneLine))
        #expect(account.last4 == "005")
        #expect(account.openingBalanceMinor == 298_730)
    }

    @Test func twoBalanceLinesThatEachQuoteTheirOwnNumberAreTwoAccounts() {
        let savings = [
            seen("0038", 900_000, 2, 10_000, line: 2),
            seen("0038", 910_000, 4, 10_000, line: 2),
        ]
        #expect(Set(AccountDiscovery.propose(oneLine + savings).map(\.last4)) == ["005", "0038"])
    }

    @Test func aReferenceAfterTheLastStoredRecordLandsInTheAccountItBelongsTo() throws {
        let existing = AccountDiscovery.propose(oneLine)
        let id = try single(existing).id
        let observations = [
            seen("005", 299_830, 5, -2_000, line: 9, accountId: id),
            seen("9182", 297_830, 7, -2_000, line: 9),
        ]
        #expect(AccountDiscovery.proposeMissing(existing, observations).isEmpty)
        #expect(AccountDiscovery.lineAccounts(existing, observations)[9] == id)
    }

    @Test func anAccountMadeFromAReferenceIsFoldedBackIntoTheRealOne() throws {
        let main = try single(AccountDiscovery.propose(oneLine))
        let phantom = with(main) { $0.id = "acc_phantom"; $0.last4 = "4410" }
        let named = with(main) { $0.id = "acc_named"; $0.last4 = "7716"; $0.name = "Mum's" }
        let folded = AccountDiscovery.foreignAccounts([main, phantom, named], oneLine)
        #expect(folded == ["acc_phantom": main.id, "acc_named": main.id])
    }

    @Test func aBanksOnlyAccountMadeFromWhereItsNumberStartsTakesTheNumbersEnd() throws {
        let withHead = oneLine.map { $0.accountTail == "005" ? with($0) { $0.head = "00350" } : $0 }
        let lone = with(try single(AccountDiscovery.propose(withHead))) { $0.last4 = "0350" }
        #expect(AccountDiscovery.renumbered([lone], withHead) == [lone.id: "005"])
    }

    @Test func aReferenceQuotedOnceInAMessageWithoutABalanceFoundsNoAccount() {
        let refs = ["1111", "2222", "3333"].enumerated().map { i, ref in
            AccountDiscovery.Observation("BANK NIZWA", ref, "OMR", nil, base + hours(10 + Int64(i)), -500)
        }
        #expect(AccountDiscovery.propose(oneLine + refs).map(\.last4) == ["005"])
        let again = refs + [AccountDiscovery.Observation("BANK NIZWA", "2222", "OMR", nil, base + hours(20), -700)]
        #expect(AccountDiscovery.propose(oneLine + again).compactMap(\.last4).sorted() == ["005", "2222"])
    }

    @Test func aNumberAFewMessagesQuoteBesideTheBanksMainOneFoldsIntoIt() throws {
        let main = try single(AccountDiscovery.propose(oneLine))
        let stray = with(main) { $0.id = "acc_stray"; $0.last4 = "0350"; $0.name = "Named" }
        let few = (0..<2).map { seen("0350", 300_000 + Int64($0), 10 + Int64($0), 1_000, line: 1) }
        let many = oneLine + (0..<30).map { seen("005", 200_000 + Int64($0), 20 + Int64($0), -100, line: 1) }
        #expect(AccountDiscovery.minorityFolds([main, stray], many + few) == ["acc_stray": main.id])
        // A rarely used account with a balance line of its own, in use alongside, stays.
        let ownLine = (0..<3).map { seen("0350", 50_000 - Int64($0), 25 + Int64($0), -10, line: 9) }
        #expect(AccountDiscovery.minorityFolds([main, stray], many + ownLine).isEmpty)
        // Many transfers to someone's "0350", on the main account's balance line, fold.
        let transfers = (0..<12).map { seen("0350", 210_000 + Int64($0), 21 + Int64($0), -500, line: 1) }
        #expect(AccountDiscovery.minorityFolds([main, stray], many + transfers) == ["acc_stray": main.id])
        // A line of its own, but all before the main account's first message.
        let older = (0..<3).map { seen("0350", 50_000 - Int64($0), -200 + Int64($0), -10, line: 9) }
        #expect(AccountDiscovery.minorityFolds([main, stray], many + older) == ["acc_stray": main.id])
    }

    // ── which group of a masked number is the account ──

    func masked(_ groups: String..., at: Int64, line: Int?) -> AccountDiscovery.Observation {
        with(seen(groups.last!.kTakeLast(4), 100_000 - at, at, -100, line: line)) { $0.groups = groups }
    }

    func settled(_ observations: [AccountDiscovery.Observation]) -> Set<String> {
        Set(AccountDiscovery.resolveMaskedTails(observations).compactMap(\.accountTail))
    }

    @Test func oneAccountWrittenEveryWhichWayIsTheGroupAllItsNumbersShare() {
        let older = (0..<4).map { masked("002", "001", at: Int64($0), line: 1) }
        let newer = (0..<4).map { masked("001", "00350", at: 10 + Int64($0), line: 1) }
        #expect(settled(older + newer) == ["001"])
        let split = older + newer.map { with($0) { $0.line = 2 } }
        #expect(settled(split) == ["001"])
    }

    @Test func anAccountAnEarlierBuildMadeFromTheBranchGroupFoldsIntoTheRealOne() throws {
        let observed = AccountDiscovery.resolveMaskedTails((0..<4).map { masked("005", "00350", at: Int64($0), line: 1) })
        let main = try single(AccountDiscovery.propose(observed))
        let stale = with(main) { $0.id = "acc_stale"; $0.last4 = "0350" }
        #expect(main.last4 == "005")
        #expect(AccountDiscovery.headFolds([main, stale], observed) == ["acc_stale": main.id])
    }

    @Test func twoAccountsAtOneBranchAreToldApartByTheirEnds() {
        let a = (0..<4).map { masked("001", "00350", at: Int64($0) * 2, line: 1) }
        let b = (0..<4).map { masked("002", "00350", at: Int64($0) * 2 + 1, line: 2) }
        let tails = AccountDiscovery.resolveMaskedTails(a + b).map(\.accountTail)
        #expect(tails == Array(repeating: "001", count: 4) + Array(repeating: "002", count: 4))
    }

    @Test func anAccountOnlyEverWrittenOneWayIsKnownByItsShorterGroup() {
        #expect(settled((0..<3).map { masked("001", "00350", at: Int64($0), line: 1) }) == ["001"])
        #expect(settled((0..<3).map { masked("0427", "0019", at: Int64($0), line: 1) }) == ["0019"])
    }

    @Test func someoneElsesNumberOnAnAccountsBalanceLineIsLeftToItself() {
        let own = (0..<4).map { masked("0350", "0019", at: Int64($0) * 2, line: 1) }
        let theirs = masked("0630", "0022", at: 3, line: 1)
        #expect(AccountDiscovery.resolveMaskedTails(own + [theirs]).map(\.accountTail)
            == Array(repeating: "0019", count: 4) + ["0022"])
        let branch = masked("0350", "0777", at: 5, line: 1)
        let end = masked("0630", "0019", at: 7, line: 1)
        #expect(AccountDiscovery.resolveMaskedTails(own + [branch, end]).map(\.accountTail)
            == Array(repeating: "0019", count: 4) + ["0777", "0019"])
    }

    @Test func aSenderIsOneBankHoweverItIsSpelled() throws {
        let main = try single(AccountDiscovery.propose(oneLine))
        let spelled = with(main) { $0.senderIds = ["BankNizwa"] }
        #expect(AccountDiscovery.ownerOf([spelled], "BANK NIZWA", "005") == main.id)
    }

    @Test func anAccountKeptUnderTheWrongDigitsByAMergeTakesTheOnesItsMessagesEndWith() throws {
        let main = try single(AccountDiscovery.propose(oneLine))
        let wrong = with(main) { $0.last4 = "0350"; $0.aliases = ["005"] }
        #expect(AccountDiscovery.renumbered([wrong], oneLine) == [main.id: "005"])
        #expect(AccountDiscovery.renumbered([with(main) { $0.aliases = ["4410"] }], oneLine).isEmpty)
    }

    @Test func anAccountMadeFromWhereAMaskedNumberStartsFoldsIntoWhereItEnds() throws {
        let withHead = oneLine.map { $0.accountTail == "005" ? with($0) { $0.head = "00350" } : $0 }
        let main = try single(AccountDiscovery.propose(withHead))
        let phantom = with(main) {
            $0.id = "acc_phantom"; $0.last4 = "0350"; $0.name = "Savings"; $0.openingAtMillis = base - hours(100)
        }
        #expect(AccountDiscovery.foreignAccounts([main, phantom], withHead) == ["acc_phantom": main.id])
        // A number some message does end with, with a balance of its own while the main
        // account is in use, is an account of its own.
        let quoted = withHead + [seen("0350", 50_000, 3, -1_000, line: 2)]
        #expect(AccountDiscovery.foreignAccounts([main, phantom], quoted).isEmpty)
    }

    @Test func anAccountReadFromANumberNoMessageQuotesAnyMoreGoesBackToTheRealOne() throws {
        let main = try single(AccountDiscovery.propose(oneLine))
        let founding = oneLine[1]
        let misread = with(main) {
            $0.id = "acc_misread"; $0.last4 = "0350"
            $0.openingBalanceMinor = founding.balanceMinor!; $0.openingAtMillis = founding.atMillis + 1
        }
        #expect(AccountDiscovery.foreignAccounts([main, misread], oneLine) == ["acc_misread": main.id])
        let other = with(misread) { $0.id = "acc_other"; $0.openingAtMillis = base - hours(100) }
        #expect(AccountDiscovery.foreignAccounts([main, other], oneLine).isEmpty)
    }

    @Test func digitsFoldedIntoAnAccountRouteToItFromThenOn() {
        let a = with(account("a", "005", sender: "BANK NIZWA")) { $0.aliases = ["4410"] }
        #expect(AccountDiscovery.routeTo([a, account("b", "0038", sender: "BANK NIZWA")], "BANK NIZWA", "4410") == "a")
        #expect(AccountDiscovery.ownerOf([a], "bank nizwa", "4410") == "a")
    }

    @Test func aCardsDigitsNeverBecomeAnAccount() {
        let existing = AccountDiscovery.propose([obs("BankMuscat", "0019", 350_250, base, -12_500)])
        let card = AccountDiscovery.Observation("BankMuscat", "4321", "OMR", 340_000, base + hours(2), -2_000, tailIsCard: true)
        #expect(AccountDiscovery.proposeMissing(existing, [card]).isEmpty)
        #expect(AccountDiscovery.routeTo(existing, "BankMuscat", "4321", tailIsCard: true) == existing[0].id)
    }

    @Test func withNothingKnownYetItIsAnOrdinaryFirstDiscovery() {
        let added = AccountDiscovery.proposeMissing([], [obs("BankMuscat", "0019", 350_250, base, -12_500)])
        #expect(added.map(\.last4) == ["0019"])
    }

    // ── the balance that comes out the other end ──

    func txn(_ id: String, _ amount: Int64, _ at: Int64, _ type: TxnType, from: String? = nil, to: String? = nil) -> Txn {
        Txn(id: id, atMillis: at, amountMinor: amount, currency: "OMR", type: type, fromAccountId: from,
            toAccountId: to, merchant: nil, sender: "BankMuscat", body: "test", categoryId: "other",
            categorySource: "auto", confidence: 100)
    }

    @Test func balanceCountsOnlyWhatHappenedAfterTheOpeningMoment() {
        let account = Account(id: "acc_a", name: "Main", bankName: "Bank Muscat", last4: "1234", currency: "OMR",
                              openingBalanceMinor: 350_250, openingAtMillis: base)
        let txns = [
            txn("before", 99_000, base - hours(1), .EXPENSE, from: "acc_a"),
            txn("out", 10_000, base + hours(1), .EXPENSE, from: "acc_a"),
            txn("in", 4_000, base + hours(2), .INCOME, to: "acc_a"),
            txn("elsewhere", 50_000, base + hours(3), .EXPENSE, from: "acc_b"),
        ]
        #expect(AccountDiscovery.balanceOf(account, txns) == 344_250)
    }

    @Test func aTransferMovesMoneyOutOfOneAccountAndIntoTheOther() {
        let a = Account(id: "acc_a", name: "Main", bankName: "B", last4: nil, currency: "OMR",
                        openingBalanceMinor: 100_000, openingAtMillis: base)
        let b = with(a) { $0.id = "acc_b"; $0.name = "Savings"; $0.openingBalanceMinor = 0 }
        let transfer = txn("t", 30_000, base + hours(1), .TRANSFER, from: "acc_a", to: "acc_b")
        #expect(AccountDiscovery.balanceOf(a, [transfer]) == 70_000)
        #expect(AccountDiscovery.balanceOf(b, [transfer]) == 30_000)
    }

    @Test func bankSenderRecognitionCoversBrandsThatOmitTheWordBank() {
        #expect(Banks.looksLikeBank("BankMuscat"))
        #expect(Banks.looksLikeBank("NBO"))
        #expect(Banks.looksLikeBank("بنك نزوى"))
        #expect(!Banks.looksLikeBank("Talabat"))
    }

    @Test func ahliIslamicIsReadHoweverItsNameIsWritten() {
        for sender in ["ahliislamic", "AHLIISLAMIC", "AhliIslamic", "Ahli Islamic"] {
            #expect(Banks.looksLikeBank(sender), "\(sender)")
            #expect(Banks.displayName(sender) == "Ahli Islamic", "\(sender)")
        }
        #expect(Banks.displayName("AhliBank") == "Ahli Bank")
    }

    @Test func aShortBrandAcronymDoesNotFireInsideAnOrdinaryName() {
        #expect(!Banks.looksLikeBank("Makasib"))
        #expect(Banks.displayName("Makasib") == "Makasib")
        #expect(Banks.looksLikeBank("SIB"))
        #expect(Banks.displayName("SIB") == "Sharjah Islamic Bank")
    }

    @Test func sendersThatAreNotBanksAndQuoteNoBalanceGetNoAccount() {
        let accounts = AccountDiscovery.propose([
            obs("Ooredoo", nil, nil, base, -5_000),
            obs("Omantel", nil, nil, base, -3_000),
            obs("BankMuscat", nil, 350_250, base, -12_500),
        ])
        #expect(accounts.map(\.bankName) == ["Bank Muscat"])
    }

    @Test func anUnrecognisedSenderThatQuotesBalancesIsStillTreatedAsABank() {
        #expect(AccountDiscovery.propose([obs("MyLocalCU", "1234", 90_000, base, -1_000)]).map(\.last4) == ["1234"])
    }

    // ── routing a message to one of them ──

    func account(_ id: String, _ tail: String?, sender: String = "BankMuscat") -> Account {
        Account(id: id, name: tail.map { "Account ···\($0)" } ?? "Main", bankName: "Bank Muscat", last4: tail,
                currency: "OMR", openingBalanceMinor: 0, openingAtMillis: base, senderIds: [sender])
    }

    @Test func aQuotedTailWinsOverEverythingElse() {
        let accounts = [account("a", "0019"), account("b", "0022"), account("c", nil)]
        #expect(AccountDiscovery.routeTo(accounts, "BankMuscat", "0022") == "b")
    }

    @Test func aMessageNamingNoAccountGoesToTheSendersUntailedAccount() {
        let accounts = [account("a", "0019"), account("b", "0022"), account("c", nil)]
        #expect(AccountDiscovery.routeTo(accounts, "BankMuscat", nil) == "c")
    }

    @Test func aSenderWithOneAccountTakesEverythingItSends() {
        #expect(AccountDiscovery.routeTo([account("a", "0019")], "BankMuscat", nil) == "a")
    }

    @Test func severalTailedAccountsAndNoUntailedOneStaysUnrouted() {
        #expect(AccountDiscovery.routeTo([account("a", "0019"), account("b", "0022")], "BankMuscat", nil) == nil)
    }

    @Test func anotherBanksMessageIsNotRoutedToThisOne() {
        #expect(AccountDiscovery.routeTo([account("a", nil, sender: "BankMuscat")], "Meethaq", nil) == nil)
    }

    // ── how an account is named ──

    @Test func aDiscoveredAccountIsNamedAfterItsBankAndLastDigits() {
        let accounts = AccountDiscovery.propose([obs("BankMuscat", "0019", 350_250, base, -12_500)])
        #expect(accounts.count == 1)
        #expect(accounts[0].name == "")
        #expect(accounts[0].displayName == "Bank Muscat · 0019")
    }

    // ── a sender that holds none of your accounts ──

    @Test func onlyASenderThatHoldsOneOfYourAccountsCanMoveYourMoney() {
        let accounts = [Account(id: "acc_a", name: "", bankName: "Bank Muscat", last4: "0019", currency: "OMR",
                                openingBalanceMinor: 0, openingAtMillis: base, senderIds: ["bank muscat"])]
        #expect(AccountDiscovery.isKnownSender(accounts, "bank muscat"))
        #expect(AccountDiscovery.isKnownSender(accounts, "Bank Muscat"))
        #expect(!AccountDiscovery.isKnownSender(accounts, "Oman TV"))
        #expect(!AccountDiscovery.isKnownSender(accounts, "Ooredoo"))
        #expect(!AccountDiscovery.isKnownSender(accounts, ""))
    }

    // ── one bank, spelled several ways ──

    @Test func aBankThatVariesHowItSpellsItsSenderIsStillOneAccount() {
        let accounts = AccountDiscovery.propose([
            obs("BankMuscat", "1234", 350_250, base, -12_500),
            obs("BANKMUSCAT", "1234", 340_000, base + hours(1), -10_250),
            obs("bankmuscat", "1234", 330_000, base + hours(2), -10_000),
        ])
        #expect(accounts.map(\.last4) == ["1234"])
    }

    @Test func everyProposedAccountHasAnIdOfItsOwn() {
        let accounts = AccountDiscovery.propose([
            obs("BankMuscat", nil, 350_250, base, -12_500),
            obs("BANKMUSCAT", nil, 340_000, base + hours(1), -10_250),
            obs("Bank Muscat", nil, 330_000, base + hours(2), -10_000),
            obs("NBO", "1111", 40_000, base, -500),
            obs("nbo", "1111", 39_500, base + hours(1), -500),
        ])
        #expect(accounts.count == Set(accounts.map(\.id)).count)
    }

    @Test func aSenderThatDiffersOnlyBySurroundingSpaceIsOneAccount() {
        let accounts = AccountDiscovery.propose([
            obs("NBO", "1111", 40_000, base, -500),
            obs(" NBO ", "1111", 39_500, base + hours(1), -500),
        ])
        #expect(accounts.count == 1)
    }

    // iOS only: wallets are shown as wallets.
    @Test func aWalletsAccountShowsAsAWalletUntilTheUserPicksAKind() {
        #expect(Banks.isWallet("Thawani Pay"))
        #expect(Banks.isWallet("ThawaniPay"))
        #expect(Banks.isWallet("Example Wallet"))
        #expect(!Banks.isWallet("Bank Muscat"))
        #expect(!Banks.isWallet("Example Pay"))

        func account(_ bank: String, senders: Set<String> = [], kind: AccountKind = .CURRENT) -> Account {
            Account(id: "acc_1", name: "", bankName: bank, last4: "1234", currency: "OMR",
                    openingBalanceMinor: 0, openingAtMillis: 0, senderIds: senders, kind: kind)
        }
        #expect(account("Thawani Pay").shownKind == .WALLET)
        #expect(account("", senders: ["ThawaniPay"]).shownKind == .WALLET)
        #expect(account("Bank Muscat").shownKind == .CURRENT)
        #expect(account("Thawani Pay", kind: .CARD).shownKind == .CARD)
        #expect(account("Bank Muscat", kind: .SAVINGS).shownKind == .SAVINGS)
    }

}
