import XCTest

/// The design errors the owner and a tester found on their iPhones (M21), each checked as it
/// showed: by where things are drawn and by what one tap does, not by what they hold. Written
/// to fail on the build they were found on.
final class DesignUITests: WalkCase {

    // MARK: - One tap opens a sheet, and it stays

    func testPlanSheetsEnglish() { planSheets(.en) }
    func testPlanSheetsArabic() { planSheets(.ar) }

    /// Start a budget and Add a goal on an empty Home: one tap each, and two seconds later
    /// the sheet is still there. (It opened, closed, and opened for good on the second tap;
    /// `PlansWalkUITests` tapped again when it wasn't there, so it never saw this.)
    private func planSheets(_ lang: Lang) {
        launch(lang, tab: "home", empty: true)
        for (id, what) in [("budget-start", "Start a budget"), ("goal-add", "Add a goal")] {
            let button = el(id)
            scrollTo(button)
            drawn(button, what)
            // The list at rest, so the one tap is a tap and not a scroll being stopped.
            settle(1.5)
            button.tap()
            let save = app.navigationBars.buttons[s("action_save")].firstMatch
            XCTAssertTrue(save.waitForExistence(timeout: 4), "\(what): one tap opened nothing")
            settle(2.5)
            step(id + "-after-one-tap")
            XCTAssertTrue(save.exists, "\(what): the sheet closed by itself")
            closeSheet()
            settle(1)
            XCTAssertFalse(save.exists, "\(what): Cancel left a sheet open")
        }
    }

    // MARK: - Choosing a category moves nothing

    func testCategoryTilesEnglish() { categoryTiles(.en) }
    func testCategoryTilesArabic() { categoryTiles(.ar) }

    /// Add's category tiles: each one's frame before and after it is chosen, three rows in
    /// line, the first column under the form's other rows, and the rest a swipe away.
    private func categoryTiles(_ lang: Lang) {
        launch(lang, tab: "home", open: "add")
        hideKeyboard()
        let row = el("categories")
        scrollTo(row)
        clearOfBars(row)
        drawn(row, "the categories")
        settle()
        step("tiles-before")
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category-'"))
        let ids = tiles.allElementsBoundByIndex.filter { $0.isHittable }.map(\.identifier)
        XCTAssertGreaterThan(ids.count, 3, "hardly any category tiles")
        for id in ids {
            let tile = el(id)
            guard !tile.isSelected else { continue }
            let before = tile.frame
            tile.tap()
            settle(0.6)
            XCTAssertTrue(tile.isSelected, "\(id) isn't chosen after a tap")
            let after = tile.frame
            XCTAssertEqual(before.height, after.height, accuracy: 0.5, "\(id) changed height when chosen")
            XCTAssertEqual(before.width, after.width, accuracy: 0.5, "\(id) changed width when chosen")
            XCTAssertEqual(before.minY, after.minY, accuracy: 0.5, "\(id) moved when chosen")
        }
        step("tiles-after")

        let frames = ids.map { el($0).frame }
        XCTAssertEqual(Set(frames.map { $0.minY.rounded() }).count, 3, "the tiles aren't in three rows")
        // The same margin as the row above (the shop's name), on the side it is read from.
        let shop = el("merchant").frame
        let start = lang == .en ? frames.map(\.minX).min() ?? 0 : frames.map(\.maxX).max() ?? 0
        XCTAssertEqual(start, lang == .en ? shop.minX : shop.maxX, accuracy: 2,
                       "the tiles start elsewhere than the form's rows")
        // The last one, which the form began with, is there after a few swipes.
        let other = categoryTile("other")
        drawn(other, "Other, the last category")
        step("tiles-end")
    }

    // MARK: - A new sender

    func testNewSenderEnglish() { newSender(.en) }
    func testNewSenderArabic() { newSender(.ar) }

