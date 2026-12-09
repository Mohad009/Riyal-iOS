import Testing
import Foundation
@testable import RiyalEngine

/// Pasted messages: blocks between blank lines, each placed in time by the date it quotes,
/// else by the date asked, in the order pasted. Made-up messages; Muscat's time zone.
@Suite struct PasteTests {

    let muscat = TimeZone(identifier: "Asia/Muscat")!
    let asked: Int64 = 1_800_000_000_000

    func millis(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0, _ s: Int = 0) -> Int64 {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = muscat
        let date = c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    @Test func blankLinesSeparateMessagesAndLineBreaksInsideOneStay() {
        let text = "  First message\r\nsecond line  \r\n\r\n \t \nSecond message\n\n\n\nThird\n"
        #expect(Paste.blocks(text) == ["First message\nsecond line", "Second message", "Third"])
        #expect(Paste.blocks(" \n\n ").isEmpty)
    }

    @Test func aMessageThatQuotesItsDateAndTimeIsPlacedThere() {
        let m = Paste.read("OMR 12.500 is debited from your a/c 0427XXXXXXXX1234 on 01/03/2027 10:05:11. New Available Balance is OMR 587.500.",
                           fallbackAt: asked, zone: muscat)
        #expect(m == [Paste.Message(body: m[0].body, atMillis: millis(2027, 3, 1, 10, 5, 11), dated: true)])
    }

    @Test func theBanksYearFirstStampIsReadToo() {
        let m = Paste.read("Transfer of OMR 5.000 done 2027/03/02 18:30:00 Ref 0000", fallbackAt: asked, zone: muscat)
        #expect(m[0].atMillis == millis(2027, 3, 2, 18, 30))
        #expect(m[0].dated)
    }

    @Test func aDayWithoutATimeIsNoonAndKeepsThePastesOrder() {
        let text = "Purchase of OMR 3.250 at EXAMPLE CAFE on 02/03/2027.\n\nPurchase of OMR 1.000 at EXAMPLE SHOP on 02-03-27."
        let m = Paste.read(text, fallbackAt: asked, zone: muscat)
        #expect(m.map(\.atMillis) == [millis(2027, 3, 2), millis(2027, 3, 2) + 60_000])
    }

    @Test func messagesWithNoDateGoAtTheDateAskedAMinuteApart() {
        let text = "Your a/c 1234 was debited OMR 2.000\n\nYour a/c 1234 was credited OMR 9.000\n\nYour a/c 1234 was debited OMR 1.000"
        let m = Paste.read(text, fallbackAt: asked, zone: muscat)
        #expect(m.map(\.atMillis) == [asked, asked + 60_000, asked + 120_000])
        #expect(m.allSatisfy { !$0.dated })
    }

    @Test func numbersThatOnlyLookLikeDatesAreNot() {
        for body in ["Card 1111XXXXXXXX2222 used for OMR 12.500", "Ref 12/34/5678", "on 31/02/2027 for OMR 1.000",
                     "Your OTP is 123456", "Call 2450/12/99 now", "a/c 0427-1234-5678"] {
            #expect(Paste.dateIn(body, zone: muscat) == nil, "\(body)")
        }
    }

    @Test func arabicDigitsAndTheEarliestDateInTheTextCount() {
        #expect(Paste.dateIn("تم خصم ٣٫٤٠٠ بتاريخ ٠١/٠٣/٢٠٢٧ ١٩:٠٢:٤١", zone: muscat)?.millis == millis(2027, 3, 1, 19, 2, 41))
        // The day it happened, not a date quoted after it (a due date, an expiry).
        #expect(Paste.dateIn("Paid 2027-03-04 for the bill due 15/03/2027", zone: muscat)?.millis == millis(2027, 3, 4))
        #expect(Paste.dateIn("Paid on 04/03/2027, next bill 2027-04-04", zone: muscat)?.millis == millis(2027, 3, 4))
    }

    @Test func entriesCarryTheSenderAndTheRoute() {
        let e = Paste.entries(Paste.read("A message", fallbackAt: asked), sender: " BankMuscat ", capturedAt: asked + 5)
        #expect(e == [InboxEntry(sender: "BankMuscat", body: "A message", atMillis: asked, route: .paste, capturedAtMillis: asked + 5)])
    }

    @Test func messagesAlreadyInTheInboxAreNotPastedTwice() {
        // A message with no time in it lands at the date asked, so the inbox's time window
        // cannot tell it is a copy of one caught by the Shortcut or pasted before.
        let caught = InboxEntry(sender: "bankmuscat", body: "OMR 5.000 paid to\nCAFE ONE", atMillis: asked - 86_400_000,
                                route: .shortcut, capturedAtMillis: asked)
        let other = InboxEntry(sender: "OtherBank", body: "Card fee OMR 1.000", atMillis: asked, route: .shortcut, capturedAtMillis: asked)
        let pasted = Paste.read("OMR 5.000 paid to CAFE ONE\n\nCard fee OMR 1.000\n\nCard fee OMR 1.000", fallbackAt: asked)
        let kept = Paste.fresh(pasted, sender: " BankMuscat", inbox: [caught, other])
        // The same words from the same sender go (line breaks and the sender's case aside); another
        // sender's message is not this one; copies inside one paste are the user's own.
        #expect(kept.map(\.body) == ["Card fee OMR 1.000", "Card fee OMR 1.000"])
        #expect(Paste.fresh(pasted, sender: "BankMuscat", inbox: []).count == 3)
    }

    @Test func aPastedHistoryReadsAsTheSameRecordsInTheEngine() {
        // Pasted in the order Messages shows them: oldest first, balances following on.
        let text = """
        OMR 500.000 is credited to your a/c 0427XXXXXXXX1234 on 01/03/2027 08:00:00. New Available Balance is OMR 600.000.

        OMR 12.500 is debited from your a/c 0427XXXXXXXX1234 on 01/03/2027 10:05:11. New Available Balance is OMR 587.500.
        """
        let raw = Inbox.messages(Paste.entries(Paste.read(text, fallbackAt: asked, zone: muscat), sender: "BankMuscat", capturedAt: asked))
        #expect(raw.map(\.atMillis) == [millis(2027, 3, 1, 8), millis(2027, 3, 1, 10, 5, 11)])
        #expect(raw.allSatisfy { $0.sender == "BankMuscat" })
    }
}
