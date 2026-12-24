import XCTest

/// The category picker while it is swiped (M23: on the owner's iPhone it flashed to its resting
/// place in the middle of a swipe, and jumped the last points to it), and where it opens. Run
/// alone (`-f run=uitests -f tests=Picker`) it is recorded, for a script to follow the row frame
/// by frame: the jumps last one frame, which no picture or frame asked for here would show.
/// The `PICKER` lines in the log say when each swipe was and where the row came to rest.
final class PickerUITests: WalkCase {

    func testSwipesEnglish() { swipes(.en) }
    func testSwipesArabic() { swipes(.ar) }

    func testOpensOnChosenEnglish() { opensOnChosen(.en) }
    func testOpensOnChosenArabic() { opensOnChosen(.ar) }

    func testEveryPlaceEnglish() { everyPlace(.en) }
    func testEveryPlaceArabic() { everyPlace(.ar) }

    func testLargestTextEnglish() { largestText(.en) }
    func testLargestTextArabic() { largestText(.ar) }

    // MARK: - Swiping

    /// Add's picker swiped quickly there and back, slowly, let go part-way, and three times in a
    /// row. Not one swipe on top of another: XCTest waits for the row to stop before the next
    /// touch, so that is for the iPhone.
    private func swipes(_ lang: Lang) {
        launch(lang, tab: "home", open: "add")
        let row = shown("add")
        for i in 1...3 { swipe(row, forward: true, 0.55, .fast, "quick \(i)") }
        for i in 1...3 { swipe(row, forward: false, 0.55, .fast, "quick back \(i)") }
        for i in 1...2 { swipe(row, forward: true, 0.45, XCUIGestureVelocity(rawValue: 180), "slow \(i)") }
        swipe(row, forward: true, 0.12, XCUIGestureVelocity(rawValue: 80), hold: 0.3, "part-way")
        for i in 1...2 { swipe(row, forward: false, 0.6, .default, "back \(i)") }
        for i in 1...3 { swipe(row, forward: true, 0.3, .fast, wait: 0, "in a row \(i)") }
        settle(1.5)
        rest("in a row", row)
        step("swiped")

        // The other kind's categories from their start, wherever these were swiped to.
        let kinds = el("record-kind")
        scrollTo(kinds, up: false)
        kinds.buttons.element(boundBy: 1).tap()
        settle()
        XCTAssertTrue(el("category-salary").exists, "Income's categories aren't there")
        let off = rest("other kind", row)
        XCTAssertEqual(off ?? 99, 0, accuracy: 2, "the other kind's row isn't at its start")
        step("other-kind")
    }

    // MARK: - Opening

    /// A record filed far along the row opens on its category.
    private func opensOnChosen(_ lang: Lang) {
        launch(lang, tab: "transactions", open: "record")
        let row = shown("record")
        chosenShows("entertainment", row, "record")
        swipe(row, forward: false, 0.5, .default, "record back")
        swipe(row, forward: true, 0.5, .default, "record on")
        step("record-swiped")
    }

    /// The budget, Needs a category, a keyword and the setup: the row there swiped on and back.
    private func everyPlace(_ lang: Lang) {
        launch(lang, tab: "home", open: "budget")
        thereAndBack("budget")

        launch(lang, tab: "home", open: "needsCategory")
        tap(el("needs-row"), "a name without a category")
        settle(1.5)
        thereAndBack("needs")

        launch(lang, tab: "home", open: "lists")
        tap(el("keyword-add"), "Add a keyword")
        settle(1.5)
        thereAndBack("keyword")

        launch(lang, fresh: true, setup: "questions")
        let no = button("setup_no")
        XCTAssertTrue(no.waitForExistence(timeout: 60), "the setup asked nothing")
        tap(no, "No")
        settle(1.5)
        thereAndBack("setup")
    }

    private func largestText(_ lang: Lang) {
        launch(lang, tab: "transactions", open: "record", largestText: true)
        let row = shown("record-largest")
        chosenShows("entertainment", row, "record-largest")
        // Not in Add, whose number pad covers the row at this size.
        let start = tileEdge("entertainment", row)
        swipe(row, forward: true, 0.6, .fast, "record-largest on")
        XCTAssertGreaterThan(abs(tileEdge("entertainment", row) - start), 100, "the row didn't move")
        step("record-largest-swiped")
        swipe(row, forward: false, 0.6, .fast, "record-largest back")
    }

    // MARK: - Pieces

