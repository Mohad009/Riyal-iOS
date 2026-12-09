import Testing
import Foundation
@testable import RiyalEngine

/// SmsParserTest.kt, translated. The parser is pure, so the whole read-classify pipeline
/// is verified here against made-up messages in the shapes Omani banks send. The
/// Categorizer cases live in CategorizerTests.
@Suite struct SmsParserTests {

    let expense = Prefs.DEFAULT_EXPENSE_KEYWORDS
    let income = Prefs.DEFAULT_INCOME_KEYWORDS
    var parser: SmsParser { SmsParser(expenseKeywords: expense, incomeKeywords: income, defaultCurrency: "OMR") }

    func parsed(_ body: String) throws -> SmsParser.Parsed {
        try #require(parser.parse(body).parsed, "expected Parsed, got \(parser.parse(body))")
    }

    func merchantOf(_ body: String) throws -> String? { try parsed(body).merchant }

    @Test func withdrawalParsesBalanceExcludedMerchantFound() throws {
        let r = try parsed("Withdrawal of RO 12.500 from a/c ...1234 at LULU HYPERMARKET MUSCAT on 02/07/26. Avl Bal RO 350.250")
        #expect(r.direction == .EXPENSE)
        #expect(r.amountMinor == 12500)
        #expect(r.currency == "OMR")
        #expect(r.merchant?.contains("LULU") == true)
    }

    @Test func moneyThatArrivedIsNotRecordedAsMoneyThatLeft() throws {
        let r = try parsed(
            "عزيزي الزبون، لقد استلمت OMR 2.000 من MOHAMMED ABDULLAH في حسابك " +
                "0630XXXXXXXX0001 باستخدام خدمات الدفع عبر الهاتف النقال/ المحفظة " +
                "الإلكترونية. رصيدك الحالي هو OMR 5.495")
        #expect(r.direction == .INCOME)
        #expect(r.amountMinor == 2_000)
    }

