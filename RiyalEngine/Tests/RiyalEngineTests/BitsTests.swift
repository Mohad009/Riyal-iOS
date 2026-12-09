import Testing
@testable import RiyalEngine

// Android's MaskedNameTest, with made-up names of the same shape.

/// The bank blanks the middle of a counterparty's name. Rendered whole it fills the row
/// and the identifying end is the part that gets cut off, so it is collapsed for display,
/// and only for display.
@Suite struct MaskedNameTests {

    @Test func aMaskedMiddleKeepsBothReadableEnds() {
        #expect(Bits.unmasked("ABCDXXXXXXXXXXWXYZ") == "ABCD…WXYZ")
        #expect(Bits.unmasked("EFGHXXXXXXXXXXXXXXXXXXXXXXXXX") == "EFGH…")
        #expect(Bits.unmasked("  IJKLXXXXXXXXXXXXXXXXXXXXXXXXX ") == "IJKL…")
    }

    @Test func anOrdinaryNameIsReturnedAsItIs() {
        #expect(Bits.unmasked("Example Food Trading LLC B") == "Example Food Trading LLC B")
        #expect(Bits.unmasked("EXAMPLE FUEL STATION PO TOWN") == "EXAMPLE FUEL STATION PO TOWN")
    }

    @Test func aShortRunOfCapitalsIsNotAMask() {
        // Three is inside the range real names reach, and collapsing it saves nothing.
        #expect(Bits.unmasked("MAXX") == "MAXX")
        #expect(Bits.unmasked("EXXA TRADING") == "EXXA TRADING")
    }
}

@Suite struct CaptureHealthTests {
    let day: Int64 = 86_400_000
    let now: Int64 = 1_800_000_000_000

    @Test func nothingEverIsNever() {
        #expect(CaptureHealth.of([], now: now) == .never)
    }

    @Test func aFewMessagesWaitAWeek() {
        let few = [now - 6 * day, now - 5 * day]
        #expect(CaptureHealth.of(few, now: now) == .fine)
        #expect(CaptureHealth.of(few.map { $0 - 3 * day }, now: now) == .quiet(days: 8))
    }

    @Test func aDailyRhythmIsQuietAfterFourDays() {
        let daily = (1...30).map { now - Int64($0) * day }
        #expect(CaptureHealth.of(daily, now: now) == .fine)
        let stopped = daily.map { $0 - 4 * day }
        #expect(CaptureHealth.of(stopped, now: now) == .quiet(days: 5))
    }

    @Test func neverQuietBeforeThreeDays() {
        // Several a day: four times the gap is under a day, but the floor holds.
        let busy = (1...40).map { now - Int64($0) * 4 * 3_600_000 }
        #expect(CaptureHealth.of(busy.map { $0 - 2 * day }, now: now) == .fine)
        #expect(CaptureHealth.of(busy.map { $0 - 3 * day }, now: now) == .quiet(days: 3))
    }

    @Test func aWeeklyRhythmWaitsLonger() {
        let weekly = (1...10).map { now - Int64($0) * 7 * day }
        #expect(CaptureHealth.of(weekly.map { $0 + 6 * day }, now: now) == .fine)
        #expect(CaptureHealth.of(weekly.map { $0 - 21 * day }, now: now) == .fine)
        #expect(CaptureHealth.of(weekly.map { $0 - 23 * day }, now: now) == .quiet(days: 30))
    }

    @Test func messagesInOneSittingAreNotARhythm() {
        // A code and a payment a minute apart, every few days: the minute is not the gap.
        let pairs = (1...8).flatMap { [now - Int64($0) * 3 * day, now - Int64($0) * 3 * day + 60_000] }
        #expect(CaptureHealth.of(pairs, now: now) == .fine)
        #expect(CaptureHealth.of(pairs.map { $0 - 8 * day }, now: now) == .fine)
        #expect(CaptureHealth.of(pairs.map { $0 - 10 * day }, now: now) == .quiet(days: 12))
    }
}
