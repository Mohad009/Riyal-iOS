import XCTest

/// Settings › Subscriptions on the demo store: the one followed, one found in the records
/// followed (and undone) and turned down, and one added by hand.
final class SubscriptionsWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "settings")
        let row = el("setting-subscriptions")
        scrollTo(row)
        tap(row, "Subscriptions")
        drawn(title("subs_title", table: "IOS"), "Subscriptions' title")
        drawn(labelled("Sample Streaming", .button), "the demo's subscription")
        step("subscriptions")

        // Found in the records: follow, Undo; then turn one down.
        let yes = el("subs-yes")
        if yes.waitForExistence(timeout: 3) {
            scrollTo(yes)
            let found = all("subs-yes").count
            tap(yes, "Follow")
            notice("subs_added", table: "IOS")
            step("found-followed")
            tapNoticeAction()
            XCTAssertEqual(all("subs-yes").count, found, "Undo didn't put the found one back")
            tap(el("subs-no"), "Not a subscription")
            notice("subs_turned_down", table: "IOS")
            XCTAssertEqual(all("subs-yes").count, found - 1, "the turned-down one is still offered")
            step("found-turned-down")
        } else {
            print("SUBS: none found in the demo's records")
        }

        // Added by hand.
        tap(el("subs-add"), "Add a subscription")
        enter("Walk Gym", into: el("subs-name"), "the name")
        enter("15", into: app.textFields["subs-amount"], "the amount")
        step("subscription-new")
        tap(app.navigationBars.buttons[s("action_save")].firstMatch, "Save")
        settle()
        drawn(labelled("Walk Gym", .button), "the new subscription")

        // An existing one opens for editing.
        tap(labelled("Sample Streaming", .button), "the demo's subscription")
        drawn(app.navigationBars.staticTexts[s("subs_edit", table: "IOS")].firstMatch, "the edit title")
        step("subscription-edit")
        closeSheet()
    }
}