    @Test func aServiceNoticeIsNotAQuestionForTheUser() {
        let notices = [
            "عزيزي الزبون ، لقد قمت بإلغاء تفعيل خدمات الدفع عبر الهاتف النقال بنجاح. " +
                "في حالة رغبتك في إعادة التفعيل ، يرجى تسجيل الدخول إلى تطبيق بنك مسقط.",
            "عزيزي الزبون ، لقد قمت بتفعيل خدمات الدفع بواسطة الهاتف النقال بنجاح.",
            "This is to remind you that your National Payment Debit Card Maal for the " +
                "A/C ending with 0022 is ready to collect from Bahla Branch.",
        ]
        for n in notices { #expect(parser.parse(n).skipped != nil, "\(n)") }
    }

    @Test func aRealPaymentIsStillRead() {
        #expect(parser.parse(
            "تم خصم 3.400 OMR من حسابك رقم 0630XXXXXXXX0001 بإستخدام بطاقة الخصم " +
                "المباشر في 5842-Al Fatah Food Com LLC B بتاريخ 12/08/2026 19:02:41.").parsed != nil)
    }

    // ── merchants in Arabic ──

    @Test func aCardPurchaseNamesTheShopAfterFiWithoutItsTillNumber() throws {
        #expect(try merchantOf(
            "تم خصم 3.400 OMR من حسابك رقم 0630XXXXXXXX0001 بإستخدام بطاقة الخصم " +
                "المباشر في 5842-Al Fatah Food Com LLC B بتاريخ 12/08/2026 19:02:41. " +
                "رصيدك الحالي هو 45.200 OMR.") == "Al Fatah Food Com LLC B")
    }

    @Test func moneySentNamesThePersonAfterIla() throws {
        #expect(try merchantOf(
            "عزيزي الزبون، لقد قمت بإرسال OMR 5.000 إلى MD REPON من حسابك " +
                "0630XXXXXXXX0001 باستخدام خدمات الدفع عبر االهاتف النقال/ المحفظة " +
                "الإلكترونية. رقم المعاملةMTHQ123. رصيدك الحالي هو OMR 40.200.") == "MD REPON")
    }

    @Test func moneyReceivedNamesTheSenderAfterMin() throws {
        #expect(try merchantOf(
            "عزيزي الزبون، لقد استلمت OMR 12.000 من SUHAIB MOHAMMED في حسابك " +
                "0427XXXXXXXX0019 باستخدام خدمات الدفع عبر الهاتف النقال/ المحفظة " +
                "الإلكترونية. رقم المعاملةBMCT456. رصيدك الحالي هو OMR 52.200.") == "SUHAIB MOHAMMED")
    }

    @Test func aMessageThatOnlyNamesItsChannelGivesTheChannel() throws {
        #expect(try merchantOf(
            "تم خصم 20.000 OMR من حسابك رقم  0630XXXXXXXX0001بتاريخ 26/08/2026 " +
                "13:41:05عن طريق MBI.رصيدك الحالي في الحساب هو 150.500 OMR.") == "MBI")
    }

    @Test func theBalanceIsNeverMistakenForAMerchant() throws {
        let m = try merchantOf(
            "تم خصم 20.000 OMR من حسابك رقم  0630XXXXXXXX0001بتاريخ 26/08/2026 " +
                "13:41:05عن طريق MBI.رصيدك الحالي في الحساب هو 150.500 OMR.")
        #expect(m == nil || !m!.contains("حساب"))
    }

    @Test func anEnglishMessageKeepsTheNameItAlwaysHad() throws {
        #expect(try merchantOf(
            "Dear Customer, You have sent OMR 8.000 to SUHAIB MOHAMMED from your " +
                "a/c 0427XXXXXXXX0019 on 26/08/2026 13:41:05 using Mobile Payment " +
                "services. Txn Id BMCT789. Avl Bal OMR 44.200.") == "SUHAIB MOHAMMED")
    }

    @Test func aMessageThatNamesNobodyInventsNobody() throws {
        #expect(try merchantOf(
            "OMR 12.500 is debited from your a/c 0427XXXXXXXX0019 on 28/08/2026 " +
                "14:05:11. New Available Balance is OMR 340.750.") == nil)
    }

    @Test func depositWithThousandsSeparatorParses() throws {
        let r = try parsed("Deposit of OMR 1,250.000 to your account XX5678. Avl Bal OMR 1,600.000")
        #expect(r.direction == .INCOME)
        #expect(r.amountMinor == 1_250_000)
        #expect(r.currency == "OMR")
    }

    @Test func arabicMessageWithArabicDigitsParses() throws {
        let r = try parsed("تم سحب مبلغ ر.ع ٢٥٫٥٠٠ من حسابك لدى LULU")
        #expect(r.direction == .EXPENSE)
        #expect(r.amountMinor == 25_500)
        #expect(r.currency == "OMR")
    }

    @Test func messageWithoutKeywordIsSkippedUnread() {
        #expect(parser.parse("Your OTP code is 1234. Do not share it with anyone.").skipped != nil)
    }

    @Test func keywordWithoutAmountGoesToReview() {
        #expect(parser.parse("Withdrawal request received for your account").needsReview?.reason == ReviewReason.NO_AMOUNT)
    }

    @Test func balanceOnlyAmountGoesToReview() {
        #expect(parser.parse("Withdrawal alert. Avl Bal RO 100.000").needsReview?.reason == ReviewReason.BALANCE_ONLY)
    }

    @Test func bareAmountFallsBackToDefaultCurrencyWithLowerConfidence() throws {
        let r = try parsed("Deposited 100.000 into your wallet")
        #expect(r.direction == .INCOME)
        #expect(r.amountMinor == 100_000)
        #expect(r.currency == "OMR")
        #expect(r.confidence < 100)
    }

    @Test func sarUsesTwoDecimals() throws {
        let r = try parsed("Withdrawal of SAR 50.00 at STARBUCKS RIYADH")
        #expect(r.amountMinor == 5_000)
        #expect(r.currency == "SAR")
    }

    @Test func debitedAndCreditedWordingIsCaughtByDefaultGate() throws {
        let debit = try parsed("Your a/c XX1234 debited OMR 4.200 at OOMCO SEEB on 03/07/26. Bal OMR 88.000")
        #expect(debit.direction == .EXPENSE)
        #expect(debit.amountMinor == 4_200)

        let credit = try parsed("Your account has been credited with OMR 500.000 from MOD PAYROLL")
        #expect(credit.direction == .INCOME)
        #expect(credit.amountMinor == 500_000)

        let purchase = try parsed("Purchase of OMR 2.500 at TALABAT with card ending 9876")
        #expect(purchase.direction == .EXPENSE)
    }

    @Test func moneyFormatsOmrWithBaisa() {
        #expect(Money.format(12_500, "OMR") == "OMR 12.500")
        #expect(Money.format(350, "USD") == "USD 3.50")
        #expect(Money.toMinor(Decimal(string: "1.5")!, "OMR") == 1_500)
        #expect(Money.decimalsFor("OMR") == 3)
        #expect(Money.decimalsFor("USD") == 2)
    }

    // ── advertising is not a transaction ──

    @Test func aPrizeDrawAdvertIsNotMoneyLeavingYourAccount() {
        let body = "Dear Customer, Be among the winners of a total cash prize worth " +
            "OMR 2,250 with Meethaq Mobile & Internet Banking! Register, pay bills or " +
            "purchase a gift card. T&Cs apply."
        #expect(parser.parse(body).skipped != nil, "advert must not become a transaction")
    }

    @Test func aSalaryTransferOfferIsNotIncome() {
        let body = "Dear customer, Transfer your salary to Meethaq & get a 15% cash " +
            "bonus with a minimum salary transfer of just OMR 500. Valid till 31 July 2026. " +
            "T&Cs apply."
        #expect(parser.parse(body).skipped != nil, "advert must not become income")
    }

    @Test func aRealDebitIsStillReadEvenThoughBanksAdvertiseFromTheSameSender() throws {
        let r = try parsed("OMR 88.425 is debited from your a/c 0427XXXXXXXX0019 on " +
            "23/07/2026 12:36:06. New Available Balance is OMR 0.000.")
        #expect(r.amountMinor == 88_425)
    }

    @Test func aStationWhoseNameEndsInTwinIsNotAnAdvert() throws {
        let r = try parsed("تم خصم 2.000 OMR من حسابك رقم 0630XXXXXXXX0001 " +
            "بإستخدام بطاقة الخصم المباشر في 655185-OMAN OIL KUMAILIA TWIN MUSC " +
            "بتاريخ 2026/10/06 13:45:56. رصيدك الحالي هو 1.015 OMR.")
        #expect(r.direction == .EXPENSE)
        #expect(r.amountMinor == 2_000)
        #expect(r.merchant?.contains("KUMAILIA TWIN") == true)
    }

    @Test func anAdvertThatReallyDoesSayWinIsStillDropped() {
        #expect(parser.parse("Top up or renew your plan to win the latest iPhone! " +
            "Pay OMR 15.000 and enter the draw.").skipped != nil)
    }

    @Test func anArabicAdvertWordStillMatchesWithTheArticleAttached() {
        #expect(parser.parse("اسحب أو ادفع واربح! الجائزة الكبرى 500.000 OMR.").skipped != nil)
    }

    // ── the bank's own transaction time ──

    @Test func theBanksTimestampIsReadFromTheBody() throws {
        let a = try parsed("تم خصم 500.000 OMR من حسابك رقم  0630XXXXXXXX0001بتاريخ " +
            "2026/07/23 10:21:53عن طريق MBI.رصيدك الحالي في الحساب هو 0.170 OMR.")
        let b = try parsed("تم إيداع 500.000 OMR إلى حسابك رقم  0630XXXXXXXX0003بتاريخ " +
            "2026/07/23 10:21:53عن طريق MBI.رصيدك الحالي في الحساب هو 660.265 OMR.")
        #expect(a.bankStamp == "2026/07/23 10:21:53")
        #expect(a.bankStamp == b.bankStamp)
    }

    @Test func aTvPrizeDrawIsNotTheBiggestExpenseOfYourLife() {
        let body = "برنامج البيت عبر تلفزيون سلطنة عُمان يمنحكم فرصة الفوز بالسيارة " +
            "الثانية اليوم 26/3 بالإضافة الى جوائز نقدية تصل الى 60,000 ر.ع " +
            "للمشاركة في السحب أرسل \"البيت\" إلى 91794 525 بيسة للرسالة"
        #expect(parser.parse(body).skipped != nil)
    }

    // ── a bank also texts about money that did not move ──

    @Test func aPaymentRequestIsNotIncome() {
        let body = "Dear Customer, You have received a payment request of OMR 2.0 from " +
            "SUHAIB MOHAMMED. Txn Id BMCT013392425587. Please login to accept/reject the payment."
        #expect(parser.parse(body).skipped != nil)
    }

    @Test func aCancelledStandingOrderIsNotAPayment() {
        #expect(parser.parse("عزيزي الزبون، تم حذف طلبك لأوامر الدفع الدائمة ACH Payment بنجاح.").skipped != nil)
    }

    @Test func oneMessageNamingBothAccountsIsATransfer() throws {
        let r = try parsed("OMR 196.850 is debited from your A/C 0372XXXXXXXX0038 and credited " +
            "to your A/C 0372XXXXXXXX0022 on 31/12/2025 10:12:10.")
        #expect(r.amountMinor == 196_850)
        #expect(r.selfTransferTo == "0022")
    }

    @Test func anOrdinaryDebitNamesNoSecondAccount() throws {
        let r = try parsed("OMR 12.500 is debited from your a/c 0372XXXXXXXX0022 on 13/06/2024 " +
            "14:32:46. New Available Balance is OMR 1.036.")
        #expect(r.selfTransferTo == nil)
    }

    @Test func oneShopWrittenInTwoLanguagesIsOneName() throws {
        let arabic = try parsed("تم خصم OMR 25.000 من حسابك 0630XXXXXXXX0001 إلى ALIS SALIM. رصيدك OMR 120.500")
        let english = try parsed("OMR 25.000 debited to ALIS SALIM in a/c 0630XXXXXXXX0022. Avl Bal OMR 120.500")
        #expect(arabic.merchant == "ALIS SALIM")
        #expect(english.merchant == "ALIS SALIM")
    }

    @Test func aConnectorInsideTheNameIsPartOfTheName() throws {
        #expect(try parsed("Purchase of RO 4.500 at MADE IN OMAN STORE on 02/07/26").merchant == "MADE IN OMAN STORE")
    }

    // ── a message with an amount but no word saying which way it went ──

    @Test func aCardUsedForAnAmountReachesReviewInsteadOfVanishing() throws {
        let r = parser.parse("Your card ending XXXX7777 was used for OMR 5.500 at LULU HYPERMARKET on 02/09/26")
        let review = try #require(r.needsReview, "expected NeedsReview, got \(r)")
        #expect(review.amountMinor == 5500)
        #expect(review.currency == "OMR")
        #expect(review.reason.contains("direction"))
    }

    @Test func theWordsOfferedAreTheOnesABankPutBeforeTheAmount() throws {
        let r = try #require(parser.parse(
            "Your card ending XXXX7777 was used for OMR 5.500 at LULU HYPERMARKET on 02/09/26").needsReview)
        #expect(r.suggestedWords.contains("used for"), "offered \(r.suggestedWords)")
        #expect(!r.suggestedWords.contains("for"), "offered \(r.suggestedWords)")
        #expect(!r.suggestedWords.contains { $0.contains("xxxx") }, "offered \(r.suggestedWords)")
    }

    @Test func aWordAlreadyInTheGateIsNotOfferedAgain() throws {
        let r = try #require(parser.parse("An amount of OMR 3.000 applied to your card XXXX1234").needsReview)
        #expect(!r.suggestedWords.contains { expense.contains($0) || income.contains($0) })
    }

    @Test func anAdvertWithAnAmountIsStillDroppedNotQueued() {
        let r = parser.parse("Win a prize worth OMR 2,250 in our summer draw!")
        #expect(r.skipped != nil, "expected Skipped, got \(r)")
    }

    @Test func aDeclinedCardIsStillDroppedNotQueued() {
        let r = parser.parse("Your transaction of OMR 12.000 was declined at LULU")
        #expect(r.skipped != nil, "expected Skipped, got \(r)")
    }

    @Test func aMessageWithSeveralAmountsAndNoKeywordIsNotWorthAskingAbout() {
        let r = parser.parse("Statement: OMR 12.000, OMR 4.500 and OMR 8.250 this month")
        #expect(r.skipped != nil, "expected Skipped, got \(r)")
    }

    @Test func chatWithNoAmountAtAllStaysSkipped() {
        #expect(parser.parse("Hi, are we still meeting tomorrow?").skipped != nil)
    }

    @Test func aPaymentAnnouncedAsReleasedIsNotMoneyArriving() {
        let notice = "Local Third Party Transfer of OMR 10.000 with Ref. 123456789012 has been " +
            "released from Example Bank by order of EXAMPLE TRADING on 28/07/2026"
        #expect(parser.parse(notice).skipped != nil)
        #expect(parser.parseAs(notice, .INCOME) == nil)
        #expect(parser.parse("OMR 10.000 credited to your a/c ####1234 by order of EXAMPLE TRADING").parsed != nil)
    }
}

