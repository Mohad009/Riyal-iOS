import XCTest

/// The record sheet on the demo store: a category from the full list, the account, and
/// "this was a transfer" with its undo.
final class RecordSheetWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "transactions")
        drawn(records.firstMatch, "a record")

        // A category from beyond the six shown first.
        open("Pharmacy")
        let education = el("category-education")
        if !education.exists { tap(el("show-all-categories"), "Show all categories") }
        step("sheet-all-categories")
        tap(education, "Education")
        gone(el("category-health"), "the sheet after filing")
        open("Pharmacy")
        XCTAssertTrue(drawn(el("category-education"), "Education").isSelected, "the new category didn't stick")
        step("sheet-refiled")

        // Its account.
        tap(el("account-demo_savings"), "the savings account's chip")
        gone(el("account-demo_savings"), "the sheet after moving it")
        open("Pharmacy")
        XCTAssertTrue(drawn(el("account-demo_savings"), "the savings account's chip").isSelected,
                      "the record didn't move to the savings account")

        // A transfer to the wallet, then back to spending, on the sheet at full height
        // (at half height the question comes up on its bottom edge).
        fullSheet()
        tap(el("was-transfer"), "This was a transfer")
        step("sheet-transfer-to")
        tap(el("transfer-demo_wallet"), "the wallet as where it went")
        gone(app.navigationBars.staticTexts[s("sheet_pick_category")].firstMatch, "the sheet after making it a transfer")
        open("Pharmacy")
        step("sheet-reopened-transfer")
        drawn(app.navigationBars.staticTexts[s("label_transfer")].firstMatch, "the sheet's title as a transfer")
        step("sheet-as-transfer")
        let undo = button("sheet_undo_transfer").exists ? button("sheet_undo_transfer") : button("sheet_split_back")
        tap(undo, "back to what it was")
        settle()
        open("Pharmacy")
        drawn(app.navigationBars.staticTexts[s("sheet_pick_category")].firstMatch, "the sheet's title as spending")
        closeSheet()
    }

    /// Opens the newest record at `shop`.
    private func open(_ shop: String) {
        if (app.searchFields.firstMatch.value as? String) != shop { search(shop) }
        tap(records(mentioning: shop).firstMatch, "the record at \(shop)")
        settle()
    }
}
