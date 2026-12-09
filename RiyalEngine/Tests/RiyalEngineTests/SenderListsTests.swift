import Testing
@testable import RiyalEngine

/// SenderListsTest.kt, translated: Settings › Lists shows each sender the way the scan's
/// gate treats it. Made-up senders.
@Suite struct SenderListsTests {
    typealias Status = SenderLists.Status

    let accounts = [
        Account(id: "acc_1", name: "", bankName: "Some Wallet", last4: "0045", currency: "OMR",
                openingBalanceMinor: 0, openingAtMillis: 0, senderIds: ["WalletCo"]),
    ]

    func status(_ sender: String, ignored: Set<String> = [], added: Set<String> = []) -> Status {
        SenderLists.statusOf(sender, accounts, ignored, added)
    }

    func reads(_ sender: String, ignored: Set<String> = [], added: Set<String> = []) -> Bool {
        SenderLists.reads(sender, accounts, ignored, added)
    }

    @Test func aBankByItsNameOrByAnAccountIsRead() {
        #expect(status("BankMuscat") == .BANK)
        #expect(status("WALLETCO") == .BANK)
    }

    @Test func newMessagesCountOnlyFromSendersTheScanReads() {
        #expect(reads("BankMuscat"))
        #expect(reads("WalletCo"))
        #expect(reads("COLLEGE", added: ["college"]))
        #expect(!reads("COLLEGE"))
        #expect(!reads("+968 9123 4567"))
        #expect(!reads("BankMuscat", ignored: ["BankMuscat"]))
    }

    @Test func anyoneElseIsLeftOutAPhoneNumberAsAPerson() {
        #expect(status("COLLEGE") == .LEFT_OUT)
        #expect(status("+968 9123 4567") == .PHONE)
    }

    @Test func whatTheUserSaidWinsHoweverTheSenderIsSpelled() {
        #expect(status("BankMuscat", ignored: ["bankmuscat "]) == .IGNORED)
        #expect(status("COLLEGE", added: ["college"]) == .ADDED)
        #expect(status("+968 9123 4567", added: ["+968 9123 4567"]) == .ADDED)
        #expect(status("BankMuscat", added: ["BankMuscat"]) == .BANK)
    }

    @Test func everySenderOnceReadFirstThenLeftOutThenIgnored() {
        let rows = SenderLists.rows(["COLLEGE", "BankMuscat", "BANKMUSCAT", "Shop"], accounts, ["Shop"], ["Telco"])
        #expect(rows.map(\.sender) == ["BankMuscat", "Telco", "COLLEGE", "Shop"])
        #expect(rows.map(\.status) == [.BANK, .ADDED, .LEFT_OUT, .IGNORED])
        #expect(rows[0].bank)
        #expect(!rows[3].bank)
    }

    @Test func anAdvertiserIsNeverReadUnlessAddedEvenUnderABanksName() {
        #expect(SenderLists.isAdvertSender("AD-Example"))
        #expect(SenderLists.isAdvertSender("ad_examplebank"))
        #expect(status("AD-BankMuscat") == .ADVERT)
        #expect(status("AD-Example", added: ["AD-Example"]) == .ADDED)
        #expect(!SenderLists.isAdvertSender("ADCB"))
        #expect(!SenderLists.reads("AD-BankMuscat", accounts, [], []))
    }
}
