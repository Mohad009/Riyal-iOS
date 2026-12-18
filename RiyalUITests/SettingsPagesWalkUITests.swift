import XCTest

/// Settings' pages on the demo store: Lists (a keyword added, the three lists), Categories
/// (a custom one added, then offered in Add), and Deleted (a removed record restored).
final class SettingsPagesWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "settings")
        lists()
        categories()
        deleted()
    }

    private func open(_ id: String) {
        goTo("settings")
        let row = el(id)
        scrollTo(row)
        if !row.isHittable { scrollTo(row, up: false) }
        tap(row, id)
        settle()
    }

    private func lists() {
        open("setting-lists")
        drawn(title("set_lists"), "Lists' title")
        tap(el("keyword-add"), "Add a keyword")
        enter("walkword", into: el("keyword-word"), "the keyword")
        let groceries = el("category-groceries")
        if !groceries.exists { tap(el("show-all-categories"), "Show all categories") }
        tap(groceries, "Groceries")
        step("keyword-new")
        tap(app.navigationBars.buttons[s("action_save")].firstMatch, "Save")
        settle()
        drawn(labelled("walkword"), "the new keyword")
        step("keywords")

        let tabs = el("lists-tabs")
        for key in ["lists_tab_senders", "lists_tab_ignored", "lists_tab_keywords"] {
            let segment = tabs.buttons[s(key)].firstMatch
            tap(segment, key)
            XCTAssertTrue(segment.isSelected, "\(key) isn't the chosen list")
            step(key)
        }
        back()
    }

    private func categories() {
        open("setting-categories")
        drawn(title("cats_title"), "Categories' title")
        let add = el("cats-add")
        scrollTo(add)
        tap(add, "Add a category")
        enter("Walk Pets", into: el("cats-name"), "the name")
        step("category-new")
        tap(app.navigationBars.buttons[s("action_save")].firstMatch, "Save")
        settle()
        // Nothing filed under it yet: it waits with the empty ones.
        let empty = el("cats-empty")
        scrollTo(empty)
        tap(empty, "the empty categories")
        let added = labelled("Walk Pets")
        scrollTo(added)
        drawn(added, "the new category")
        step("categories")
        back()

        // Add offers it.
        goTo("home")
        tap(el("add"), "Add")
        let all = el("show-all-categories")
        scrollTo(all)
        tap(all, "Show all categories")
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Walk Pets")).firstMatch
        scrollTo(tile)
        drawn(tile, "the new category in Add")
        step("category-in-add")
        closeSheet()
    }

    private func deleted() {
        // A record removed in Transactions…
        goTo("transactions")
        let field = app.searchFields.firstMatch
        if !field.exists { app.swipeDown() }
        tap(field, "the search field")
        field.typeText("Clothing")
        settle()
        let before = records.count
        swipeOpen(drawn(records.firstMatch, "a clothing record"), archive: false)
        tap(button("row_remove"), "Remove")
        settle()
        XCTAssertEqual(records.count, before - 1)

        // …is in Deleted, and comes back from there.
        open("setting-deleted")
        drawn(title("deleted_title"), "Deleted's title")
        drawn(labelled("Sample Clothing"), "the removed record")
        step("deleted")
        tap(el("restore"), "Restore")
        settle()
        XCTAssertFalse(labelled("Sample Clothing").exists, "the restored record is still in Deleted")
        step("restored")
        back()
        goTo("transactions")
        XCTAssertEqual(records.count, before, "the restored record isn't back in Transactions")
    }
}
