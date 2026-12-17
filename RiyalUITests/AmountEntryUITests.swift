import XCTest

/// Typing an amount into Add's amount field on the demo store, in Arabic and in English
/// (M17: in Arabic the typed figure never showed on the owner's iPhone). Each run keeps
/// screenshots of the form before and after, and logs what the field holds and whether
/// Save turned on, so the job's artifact says whether the text was entered and not
/// drawn, or never entered at all. It was entered and not drawn: a right-to-left field
/// lost its line of Arabic-Indic digits (fixed by `amountEntry`). Run by hand: `gh workflow run ios.yml --ref <branch>
/// -f run=uitests`.
final class AmountEntryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    func testArabic() {
        typeAmount(language: "ar", locale: "ar_OM", keys: ["١", "٢", "٫", "٥"])
    }

    func testEnglish() {
        typeAmount(language: "en", locale: "en_OM", keys: ["1", "2", ".", "5"])
    }

    private func typeAmount(language: String, locale: String, keys: [String]) {
        let app = XCUIApplication()
        app.launchArguments = ["-RiyalDemo", "-RiyalTab", "home",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()

        let add = app.buttons["add"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "Add not found")
        add.tap()
        let field = app.textFields["amount"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "amount field not found")
        field.tap()
        shot(app, "\(language)-1-open")

        let shown = app.keys.allElementsBoundByIndex.map(\.label)
        print("AMOUNT[\(language)] keyboard keys: \(shown)")
        for key in keys {
            // The Arabic pad lists each key twice (its preview layout too).
            let button = app.keys[key].firstMatch
            if button.exists {
                button.tap()
            } else {
                // No on-screen key by that name (a hardware keyboard, or another label):
                // type the character itself.
                print("AMOUNT[\(language)] no key \(key); typing it")
                field.typeText(key)
            }
        }
        shot(app, "\(language)-2-typed")

        let value = field.value as? String ?? "(none)"
        let save = app.buttons["save"]
        print("AMOUNT[\(language)] field value: \(value); save enabled: \(save.exists && save.isEnabled)")
        XCTAssertTrue(save.exists && save.isEnabled, "Save stayed off: the amount wasn't taken")
        // The Arabic pad's digits are turned into the app's Latin ones as they are typed.
        XCTAssertEqual(value, "12.5", "The field holds something else")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