/// SubRiyalAmountTest.kt: amounts under one riyal written ".543 OMR", in either script,
/// and "543. OMR" as ".543" looks right to left.
@Suite struct SubRiyalAmountTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")

    func parsed(_ body: String) throws -> SmsParser.Parsed {
        try #require(parser.parse(body).parsed, "expected Parsed, got \(parser.parse(body))")
    }

    func payment(_ amount: String, balance: String = "12.250") -> String {
        "عزيزي المستخدم ، تم استخدام بطاقة موجب الخاصة بك رقم 1111XXXXXXXX1234 " +
            "لدفع مبلغ \(amount) OMR  إلى EXAMPLE CAFE بتاريخ 03/02/2026. " +
            "الرصيد المتاح لديك هو \(balance) OMR ر.ع."
    }

    @Test func anAmountUnderARiyalKeepsItsPoint() throws {
        let p = try parsed(payment(".543"))
        #expect(p.amountMinor == 543)
        #expect(p.currency == "OMR")
        #expect(p.balanceMinor == 12_250)
    }

    @Test func inArabicDigits() throws {
        let p = try parsed(payment("٫٥٤٣", balance: "١٢٫٢٥٠"))
        #expect(p.amountMinor == 543)
        #expect(p.balanceMinor == 12_250)
    }

    @Test func withThePointAfterTheDigits() throws {
        #expect(try parsed(payment("543.")).amountMinor == 543)
    }

    @Test func inArabicDigitsWithThePointAfterThem() throws {
        #expect(try parsed(payment("٥٤٣٫")).amountMinor == 543)
    }

    @Test func halfARiyalIsNotFiveHundred() throws {
        #expect(try parsed(payment(".500")).amountMinor == 500)
        #expect(try parsed(payment("500.")).amountMinor == 500)
    }

    @Test func aBalanceUnderARiyal() throws {
        #expect(try parsed(payment("4.500", balance: ".250")).balanceMinor == 250)
    }

    @Test func theCurrencyFirst() throws {
        #expect(try parsed("Dear Customer, your Mojab Card XX1234 was charged OMR .500 for annual fees on 10-02-2026.").amountMinor == 500)
    }

    @Test func aWalletCheckOfNothingIsStillNothing() {
        let check = payment(".00").replacingOccurrences(of: "OMR  إلى", with: "USD  إلى")
        #expect(parser.parse(check).skipped != nil)
    }

    @Test func wholeRiyalsAndAmountsWithTheirPointAreLeftAsTheyAre() throws {
        #expect(try parsed(payment("5")).amountMinor == 5_000)
        #expect(try parsed(payment("4.500")).amountMinor == 4_500)
        #expect(try parsed(payment("1,234.500")).amountMinor == 1_234_500)
    }

    @Test func aReferenceIsNotAnAmount() throws {
        let p = try parsed("Ref.123 paid OMR 5.000 to EXAMPLE CAFE")
        #expect(p.amountMinor == 5_000)
        #expect(p.merchant == "EXAMPLE CAFE")
    }

    @Test func aFullStopBeforeTheNextAmountStaysAFullStop() throws {
        #expect(try parsed("تم خصم 100. OMR 5.000 من حسابك").amountMinor == 5_000)
        #expect(parser.parseAs("تم خصم 100. OMR 5.000 من حسابك", .EXPENSE)?.amountMinor == 5_000)
    }
}

