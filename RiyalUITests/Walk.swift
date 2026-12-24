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

    /// The demo store in `lang`, on `tab`, opening `open` (a page or sheet the demo knows);
    /// `empty`: with nothing in it, as just installed; `setup`: a fresh one's setup, on that step.
    func launch(_ lang: Lang, tab: String = "home", open: String? = nil, dark: Bool = false,
                largestText: Bool = false, fresh: Bool = false, empty: Bool = false, setup: String? = nil) {
        self.lang = lang
        app = XCUIApplication()
        var args = ["-RiyalDemo", "-RiyalTab", tab, "-AppleLanguages", "(\(lang.rawValue))", "-AppleLocale", lang.locale]
        if let open { args += ["-RiyalOpen", open] }
        if dark { args += ["-RiyalAppearance", "dark"] }
        if fresh { args += ["-RiyalFresh"] }
        if let setup { args += ["-RiyalSetup", setup] }
        if empty { args += ["-RiyalEmpty"] }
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

    /// Waits for `element`, looking for it down and up the screen's list if it isn't
    /// there (iOS 26 leaves a lazy list's rows offscreen out of the tree), then checks it
    /// is on screen: inside the window, with a size, and touchable (unless `touchable` is
    /// false, for what only shows, like a notice). Returns it, for a tap.
    @discardableResult
    func drawn(_ element: XCUIElement, _ what: String, timeout: Double = 10, touchable: Bool = true,
               search: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !element.waitForExistence(timeout: search ? min(timeout, 4) : timeout) && search {
            find(element)
            if !element.exists { _ = element.waitForExistence(timeout: max(timeout - 4, 1)) }
        }
        guard element.exists else {
            XCTFail("\(what): not there", file: file, line: line)
            return element
        }
        if !onScreen(element) || (touchable && !element.isHittable) {
            // Towards it: back up when it sits above the middle (under the bars at the
            // top), on down otherwise; then the other way if that didn't bring it.
            let above = element.frame.midY < app.windows.firstMatch.frame.midY
            scrollTo(element, up: !above)
            if !onScreen(element) || (touchable && !element.isHittable) { scrollTo(element, up: above) }
        }
        // On a sheet's or the screen's bottom edge a tap can miss: up a little. Not the
        // tab bar's own buttons, which live there (and a scroll would shrink the bar).
        let bar = app.tabBars.firstMatch
        var lift = 2
        while touchable && lift > 0 && element.exists
                && !(bar.exists && bar.frame.intersects(element.frame))
                && element.frame.maxY > app.windows.firstMatch.frame.maxY - 40 {
            nudgeUp()
            lift -= 1
        }
        guard element.exists else {
            XCTFail("\(what): went away while being looked at", file: file, line: line)
            return element
        }
        let frame = element.frame
        let window = app.windows.firstMatch.frame
        XCTAssertFalse(frame.isEmpty, "\(what): drawn with no size", file: file, line: line)
        XCTAssertTrue(window.intersects(frame), "\(what): drawn outside the screen (\(frame) in \(window))",
                      file: file, line: line)
        if touchable {
            XCTAssertTrue(element.isHittable, "\(what): on screen but can't be touched", file: file, line: line)
        }
        return element
    }

    /// A list row under a navigation bar (glass, so counted as touchable) takes no tap: the
    /// bar does. Scrolls the list back until `element` is clear of every bar. Asked for by a
    /// walk where it happens (a sheet's tiles), not by every tap: a menu opened from the bar
    /// sits over it, and a scroll would close it.
    func clearOfBars(_ element: XCUIElement) {
        var left = 3
        while left > 0 && element.exists && underBar(element) {
            scrollList(up: false)
            left -= 1
        }
    }

    /// Whether `element`'s middle sits under a navigation bar, for an element known by its
    /// identifier that isn't one of the bar's own (by its words, it may be the bar's title).
    func underBar(_ element: XCUIElement) -> Bool {
        guard !element.identifier.isEmpty else { return false }
        let f = element.frame
        let middle = CGPoint(x: f.midX, y: f.midY)
        return app.navigationBars.allElementsBoundByIndex.contains { bar in
            bar.exists && bar.frame.contains(middle) && !bar.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", element.identifier)).firstMatch.exists
        }
    }

    /// Whether `element` is inside the window.
    func onScreen(_ element: XCUIElement) -> Bool {
        element.exists && !element.frame.isEmpty && app.windows.firstMatch.frame.intersects(element.frame)
    }

    /// Looks for a missing element down the screen's list, then back up.
    func find(_ element: XCUIElement, tries: Int = 5) {
        // Down first, then back up past where it started.
        for up in [true, false] {
            var left = up ? tries : tries * 2 + 2
            while left > 0 && !element.exists {
                scrollList(up: up)
                left -= 1
            }
            if element.exists { return }
        }
    }

    /// The first of `query`'s elements that can be touched (a menu's item, not the row
    /// behind the sheet that says the same), waiting up to `timeout` for one.
    func touchable(_ query: XCUIElementQuery, timeout: Double = 5) -> XCUIElement {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if let hit = query.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) { return hit }
            settle(0.3)
        } while Date() < end
        return query.firstMatch
    }

    /// Opens `menu` and returns its item among `items` that can be touched; a tap that
    /// doesn't open it (still settling, or its label on the far side in Arabic) is tried
    /// again on the label.
    func openMenu(_ menu: XCUIElement, _ what: String, item items: XCUIElementQuery,
                  file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        drawn(menu, what, file: file, line: line)
        for attempt in 0..<3 {
            if attempt == 0 { menu.tap() } else {
                menu.coordinate(withNormalizedOffset: CGVector(dx: lang == .ar ? 0.85 : 0.15, dy: 0.5)).tap()
            }
            let item = touchable(items, timeout: 3)
            if item.exists && item.isHittable { return item }
        }
        XCTFail("\(what): its menu never opened", file: file, line: line)
        return items.firstMatch
    }

    /// Waits for `element` and taps it, once it is drawn.
    func tap(_ element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        drawn(element, what, file: file, line: line).tap()
    }

    /// Taps `element` and waits for `opened`, what it leads to. A tap that did nothing is
    /// kept: where it was, the bar's place and a picture, then one more tap.
    func tap(_ element: XCUIElement, _ what: String, opens opened: XCUIElement,
             file: StaticString = #filePath, line: UInt = #line) {
        drawn(element, what, file: file, line: line)
        let at = element.frame, bar = app.tabBars.firstMatch.frame
        element.tap()
        if opened.waitForExistence(timeout: 5) { return }
        let now = element.exists ? "\(element.frame)" : "gone"
        print("WALK: \(what): the first tap at \(at) opened nothing (now \(now); "
              + "tab bar \(bar), now \(app.tabBars.firstMatch.frame)); tapped again")
        step("no-answer")
        tap(element, what, file: file, line: line)
        XCTAssertTrue(opened.waitForExistence(timeout: 5), "\(what) opened nothing, twice", file: file, line: line)
    }

    /// The screen's scrolling list (or the window, if it has none).
    /// The frontmost: a sheet's list starts lower on the screen than the page under it, so
    /// the one starting lowest wins (the last in the tree on a tie).
    private var list: XCUIElement {
        let tall = (app.collectionViews.allElementsBoundByIndex + app.scrollViews.allElementsBoundByIndex)
            .filter { $0.exists && $0.frame.height > 200 && $0.frame.width > 200 }
        var best: XCUIElement?
        for e in tall where best == nil || e.frame.minY >= best!.frame.minY - 1 { best = e }
        return best ?? app.windows.firstMatch
    }

    /// One slow swipe of the screen's list: `up` shows what is further down.
    func scrollList(up: Bool) {
        hideKeyboard()
        if up { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
        // A slow swipe still glides: a tap before it stops only stops it.
        settle(0.7)
    }

    /// A short drag up of the screen's list (a swipe would glide past what it lifts).
    func nudgeUp() {
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))
        settle(0.6)
    }

    /// Puts the keyboard away: a short drag up on the list above it (a scroll dismisses
    /// it, and a swipe on the list's middle would land on its keys).
    func hideKeyboard() {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        let frame = list.frame
        let top = keyboard.frame.minY
        guard top > frame.minY + 60 else { return }
        let y = (frame.minY + (top - frame.minY) * 0.7 - frame.minY) / frame.height
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -50)))
        if !keyboard.waitForNonExistence(timeout: 2) { settle(0.5) }
    }

    /// Scrolls the screen's list until `element` can be touched (a few swipes at most).
    func scrollTo(_ element: XCUIElement, up: Bool = true, tries: Int = 6) {
        var left = tries
        while left > 0 && !(element.exists && element.isHittable) {
            scrollList(up: up)
            left -= 1
        }
    }

    /// Swipes a sideways row of chips until `element` can be touched, both ways.
    func scrollSideways(to element: XCUIElement, in row: XCUIElement, tries: Int = 6) {
        for forward in [true, false] {
            var left = tries
            while left > 0 && !(element.exists && element.isHittable) {
                // Forward is the reading direction: leftwards in English, rightwards in Arabic.
                if forward == (lang == .en) { row.swipeLeft(velocity: .slow) } else { row.swipeRight(velocity: .slow) }
                settle(0.3)
                left -= 1
            }
            if element.exists && element.isHittable { return }
        }
    }

    /// A category's tile in the open form's picker, swiped sideways into reach.
    func categoryTile(_ id: String) -> XCUIElement {
        let row = el("categories")
        scrollTo(row)
        clearOfBars(row)
        let tile = el("category-" + id)
        scrollSideways(to: tile, in: row)
        return tile
    }

    /// Taps `element` and waits for `goes` to leave (a sheet a choice closes); a tap lost
    /// while the sheet still moved is tried once more, so a choice that never closes it
    /// still fails.
    func tap(_ element: XCUIElement, _ what: String, until goes: XCUIElement, _ gone: String,
             file: StaticString = #filePath, line: UInt = #line) {
        tap(element, what, file: file, line: line)
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: goes)
        if XCTWaiter().wait(for: [wait], timeout: 5) != .completed, element.exists, element.isHittable {
            print("WALK: \(what): the first tap didn't close it; tapped again")
            element.tap()
        }
        self.gone(goes, gone, file: file, line: line)
    }

    /// Waits for `element` to go.
    func gone(_ element: XCUIElement, _ what: String, timeout: Double = 10,
              file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "exists == false")
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: timeout), .completed, "\(what): still there",
                       file: file, line: line)
    }

    /// Waits until `query` holds `count` elements (a list animating a row in or out).
    func waitCount(_ query: XCUIElementQuery, _ count: Int, _ what: String, timeout: Double = 5,
                   file: StaticString = #filePath, line: UInt = #line) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if query.count == count { return }
            settle(0.25)
        }
        XCTAssertEqual(query.count, count, what, file: file, line: line)
    }

    /// The first tap after a launch can land while the figures still roll in and be lost:
    /// tapped once more then (logged). Not for later taps: M17's stuck arrows did nothing on
    /// every tap, which this still catches.
    func firstTap(_ element: XCUIElement, changes label: XCUIElement, _ what: String) {
        let before = label.label
        element.tap()
        let end = Date().addingTimeInterval(3)
        while Date() < end {
            if label.label != before { return }
            settle(0.2)
        }
        print("WALK: \(what): the first tap after the launch did nothing; tapped again")
        element.tap()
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
    /// Whether `tab` is the chosen tab. While iOS 26 has the bar shrunk to the chosen tab
    /// alone, the others aren't in it, so a missing button counts as not chosen.
    func isChosen(_ tab: String) -> Bool {
        let button = tabButton(tab)
        return button.waitForExistence(timeout: 2) && button.isSelected
    }

    func goTo(_ tab: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = tabButton(tab)
        // iOS 26 shrinks the tab bar as a list scrolls to its chosen tab alone: a tap on
        // the bar opens it out again, as does going back up the list.
        var left = 4
        while left > 0 && !(button.exists && button.isHittable) {
            let bar = app.tabBars.firstMatch
            if bar.exists && left % 2 == 0 {
                bar.buttons.element(boundBy: 0).tap()
                settle(0.8)
            } else {
                scrollList(up: false)
            }
            left -= 1
        }
        tap(button, "the \(tab) tab", file: file, line: line)
        settle()
        XCTAssertTrue(isChosen(tab), "the \(tab) tab isn't the chosen one", file: file, line: line)
    }

    /// Searches the screen's list for `text` (the search field under the title), with the
    /// keyboard put away after, so the whole list can be seen and touched.
    func search(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.searchFields.firstMatch
        var left = 4
        while left > 0 && !(field.exists && field.isHittable) {
            scrollList(up: false)
            left -= 1
        }
        tap(field, "the search field", file: file, line: line)
        clear(field)
        // Return searches and puts the keyboard away.
        field.typeText(text + "\n")
        settle()
    }

    /// Leaves the search, the list whole again. iOS 26 closes it with a round X beside the
    /// field (no Cancel); older ones with Cancel.
    func endSearch() {
        let field = app.searchFields.firstMatch
        guard field.exists else { return }
        let cancel = app.buttons[s("action_cancel")].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
            settle()
            return
        }
        let f = field.frame
        let beside = app.buttons.allElementsBoundByIndex.first { b in
            guard b.exists, b.isHittable else { return false }
            let g = b.frame
            let sameRow = abs(g.midY - f.midY) < f.height
            return sameRow && (lang == .en ? g.minX >= f.maxX - 2 : g.maxX <= f.minX + 2)
        }
        if let beside { beside.tap() } else {
            clear(field)
            field.typeText("\n")
        }
        settle()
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
    /// Opens a half-height sheet out to full height: its title bar dragged to the top, so
    /// nothing the walk taps sits on the sheet's bottom edge.
    func fullSheet() {
        let bar = app.navigationBars.allElementsBoundByIndex.filter { $0.exists }
            .max { $0.frame.minY < $1.frame.minY }
        guard let bar, bar.frame.minY > app.windows.firstMatch.frame.height * 0.25 else { return }
        let grip = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: app.windows.firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        settle(0.8)
    }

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
        // The keyboard can come up a moment after the tap, or the first tap only scroll.
        var left = 3
        while left > 0 && !hasFocus(element) {
            settle(0.5)
            if !hasFocus(element) { element.tap() }
            left -= 1
        }
        element.typeText(text)
    }

    /// Whether `element` (or a field inside it) holds the keyboard's focus.
    func hasFocus(_ element: XCUIElement) -> Bool {
        if (element.value(forKey: "hasKeyboardFocus") as? Bool) == true { return true }
        let inner = element.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        return inner.exists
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
        // A notice only shows (its Undo is what takes a touch), for a few seconds: it is read
        // once, in one snapshot, so it can't go between two questions put to it.
        guard toast.waitForExistence(timeout: 5), let shot = try? toast.snapshot() else {
            XCTFail("the notice: not there", file: file, line: line)
            return toast
        }
        let window = app.windows.firstMatch.frame
        XCTAssertFalse(shot.frame.isEmpty, "the notice: drawn with no size", file: file, line: line)
        XCTAssertTrue(window.contains(shot.frame), "the notice: drawn outside the screen (\(shot.frame))",
                      file: file, line: line)
        XCTAssertFalse(shot.label.isEmpty, "the notice says nothing", file: file, line: line)
        let bar = app.tabBars.firstMatch
        if bar.exists && !bar.frame.isEmpty {
            XCTAssertLessThanOrEqual(shot.frame.maxY, bar.frame.minY + 1,
                                     "the notice covers the tab bar (\(shot.frame) over \(bar.frame))", file: file, line: line)
        }
        if let key {
            XCTAssertTrue(shot.label.contains(stem(key, table: table)),
                          "the notice says \"\(shot.label)\", not \(key)", file: file, line: line)
        }
        return toast
    }

    /// Taps the notice's button (Undo): it sits at the notice's trailing end.
    func tapNoticeAction(file: StaticString = #filePath, line: UInt = #line) {
        let toast = drawn(el("toast"), "the notice", timeout: 5, touchable: false, search: false, file: file, line: line)
        toast.coordinate(withNormalizedOffset: CGVector(dx: lang == .ar ? 0.08 : 0.92, dy: 0.5)).tap()
        settle()
    }

    // MARK: - Screenshots

    /// A failure keeps a screenshot of the screen as it was.
    override func record(_ issue: XCTIssue) {
        if let app, app.state == .runningForeground {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = String(format: "%@-%@-FAILED", String(describing: type(of: self)), lang.rawValue)
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        super.record(issue)
    }

    /// A screenshot of this step, kept with the run, named for the walk and the language.
    func step(_ name: String) {
        stepNumber += 1
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = String(format: "%@-%@-%02ld-%@", String(describing: type(of: self)), lang.rawValue,
                                 stepNumber, name)
        attachment.lifetime = .keepAlways
        add(attachment)
        // No sentence on screen with a hole in it: a name left empty between quotes, or a
        // placeholder never filled in.
        let marks = ["\"\"", "«»", "“”", "%@", "%lld", "(null)"]
        let holes = NSPredicate(format: marks.map { _ in "label CONTAINS %@" }.joined(separator: " OR "),
                                argumentArray: marks)
        let hole = app.staticTexts.matching(holes).firstMatch
        if hole.exists { XCTFail("\(name): a text with a hole in it: \(hole.label)") }
    }
}
