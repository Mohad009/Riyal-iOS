import XCTest
import UIKit

/// Typing an amount into Add's amount field on the demo store, in Arabic and in English
/// (M17: in Arabic the typed figure never showed on the owner's iPhone). Each run keeps
/// screenshots of the form before and after, and logs what the field holds and whether
/// Save turned on, so the job's artifact says whether the text was entered and not
/// drawn, or never entered at all. It was entered and not drawn while the field had the
/// focus, in a SwiftUI field either way round (now UIKit's, `AmountField`). So the test
/// also counts the dark pixels of the field itself while it is being edited: a figure
/// drawn in the text colour has some, an empty field (placeholder, blue caret) has none.
/// Run by hand: `gh workflow run ios.yml --ref <branch> -f run=uitests`.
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
        let inked = Self.inkedPixels(field.screenshot().image)
        print("AMOUNT[\(language)] text pixels while editing: \(inked)")
        XCTAssertGreaterThan(inked, 40, "The figure isn't drawn while the field is edited")

        let value = field.value as? String ?? "(none)"
        let save = app.buttons["save"]
        print("AMOUNT[\(language)] field value: \(value); save enabled: \(save.exists && save.isEnabled)")
        XCTAssertTrue(save.exists && save.isEnabled, "Save stayed off: the amount wasn't taken")
        // The Arabic pad's digits are turned into the app's Latin ones as they are typed.
        XCTAssertEqual(value, "12.5", "The field holds something else")

        // The rest of the form, the categories among it.
        app.swipeUp()
        sleep(1)
        shot(app, "\(language)-3-form")
    }

    /// How many of `image`'s pixels are dark and grey (the text colour in light mode),
    /// leaving out the light placeholder and the blue caret.
    private static func inkedPixels(_ image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 0 }
        let width = cg.width, height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        var count = 0
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i] < 90 && bytes[i + 1] < 90 && bytes[i + 2] < 90 {
            count += 1
        }
        return count
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