/// ForeignPurchaseTest.kt, the parser half. The sign-drawing half (`withCurrencySigns`)
/// is UI and moves with `MoneyText` in M5.
@Suite struct ForeignPurchaseTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")

    func parsed(_ body: String) throws -> SmsParser.Parsed {
        try #require(parser.parse(body).parsed, "expected Parsed, got \(parser.parse(body))")
    }

    let steam = "Purchase of USD 9.99 at STEAMGAMES.COM with card ending 1234 on 12/10/2026. Avl Bal OMR 120.500"

    @Test func aPurchaseQuotedOnlyInDollarsIsReadInDollars() throws {
        let r = try parsed(steam)
        #expect(r.currency == "USD")
        #expect(r.amountMinor == 999)
    }

    @Test func theBalanceIsReadInItsOwnCurrency() throws {
        let r = try parsed(steam)
        #expect(r.balanceCurrency == "OMR")
        #expect(r.balanceMinor == 120_500)
    }

    @Test func usDollarWrittenUSDollarSignIsADollar() throws {
        let r = try parsed("Purchase of US$ 4.99 at GOOGLE PLAY with card ending 1234")
        #expect(r.currency == "USD")
        #expect(r.amountMinor == 499)
    }

    @Test func whenBothFiguresAreGivenTheRialOneIsWhatLeftTheAccount() throws {
        let r = try parsed("Purchase of USD 9.99 (OMR 3.912) at STEAMGAMES.COM on 12/10/2026")
        #expect(r.currency == "OMR")
        #expect(r.amountMinor == 3_912)
    }

    @Test func aRialPurchaseIsUntouched() throws {
        let r = try parsed("Purchase of OMR 2.500 at TALABAT with card ending 9876")
        #expect(r.currency == "OMR")
        #expect(r.amountMinor == 2_500)
    }
}

