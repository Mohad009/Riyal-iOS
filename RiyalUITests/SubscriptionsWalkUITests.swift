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

        // The page's own question first (a followed one with a reminder would ask anyway,
        // over the page): iOS's alert answered, the row goes.
        let allow = app.buttons[s("notif_allow", table: "IOS")].firstMatch
        // The row comes once iOS has said what was answered, seconds on a slow simulator.
        if allow.waitForExistence(timeout: 12) {
            tap(allow, "Allow notifications")
            allowSystemAlert(timeout: 5)
            gone(allow, "the notifications row once allowed")
        }

        // Found in the records: follow, Undo; then turn one down.
        let yes = el("subs-yes")
        if yes.waitForExistence(timeout: 3) {
            scrollTo(yes)
            // By name: the list draws only the rows in view, so as one goes another comes,
            // and their number says nothing.
            let offered = drawn(el("subs-found"), "a found one").label
            tap(yes, "Follow")
            notice("subs_added", table: "IOS")
            step("found-followed")
            tapNoticeAction()
            XCTAssertTrue(isOffered(offered), "Undo didn't put the found one back")
            tap(el("subs-no"), "Not a subscription")
            notice("subs_turned_down", table: "IOS")
            XCTAssertFalse(isOffered(offered), "the turned-down one is still offered")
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

    /// Whether the found one saying `label` is in the list.
    private func isOffered(_ label: String) -> Bool {
        all("subs-found").matching(NSPredicate(format: "label == %@", label)).firstMatch.waitForExistence(timeout: 2)
    }
}