    /// The open form's picker, scrolled clear of the bars, and a picture of it as it opened.
    private func shown(_ place: String) -> XCUIElement {
        settle(1.5)
        hideKeyboard()
        let row = el("categories")
        scrollTo(row)
        clearOfBars(row)
        // Enough of it to drag along: at the largest text it is nearly half the screen high.
        var left = 4
        while left > 0 && row.exists && seen(row).height < 100 {
            // Gone up under the title bar, or still below the edge?
            if row.frame.minY < seen(row).minY { scrollList(up: false) } else { nudgeUp() }
            left -= 1
        }
        drawn(row, "the categories (\(place))", touchable: false)
        settle()
        let f = row.frame, window = app.windows.firstMatch.frame
        print("PICKER[\(lang.rawValue)] \(now) \(place): row \(f) in \(window)")
        rest("\(place) opened", row)
        step(place + "-opened")
        return row
    }

    private func thereAndBack(_ place: String) {
        let row = shown(place)
        swipe(row, forward: true, 0.5, .fast, place + " on")
        swipe(row, forward: true, 0.4, XCUIGestureVelocity(rawValue: 200), place + " on slowly")
        step(place + "-swiped")
        swipe(row, forward: false, 0.5, .fast, place + " back")
    }

    /// The part of the row that can be touched: below its sheet's title bar, above the screen's
    /// edge and the keyboard.
    private func seen(_ row: XCUIElement) -> CGRect {
        let f = row.frame, keyboard = app.keyboards.firstMatch
        let bars = app.navigationBars.allElementsBoundByIndex.filter(\.exists).map(\.frame.maxY)
        let top = max(f.minY, bars.max() ?? 0)
        let bottom = min(f.maxY, app.windows.firstMatch.frame.maxY - 30, keyboard.exists ? keyboard.frame.minY : .infinity)
        return CGRect(x: f.minX, y: min(top, bottom), width: f.width, height: max(bottom - top, 0))
    }

    /// One drag along the middle of what shows of the row, by a share of its width: forward is
    /// towards the categories further along, leftwards in English and rightwards in Arabic.
    private func swipe(_ row: XCUIElement, forward: Bool, _ share: Double, _ velocity: XCUIGestureVelocity,
                       hold: TimeInterval = 0, wait: Double = 1.5, _ what: String) {
        let left = forward == (lang == .en)
        let f = seen(row)
        let from = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: f.minX + f.width * (left ? 0.8 : 0.2), dy: f.midY))
        let to = from.withOffset(CGVector(dx: f.width * (left ? -share : share), dy: 0))
        print("PICKER[\(lang.rawValue)] \(now) \(what): starts")
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: velocity, thenHoldForDuration: hold)
        guard wait > 0 else { return }
        settle(wait)
        rest(what, row)
    }

    /// Where the row stands: how far the nearest column's start is from the row's own; returned,
    /// how far the first one's is.
    @discardableResult
    private func rest(_ what: String, _ row: XCUIElement) -> CGFloat? {
        // One look at the whole row: asked tile by tile, it took the simulator ten seconds.
        guard let whole = try? row.snapshot() else {
            print("PICKER[\(lang.rawValue)] \(now) \(what): no row")
            return nil
        }
        var tiles: [(String, CGRect)] = [], left: [XCUIElementSnapshot] = [whole]
        while let e = left.popLast() {
            if e.identifier.hasPrefix("category-") { tiles.append((e.identifier, e.frame)) } else { left += e.children }
        }
        let edge = lang == .en ? whole.frame.minX : whole.frame.maxX
        let offs = tiles.map { ($0.0, lang == .en ? $0.1.minX - edge : edge - $0.1.maxX) }
        guard let near = offs.min(by: { abs($0.1) < abs($1.1) }) else {
            print("PICKER[\(lang.rawValue)] \(now) \(what): no tiles")
            return nil
        }
        let all = offs.map { "\($0.0.dropFirst(9)) \(Int($0.1.rounded()))" }.joined(separator: ", ")
        print("PICKER[\(lang.rawValue)] \(now) \(what): rests \(String(format: "%.1f", near.1)) from \(near.0) (\(all))")
        return offs.map(\.1).min()
    }

    /// The chosen category is whole on the screen without a swipe, its column at the row's start.
    private func chosenShows(_ id: String, _ row: XCUIElement, _ place: String) {
        let tile = el("category-" + id)
        XCTAssertTrue(tile.exists && tile.isSelected, "\(place): \(id) isn't the chosen one")
        let f = tile.frame, window = app.windows.firstMatch.frame
        XCTAssertTrue(f.minX >= window.minX && f.maxX <= window.maxX, "\(place): \(id) is cut, \(f) in \(window)")
        XCTAssertEqual(lang == .en ? f.minX : f.maxX, lang == .en ? row.frame.minX : row.frame.maxX, accuracy: 2,
                       "\(place): \(id)'s column isn't at the start")
    }

    /// How far `id`'s tile starts from the row's start, on the screen or off it.
    private func tileEdge(_ id: String, _ row: XCUIElement) -> CGFloat {
        let f = el("category-" + id).frame
        return lang == .en ? f.minX - row.frame.minX : row.frame.maxX - f.maxX
    }

    private var now: String { String(format: "%.3f", Date().timeIntervalSince1970) }
}
