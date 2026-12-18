import XCTest

/// The two languages a walk runs in.
enum Lang: String {
    case en, ar

    var locale: String { self == .en ? "en_OM" : "ar_OM" }
}

/// The app's own words, read from its string catalogs in the repo, so a walk finds a
/// button by what it says in either language without a copy of the strings to go stale.
/// The simulator reads the Mac's files, so the catalogs are found from this file's path.
enum Catalog {
    private static let catalogs: [String: [String: Any]] = {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Riyal/Resources")
        var out: [String: [String: Any]] = [:]
        for table in ["Localizable", "IOS"] {
            let url = resources.appending(path: table + ".xcstrings")
            guard let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let strings = json["strings"] as? [String: Any] else {
                XCTFail("string catalog not readable: \(url.path)")
                continue
            }
            out[table] = strings
        }
        return out
    }()

    /// The string for `key` in `lang`; for a plural, its "other" form.
    static func string(_ key: String, _ lang: Lang, table: String = "Localizable") -> String {
        guard let entry = catalogs[table]?[key] as? [String: Any],
              let local = (entry["localizations"] as? [String: Any])?[lang.rawValue] as? [String: Any] else {
            XCTFail("no \(lang.rawValue) string for \(table).\(key)")
            return key
        }
        if let unit = local["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
            return value
        }
        if let plural = (local["variations"] as? [String: Any])?["plural"] as? [String: Any],
           let other = plural["other"] as? [String: Any],
           let unit = other["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
            return value
        }
        XCTFail("no value for \(table).\(key) in \(lang.rawValue)")
        return key
    }
}

/// What every walk shares: the demo store launched in a language, the tabs, the app's own
/// words, a screenshot at each step, and checks that something is drawn where it can be
/// seen and touched, not only that it exists (M17's lesson: an amount field held the
/// figure while nothing showed).
///
/// A walk runs as `testEnglish` and `testArabic`, each calling `walk()` with `lang` set.
/// Made-up data only: every launch passes `-RiyalDemo`, a store of its own made afresh.
class WalkCase: XCTestCase {
    var app: XCUIApplication!
    var lang = Lang.en
    private var stepNumber = 0

    override func setUp() {
        super.setUp()
        // A walk's steps build on each other: the first failure ends it, with its screenshot.
        continueAfterFailure = false
    }

    // MARK: - Launching

