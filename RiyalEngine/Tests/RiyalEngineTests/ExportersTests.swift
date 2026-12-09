import Testing
import Foundation
@testable import RiyalEngine

/// Exporter files, made up in the shapes imessage-exporter's templates and a CSV export
/// write. Muscat's time zone.
@Suite struct ExportersTests {

    let muscat = TimeZone(identifier: "Asia/Muscat")!

    func millis(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int = 0) -> Int64 {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = muscat
        return Int64(c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!.timeIntervalSince1970 * 1000)
    }

    let txt = """
    Mar 01, 2027  8:00:00 AM

    BankMuscat

    OMR 500.000 is credited to your a/c 0427XXXXXXXX1234 on 01/03/2027 08:00:00.
    New Available Balance is OMR 600.000.

    Mar 01, 2027 12:05:11 PM (Read by you after 1 hour, 49 seconds)

    BankMuscat

    OMR 12.500 is debited from your a/c 0427XXXXXXXX1234. Avl Bal OMR 587.500.

    Mar 02, 2027 12:30:00 AM

    Me

    Thanks

    """

    @Test func aTXTExportGivesTheMessagesReceivedWithTheirTimes() {
        let m = Exporters.readTXT(txt, zone: muscat)
        #expect(m.count == 2)
        #expect(m[0] == Exporters.Message(
            body: "OMR 500.000 is credited to your a/c 0427XXXXXXXX1234 on 01/03/2027 08:00:00.\nNew Available Balance is OMR 600.000.",
            atMillis: millis(2027, 3, 1, 8, 0)))
        #expect(m[1].atMillis == millis(2027, 3, 1, 12, 5, 11))
        #expect(m[1].body == "OMR 12.500 is debited from your a/c 0427XXXXXXXX1234. Avl Bal OMR 587.500.")
    }

    @Test func midnightAndNoonAreTwelve() {
        let m = Exporters.readTXT("Mar 02, 2027 12:30:00 AM\n\nBank\n\nA\n\nMar 02, 2027 12:30:00 PM\n\nBank\n\nB\n", zone: muscat)
        #expect(m.map(\.atMillis) == [millis(2027, 3, 2, 0, 30), millis(2027, 3, 2, 12, 30)])
    }

    @Test func aCSVIsReadByItsHeadersAndWhatWasSentIsLeftOut() throws {
        let csv = #"""
        Chat Session,Message Date,Service,Type,Sender ID,Text
        BankMuscat,2027-03-01 08:00:00,SMS,Incoming,BankMuscat,"OMR 500.000 is credited, a/c 0427XXXXXXXX1234"
        BankMuscat,2027-03-01 12:05:11,SMS,Incoming,BankMuscat,"Two lines
        and a ""quote"""
        BankMuscat,2027-03-01 12:06:00,SMS,Outgoing,,Thanks
        """#
        let m = try Exporters.readCSV(csv, zone: muscat)
        #expect(m == [
            Exporters.Message(body: "OMR 500.000 is credited, a/c 0427XXXXXXXX1234", atMillis: millis(2027, 3, 1, 8, 0)),
            Exporters.Message(body: "Two lines\nand a \"quote\"", atMillis: millis(2027, 3, 1, 12, 5, 11)),
        ])
    }

    @Test func theDateFormatIsTheOneThatReadsEveryRow() throws {
        // 25/03 can only be day first, so 01/03 is the first of March too.
        let csv = "\u{FEFF}Date;Text\n01/03/2027 08:00;First\n25/03/2027 18:30;Second\n"
        let m = try Exporters.readCSV(csv, zone: muscat)
        #expect(m.map(\.atMillis) == [millis(2027, 3, 1, 8, 0), millis(2027, 3, 25, 18, 30)])
        let us = try Exporters.readCSV("Date,Text\n03/25/2027 6:30:00 PM,A\n", zone: muscat)
        #expect(us.map(\.atMillis) == [millis(2027, 3, 25, 18, 30)])
    }

    @Test func theDateColumnIsNeverTakenForTheText() throws {
        // "Message Date" holds the word "message"; the text is the other column.
        let m = try Exporters.readCSV("Message Date,Body of SMS\n2027-03-01 08:00:00,Hello\n", zone: muscat)
        #expect(m == [Exporters.Message(body: "Hello", atMillis: millis(2027, 3, 1, 8, 0))])
        #expect(throws: Exporters.CSVProblem.noColumns) {
            try Exporters.readCSV("Message Date,Sender\n2027-03-01 08:00:00,Bank\n", zone: muscat)
        }
    }

    @Test func aCSVItCannotReadSaysWhy() {
        #expect(throws: Exporters.CSVProblem.noColumns) { try Exporters.readCSV("Name,Amount\nA,1\n", zone: muscat) }
        #expect(throws: Exporters.CSVProblem.unknownDates(sample: "yesterday")) {
            try Exporters.readCSV("Date,Text\nyesterday,A\n", zone: muscat)
        }
    }

    @Test func entriesCarryTheSenderAndTheRoute() {
        let e = Exporters.entries(Exporters.readTXT(txt, zone: muscat), sender: "BankMuscat", capturedAt: 7)
        #expect(e.count == 2 && e.allSatisfy { $0.route == .export && $0.sender == "BankMuscat" && $0.capturedAtMillis == 7 })
    }
}
