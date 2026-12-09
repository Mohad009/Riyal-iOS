import Foundation
import Testing
@testable import RiyalEngine

// Every message here is made up.

private let minute: Int64 = 60 * 1000
private let t0: Int64 = 1_765_000_000_000

private func entry(
    _ body: String = "Purchase of OMR 1.250 at Example Cafe. Bal OMR 99.000",
    sender: String = "TestBank",
    at: Int64 = t0,
    route: InboxRoute = .shortcut
) -> InboxEntry {
    InboxEntry(sender: sender, body: body, atMillis: at, route: route, capturedAtMillis: at)
}

@Suite struct InboxLines {
    @Test func entryRoundTripsThroughALine() throws {
        let e = entry("تم خصم ١٫٥٠٠ ر.ع\nمن حسابك", sender: "بنك")
        let line = try Inbox.line(e)
        #expect(line.last == 0x0A)
        #expect(line.dropLast().contains(0x0A) == false) // a newline in the body stays escaped
        #expect(Inbox.decode(line).entries == [e])
    }

    @Test func linesAreReadInOrder() throws {
        let a = entry("one", at: t0), b = entry("two", at: t0 + minute)
        let data = try Inbox.line(a) + Inbox.line(b)
        #expect(Inbox.decode(data).entries == [a, b])
    }

    @Test func aCutShortLineIsCountedNotFatal() throws {
        let a = entry("one")
        var data = try Inbox.line(a)
        data.append(contentsOf: Array("{\"sender\":\"TestB".utf8))
        let decoded = Inbox.decode(data)
        #expect(decoded.entries == [a])
        #expect(decoded.unreadable == 1)
    }

    @Test func blankLinesAreIgnored() throws {
        let data = try Data("\n \r\n".utf8) + Inbox.line(entry()) + Data("\n\n".utf8)
        let decoded = Inbox.decode(data)
        #expect(decoded.entries.count == 1)
        #expect(decoded.unreadable == 0)
    }

    @Test func usesShortStableKeys() throws {
        let text = String(decoding: try Inbox.line(entry()), as: UTF8.self)
        #expect(text.contains("\"at\":"))
        #expect(text.contains("\"captured\":"))
        #expect(text.contains("\"route\":\"shortcut\""))
    }
}

@Suite struct InboxDuplicates {
    @Test func sameMessageThroughTwoRoutesIsKeptOnce() {
        let imported = entry(at: t0, route: .smsDb)
        let captured = entry(at: t0 + 3 * minute, route: .shortcut)
        #expect(Inbox.unique([imported, captured]) == [imported])
    }

    @Test func crossRouteCopyOutsideTheWindowIsKept() {
        let a = entry(at: t0, route: .smsDb)
        let b = entry(at: t0 + 11 * minute, route: .shortcut)
        #expect(Inbox.unique([a, b]).count == 2)
    }

    @Test func twoIdenticalPurchasesThroughOneRouteAreBothKept() {
        let a = entry(at: t0), b = entry(at: t0 + 2 * minute)
        #expect(Inbox.unique([a, b]).count == 2)
    }

    @Test func oneMessageHandedOverTwiceBySeparateAutomationsIsKeptOnce() {
        let a = entry(at: t0), b = entry(at: t0 + 2_000)
        #expect(Inbox.unique([a, b]) == [a])
    }

    @Test func importingTheSameBackupTwiceAddsNothing() {
        let a = entry("one", at: t0, route: .androidBackup)
        let b = entry("two", at: t0 + minute, route: .androidBackup)
        #expect(Inbox.unique([a, b, a, b]) == [a, b])
    }

    @Test func spacingAndLineEndingsDoNotMakeANewMessage() {
        let a = entry("Purchase of OMR 1.250\nat Example Cafe", route: .smsDb)
        let b = entry("Purchase of  OMR 1.250\r\nat Example Cafe ", at: t0 + minute, route: .shortcut)
        #expect(Inbox.unique([a, b]) == [a])
    }

    @Test func differentWordsAreDifferentMessages() {
        let a = entry("Purchase of OMR 1.250 at Example Cafe", route: .smsDb)
        let b = entry("Purchase of OMR 1.250 at Sample Bakery", at: t0 + minute, route: .shortcut)
        #expect(Inbox.unique([a, b]).count == 2)
    }

    @Test func senderCaseAndSpacesDoNotMatter() {
        let a = entry(sender: "TestBank", route: .smsDb)
        let b = entry(sender: " testbank ", at: t0 + minute, route: .shortcut)
        #expect(Inbox.unique([a, b]) == [a])
    }

    @Test func aliasesJoinTwoNamesForOneSender() {
        let a = entry(sender: "TESTBNK", route: .smsDb)
        let b = entry(sender: "Test Bank", at: t0 + minute, route: .shortcut)
        #expect(Inbox.unique([a, b]).count == 2)
        let keys = SenderKey(aliases: ["Test Bank": "testbnk"])
        #expect(Inbox.unique([a, b], senderKey: keys) == [a])
    }

    @Test func theFirstCopySeenIsTheOneKept() {
        let captured = entry(at: t0 + minute, route: .shortcut)
        let imported = entry(at: t0, route: .smsDb)
        #expect(Inbox.unique([captured, imported]) == [captured])
    }
}

@Suite struct InboxReading {
    @Test func compactingDropsCopiesAndBrokenLines() throws {
        let a = entry("one", at: t0)
        let b = entry("two", at: t0 + minute)
        var data = try Inbox.line(a) + Inbox.line(b) + Inbox.line(a)
        data.append(contentsOf: Array("{broken".utf8))
        let compacted = try Inbox.compacted(data)
        #expect(Inbox.decode(compacted).entries == [a, b])
        #expect(Inbox.decode(compacted).unreadable == 0)
    }

    @Test func messagesAreOldestFirstWithPositionsAsIds() {
        let late = entry("late", at: t0 + 2 * minute)
        let early = entry("early", at: t0)
        let msgs = Inbox.messages([late, early])
        #expect(msgs.map(\.body) == ["early", "late"])
        #expect(msgs.map(\.id) == [0, 1])
        #expect(msgs[0].sender == "TestBank")
        #expect(msgs[0].atMillis == t0)
    }

    @Test func messagesKeepTheSenderExactlyAsGiven() {
        let msgs = Inbox.messages([entry(sender: " TestBank ")])
        #expect(msgs[0].sender == " TestBank ")
    }
}
