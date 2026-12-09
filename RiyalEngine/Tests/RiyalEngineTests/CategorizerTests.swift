import Testing
@testable import RiyalEngine

/// CategorizerBuiltinTest.kt, CategorizerRuleTest.kt and the Categorizer cases of
/// SmsParserTest.kt. CategoryRankTest moves with Stats.
@Suite struct CategorizerTests {

    func categorize(_ direction: Direction, _ body: String) -> String {
        Categorizer.categorize(direction, nil, body, []).categoryId
    }

    // ── the table ──

    @Test func everyKeywordPointsAtACategoryThatExists() {
        let known = Set(Categories.builtin.map(\.id))
        let unknown = Categorizer.BUILTIN.map(\.1).kDistinctBy { $0 }.filter { !known.contains($0) }
        #expect(unknown == [], "keywords pointing at a category that does not exist")
    }

    @Test func noKeywordIsListedTwiceForTheSameSideOfTheLedger() {
        var seen: [String: Int] = [:]
        for (word, id) in Categorizer.BUILTIN { seen["\(word)|\(Categories.byId(id).income)", default: 0] += 1 }
        #expect(seen.filter { $0.value > 1 }.keys.sorted() == [])
    }

    @Test func powerAndWaterNoLongerLandInTheTelecomCategory() {
        #expect(categorize(.EXPENSE, "NAMA Electricity bill paid") == "utilities")
        #expect(categorize(.EXPENSE, "DIAM water charge") == "utilities")
        #expect(categorize(.EXPENSE, "Omantel recharge") == "bills")
    }

    @Test func streamingIsASubscriptionAStorefrontIsNot() {
        #expect(categorize(.EXPENSE, "NETFLIX.COM") == "subscriptions")
        #expect(categorize(.EXPENSE, "Anghami Plus") == "subscriptions")
        #expect(categorize(.EXPENSE, "GOOGLE PLAY") == "entertainment")
    }

    @Test func aLoanIsToldApartByTheDirectionOfTheMessage() {
        #expect(categorize(.EXPENSE, "Loan installment debited") == "loan")
        #expect(categorize(.INCOME, "Loan amount credited") == "borrowed")
    }

    @Test func aHotelSpaIsTravelBecauseSpaMatchesAsAWholeWord() {
        #expect(categorize(.EXPENSE, "GRAND HOTEL SPA MUSCAT") == "travel")
        #expect(categorize(.EXPENSE, "AL NAHDA SPA") == "personalcare")
    }

    @Test func rentHasNoEnglishKeywordSoACarRentalIsNotFiledAsHousing() {
        #expect(categorize(.EXPENSE, "CAR RENT LLC") != "rent")
        #expect(categorize(.EXPENSE, "دفع إيجار الشقة") == "rent")
    }

    @Test func theNewCategoriesAreReachableAndOnTheSideTheyBelongTo() {
        let cases = [
            ("AL MADINA INSURANCE", "insurance"),
            ("ZAKAT payment", "charity"),
            ("MUSCAT MUNICIPALITY fee", "government"),
            ("IKEA Oman", "home"),
            ("GENTS SALON", "personalcare"),
        ]
        for (body, expected) in cases { #expect(categorize(.EXPENSE, body) == expected, "\(body)") }
        #expect(categorize(.INCOME, "Cashback credited") == "cashback")
        #expect(categorize(.INCOME, "Expense claim reimburse") == "reimbursement")
    }

    @Test func theCarsUpkeepAndGettingAboutWithoutOneHaveCategoriesOfTheirOwn() {
        func filed(_ merchant: String) -> String {
            Categorizer.categorize(.EXPENSE, merchant, "Paid OMR 5.000 at \(merchant)", []).categoryId
        }
        #expect(filed("EXAMPLE CAR WASH") == "car")
        #expect(filed("EXAMPLE TYRES TRADING") == "car")
        #expect(filed("MWASALAT") == "publictransport")
        #expect(filed("EXAMPLE TAXI") == "publictransport")
        #expect(filed("EXAMPLE FUEL STATION") == "transport")
        #expect(filed("EXAMPLE BUSINESS CENTRE") == "other")
    }

    // ── from SmsParserTest ──

    @Test func categorizerMapsOmaniMerchants() {
        #expect(Categorizer.categorize(.EXPENSE, "LULU HYPERMARKET", "withdrawal at LULU", []).categoryId == "groceries")
        #expect(categorize(.EXPENSE, "Withdrawal at COSTA COFFEE") == "food") // "coffee" must not trip "fee"
        #expect(categorize(.EXPENSE, "Withdrawal at XYZ") == "other")
        #expect(categorize(.INCOME, "Salary deposit received") == "salary")
    }

    @Test func categorizerUsesSenderAsSignal() {
        #expect(Categorizer.categorize(.EXPENSE, nil, "debited OMR 3.000 for order 4412", [], sender: "Talabat").categoryId == "food")
    }

    @Test func categorizerMatchesArabicKeywords() {
        #expect(categorize(.INCOME, "تم إيداع راتب شهر يوليو") == "salary")
        #expect(categorize(.EXPENSE, "شراء وقود من المحطة") == "transport")
    }

    // ── user rules (CategorizerRuleTest) ──

    let sending = [UserRule(pattern: "mbi", categoryId: "sending")]

    @Test func aRuleMadeOnMoneyOutFilesMoneyOut() {
        let m = Categorizer.categorize(.EXPENSE, "MBI", "تم خصم 20.000 OMR عن طريق MBI", sending, sender: "Meethaq")
        #expect(m.categoryId == "sending")
        #expect(m.source.id == "scanlog_cat_rule")
    }

    @Test func theSameRuleLeavesMoneyInWhereItWas() {
        let m = Categorizer.categorize(.INCOME, "MBI", "لقد استلمت OMR 20.000 عن طريق MBI", sending, sender: "Meethaq")
        #expect(m.categoryId == "income")
        #expect(m.source.id == "scanlog_cat_default")
    }

    @Test func aRuleForEachSideCoexists() {
        let rules = [UserRule(pattern: "mbi", categoryId: "sending"), UserRule(pattern: "mbi", categoryId: "gift")]
        #expect(Categorizer.categorize(.EXPENSE, "MBI", "عن طريق MBI", rules, sender: "").categoryId == "sending")
        #expect(Categorizer.categorize(.INCOME, "MBI", "عن طريق MBI", rules, sender: "").categoryId == "gift")
    }
}
