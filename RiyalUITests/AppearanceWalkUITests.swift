import XCTest
import UIKit

/// The five tabs in dark mode, and at the largest text size in both languages: each tab's
/// title and main controls drawn inside the screen and touchable, nothing pushed off
/// either side.
final class AppearanceWalkUITests: WalkCase {
    func testDarkEnglish() { walk(.en, dark: true) }
    func testLargestTextEnglish() { walk(.en, largest: true) }
    func testLargestTextArabic() { walk(.ar, largest: true) }

    private func walk(_ lang: Lang, dark: Bool = false, largest: Bool = false) {
        launch(lang, tab: "home", dark: dark, largestText: largest)
        let tag = dark ? "dark" : "ax5"

        tab("home", title: "tab_home", main: ["period-title", "period-back", "period-forward", "add", "bell", "filter"], tag)
        if dark {
            // Dark: the screen behind the cards is dark.
            let shot = app.screenshot().image
            XCTAssertLessThan(Self.brightness(shot), 0.35, "dark mode isn't dark")
        }
        tab("transactions", title: "tab_transactions", main: ["txn-pages", "sort", "filter"], tag)
        drawn(records.firstMatch, "a record")
        tab("analysis", title: "an_title", main: ["analysis-tabs", "period-title"], tag)
        tab("accounts", title: "tab_accounts", table: "IOS", main: ["acct-demo_main"], tag)
        // A row wider than tall: its name isn't squeezed to a letter a line by the balance.
        let row = el("acct-demo_main").frame
        XCTAssertLessThan(row.height, row.width, "an account's row is squeezed (\(row))")
        tab("settings", title: "tab_settings", main: ["setting-currency"], tag)
    }

    private func tab(_ name: String, title key: String, table: String = "Localizable", main: [String], _ tag: String) {
        goTo(name)
        app.swipeDown()
        settle()
        let window = app.windows.firstMatch.frame
        for id in main {
            let e = drawn(el(id), "\(id) on \(name)")
            XCTAssertGreaterThanOrEqual(e.frame.minX, window.minX - 1, "\(id) runs off the left on \(name)")
            XCTAssertLessThanOrEqual(e.frame.maxX, window.maxX + 1, "\(id) runs off the right on \(name)")
        }
        // The large title, or the inline one at the largest sizes.
        XCTAssertTrue(title(key, table: table).waitForExistence(timeout: 5), "\(name)'s title isn't shown")
        for i in 0..<app.tabBars.buttons.count {
            XCTAssertTrue(app.tabBars.buttons.element(boundBy: i).isHittable, "tab \(i) can't be touched")
        }
        step("\(tag)-\(name)")
    }

    /// The mean brightness of the top fifth of `image` (behind the title), 0 to 1.
    private static func brightness(_ image: UIImage) -> Double {
        guard let cg = image.cgImage else { return 1 }
        let width = 40, height = 40
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 1 }
        let top = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: cg.height / 5)) ?? cg
        context.draw(top, in: CGRect(x: 0, y: 0, width: width, height: height))
        var sum = 0
        for i in stride(from: 0, to: bytes.count, by: 4) { sum += Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2]) }
        return Double(sum) / Double(width * height * 3 * 255)
    }
}
