import XCTest

/// Add on the demo store, every kind: money out in another currency from another account
/// into a chosen category, money in, and a transfer (with two accounts the same refused).
/// Each one saved shows up in Transactions.
final class AddWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "home")

        // Money out: an amount, dollars, the wallet, a shop, a category.
        tap(el("add"), "Add")
        let amount = drawn(app.textFields["amount"], "the amount")
        XCTAssertTrue(kind("label_expense").isSelected, "Add doesn't start on money out")
        typeAmount("7.5", into: amount)
        XCTAssertEqual(amount.value as? String, "7.5")
        let currency = drawn(el("currency"), "the currency")
        let before = currency.label
        currency.tap()
        let search = drawn(app.searchFields.firstMatch, "the currency search")
        search.tap()
        search.typeText("USD")
        tap(labelled("USD", .button), "US dollars")
        labelChanges(el("currency"), from: before, "the currency after picking dollars")
        pick("from-account", "Example Pay")
        enter("Walk Test Shop", into: el("merchant"), "the shop")
        pickCategory("food")
        step("add-expense")
        tap(el("save"), "Save")
        gone(el("save"), "Add after saving")

        // Money in, from Transactions' own Add.
        goTo("transactions")
        tap(el("add"), "Add on Transactions")
        tap(kind("label_income"), "money in")
        typeAmount("20", into: drawn(app.textFields["amount"], "the amount"))
        pick("to-account", "Sample Bank")
        enter("Walk Test Pay", into: el("merchant"), "who paid")
        step("add-income")
        tap(el("save"), "Save")
        gone(el("save"), "Add after saving")

        listed("Walk Test Shop")
        listed("Walk Test Pay")

        // A transfer: refused between one account and itself, then saved.
        tap(el("kind-TRANSFER"), "the transfers chip")
        let firstTransfer = drawn(records.firstMatch, "the newest transfer").label
        tap(el("kind-all"), "the All chip")
        tap(el("add"), "Add")
        tap(kind("label_transfer"), "a transfer")
        typeAmount("3", into: drawn(app.textFields["amount"], "the amount"))
        pick("to-account", "Example Bank")
        drawn(text("sheet_two_accounts"), "why one account twice can't be saved")
        step("add-transfer-refused")
        // iOS 26's bar may report its button as on whatever it is; a tap must do nothing.
        el("save").tap()
        settle()
        XCTAssertTrue(el("save").exists && text("sheet_two_accounts").exists,
                      "a transfer from an account to itself was saved")
        pick("to-account", "Sample Bank")
        tap(el("save"), "Save")
        gone(el("save"), "Add after saving")
        tap(el("kind-TRANSFER"), "the transfers chip")
        let newest = drawn(records.firstMatch, "the newest transfer")
        XCTAssertNotEqual(newest.label, firstTransfer, "the transfer didn't show up")
        step("transfer-listed")
    }

    /// Add's segment for a kind, by its word.
    private func kind(_ key: String) -> XCUIElement {
        el("record-kind").buttons[s(key)].firstMatch
    }

    /// Types an amount on the decimal pad, with its own digits in Arabic.
    private func typeAmount(_ figure: String, into field: XCUIElement) {
        if (field.value(forKey: "hasKeyboardFocus") as? Bool) != true { field.tap() }
        for ch in figure {
            let key = lang == .ar ? Self.arabic[ch] ?? String(ch) : String(ch)
            let button = app.keys[key].firstMatch
            if button.exists { button.tap() } else { field.typeText(String(ch)) }
        }
        settle(0.3)
    }

    private static let arabic: [Character: String] = [
        "0": "٠", "1": "١", "2": "٢", "3": "٣", "4": "٤", "5": "٥", "6": "٦", "7": "٧", "8": "٨", "9": "٩", ".": "٫",
    ]

    /// Chooses `name` in the account picker `id` (a menu).
    private func pick(_ id: String, _ name: String) {
        let picker = el(id)
        scrollTo(picker)
        openMenu(picker, "the account picker \(id)",
                 item: app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name))).tap()
        settle()
        // iOS 26 labels the menu by its title and shows the choice beside it.
        let picker2 = el(id)
        let says = picker2.label.contains(name) || (picker2.value as? String)?.contains(name) == true
            || picker2.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).count > 0
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", name)).count > 0
        XCTAssertTrue(says, "\(id) doesn't show \(name) after picking it: \(picker2.label)")
    }

    /// Chooses a category tile, from the full list if need be.
    private func pickCategory(_ id: String) {
        let tile = el("category-" + id)
        scrollTo(tile)
        if !tile.exists { tap(el("show-all-categories"), "Show all categories") }
        tap(tile, "the \(id) tile")
        XCTAssertTrue(tile.isSelected, "the \(id) tile isn't chosen")
    }

    /// The record at `shop` is listed.
    private func listed(_ shop: String) {
        search(shop)
        drawn(records(mentioning: shop).firstMatch, "the new record at \(shop)")
        step("found-\(shop.replacingOccurrences(of: " ", with: "-"))")
        endSearch()
    }
}
