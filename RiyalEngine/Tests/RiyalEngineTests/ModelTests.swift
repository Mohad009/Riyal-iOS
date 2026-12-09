import Foundation
import Testing
@testable import RiyalEngine

/// Model.kt has no test file of its own on Android; these pin the behaviour the ported
/// code relies on. Made-up names only.
@Suite struct ModelTests {
    @Test func stripDanglingDropsOnlyATrailingRunOfConnectors() {
        #expect(UserRule.stripDangling("SAMPLE NAME in") == "SAMPLE NAME")
        #expect(UserRule.stripDangling("Made in Oman") == "Made in Oman")
        #expect(UserRule.stripDangling("  Example   Cafe  at ") == "Example Cafe")
        #expect(UserRule.stripDangling("متجر المثال من") == "متجر المثال")
        #expect(UserRule.stripDangling("Example to from") == "Example")
    }

    @Test func aNameOfOnlyConnectorsIsNeverEmptied() {
        // Each dropped connector needs a space before it, so the first word stays.
        #expect(UserRule.stripDangling(" in  to ") == "in")
        #expect(UserRule.stripDangling("to") == "to")
    }

    @Test func patternOfFlattensCaseButKeepsPunctuation() {
        #expect(UserRule.patternOf("H&M  Store in") == "h&m store")
    }

    @Test func accountNames() {
        let a = Account(id: "acc_1", name: "", bankName: "Test Bank", last4: "0019", currency: "OMR",
                        openingBalanceMinor: 0, openingAtMillis: 0)
        #expect(a.displayName == "Test Bank · 0019")
        #expect(a.shortName == "0019")
        var nick = a; nick.name = " Daily "
        #expect(nick.displayName == "Daily")
        #expect(Account.defaultNameOf("", nil) == Account.genericName)
        #expect(a.answersTo("0019"))
        var aliased = a; aliased.aliases = ["7777"]
        #expect(aliased.answersTo("7777"))
    }

    @Test func txnSignedForItsAccounts() {
        let t = Txn(id: "t", atMillis: 0, amountMinor: 1500, currency: "OMR", type: .TRANSFER,
                    fromAccountId: "a", toAccountId: "b", merchant: nil, sender: "TestBank", body: "",
                    categoryId: "transfer", categorySource: "auto", confidence: 100)
        #expect(t.signedFor("a") == -1500)
        #expect(t.signedFor("b") == 1500)
        #expect(t.signedFor("c") == 0)
        #expect(t.accountId == "a")
    }

    @Test func budgetPlanCoversItsHalfOpenPeriod() {
        let p = BudgetPlan(id: "bp_1", label: "", startMillis: 100, endExclusiveMillis: 200, lines: ["food": 5, "car": 7])
        #expect(p.covers(100) && p.covers(199) && !p.covers(200))
        #expect(p.overlaps(199, 300) && !p.overlaps(200, 300))
        #expect(p.totalMinor == 12)
    }

    @Test func categoriesResolveAndPick() {
        #expect(Categories.byId("food").name == "Food & Dining")
        #expect(Categories.byId("no-such-id").id == "other")
        #expect(!Categories.forDirection(.EXPENSE).contains { $0.id == "transfer" })
        #expect(Categories.forType(.TRANSFER).isEmpty)
        #expect(Categories.colorFor("food") == Int32(bitPattern: 0xFFFF7043))
        #expect(Categories.colorFor("u_missing") == Int32(bitPattern: 0xFF9E9E9E))
    }
}
