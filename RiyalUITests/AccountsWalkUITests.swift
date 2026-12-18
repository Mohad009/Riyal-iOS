import XCTest

/// Accounts on the demo store: add one with its balance, rename it, merge it into the bank
/// account it duplicates, and archive the wallet.
final class AccountsWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "accounts")
        drawn(title("acct_title"), "Accounts' title")
        drawn(el("acct-demo_main"), "the bank account")
        drawn(el("acct-demo_wallet"), "the wallet")
        step("accounts")

        // Add: a nickname, the same bank as the first account, a balance.
        let add = el("acct-add")
        scrollTo(add)
        tap(add, "Add an account")
        drawn(app.navigationBars.staticTexts[s("acct_add_title")].firstMatch, "the new account's title")
        enter("Walk Bank", into: el("acct-name"), "the nickname")
        enter("Example Bank", into: el("acct-bank"), "the bank")
        let balance = el("acct-balance")
        scrollTo(balance)
        enter("100", into: balance, "the balance")
        step("account-new")
        save()
        let added = labelled("Walk Bank", .button)
        drawn(added, "the new account")

        // Edit: a new nickname.
        added.tap()
        drawn(app.navigationBars.staticTexts[s("acct_edit_title")].firstMatch, "the edit title")
        let name = el("acct-name")
        clear(name)
        name.typeText("Walk Bank Two")
        save()
        let renamed = labelled("Walk Bank Two", .button)
        drawn(renamed, "the renamed account")

        // Merge: the same bank as Example Bank, so it can be folded into it.
        renamed.tap()
        let sameAs = el("acct-same-as")
        scrollTo(sameAs)
        tap(sameAs, "Same account as")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Example Bank")).firstMatch,
            "Example Bank in the menu")
        drawn(app.alerts.firstMatch, "the merge question")
        step("merge-ask")
        tap(app.alerts.buttons[s("acct_merge")].firstMatch, "Merge")
        settle(1.5)
        XCTAssertFalse(labelled("Walk Bank Two", .button).exists, "the merged account is still listed")
        drawn(el("acct-demo_main"), "the bank account it was merged into")
        step("merged")

        // Archive the wallet: still listed, its switch on when opened again.
        tap(el("acct-demo_wallet"), "the wallet")
        let archived = el("acct-archived")
        scrollTo(archived)
        XCTAssertEqual(flip("acct-archived"), "1", "the archive switch isn't on")
        save()
        tap(el("acct-demo_wallet"), "the archived wallet")
        let again = el("acct-archived")
        scrollTo(again)
        XCTAssertEqual(again.value as? String, "1", "the wallet didn't stay archived")
        step("wallet-archived")
        closeSheet()
    }

    private func save() {
        tap(app.navigationBars.buttons[s("action_save")].firstMatch, "Save")
        settle()
    }
}