    /// A message from someone Riyal doesn't know, at the top of Home: turned away and taken
    /// back, then added; and the same question on the setup's accounts page.
    private func newSender(_ lang: Lang) {
        launch(lang, tab: "home", open: "newSender")
        drawn(el("new-sender-add"), "Add")
        step("new-sender")
        tap(el("new-sender-refuse"), "Not my bank")
        gone(el("new-sender-add"), "the question after a no")
        notice()
        tapNoticeAction()
        drawn(el("new-sender-add"), "the question, asked again after Undo")
        tap(el("new-sender-add"), "Add")
        gone(el("new-sender-add"), "the question after a yes")
        settle(2)
        step("new-sender-added")
        goTo("transactions")
        search("Example Trading")
        drawn(records(mentioning: "EXAMPLE TRADING").firstMatch, "the message's record")
    }

    // MARK: - Add: its kinds in one row, and yesterday's date

    func testAddYesterdayEnglish() throws { try addYesterday(.en) }
    func testAddYesterdayArabic() throws { try addYesterday(.ar) }

    /// The three kinds side by side, then a payment dated yesterday, which Transactions lists
    /// under Yesterday.
    private func addYesterday(_ lang: Lang) throws {
        let calendar = Calendar(identifier: .gregorian)
        let yesterday = calendar.component(.day, from: Date().addingTimeInterval(-86_400))
        try XCTSkipIf(calendar.component(.day, from: Date()) == 1, "yesterday is on the calendar's other page")

        launch(lang, tab: "home", open: "add")
        let kinds = drawn(el("record-kind"), "the kinds").buttons
        XCTAssertEqual(kinds.count, 3, "not three kinds")
        let tops = Set(kinds.allElementsBoundByIndex.map { $0.frame.minY.rounded() })
        XCTAssertEqual(tops.count, 1, "the kinds aren't in one row")
        step("add")

        enter("4", into: app.textFields["amount"], "the amount")
        hideKeyboard()
        // The date before the shop: scrolled to the shop, the date's row is under the sheet's
        // title bar, which takes the tap.
        let date = app.datePickers["add-date"].firstMatch
        scrollTo(date)
        tap(drawn(date, "the date").buttons.firstMatch, "the date")
        settle()
        step("add-calendar")
        // The day's button says the whole date, whose digits may be Arabic ones there: the
        // screen shows Latin ones, but VoiceOver's words are iOS's own.
        let days = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.width < 80 }
        let day = days.last { numbers(in: $0.label).contains(yesterday) }
        try XCTUnwrap(day, "yesterday isn't on the calendar: \(days.map(\.label))").tap()
        settle()
        // A tap outside closes the calendar.
        app.navigationBars.firstMatch.tap()
        settle()
        let shop = el("merchant")
        scrollTo(shop)
        enter("Walk Yesterday", into: shop, "the shop")
        hideKeyboard()
        step("add-yesterday")
        tap(el("save"), "Save")
        gone(el("save"), "Add after saving")

