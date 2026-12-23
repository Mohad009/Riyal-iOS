import XCTest

/// Analysis on the demo store: the period's arrows, the wheel's sides and a category's
/// page, the charts' switch, then Places: a place's page, and two places merged into one.
final class AnalysisWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "analysis")
        drawn(title("an_title"), "Analysis's title")
        drawn(el("analysis-tabs"), "Overview and Places")
        step("overview")

        arrows()
        wheel()
        charts()
        places()
    }

    /// Back two periods and forward again (M17: the arrows stuck on Analysis too).
    private func arrows() {
        let title = drawn(el("period-title"), "the period")
        let start = title.label
        firstTap(el("period-back"), changes: title, "Analysis's earlier arrow")
        let one = labelChanges(title, from: start, "one period back")
        el("period-back").tap()
        let two = labelChanges(title, from: one, "two periods back")
        XCTAssertNotEqual(two, start)
        el("period-forward").tap()
        labelChanges(title, from: two, "one forward")
        XCTAssertEqual(title.label, one)
        el("period-forward").tap()
        labelChanges(title, from: one, "back at this period")
        XCTAssertEqual(title.label, start)
    }

    /// Money in and out on the wheel, then a category's page from its legend row.
    private func wheel() {
        let income = el("wheel-kind").buttons[s("label_income")].firstMatch
        scrollTo(income)
        tap(income, "the wheel's money-in side")
        XCTAssertTrue(income.isSelected)
        drawn(el("legend-salary"), "salary in the legend")
        step("wheel-income")
        tap(el("wheel-kind").buttons[s("label_expense")].firstMatch, "the wheel's money-out side")
        let groceries = el("legend-groceries")
        scrollTo(groceries)
        tap(groceries, "groceries in the legend")
        drawn(records.firstMatch, "a groceries record on its page")
        XCTAssertTrue(records.firstMatch.label.contains("Hypermarket"), "groceries' page lists \(records.firstMatch.label)")
        drawn(el("period-title"), "the page's period")
        step("category-page")
        back()
        drawn(title("an_title"), "Analysis again")
    }

    /// Cash flow and the running total, one at a time.
    private func charts() {
        let picker = el("charts-switch")
        scrollTo(picker)
        drawn(picker, "the charts' switch")
        tap(picker.buttons[s("an_running_total")].firstMatch, "Running total")
        drawn(text("an_running_total_note"), "the running total's note")
        step("chart-running-total")
        tap(picker.buttons[s("an_cashflow")].firstMatch, "Cash flow")
        drawn(text("an_cashflow_note"), "the cash flow's note")
        step("chart-cashflow")
        app.swipeDown()
        app.swipeDown()
    }

    private func places() {
        tap(el("analysis-tabs").buttons[s("an_tab_places")].firstMatch, "Places")
        let place = drawn(all("place").firstMatch, "a place")
        step("places")

        // A place's page.
        let name = place.label
        place.tap()
        drawn(records.firstMatch, "a record on the place's page")
        step("place-page")
        back()
        XCTAssertEqual(all("place").firstMatch.label, name)

        // Two chosen, merged under one name.
        let rows = all("place")
        let second = rows.element(boundBy: 1).label
        tap(el("places-select"), "Select")
        tap(rows.element(boundBy: 0), "the first place")
        tap(rows.element(boundBy: 1), "the second place")
        XCTAssertTrue(rows.element(boundBy: 0).isSelected && rows.element(boundBy: 1).isSelected,
                      "the chosen places aren't ticked")
        let merge = drawn(el("places-merge"), "Merge")
        XCTAssertTrue(merge.isEnabled, "Merge is off with two chosen")
        step("places-chosen")
        merge.tap()
        drawn(app.textFields.firstMatch, "the merged place's name")
        step("places-merge-name")
        tap(app.navigationBars.buttons[s("places_merge")].firstMatch, "Merge in the sheet")
        settle(1.5)
        XCTAssertEqual(all("place").matching(NSPredicate(format: "label == %@", second)).count, 0,
                       "the second place is still a row of its own")
        step("places-merged")
    }
}
