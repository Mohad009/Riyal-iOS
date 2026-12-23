import XCTest

/// Budgets and goals on Home, on the demo store: a cap added to this month's budget, a
/// budget started for last month, a goal's target changed, and a goal added.
final class PlansWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "home")
        drawn(el("period-title"), "Home")

        // This month's budget: 270 in caps, then bills capped at 20 more.
        let edit = el("budget-edit")
        scrollTo(edit)
        drawn(labelled("270.000"), "the budget's total")
        step("budget")
        opensSheet(edit, "the budget's Edit")
        addCap("bills", "20")
        step("budget-editor")
        save()
        scrollTo(el("budget-edit"))
        drawn(labelled("290.000"), "the budget's new total")
        step("budget-saved")

        // Last month has none yet: start one.
        app.swipeDown()
        app.swipeDown()
        tap(el("period-back"), "the earlier arrow")
        let start = el("budget-start")
        scrollTo(start)
        opensSheet(start, "Start a budget")
        addCap("food", "30")
        save()
        let lastEdit = el("budget-edit")
        scrollTo(lastEdit)
        drawn(lastEdit, "last month's new budget")
        drawn(labelled("30.000"), "last month's budget total")
        step("budget-started")
        app.swipeDown()
        app.swipeDown()
        tap(el("period-forward"), "the later arrow")

        // The demo's goal: a new target changes what the row says.
        let goal = el("goal-row")
        scrollTo(goal)
        let before = drawn(goal, "the goal").label
        opensSheet(goal, "the goal")
        let target = drawn(app.textFields["goal_target"], "the goal's target")
        clear(target)
        target.typeText("3000")
        save()
        labelChanges(el("goal-row"), from: before, "the goal after a new target")
        step("goal-edited")

        // A new goal.
        let add = el("goal-add")
        scrollTo(add)
        opensSheet(add, "Add a goal")
        enter("Walk goal", into: el("goal-name"), "the goal's name")
        enter("100", into: app.textFields["goal_target"], "the goal's target")
        enter("10", into: app.textFields["goal_saved"], "what is saved so far")
        step("goal-new")
        save()
        let added = all("goal-row").matching(NSPredicate(format: "label CONTAINS %@", "Walk goal")).firstMatch
        scrollTo(added)
        drawn(added, "the new goal")
        step("goal-added")
    }

    /// Caps a category in the open budget editor.
    private func addCap(_ category: String, _ amount: String) {
        step("budget-editor-open")
        let chip = el("cap-" + category)
        // The chips are a sideways grid, built only as far as it shows.
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "cap-")).firstMatch
        drawn(row, "the categories to cap")
        scrollSideways(to: chip, in: row)
        drawn(chip, "\(category)'s chip in the editor")
        chip.tap()
        let fields = app.textFields.matching(identifier: "cap-amount")
        let field = fields.element(boundBy: fields.count - 1)
        scrollTo(field)
        enter(amount, into: field, "\(category)'s cap")
    }

    /// One tap on a button that opens an editor, with the list at rest: the editor opens and
    /// stays. (Tapping again when it wasn't there hid the sheet that closed itself, M21.)
    private func opensSheet(_ button: XCUIElement, _ what: String) {
        settle(1)
        tap(button, what)
        let saveButton = app.navigationBars.buttons[s("action_save")].firstMatch
        XCTAssertTrue(saveButton.waitForExistence(timeout: 4), "\(what) didn't open the editor")
        settle(1.5)
        XCTAssertTrue(saveButton.exists, "\(what): the editor closed by itself")
    }

    private func save() {
        let button = app.navigationBars.buttons[s("action_save")].firstMatch
        XCTAssertTrue(button.isEnabled, "Save is off")
        tap(button, "Save")
        settle()
    }
}