        goTo("transactions")
        search("Walk Yesterday")
        drawn(records(mentioning: "Walk Yesterday").firstMatch, "the new record")
        XCTAssertTrue(text("day_yesterday").exists, "it isn't under Yesterday")
        step("listed-yesterday")
    }

    /// The whole numbers in `label`, whatever digits they are written in.
    private func numbers(in label: String) -> [Int] {
        label.split { !$0.isWholeNumber }.compactMap { run in
            Int(run.compactMap(\.wholeNumberValue).map(String.init).joined())
        }
    }

    // MARK: - The empty store

    func testEmptyPagesEnglish() { emptyPages(.en) }
    func testEmptyPagesArabic() { emptyPages(.ar) }

    /// Every tab with nothing in it, and the pages a new user can reach; on Accounts, Add an
    /// account is a button's height and says what it is.
    private func emptyPages(_ lang: Lang) {
        launch(lang, tab: "home", empty: true)
        step("empty-home")
        for tab in ["transactions", "analysis"] {
            goTo(tab)
            step("empty-" + tab)
        }
        goTo("accounts")
        settle()
        step("empty-accounts")
        let add = drawn(el("acct-add"), "Add an account")
        XCTAssertLessThan(add.frame.height, 80, "Add an account isn't a button's height")
        XCTAssertTrue(add.label.contains(s("acct_add")), "Add an account says \"\(add.label)\"")
        add.tap()
        drawn(el("acct-name"), "the new account's name")
        closeSheet()

        goTo("settings")
        step("empty-settings")
        // In the page's own order, so each is further down; and clear of the title bar, where
        // a tap takes the list back to its top instead (Categories, on iOS 27).
        for (row, name) in [("setting-capture", "captured"), ("setting-categories", "categories"),
                            ("setting-lists", "lists"), ("setting-deleted", "deleted"),
                            ("setting-subscriptions", "subscriptions")] {
            let link = el(row)
            scrollTo(link)
            clearOfBars(link)
            // The list at rest: a tap while it still slides only stops it.
            settle(1)
            step("before-" + name)
            tap(link, row, opens: app.navigationBars.buttons["BackButton"])
            settle()
            step("empty-" + name)
            back()
        }
    }

    // MARK: - The setup with nothing brought in

    func testEmptySetupEnglish() { emptySetup(.en) }
    func testEmptySetupArabic() { emptySetup(.ar) }

    /// The first launch with no messages anywhere: every step shot, ending on Home. No page
    /// asks about accounts there are none of, and the last one says Riyal is ready.
    private func emptySetup(_ lang: Lang) {
        launch(lang, fresh: true, empty: true)
        tap(drawn(el("onboarding-start"), "Get started", timeout: 30), "Get started")
        let history = text("history_title", table: "IOS")
        drawn(history, "the history step")
        tap(el("setup-continue"), "Continue")
        gone(history, "the history step")
        drawn(el("setup-continue"), "I've made it")
        drawn(el("setup-later"), "Set up later")
        step("setup-capture-nothing-yet")
        // Said to be made in one language, left for later in the other.
        tap(el(lang == .en ? "setup-continue" : "setup-later"), "the capture step's way on")
        allowSystemAlert()

        let end = Date().addingTimeInterval(60)
        let tabs = app.tabBars.firstMatch
        let ready = text("setup_ready_title", table: "IOS")
        var shot = 0
        while Date() < end && !tabs.exists {
            if button("setup_continue").exists {
                step("setup-accounts-none")
                XCTFail("a page asks about accounts, and there are none")
                return
            }
            if shot < 4 && ready.exists {
                shot += 1
                step("setup-done-nothing")
            }
            settle(0.3)
        }
        XCTAssertGreaterThan(shot, 0, "the last page never said Riyal is ready")
        XCTAssertTrue(tabs.waitForExistence(timeout: 15), "Home never came after the setup")
        settle(1)
        step("home-after-empty-setup")
    }

    // MARK: - The live-capture guide

    func testLiveCaptureGuideEnglish() { liveCaptureGuide(.en) }
    func testLiveCaptureGuideArabic() { liveCaptureGuide(.ar) }

    /// The guide from Settings: its video where it shows (iOS 27), playing over the page and
    /// closed again, its written steps behind a tap, and "I've made it", after which Riyal
    /// waits instead of asking.
    private func liveCaptureGuide(_ lang: Lang) {
        launch(lang, tab: "settings", empty: true)
        let row = el("setting-capture")
        scrollTo(row)
        tap(row, "Live capture")
        settle()
        drawn(text("capture_never", table: "IOS"), "no message yet")
        step("captured-empty")
        tap(text("capture_guide_title", table: "IOS"), "the guide")
        settle()
        step("guide")
        if #available(iOS 27, *) {
            // As wide as the card it heads: it came out narrower, and once the size of an icon.
            let video = drawn(el("guide-video"), "the guide's video")
            XCTAssertGreaterThan(video.frame.width, app.windows.firstMatch.frame.width * 0.85, "the video is small")
            tap(video, "the video")
            settle(3)
            step("guide-playing")
            app.swipeDown(velocity: .fast)
            settle()
            drawn(video, "the guide after its video")
            tap(el("guide-steps"), "Read the steps")
            drawn(text("capture_step_new_1", table: "IOS"), "the first step")
            step("guide-written")
            closeSheet()
        } else {
            XCTAssertFalse(el("guide-video").exists, "the video shows another iOS's Shortcuts")
        }
        scrollTo(text("capture_open_shortcuts", table: "IOS"))
        step("guide-end")
        tap(el("capture-made"), "I've made it", opens: text("capture_waiting", table: "IOS"))
        settle()
        step("captured-waiting")
        drawn(text("capture_waiting", table: "IOS"), "waiting for the first message")
    }
}
