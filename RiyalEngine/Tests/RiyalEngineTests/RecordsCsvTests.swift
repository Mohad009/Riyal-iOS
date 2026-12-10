import Testing
import Foundation
@testable import RiyalEngine

/// The CSV export, as Android's `exportCsv` writes it. Android has no test for it; these
/// are our own, with made-up records.
@Suite struct RecordsCsvTests {

    let muscat = TimeZone(identifier: "Asia/Muscat")!

    let account = Account(id: "acc_1", name: "", bankName: "Example Bank", last4: "1234", currency: "OMR",
                          openingBalanceMinor: 0, openingAtMillis: 0)

    func txn(_ id: String, at: Int64, amount: Int64, type: TxnType = .EXPENSE, from: String? = "acc_1",
             merchant: String? = "Example Cafe", body: String = "Paid OMR 1.500 at Example Cafe",
             charged: (Int64, String)? = nil) -> Txn {
        Txn(id: id, atMillis: at, amountMinor: amount, currency: "OMR", type: type, fromAccountId: from,
            merchant: merchant, sender: "ExampleBank", body: body, categoryId: "food",
            categorySource: "auto", confidence: 90, originalAmountMinor: charged?.0, originalCurrency: charged?.1)
    }

    @Test func eachRecordIsOneLineUnderTheHeader() {
        // 2026-03-05 09:04:07 in Muscat (UTC+4).
        let at: Int64 = 1_772_687_047_000
        let file = RecordsCsv.write([txn("t1", at: at, amount: 1500)], accounts: [account], zone: muscat)
        let lines = file.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[0] == RecordsCsv.HEADER)
        #expect(lines[1] == "t1,2026-03-05T09:04:07,EXPENSE,1.500,OMR,\"\(account.displayName)\",\"\",\"Example Cafe\"," +
                "\"Food & Dining\",\"ExampleBank\",\"Paid OMR 1.500 at Example Cafe\",90,false,,")
        #expect(lines[2].isEmpty)
    }

    @Test func quotesInTextAreDoubledAndAnUnknownAccountKeepsItsId() {
        let t = txn("t2", at: 0, amount: 5, from: "acc_gone", merchant: nil, body: "said \"hello\", twice")
        let line = RecordsCsv.write([t], accounts: [], zone: TimeZone(identifier: "UTC")!).components(separatedBy: "\n")[1]
        #expect(line.contains(",\"acc_gone\","))
        #expect(line.contains(",\"\",\"Food & Dining\","))
        #expect(line.contains("\"said \"\"hello\"\", twice\""))
        #expect(line.contains(",0.005,OMR,"))
    }

    @Test func whatTheBankChargedInAnotherCurrencyHasItsOwnColumns() {
        let t = txn("t3", at: 0, amount: 1925, charged: (500, "USD"))
        let line = RecordsCsv.write([t], accounts: [account], zone: muscat).components(separatedBy: "\n")[1]
        #expect(line.hasSuffix(",90,false,5.00,USD"))
    }

    @Test func millisecondsShowOnlyWhenThereAreAnyAndWithoutTrailingZeros() {
        let utc = TimeZone(identifier: "UTC")!
        #expect(RecordsCsv.localDateTime(0, utc) == "1970-01-01T00:00:00")
        #expect(RecordsCsv.localDateTime(120, utc) == "1970-01-01T00:00:00.12")
        #expect(RecordsCsv.localDateTime(7, utc) == "1970-01-01T00:00:00.007")
        #expect(RecordsCsv.localDateTime(-1, utc) == "1969-12-31T23:59:59.999")
    }

    @Test func noRecordsIsTheHeaderAlone() {
        #expect(RecordsCsv.write([], accounts: []) == RecordsCsv.HEADER + "\n")
    }
}

@Suite struct ChangelogTests {

    @Test func releasesAreCutAtTheirMarksNewestFirstAsWritten() {
        let file = """
        Not a release.
        <!-- release: 0.2.0 2026-12-20 -->
        # What's Changed
        - Two
        <!-- release: 0.1.0 -->
        # What's Changed
        - One
        """
        let releases = Changelog.releases(file)
        #expect(releases.map(\.tag) == ["0.2.0", "0.1.0"])
        #expect(releases[0].date == "2026-12-20")
        #expect(releases[1].date == "")
        #expect(releases[0].notes == "# What's Changed\n- Two")
    }

    @Test func notesAreCutIntoTitlesHeadingsBulletsAndParagraphs() {
        let notes = """
        # What's Changed
        ## Records from your messages
        Riyal reads what the Shortcut hands it
        and nothing else.

        ## Other stuff
        - A fix
        * Another
        """
        #expect(Changelog.blocks(notes) == [
            .title("What's Changed"),
            .heading("Records from your messages"),
            .paragraph("Riyal reads what the Shortcut hands it and nothing else."),
            .heading("Other stuff"),
            .bullet("A fix"),
            .bullet("Another"),
        ])
    }

    /// The file that ships in the app: every release has notes in both languages.
    @Test func theAppsChangelogHasEveryReleaseInEnglishAndArabic() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Riyal/Resources/Changelog.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        let releases = Changelog.releases(text)
        #expect(!releases.isEmpty)
        for r in releases {
            let english = ReleaseNotes.notesIn(r.notes, "en")
            let arabic = ReleaseNotes.notesIn(r.notes, "ar")
            #expect(!english.kIsBlank, "\(r.tag)")
            #expect(arabic != english, "\(r.tag) has no Arabic")
            #expect(Changelog.blocks(arabic).first.map { if case .title = $0 { true } else { false } } == true)
        }
    }
}