    /// The demo store in `lang`, on `tab`, opening `open` (a page or sheet the demo knows).
    func launch(_ lang: Lang, tab: String = "home", open: String? = nil, dark: Bool = false,
                largestText: Bool = false, fresh: Bool = false) {
        self.lang = lang
        app = XCUIApplication()
        var args = ["-RiyalDemo", "-RiyalTab", tab, "-AppleLanguages", "(\(lang.rawValue))", "-AppleLocale", lang.locale]
        if let open { args += ["-RiyalOpen", open] }
        if dark { args += ["-RiyalAppearance", "dark"] }
        if fresh { args += ["-RiyalFresh"] }
        if largestText {
            args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchArguments = args
        app.launch()
        if !fresh {
            // The tab bar is there once the splash has lifted.
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30), "the tabs never showed")
            settle()
        }
    }

    /// A moment for an animation or a sheet to finish.
    func settle(_ seconds: Double = 1) {
        Thread.sleep(forTimeInterval: seconds)
    }

    // MARK: - Words

    /// The app's string for `key` in the walk's language.
    func s(_ key: String, table: String = "Localizable") -> String {
        Catalog.string(key, lang, table: table)
    }

    /// The longest fixed part of a string with a figure or name in it, between its
    /// placeholders: "Archived (%lld)" → "Archived (", "%@ found" → "found".
    func stem(_ key: String, table: String = "Localizable") -> String {
        let full = s(key, table: table)
        let parts = full.replacingOccurrences(of: "%([0-9]+\\$)?(lld|ld|d|@|s|f)", with: "\u{0}",
                                              options: .regularExpression)
            .split(separator: "\u{0}").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.max { $0.count < $1.count } ?? full
    }

    // MARK: - Finding

    /// The element with this accessibility identifier, whatever kind it is.
    func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Every element with this identifier.
    func all(_ id: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: id)
    }

    /// A button by the app's word for it.
    func button(_ key: String, table: String = "Localizable") -> XCUIElement {
        app.buttons[s(key, table: table)].firstMatch
    }

    /// An element whose label holds `text`.
    func labelled(_ text: String, _ type: XCUIElement.ElementType = .any) -> XCUIElement {
        app.descendants(matching: type).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Text on screen that says `key`'s words (its fixed part, for a formatted one).
    func text(_ key: String, table: String = "Localizable") -> XCUIElement {
        let words = stem(key, table: table)
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)).firstMatch
    }

    /// The records listed (Transactions and the pages like it).
    var records: XCUIElementQuery { all("record") }

    /// Records whose row mentions `text`.
    func records(mentioning text: String) -> XCUIElementQuery {
        records.matching(NSPredicate(format: "label CONTAINS %@", text))
    }

    // MARK: - Is it drawn?

    /// Waits for `element`, then checks it is on screen: inside the window, with a size,
    /// and touchable. Returns it, for a tap.
    @discardableResult
    func drawn(_ element: XCUIElement, _ what: String, timeout: Double = 10,
               file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(what): not there", file: file, line: line)
        let frame = element.frame
        let window = app.windows.firstMatch.frame
        XCTAssertFalse(frame.isEmpty, "\(what): drawn with no size", file: file, line: line)
        XCTAssertTrue(window.intersects(frame), "\(what): drawn outside the screen (\(frame) in \(window))",
                      file: file, line: line)
        if !element.isHittable {
            // Below the fold, or under the keyboard: one scroll, then it has to be there.
            scrollTo(element)
        }
        XCTAssertTrue(element.isHittable, "\(what): on screen but can't be touched", file: file, line: line)
        return element
    }

    /// Waits for `element` and taps it, once it is drawn.
    func tap(_ element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        drawn(element, what, file: file, line: line).tap()
    }

    /// Scrolls the screen's list until `element` can be touched (a few swipes at most).
    func scrollTo(_ element: XCUIElement, up: Bool = true, tries: Int = 6) {
        var left = tries
        while left > 0 && !(element.exists && element.isHittable) {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch
                : app.scrollViews.firstMatch.exists ? app.scrollViews.firstMatch : app.windows.firstMatch
            if up { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
            left -= 1
        }
    }

    /// Waits for `element` to go.
    func gone(_ element: XCUIElement, _ what: String, timeout: Double = 10,
              file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "exists == false")
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: timeout), .completed, "\(what): still there",
                       file: file, line: line)
    }

    /// Waits until `element`'s label is no longer `old`, and returns the new one.
    @discardableResult
    func labelChanges(_ element: XCUIElement, from old: String, _ what: String, timeout: Double = 5,
                      file: StaticString = #filePath, line: UInt = #line) -> String {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if element.exists && element.label != old { return element.label }
            settle(0.2)
        }
        XCTFail("\(what): still \"\(old)\"", file: file, line: line)
        return old
    }

    // MARK: - Moving around

    /// The tab bar's button for a tab, by the name the app gives it.
    func tabButton(_ tab: String) -> XCUIElement {
        let key: (String, String) = switch tab {
        case "home": ("tab_home_a11y", "Localizable")
        case "transactions": ("tab_transactions", "Localizable")
        case "analysis": ("tab_analysis", "Localizable")
        case "accounts": ("tab_accounts", "IOS")
        default: ("tab_settings", "Localizable")
        }
        return app.tabBars.buttons[s(key.0, table: key.1)].firstMatch
    }

    /// Opens a tab and checks it is the chosen one.
    func goTo(_ tab: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = tabButton(tab)
        tap(button, "the \(tab) tab", file: file, line: line)
        settle()
        XCTAssertTrue(button.isSelected, "the \(tab) tab isn't the chosen one", file: file, line: line)
    }

    /// Back from a pushed page: the navigation bar's first button.
    func back(file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars.firstMatch
        tap(bar.buttons.element(boundBy: 0), "Back", file: file, line: line)
        settle()
    }

    /// A screen's title in the navigation bar (large or inline).
    func title(_ key: String, table: String = "Localizable") -> XCUIElement {
        app.navigationBars.staticTexts[s(key, table: table)].firstMatch
    }

    /// Closes a sheet by its toolbar button (Cancel, Close or Done, whichever it has).
    func closeSheet(file: StaticString = #filePath, line: UInt = #line) {
        for (key, table) in [("action_cancel", "Localizable"), ("action_close", "Localizable"),
                             ("sheet_done", "IOS")] {
            let b = app.navigationBars.buttons[s(key, table: table)].firstMatch
            if b.exists && b.isHittable {
                b.tap()
                settle()
                return
            }
        }
        XCTFail("no button to close the sheet with", file: file, line: line)
    }

    /// Flips a switch (the switch itself, not its label) and returns its new value.
    @discardableResult
    func flip(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        let row = drawn(el(id), "switch \(id)", file: file, line: line)
        let before = row.value as? String ?? ""
        let inner = row.switches.firstMatch
        if inner.exists && inner.isHittable { inner.tap() } else {
            // The switch sits on the trailing side, the far side in Arabic.
            row.coordinate(withNormalizedOffset: CGVector(dx: lang == .ar ? 0.08 : 0.92, dy: 0.5)).tap()
        }
        settle(0.6)
        allowSystemAlert()
        let after = row.value as? String ?? ""
        XCTAssertNotEqual(before, after, "switch \(id) didn't change", file: file, line: line)
        return after
    }

    /// iOS's own question (notifications), if one came up: allowed, so the walk goes on.
    func allowSystemAlert(timeout: Double = 1.5) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { return }
        let buttons = alert.buttons
        // Allow is the last of its buttons ("Don't Allow", "Allow").
        buttons.element(boundBy: buttons.count - 1).tap()
        settle()
    }

    /// Types into a field after taking the focus.
    func enter(_ text: String, into element: XCUIElement, _ what: String,
               file: StaticString = #filePath, line: UInt = #line) {
        tap(element, what, file: file, line: line)
        element.typeText(text)
    }

    /// Empties a text field.
    func clear(_ element: XCUIElement) {
        element.tap()
        let current = (element.value as? String) ?? ""
        if !current.isEmpty {
            element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
    }

    /// Swipes a list row open from the start edge (archive) or the end edge (remove); in
    /// Arabic the screen directions turn round with the row (`SwipeableTxnRow`).
    func swipeOpen(_ row: XCUIElement, archive: Bool) {
        // Archive is dragged to the right in both languages.
        if archive { row.swipeRight() } else { row.swipeLeft() }
        settle(0.8)
    }

    // MARK: - Notices

    /// The notice at the foot of the screen, checked to say `key`'s words when given.
    @discardableResult
    func notice(_ key: String? = nil, table: String = "Localizable", file: StaticString = #filePath,
                line: UInt = #line) -> XCUIElement {
        let toast = el("toast")
        drawn(toast, "the notice", file: file, line: line)
        XCTAssertFalse(toast.label.isEmpty, "the notice says nothing", file: file, line: line)
        if let key {
            XCTAssertTrue(toast.label.contains(stem(key, table: table)),
                          "the notice says \"\(toast.label)\", not \(key)", file: file, line: line)
        }
        return toast
    }

    /// Taps the notice's button (Undo): it sits at the notice's trailing end.
    func tapNoticeAction(file: StaticString = #filePath, line: UInt = #line) {
        let toast = drawn(el("toast"), "the notice", file: file, line: line)
        toast.coordinate(withNormalizedOffset: CGVector(dx: lang == .ar ? 0.08 : 0.92, dy: 0.5)).tap()
        settle()
    }

    // MARK: - Screenshots

    /// A screenshot of this step, kept with the run, named for the walk and the language.
    func step(_ name: String) {
        stepNumber += 1
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = String(format: "%@-%@-%02ld-%@", String(describing: type(of: self)), lang.rawValue,
                                 stepNumber, name)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
