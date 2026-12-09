import Testing
@testable import RiyalEngine

/// Scanning reads what is new rather than the whole inbox, and keeps the records it made
/// last time instead of deriving them again. Both halves of that are here.
///
/// The failure this guards against is not slowness. It is a message that is silently
/// never read, or one that is read twice: the first is a transaction that does not exist,
/// the second is a purchase counted twice, and neither looks wrong on any screen.
@Suite struct IncrementalScanTests {

    let overlap = Prefs.SCAN_OVERLAP_MILLIS
    let day: Int64 = 24 * 60 * 60_000
    let now: Int64 = 1_760_000_000_000
    let fp = "v1|debited|credited"

    func plan(full: Bool = false, since: Int64 = 0, highWater: Int64? = nil, stored: String? = nil,
              fingerprint: String? = nil, historyAdded: Bool = false) -> ScanWindow.Plan {
        ScanWindow.plan(full: full, sinceMillis: since, highWaterMillis: highWater ?? now, storedFingerprint: stored ?? fp,
                        fingerprint: fingerprint ?? fp, overlapMillis: overlap, historyAdded: historyAdded)
    }

    @Test func historyAddedToTheInboxIsReadInFullFromTheUsersFloor() {
        // iOS only: a backup, a paste or an export puts in messages dated long before the
        // mark, which the usual window would never reach.
        let p = plan(since: now - 90 * day, historyAdded: true)
        #expect(p.readEverything)
        #expect(p.fromMillis == now - 90 * day)
        #expect(p.reason == .HISTORY_ADDED)
        // A stronger reason is still the one logged.
        #expect(plan(stored: "v0", historyAdded: true).reason == .RULES_CHANGED)
        #expect(plan(highWater: 0, historyAdded: true).reason == .NOTHING_READ_YET)
    }

    // ── which messages to read ──

    @Test func theUsualPassReadsFromBeforeTheNewestMessageItSawLastTime() {
        let p = plan()
        #expect(!p.readEverything)
        #expect(p.fromMillis == now - overlap)
        #expect(p.reason == .ONLY_WHAT_IS_NEW)
    }

    @Test func aMessageDatedBeforeTheMarkIsStillReadRatherThanSteppedOver() {
        // The whole reason the window starts early: a delayed delivery, a clock change or
        // a restored backup can date a message before one already read.
        let p = plan()
        let backdated = now - day
        #expect(backdated >= p.fromMillis, "a message dated \(day) ms before the mark must still fall inside the window")
    }

    @Test func theOverlapIsWiderThanTheMatcherLooksSoTransferPairsStayTogether() {
        // A transfer is two messages. If the second is new and the first is not re-read
        // with it, the pair is never nominated.
        #expect(overlap > TransferMatcher.HINTED_WINDOW_MILLIS)
    }

    @Test func nothingIsReadFromBeforeTheRangeTheUserChose() {
        let floor = now - day
        let p = plan(since: floor)
        #expect(p.fromMillis == floor)
        #expect(!p.readEverything)
    }

    @Test func aKeywordChangeForcesOneFullReReadAndOnlyOne() {
        let changed = plan(stored: "v1|debited", fingerprint: "v1|debited,used for")
        #expect(changed.readEverything)
        #expect(changed.reason == .RULES_CHANGED)
        let next = plan(stored: "v1|debited,used for", fingerprint: "v1|debited,used for")
        #expect(!next.readEverything)
    }

    @Test func aParserVersionBumpForcesAFullReRead() {
        let p = plan(stored: "v1|debited", fingerprint: "v2|debited")
        #expect(p.readEverything)
        #expect(p.reason == .RULES_CHANGED)
    }

    @Test func theFirstPassEverReadsEverythingInRange() {
        let p = plan(since: 5_000, highWater: 0)
        #expect(p.readEverything)
        #expect(p.fromMillis == 5_000)
        #expect(p.reason == .NOTHING_READ_YET)
    }

    @Test func askingForAFullRescanReadsEverythingWhateverElseIsTrue() {
        let p = plan(full: true)
        #expect(p.readEverything)
        #expect(p.reason == .ASKED)
    }

    // ── what to do with what it found ──

