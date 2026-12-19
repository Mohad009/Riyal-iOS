import XCTest

/// Home on the demo store: the period's arrows back and forward several times (M17: they
/// stuck after one step), the period sheet and a range of one's own, the filter and its
/// chip, the bell's tray and the pages it opens, and Top spending's way to Analysis.
final class HomeWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "home")
        drawn(el("add"), "Add")
        step("home")

        periodArrows()
        periodSheet()
        filter()
        bell()

        // Top spending's "See all" opens Analysis on the same period.
        let seeAll = el("see-all")
        scrollTo(seeAll)
        tap(seeAll, "Top spending's See all")
        drawn(title("an_title"), "Analysis's title")
        XCTAssertTrue(isChosen("analysis"), "See all didn't open Analysis")
        step("see-all-analysis")
    }

    /// Back three periods and forward three, each step drawing a new period's name, and
    /// forward off at this period.
    private func periodArrows() {
        let title = drawn(el("period-title"), "the period")
        let backArrow = drawn(el("period-back"), "the earlier arrow")
        let forward = drawn(el("period-forward"), "the later arrow")
        let start = title.label
        XCTAssertFalse(start.isEmpty, "the period has no name")
        XCTAssertFalse(forward.isEnabled, "later is on at this period")

        var seen = [start]
        for i in 1...3 {
            if i == 1 { firstTap(backArrow, changes: title, "Home's earlier arrow") } else { backArrow.tap() }
            let now = labelChanges(title, from: seen.last!, "the period after \(i) step(s) back")
            XCTAssertFalse(seen.contains(now), "stepping back came round to \(now) again")
            seen.append(now)
            drawn(title, "the period after \(i) step(s) back")
        }
        step("period-3-back")
        XCTAssertTrue(forward.isEnabled, "later is off on an earlier period")
        for i in 1...3 {
            forward.tap()
            let expected = seen[seen.count - 1 - i]
            labelChanges(title, from: seen[seen.count - i], "the period after \(i) step(s) forward")
            XCTAssertEqual(title.label, expected, "forward didn't retrace the way back")
        }
        XCTAssertEqual(title.label, start)
        XCTAssertFalse(forward.isEnabled, "later is on again at this period")
        step("period-back-again")
    }

    /// The tiles: last month, this month again, then a range of one's own.
    private func periodSheet() {
        let title = el("period-title")
        let thisMonth = title.label
        el("period-back").tap()
        let lastMonth = labelChanges(title, from: thisMonth, "the period a month back")
        el("period-forward").tap()
        labelChanges(title, from: lastMonth, "the period back at this month")

        tap(title, "the period")
        // Tiles: this week, this month, last month, 3 and 6 months, this year, all time, custom.
        for i in 0..<8 { drawn(el("preset-\(i)"), "period tile \(i)") }
        XCTAssertTrue(el("preset-1").isSelected, "this month isn't the chosen tile")
        step("period-sheet")
        el("preset-2").tap()
        settle()
        XCTAssertEqual(title.label, lastMonth, "the last-month tile didn't set last month")
        drawn(title, "the period after a tile")

        tap(title, "the period")
        tap(el("preset-1"), "this month's tile")
        settle()
        XCTAssertEqual(title.label, thisMonth)

        // A range of one's own: the dates, then Apply.
        tap(title, "the period")
        // The sheet opens half way; its last tile can sit under its edge (taller in
        // Arabic). A swipe on the tiles takes the sheet up.
        drawn(el("preset-0"), "the first tile").swipeUp()
        settle()
        step("period-sheet-up")
        tap(el("preset-7"), "the custom tile")
        drawn(app.datePickers.firstMatch, "the first day's picker")
        // Latin digits, as everywhere else in the app (iOS would write ٢٠٢٦ in Arabic).
        // What is drawn: text and buttons (iOS's spoken name for a scroll bar counts its
        // pages in the language's digits, unseen).
        let digits = NSPredicate(format: "label MATCHES %@", ".*[٠-٩].*")
        for kind in [app.staticTexts, app.buttons] {
            let indic = kind.matching(digits)
            XCTAssertEqual(indic.count, 0, "the range's dates are in Arabic-Indic digits: \(indic.firstMatch.label)")
        }
        step("period-range")
        tap(app.navigationBars.buttons[s("action_apply")].firstMatch, "Apply")
        settle()
        let ranged = labelChanges(title, from: thisMonth, "the period after a range")
        drawn(title, "a range's name")
        XCTAssertNotEqual(ranged, lastMonth)
        step("period-ranged")

        // Back to this month for the rest of the walk.
        tap(title, "the period")
        tap(el("preset-1"), "this month's tile")
        settle()
        XCTAssertEqual(title.label, thisMonth)
    }

    /// One category in the filter narrows Top spending to it; its chip takes it off.
    private func filter() {
        // This month's biggest: the car and the rent; groceries among the top four.
        drawn(el("top-rent"), "rent in Top spending")
        tap(el("filter"), "the filter")
        let groceries = el("filter-category-groceries")
        tap(groceries, "groceries in the filter")
        XCTAssertTrue(groceries.isSelected, "groceries isn't ticked")
        step("filter-sheet")
        tap(app.navigationBars.buttons[s("sheet_done", table: "IOS")].firstMatch, "Done")
        settle()

        drawn(el("filter-chip"), "the filter's chip")
        drawn(el("top-groceries"), "groceries in Top spending")
        XCTAssertFalse(el("top-rent").exists, "rent still in Top spending under a groceries filter")
        step("filtered")

        tap(el("filter-chip"), "the filter's chip")
        gone(el("filter-chip"), "the filter's chip")
        drawn(el("top-rent"), "rent back in Top spending")
    }

    /// The bell: its tray lists what waits, and each row opens its page.
    private func bell() {
        app.swipeDown()
        tap(el("bell"), "the bell")
        drawn(el("attention-review"), "Review in the tray")
        drawn(el("attention-needs"), "Needs a category in the tray")
        step("tray")
        el("attention-review").tap()
        drawn(title("review_title"), "Review's title")
        step("tray-review")
        back()

        tap(el("bell"), "the bell")
        tap(el("attention-needs"), "Needs a category in the tray")
        drawn(title("needs_title"), "Needs a category's title")
        drawn(all("needs-row").firstMatch, "a name to file")
        step("tray-needs")
        back()
        drawn(el("period-title"), "Home again")
    }
}
