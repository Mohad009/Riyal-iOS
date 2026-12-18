import XCTest

/// Transactions on the demo store: search, the kinds, the filter, the order, opening a
/// record, a swipe to archive (with Undo, and back from the archive), a swipe to remove,
/// and the long-press menu.
final class TransactionsWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "transactions")
        drawn(records.firstMatch, "a record")
        drawn(el("txn-pages"), "Records and Archived")
        step("transactions")

        searching()
        kinds()
        filtered()
        sorted()
        opening()
        archiving()
        removing()
        longPress()
    }

    // MARK: - Search

    /// Searches the list for `text`.
    private func search(_ text: String) {
        let field = app.searchFields.firstMatch
        if !field.exists { app.swipeDown() }
        tap(field, "the search field")
        clear(field)
        field.typeText(text)
        settle()
    }

    /// Leaves the search, the list whole again.
    private func endSearch() {
        let cancel = app.navigationBars.buttons[s("action_cancel")].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            clear(app.searchFields.firstMatch)
            app.keyboards.buttons.element(boundBy: app.keyboards.buttons.count - 1).tap()
        }
        settle()
    }

    private func searching() {
        search("Cafe")
        drawn(records.firstMatch, "a record found by its shop")
        let found = records.allElementsBoundByIndex.prefix(6)
        XCTAssertFalse(found.isEmpty)
        for r in found where r.exists {
            XCTAssertTrue(r.label.contains("Cafe"), "a search for Cafe shows \"\(r.label)\"")
        }
        step("search-cafe")

        search("zzzz")
        XCTAssertFalse(records.firstMatch.waitForExistence(timeout: 2), "a search for nothing still lists records")
        drawn(text("txn_no_match"), "what a search with no match says")
        step("search-nothing")
        endSearch()
        drawn(records.firstMatch, "the records after the search")
    }

    // MARK: - Kinds, filter, order

    private func kinds() {
        tap(el("kind-INCOME"), "the money-in chip")
        XCTAssertTrue(el("kind-INCOME").isSelected)
        drawn(records(mentioning: "Example Company").firstMatch, "the salary under money in")
        XCTAssertEqual(records(mentioning: "Hypermarket").count, 0, "spending shows under money in")
        step("kind-income")
        tap(el("kind-all"), "the All chip")
        drawn(records(mentioning: "Hypermarket").firstMatch, "spending again under All")
    }

    private func filtered() {
        tap(el("filter"), "the filter")
        tap(el("filter-account-demo_wallet"), "the wallet in the filter")
        tap(app.navigationBars.buttons[s("sheet_done", table: "IOS")].firstMatch, "Done")
        settle()
        drawn(el("filter-chip"), "the filter's chip")
        drawn(records(mentioning: "Example Cafe").firstMatch, "the wallet's café record")
        XCTAssertEqual(records(mentioning: "Hypermarket").count, 0, "the bank's records show under the wallet")
        step("filter-wallet")
        tap(el("filter-chip"), "the filter's chip")
        gone(el("filter-chip"), "the filter's chip")
    }

    private func sorted() {
        tap(el("sort"), "the order")
        tap(app.buttons[s("sort_biggest_out")].firstMatch, "biggest spending first")
        settle()
        let first = drawn(records.firstMatch, "the first record by size")
        XCTAssertTrue(first.label.contains("Car Showroom"), "the biggest isn't first: \(first.label)")
        step("sort-biggest")
        tap(el("sort"), "the order")
        tap(app.buttons[s("sort_newest")].firstMatch, "newest first")
        settle()
        drawn(records.firstMatch, "the records newest first")
    }

    // MARK: - A record

    private func opening() {
        search("Cinema")
        tap(records.firstMatch, "the cinema record")
        drawn(app.navigationBars.staticTexts[s("sheet_pick_category")].firstMatch, "the record sheet's title")
        drawn(el("category-entertainment"), "its category's tile")
        XCTAssertTrue(el("category-entertainment").isSelected, "its category isn't the chosen tile")
        step("record-sheet")
        closeSheet()
        gone(el("category-entertainment"), "the record sheet")
    }

    /// Archive with Undo, then archive and bring it back from the archive.
    private func archiving() {
        search("Cinema")
        let before = records.count
        swipeOpen(records.firstMatch, archive: true)
        step("swipe-archive")
        tap(button("row_archive"), "Archive")
        notice("row_archived")
        let pages = el("txn-pages")
        XCTAssertEqual(records.count, before - 1, "the archived record still listed")
        drawn(pages.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", stem("txn_archived_count"))).firstMatch,
              "Archived with its count")
        step("archived")
        tapNoticeAction()
        XCTAssertEqual(records.count, before, "Undo didn't bring the record back")

        swipeOpen(records.firstMatch, archive: true)
        tap(button("row_archive"), "Archive")
        settle()
        let archivedPage = pages.buttons.matching(NSPredicate(format: "label BEGINSWITH %@",
                                                              stem("txn_archived_count"))).firstMatch
        tap(archivedPage, "the Archived page")
        drawn(records(mentioning: "Cinema").firstMatch, "the record in the archive")
        step("archive-page")
        swipeOpen(records.firstMatch, archive: true)
        tap(button("row_unarchive"), "Unarchive")
        notice("row_unarchived")
        XCTAssertFalse(records.firstMatch.waitForExistence(timeout: 2), "the archive still lists it")
        tap(pages.buttons[s("txn_tab_records")].firstMatch, "the Records page")
        XCTAssertEqual(records.count, before, "the record isn't back in Records")
        endSearch()
    }

    /// A swipe the other way removes it (back from Settings › Deleted, its own walk).
    private func removing() {
        search("Clothing")
        let before = records.count
        XCTAssertGreaterThan(before, 0)
        swipeOpen(records.firstMatch, archive: false)
        step("swipe-remove")
        tap(button("row_remove"), "Remove")
        notice("row_removed")
        XCTAssertEqual(records.count, before - 1, "the removed record still listed")
        step("removed")
        endSearch()
    }

    private func longPress() {
        search("Cinema")
        drawn(records.firstMatch, "the cinema record").press(forDuration: 1.2)
        drawn(button("action_edit"), "Edit in the menu")
        drawn(button("row_copy_amount", table: "IOS"), "Copy amount in the menu")
        drawn(button("row_archive"), "Archive in the menu")
        drawn(button("row_remove"), "Remove in the menu")
        step("long-press")
        button("action_edit").tap()
        drawn(el("category-entertainment"), "the record sheet from the menu")
        closeSheet()
        endSearch()
    }
}
