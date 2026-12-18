import XCTest

/// Needs a category on the demo store, in English and Arabic (M17: the owner's
/// screenshots showed a page with no title, a strip pinned over it and cut names): the
/// page, a name's filing sheet, and the sheet scrolled to its records. Screenshots only,
/// to look at; it fails only if the page or a name isn't there.
final class NeedsCategoryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    func testArabic() { walk(language: "ar", locale: "ar_OM") }

    func testEnglish() { walk(language: "en", locale: "en_OM") }

    private func walk(language: String, locale: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-RiyalDemo", "-RiyalTab", "home", "-RiyalOpen", "needsCategory",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()

        let row = app.buttons["needs-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no name on Needs a category")
        shot(app, "\(language)-needs-1-page")
        row.tap()
        sleep(2)
        shot(app, "\(language)-needs-2-sheet")
        app.swipeUp()
        sleep(1)
        shot(app, "\(language)-needs-3-sheet-scrolled")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
