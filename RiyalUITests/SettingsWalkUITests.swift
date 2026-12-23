import XCTest

/// Settings on the demo store: each row opens its page or sheet and comes back, and each
/// switch changes what it says it changes (the budget and goals sections on Home).
/// Backup, restore and paste have their own walk (`DataWalkUITests`).
final class SettingsWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "settings")
        drawn(title("tab_settings"), "Settings' title")
        // Opens the iPhone's own Settings, so it is only looked at, not tapped.
        drawn(el("setting-language"), "Language")
        step("settings")

        sheet("setting-currency", shows: app.navigationBars.staticTexts[s("cur_pick_title")].firstMatch)
        sheet("setting-rates", shows: app.navigationBars.staticTexts[s("cur_rates_title")].firstMatch)
        page("setting-capture")
        // Teaching again opens the setup over everything, with Close.
        tap(el("setting-teach"), "Teach Riyal again")
        tap(app.navigationBars.buttons[s("action_close")].firstMatch, "Close the setup")
        drawn(el("setting-teach"), "Settings after the setup")

        // Switches that only change a setting: each says it changed, and goes back.
        for id in ["switch-scan-on-open", "switch-notices", "switch-confirm-transfers", "switch-smart-rules"] {
            scrollTo(el(id))
            flip(id)
            flip(id)
        }

        // Accounts' row moves to the Accounts tab.
        tap(scrolled("setting-accounts"), "Bank accounts")
        drawn(title("tab_accounts", table: "IOS"), "Accounts' title, from the accounts row")
        XCTAssertTrue(isChosen("accounts"), "the accounts row didn't open Accounts")
        goTo("settings")

        page("setting-categories", title: title("cats_title"))
        page("setting-lists", title: title("set_lists"))
        page("setting-deleted", title: title("deleted_title"))
        page("setting-subscriptions", title: title("subs_title", table: "IOS"))

        budgetsAndGoals()

        // Data: export asks first; the backup sheet; Repair (its own sheet); the log.
        tap(scrolled("setting-export"), "Export")
        drawn(app.alerts.firstMatch, "the export question")
        step("export-ask")
        tap(app.alerts.buttons[s("action_cancel")].firstMatch, "Cancel")
        sheet("setting-backup", shows: app.navigationBars.staticTexts[s("backup_save_title")].firstMatch)
        page("setting-log")
        page("setting-changelog")
        page("setting-privacy")

        // Erase everything asks first, and Cancel leaves everything.
        tap(scrolled("setting-wipe"), "Erase everything")
        drawn(app.alerts.firstMatch, "the erase question")
        step("wipe-ask")
        tap(app.alerts.buttons[s("action_cancel")].firstMatch, "Cancel")
        goTo("home")
        drawn(el("period-title"), "Home after Cancel")
    }

    /// The row, scrolled to.
    private func scrolled(_ id: String) -> XCUIElement {
        let row = el(id)
        if !(row.exists && row.isHittable) { scrollTo(row) }
        if !(row.exists && row.isHittable) { scrollTo(row, up: false) }
        return row
    }

    /// A row that opens a sheet showing `shows`, closed again.
    private func sheet(_ id: String, shows: XCUIElement) {
        tap(scrolled(id), id)
        drawn(shows, "what \(id) opens")
        step(id)
        closeSheet()
        drawn(el(id), "\(id) after its sheet")
    }

    /// A row that pushes a page, and back.
    private func page(_ id: String, title: XCUIElement? = nil) {
        tap(scrolled(id), id)
        settle()
        if let title { drawn(title, "the page \(id) opens") }
        XCTAssertFalse(el(id).exists && el(id).isHittable, "\(id) didn't open a page")
        step(id)
        back()
        drawn(el(id), "\(id) after Back")
    }

    /// Budgets and goals off: their sections leave Home; on: they are back.
    private func budgetsAndGoals() {
        scrollTo(el("switch-budgets"))
        XCTAssertEqual(flip("switch-budgets"), "0")
        XCTAssertEqual(flip("switch-goals"), "0")
        goTo("home")
        drawn(el("period-title"), "Home")
        XCTAssertFalse(text("budget_title").exists, "the budget is still on Home")
        XCTAssertFalse(text("goals_title").exists, "the goals are still on Home")
        step("home-without-plans")
        goTo("settings")
        scrollTo(el("switch-budgets"))
        XCTAssertEqual(flip("switch-budgets"), "1")
        XCTAssertEqual(flip("switch-goals"), "1")
        goTo("home")
        let budget = text("budget_title")
        scrollTo(budget)
        drawn(budget, "the budget on Home")
        let goals = text("goals_title")
        scrollTo(goals)
        drawn(goals, "the goals on Home")
        step("home-with-plans")
        goTo("settings")
    }
}
