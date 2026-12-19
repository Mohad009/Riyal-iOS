import XCTest

/// A fresh install (`-RiyalFresh`): the welcome, then every step of the setup on the demo's
/// made-up messages (history, live capture, reading, the accounts found, the questions),
/// ending on Home.
final class SetupWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, fresh: true)

        // The welcome.
        let start = el("onboarding-start")
        drawn(start, "Get started", timeout: 30)
        drawn(text("app_name"), "the app's name")
        step("welcome")
        start.tap()

        // 1: history, nothing brought in.
        let history = text("history_title", table: "IOS")
        drawn(history, "the history step")
        step("setup-history")
        tap(el("setup-continue"), "Continue")

        // 2: live capture; the demo's messages count as already arriving. Its test line
        // is under the guide (a list header iOS may write in capitals), so the step is
        // known by the history's title going and its own Continue.
        gone(history, "the history step")
        drawn(el("setup-continue"), "the capture step's Continue")
        step("setup-capture")
        tap(el("setup-continue"), "Continue")
        allowSystemAlert()

        // 3: reading, then the accounts found.
        let right = button("setup_accounts_right")
        let none = button("setup_continue")
        let end = Date().addingTimeInterval(120)
        while Date() < end && !right.exists && !none.exists { settle(1) }
        step("setup-accounts")
        tap(right.exists ? right : none, "the accounts are right")

        // 4: the questions, answered yes until done (Skip after a few).
        var answered = 0
        let yes = button("setup_yes")
        let done = text("setup_done_title")
        while yes.waitForExistence(timeout: 5) && !done.exists {
            if answered == 0 { step("setup-question") }
            if answered >= 6 {
                tap(button("setup_skip"), "Skip")
                break
            }
            yes.tap()
            answered += 1
            settle()
        }
        print("SETUP[\(lang.rawValue)] questions answered: \(answered)")

        // 5: done (shown two seconds), then Home by itself.
        let tabs = app.tabBars.firstMatch
        let end2 = Date().addingTimeInterval(30)
        while Date() < end2 && !done.exists && !tabs.exists { settle(0.3) }
        if done.exists { step("setup-done") }
        XCTAssertTrue(tabs.waitForExistence(timeout: 15), "Home never came after the setup")
        drawn(el("period-title"), "Home's period")
        drawn(el("add"), "Add")
        step("home-after-setup")
    }
}