    func txn(_ id: String, _ amount: Int64, manual: Bool = false) -> Txn {
        Txn(id: id, atMillis: now, amountMinor: amount, currency: "OMR", type: .EXPENSE, fromAccountId: "acc-1",
            toAccountId: nil, merchant: "SHOP \(id)", sender: "BankMuscat", body: "body \(id)", categoryId: "other",
            categorySource: "auto", confidence: 90, manual: manual)
    }

    func sum(_ txns: [Txn]) -> Int64 { txns.reduce(0) { $0 + $1.amountMinor } }

    @Test func aPassThatReadNothingNewChangesNothing() {
        let stored = [txn("a", 100), txn("b", 200)]
        let merged = ScanMerge.records(previous: stored, scanned: [], examinedIds: [], manuals: [])
        #expect(Set(merged.map(\.id)) == Set(stored.map(\.id)))
        #expect(sum(merged) == 300)
    }

    @Test func aNewMessageIsAddedWithoutDisturbingTheRest() {
        let stored = [txn("a", 100), txn("b", 200)]
        let merged = ScanMerge.records(previous: stored, scanned: [txn("c", 50)], examinedIds: ["c"], manuals: [])
        #expect(Set(merged.map(\.id)) == ["a", "b", "c"])
        #expect(sum(merged) == 350)
    }

    @Test func reReadingAMessageReplacesItsRecordInsteadOfAddingASecond() {
        var merged = [txn("a", 100), txn("b", 200)]
        for _ in 0..<3 {
            merged = ScanMerge.records(previous: merged, scanned: [txn("b", 200)], examinedIds: ["b"], manuals: [])
        }
        #expect(merged.count == 2)
        #expect(merged.map(\.id) == merged.map(\.id).kDistinct())
        #expect(sum(merged) == 300)
    }

    @Test func aMessageThatStopsProducingARecordLosesTheOneItHad() {
        let stored = [txn("a", 100), txn("b", 200)]
        let merged = ScanMerge.records(previous: stored, scanned: [], examinedIds: ["b"], manuals: [])
        #expect(merged.map(\.id) == ["a"])
    }

    @Test func aMessageOutsideTheWindowKeepsItsRecordEvenWhenNothingReReadIt() {
        let merged = ScanMerge.records(previous: [txn("old", 999)], scanned: [txn("new", 1)], examinedIds: ["new"], manuals: [])
        #expect(Set(merged.map(\.id)) == ["old", "new"])
    }

    @Test func aFullPassIsTheTruthAboutEverythingIncludingWhatIsGone() {
        let stored = [txn("a", 100), txn("deleted-from-inbox", 200)]
        let merged = ScanMerge.records(previous: stored, scanned: [txn("a", 100)], examinedIds: nil, manuals: [])
        #expect(merged.map(\.id) == ["a"])
    }

    @Test func handMadeRecordsSurviveAPassThatNeverLookedAtThem() {
        let stored = [txn("a", 100), txn("typed-by-hand", 500, manual: true)]
        let merged = ScanMerge.records(previous: stored, scanned: [], examinedIds: [],
                                       manuals: [txn("typed-by-hand", 500, manual: true)])
        #expect(Set(merged.map(\.id)) == ["a", "typed-by-hand"])
        #expect(merged.filter { $0.id == "typed-by-hand" }.count == 1)
    }

    @Test func anythingKeyedByItsMessageFollowsTheSameRule() {
        #expect(ScanMerge.keepUnexamined(["a", "b", "c"], ["b"]) { $0 } == ["a", "c"])
        #expect(ScanMerge.keepUnexamined(["a"], nil) { $0 } == [])
    }
}

/// The message hash under every record id: Android's SHA-256, first 8 bytes.
@Suite struct SHA256Tests {

    @Test func knownVectors() {
        #expect(SHA256.hex(SHA256.hash([])) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(SHA256.hex(SHA256.hash(Array("abc".utf8))) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        // Two blocks: the padding spills into a second block.
        #expect(SHA256.hex(SHA256.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)))
                == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        #expect(SHA256.hex(SHA256.hash(Array(repeating: UInt8(ascii: "a"), count: 1_000_000)))
                == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    @Test func aMessageIdIsTheFirstEightBytesOfSenderMillisAndBody() {
        // Computed independently (Python's hashlib), as Android's MessageDigest gives it.
        let m = RawSms(id: 1, sender: "BankMuscat", body: "made-up", atMillis: 1_800_000_000_000)
        #expect(ScanEngine.hashOf(m) == "00c81f7509911210")
    }
}
