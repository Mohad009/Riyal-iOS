import Foundation
import Testing
@testable import RiyalEngine

/// Port of VerboseBufferTest.kt. Each test has its own log (Android shares one object).
@Suite struct VerboseBufferTests {
    @Test func everyLineReachesTheBufferWithNobodyWatching() {
        let log = VerboseLog()
        for i in 0..<100 { log.info("line \(i)") }
        let dumped = log.dump().components(separatedBy: "\n")
        #expect(dumped.count == 100)
        #expect(dumped.first!.contains("line 0"))
        #expect(dumped.last!.contains("line 99"))
    }

    @Test func flushPublishesWhatTheBufferHolds() {
        let log = VerboseLog()
        for i in 0..<20 { log.info("x\(i)") }
        #expect(log.lines.isEmpty) // nobody watching: nothing published yet
        log.flush()
        #expect(log.lines.count == 20)
        #expect(log.lines.first?.text == "x0")
        #expect(log.lines.last?.text == "x19")
    }

    @Test func clearEmptiesBothTheBufferAndThePublishedLines() {
        let log = VerboseLog()
        for i in 0..<30 { log.info("old \(i)") }
        log.clear()
        #expect(log.lines.isEmpty)
        #expect(log.dump() == "")
    }

    @Test func theBufferIsCappedAndKeepsTheNewestLines() {
        let log = VerboseLog()
        for i in 0..<4200 { log.info("n\(i)") }
        let dumped = log.dump().components(separatedBy: "\n")
        #expect(dumped.count == 4000)
        #expect(dumped.first!.contains("n200"))
        #expect(dumped.last!.contains("n4199"))
    }

    @Test func kindsSurviveTheRoundTrip() {
        let log = VerboseLog()
        log.ok("good"); log.fail("bad"); log.skip("meh")
        log.scan("scanning"); log.info("fyi")
        log.flush()
        #expect(log.lines.map(\.kind) == [.OK, .FAIL, .SKIP, .SCAN, .INFO])
    }

    @Test func aWatcherIsSentLinesEverySixteenWrites() {
        final class Seen: @unchecked Sendable { var counts: [Int] = [] }
        let seen = Seen()
        let log = VerboseLog()
        log.observe { seen.counts.append($0.count) }
        for i in 0..<40 { log.info("w\(i)") }
        #expect(seen.counts == [16, 32])
    }

    @Test func keyedLinesUseTheAttachedStringsAndAreEmptyWithout() {
        struct Words: VerboseStrings {
            func string(_ key: String, _ args: [CVarArg]) -> String { String(format: key + " %@", arguments: args) }
            func plural(_ key: String, _ n: Int) -> String { "\(n) \(key)" }
        }
        let log = VerboseLog()
        #expect(log.str("scanlog_x", "a") == "")
        log.attach(Words())
        #expect(log.str("scanlog_x", "a") == "scanlog_x a")
        #expect(log.count("messages", 3) == "3 messages")
        log.scan(key: "scanlog_y", "b")
        log.flush()
        #expect(log.lines.last?.text == "scanlog_y b")
    }
}
