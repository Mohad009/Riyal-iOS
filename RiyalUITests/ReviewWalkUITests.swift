import XCTest

/// Needs review and Needs a category on the demo store: a message dismissed and brought
/// back with Undo, one answered (and undone), one added by hand; a name filed into a
/// category, the sheet moving on to the next name.
final class ReviewWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "home", open: "review")
        review()
        needsCategory()
    }

    private func review() {
        drawn(title("review_title"), "Review's title")
        let dismiss = drawn(all("review-dismiss").firstMatch, "a message's Dismiss")
        let cards = all("review-dismiss").count
        step("review")

        // Dismissed, then Undo.
        dismiss.tap()
        notice()
        waitCount(all("review-dismiss"), cards - 1, "the dismissed message is still waiting")
        step("review-dismissed")
        tapNoticeAction()
        waitCount(all("review-dismiss"), cards, "Undo didn't bring the message back")

        // Answered: money out, from the bank account, saved; then Undo. The answer reads
        // the messages again, so the card goes once that reading is done.
        let out = el("review-kind-OUT")
        if out.waitForExistence(timeout: 3) {
            let laundry = labelled("Example Laundry")
            drawn(laundry, "the message whose direction is asked")
            tap(out, "Money out")
            let account = el("review-account-demo_main")
            if account.waitForExistence(timeout: 2) { tap(account, "the bank account") }
            step("review-answer")
            tap(app.buttons[s("action_save")].firstMatch, "Save")
            notice("review_taught")
            gone(laundry, "the answered message", timeout: 20)
            step("review-answered")
            tapNoticeAction()
            XCTAssertTrue(laundry.waitForExistence(timeout: 20), "Undo didn't bring the answered message back")
        }

        // No amount to read: added by hand.
        let add = el("review-add")
        if add.waitForExistence(timeout: 3) {
            let left = all("review-dismiss").count
            tap(add, "Add by hand")
            drawn(app.navigationBars.staticTexts[s("review_what_was_this")].firstMatch, "the form's title")
            let amount = drawn(app.textFields["amount"], "the amount")
            if (amount.value(forKey: "hasKeyboardFocus") as? Bool) != true { amount.tap() }
            amount.typeText("4")
            step("review-by-hand")
            tap(el("save"), "Save")
            notice("review_recorded")
            waitCount(all("review-dismiss"), left - 1, "the message added by hand is still waiting")
            step("review-recorded")
        }
        back()
    }

    /// From a launch of its own: the answer above read every message again, and the demo's
    /// records have none behind them (made up straight into the store), so they went.
    private func needsCategory() {
        launch(lang, tab: "home")
        tap(el("bell"), "the bell")
        tap(el("attention-needs"), "Needs a category in the tray")
        drawn(title("needs_title"), "Needs a category's title")
        let row = drawn(all("needs-row").firstMatch, "a name to file")
        let name = row.label
        step("needs")
        row.tap()
        let save = app.navigationBars.buttons[s("action_save")].firstMatch
        drawn(save, "the filing sheet's Save")
        XCTAssertFalse(save.isEnabled, "Save is on before a category is chosen")
        let shopping = el("category-shopping")
        if !shopping.exists { tap(el("show-all-categories"), "Show all categories") }
        tap(shopping, "Shopping")
        XCTAssertTrue(save.isEnabled, "Save is off with a category chosen")
        step("needs-sheet")
        save.tap()
        settle(1.5)
        step("needs-next")
        // Filed: the sheet moves on to the next name, or closes after the last.
        if app.navigationBars.buttons[s("action_close")].firstMatch.exists { closeSheet() }
        XCTAssertEqual(all("needs-row").matching(NSPredicate(format: "label == %@", name)).count, 0,
                       "the filed name is still waiting")
        step("needs-filed")
    }
}
