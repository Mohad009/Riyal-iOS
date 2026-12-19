import XCTest

/// Settings' data rows on the demo store: a made-up backup restored (from the file iOS's
/// picker would hand over: the picker itself is iOS's), messages pasted, a backup made up
/// to iOS's save sheet, and Repair's sheet cancelled.
final class DataWalkUITests: WalkCase {
    func testEnglish() { walk(.en) }
    func testArabic() { walk(.ar) }

    private func walk(_ lang: Lang) {
        launch(lang, tab: "settings", open: "restore")
        restore()
        paste()
        backup()
        repair()
    }

    /// What the backup holds, offered part by part, brought in.
    private func restore() {
        drawn(app.navigationBars.staticTexts[s("backup_import_title")].firstMatch, "the restore sheet")
        drawn(app.switches.firstMatch, "the parts to bring in")
        step("restore-offer")
        tap(app.navigationBars.buttons[s("backup_import_action")].firstMatch, "Restore")
        closeScanSheet()
        step("restored")

        // The backup was saved without message text: its records stay through the full
        // read that followed (the demo's car is this month's; the backup's, three years back).
        goTo("transactions")
        search("Car Showroom")
        drawn(records.firstMatch, "a Car Showroom record after the restore")
        step("restored-records")
        endSearch()
        goTo("settings")
    }

    /// A made-up message pasted in, with its sender.
    private func paste() {
        let row = el("setting-paste")
        scrollTo(row)
        tap(row, "Paste messages")
        enter("EXAMPLEBNK", into: el("paste-sender"), "the sender")
        enter("OMR 2.500 was debited from a/c XXXX1234 at Example Bakery. Avl Bal OMR ####.###",
              into: el("paste-text"), "the message")
        drawn(text("history_found", table: "IOS"), "how many messages were found")
        step("paste")
        tap(app.navigationBars.buttons[s("history_add", table: "IOS")].firstMatch, "Add")
        closeScanSheet()
        step("pasted")
    }

    /// What was brought in is read at once, in the scan sheet: what came in at its top, its
    /// summary, then Close.
    private func closeScanSheet() {
        let close = app.buttons[s("action_close")].firstMatch
        drawn(close, "the scan sheet's Close, once the reading is done", timeout: 30)
        drawn(text("scan_done"), "the scan's summary")
        // What came in is said at the sheet's top (a notice would sit under it, unseen).
        let note = drawn(el("scan-note"), "what came in, at the scan sheet's top", touchable: false)
        XCTAssertTrue(note.label.contains(stem("history_added", table: "IOS")),
                      "the scan sheet's note says \"\(note.label)\"")
        step("scan-sheet")
        close.tap()
        gone(close, "the scan sheet")
    }

    /// The parts to back up, then iOS's own save sheet, cancelled.
    private func backup() {
        let row = el("setting-backup")
        scrollTo(row)
        tap(row, "Back up")
        drawn(app.navigationBars.staticTexts[s("backup_save_title")].firstMatch, "the backup sheet")
        drawn(app.switches.firstMatch, "the parts to back up")
        step("backup-parts")
        tap(app.navigationBars.buttons[s("action_save")].firstMatch, "Save")
        // iOS's save sheet, known by the file name it offers (it can take a few seconds).
        let name = app.descendants(matching: .any)
            .matching(NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", "riyal-backup", "riyal-backup"))
            .firstMatch
        drawn(name, "iOS's save sheet with the backup's name", timeout: 20, touchable: false)
        step("backup-save-sheet")
        // iOS 26's has no Cancel (older ones do): a swipe down from its top closes it unsaved.
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", s("action_cancel")])).firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
                .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
        gone(name, "iOS's save sheet")
        drawn(el("setting-backup"), "Settings after the save sheet")
    }

    /// Repair reads the messages again and says what would change; leaving it changes nothing.
    private func repair() {
        let row = el("setting-repair")
        scrollTo(row)
        tap(row, "Repair")
        let checked = app.staticTexts.matching(NSPredicate(format: "label IN %@",
                                                           [s("repair_none_title"), s("repair_ready_title")])).firstMatch
        drawn(checked, "what Repair found", timeout: 30)
        step("repair")
        let close = app.buttons[s("action_close")].firstMatch
        tap(close.exists ? close : app.buttons[s("action_cancel")].firstMatch, "Repair's Close")
        settle()
        drawn(el("setting-repair"), "Settings after Repair")
    }
}