/// ThawaniPayFormatTest.kt: a wallet's card alerts, made-up shops, figures and digits.
@Suite struct ThawaniPayFormatTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")

    @Test func theSenderIsReadAsABank() {
        #expect(Banks.looksLikeBank("Thawani Pay"))
        #expect(Banks.displayName("Thawani Pay") == "Thawani Pay")
    }

    func parsed(_ body: String) throws -> SmsParser.Parsed {
        try #require(parser.parse(body).parsed, "expected Parsed, got \(parser.parse(body))")
    }

    let purchase = "عزيزي المستخدم ، تم استخدام بطاقة موجب الخاصة بك رقم 1111XXXXXXXX1234 " +
        "لدفع مبلغ 4.500 OMR  إلى EXAMPLE CAFE AND TRADIN بتاريخ 03/02/2026. " +
        "الرصيد المتاح لديك هو 12.250 OMR ر.ع."

    let subscription = "عزيزي المستخدم ، تم استخدام بطاقة موجب الخاصة بك رقم 1111XXXXXXXX1234 " +
        "لدفع مبلغ 9.99 USD  إلى EXAMPLE* STREAM SUB   + بتاريخ 05/02/2026. " +
        "الرصيد المتاح لديك هو 8.405 OMR ر.ع."

    let walletCheck = "عزيزي المستخدم ، تم استخدام بطاقة موجب الخاصة بك رقم 1111XXXXXXXX1234 " +
        "لدفع مبلغ .00 USD  إلى Example Wallet Servic  بتاريخ 06/02/2026. " +
        "الرصيد المتاح لديك هو 8.405 OMR ر.ع."

    let fee = "Dear Customer, your Mojab Card XX1234 was charged OMR 2.15 for annual fees " +
        "on 10-02-2026 21:40. Thank you for using Thawani."

    let topUp = "تم إضافة مبلغ  5.0 OMR إلى بطاقة موجب الخاصة بك XX1234 " +
        "بتاريخ 12-02-2026 18:05. رصيدك المتاح هو 11.255 OMR ."

    @Test func aPaymentReadsItsAmountShopAndBalance() throws {
        let p = try parsed(purchase)
        #expect(p.direction == .EXPENSE)
        #expect(p.amountMinor == 4_500)
        #expect(p.currency == "OMR")
        #expect(p.merchant == "EXAMPLE CAFE AND TRADIN")
        #expect(p.balanceMinor == 12_250)
        #expect(p.balanceCurrency == "OMR")
    }

    @Test func aPaymentInDollarsKeepsTheDollarsAndDropsTheTrailingPlus() throws {
        let p = try parsed(subscription)
        #expect(p.direction == .EXPENSE)
        #expect(p.amountMinor == 999)
        #expect(p.currency == "USD")
        #expect(p.merchant == "EXAMPLE* STREAM SUB")
        #expect(p.balanceMinor == 8_405)
        #expect(p.balanceCurrency == "OMR")
    }

    @Test func aZeroChargeCheckingTheCardIsNotAskedAbout() {
        #expect(parser.parse(walletCheck).skipped != nil)
    }

    @Test func theYearlyFeeIsSpendingOnTheCard() throws {
        let p = try parsed(fee)
        #expect(p.direction == .EXPENSE)
        #expect(p.amountMinor == 2_150)
        #expect(p.currency == "OMR")
        #expect(p.accountTail == "1234")
        #expect(p.tailIsCard)
    }

    @Test func aTopUpIsMoneyInWithTheBalanceAfterIt() throws {
        let p = try parsed(topUp)
        #expect(p.direction == .INCOME)
        #expect(p.amountMinor == 5_000)
        #expect(p.currency == "OMR")
        #expect(p.balanceMinor == 11_255)
    }
}
