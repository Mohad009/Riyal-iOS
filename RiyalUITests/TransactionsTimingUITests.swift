import XCTest

/// How long Transactions takes to show its first record on a long history (M17: slow on
/// its first open). The demo store with ten years of made-up records; the time from the
/// tab's tap to the first record, the first time and again after leaving the tab. Logged
/// as `TXNS[...]` lines for the job's summary; nothing is asserted but that it shows.
final class TransactionsTimingUITests: XCTestCase {
    func testFirstOpenOnALongHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-RiyalDemo", "-RiyalDemoMonths", "120", "-RiyalTab", "home",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_OM"]
        app.launch()
        XCTAssertTrue(app.buttons["add"].waitForExistence(timeout: 60), "Home never showed")
        // The splash gone and Home settled.
        sleep(3)

        let tab = app.tabBars.buttons["Transactions"]
        let home = app.tabBars.buttons["Home"]
        let record = app.descendants(matching: .any)["record"].firstMatch

        var first = Date()
        tab.tap()
        XCTAssertTrue(record.waitForExistence(timeout: 60), "No record showed")
        let firstOpen = Date().timeIntervalSince(first)

        home.tap()
        sleep(1)
        first = Date()
        tab.tap()
        XCTAssertTrue(record.waitForExistence(timeout: 60))
        let again = Date().timeIntervalSince(first)

        print(String(format: "TXNS[first open] %.2f s", firstOpen))
        print(String(format: "TXNS[again] %.2f s", again))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "transactions-long-history"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
