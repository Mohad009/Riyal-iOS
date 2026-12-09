import Testing
import Foundation
@testable import RiyalEngine

/// BankNizwaFormatTest.kt, translated: Arabic alerts in the bank's own shape with made-up
/// shops, figures and digits. Purchases put the shop where the account number usually
/// goes, withdrawals mask the account with "#", and the card network's
/// name\city\country field is pasted in as it is.
@Suite struct BankNizwaFormatTests {

    let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                           incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")

    func parsed(_ body: String) throws -> SmsParser.Parsed {
        try #require(parser.parse(body).parsed, "expected Parsed, got \(parser.parse(body))")
    }

    let purchase = "تم خصم 2.750 ر.ع من حسابك رقم CAFE NOVA\\AL MAABELA\\OM\\778812omaOMN " +
        "في 14-OCT , 09:12:40 الرصيد المتوفر هو 310.420 ر.ع"

    let withdrawal = "تم سحب 6.000 ر.ع من حساب رقم 005######00350 الى SALI####AHMD. " +
        "الرصيد المتوفر هو 304.420 ر.ع"

    @Test func aPurchaseReadsItsAmountBalanceAndShopAndNamesNoAccount() throws {
        let r = try parsed(purchase)
        #expect(r.direction == .EXPENSE)
        #expect(r.amountMinor == 2_750)
        #expect(r.balanceMinor == 310_420)
        #expect(r.merchant == "CAFE NOVA")
        #expect(r.accountTail == nil)
    }

    @Test func theCurrencyCanComeBeforeTheAmount() throws {
        let r = try parsed("تم خصم ر.ع 2.750 من حسابك رقم CAFE NOVA\\AL MAABELA\\OM\\ في 14-OCT , 09:12:40 " +
            "الرصيد المتوفر هو ر.ع 310.420")
        #expect(r.amountMinor == 2_750)
        #expect(r.balanceMinor == 310_420)
    }

    @Test func theDateAfterTheShopIsNeverTakenForTheShop() throws {
        let r = try parsed("تم خصم 1.100 ر.ع من حسابك رقم GREEN MART\\\\SEEB\\0 في 15-OCT , 19:15:37 " +
            "الرصيد المتوفر هو 303.320 ر.ع")
        #expect(r.merchant == "GREEN MART")
    }

    @Test func aMaskedAccountNumberGivesItsGroupsInNoParticularOrder() throws {
        let r = try parsed(withdrawal)
        #expect(Set(try #require(r.accountGroups)) == ["005", "00350"])
        #expect(r.amountMinor == 6_000)
        #expect(r.balanceMinor == 304_420)
        #expect(try parsed("Withdrawal of RO 1.000 from a/c XXXX 1234 at X").accountTail == "1234")
    }

    @Test func spacingInvisibleMarksAndFullWidthMasksGiveTheSameGroups() throws {
        let numbers = [
            "005 ###### 00350", "005  ###### 00350", "005 ### ### 00350", "005######00350",
            "00350\u{200E} ###### \u{200E}005", "\u{2066}00350######005\u{2069}",
            "005\u{FF03}\u{FF03}\u{FF03}\u{FF03}00350", "005\u{00A0}######\u{00A0}00350",
        ]
        for number in numbers {
            let r = try parsed("تم سحب 6.000 ر.ع من حساب رقم \(number) الى SALI####AHMD. الرصيد المتوفر هو 304.420 ر.ع")
            #expect(Set(r.accountGroups ?? []) == ["005", "00350"], "\(number.debugDescription)")
        }
    }

    @Test func aHiddenEndNamesNothing() throws {
        #expect(try parsed("تم سحب 6.000 ر.ع من حساب رقم 00350###### الى SALI. الرصيد المتوفر هو 304.420 ر.ع").accountTail == nil)
        #expect(try parsed("تم سحب 6.000 ر.ع من حساب رقم 00350 ###### الى SALI. الرصيد المتوفر هو 304.420 ر.ع").accountTail == nil)
    }

    @Test func aRefundThatRepeatsTheBranchWhereTheLastDigitsGoNamesNoAccount() throws {
        for number in ["00350 ###### 00350", "00350######00350"] {
            let r = try #require(parser.parseAs(
                "تم إسترجاع 2.600 ر.ع في حساب رقم \(number) من ANAS####SAIF. الرصيد المتوفر هو 542.006 ر.ع", .INCOME))
            #expect(r.accountTail == nil, "\(number)")
            #expect(r.accountGroups == nil, "\(number)")
            #expect(r.balanceMinor == 542_006)
        }
    }

    @Test func ofTwoAccountsInOneMessageTheOneWrittenAsYoursIsTheOneItIsAbout() throws {
        let r = try parsed("تم خصم 10.000 ر.ع للتحويل إلى حساب رقم 0123456784410 من حسابك رقم 005######00350 " +
            "الرصيد المتوفر هو 294.420 ر.ع")
        #expect(Set(r.accountGroups ?? []) == ["005", "00350"])
    }

    @Test func aMaskedNameIsOneTemplateWhateverTheLengthOfItsMask() {
        let a = "تم سحب 6.000 ر.ع من حساب رقم 00350######005 الى SALI####AHMD. الرصيد المتوفر هو 304.420 ر.ع"
        let b = "تم سحب 2.000 ر.ع من حساب رقم 00350######005 الى MOHA######KHALID. الرصيد المتوفر هو 302.420 ر.ع"
        #expect(Skeleton.of("BANK NIZWA", a) == Skeleton.of("BANK NIZWA", b))
    }

    @Test func purchasesAtDifferentShopsAreOneTemplate() {
        let other = "تم خصم 0.900 ر.ع من حسابك رقم GREEN MART\\\\SEEB\\0 في 15-OCT , 19:15:37 " +
            "الرصيد المتوفر هو 303.320 ر.ع"
        let bare = "تم خصم 0.700 ر.ع من حسابك رقم HOME STORE - FOOD SALES\\\\AL KHUWAIR في 15-OCT , 20:03:11 " +
            "الرصيد المتوفر هو 302.620 ر.ع"
        #expect(Skeleton.of("BANK NIZWA", purchase) == Skeleton.of("BANK NIZWA", other))
        #expect(Skeleton.of("BANK NIZWA", purchase) == Skeleton.of("BANK NIZWA", bare))
    }
}
