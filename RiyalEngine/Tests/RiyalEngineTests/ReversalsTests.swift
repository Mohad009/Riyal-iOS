import Testing
@testable import RiyalEngine

/// ReversalsTest.kt: a payment the bank took back counts towards nothing. Made-up.
@Suite struct ReversalsTests {

    let minute: Int64 = 60_000
    let base: Int64 = 1_800_000_000_000

    func payment(_ id: String, _ amount: Int64, _ at: Int64, sender: String = "ExampleBank", manual: Bool = false) -> Txn {
        Txn(id: id, atMillis: base + at, amountMinor: amount, currency: "OMR", type: .EXPENSE,
            fromAccountId: "acc_a", merchant: "EXAMPLE PAY", sender: sender, body: "b \(id)",
            categoryId: "other", categorySource: "auto", confidence: 90, manual: manual)
    }

    func reversal(_ id: String, _ amount: Int64, _ at: Int64, sender: String = "ExampleBank") -> Reversal {
        Reversal(id, sender, base + at, amount, "OMR")
    }

    @Test func aReversalTakesBackThePaymentItCameWith() {
        #expect(Reversals.pair([payment("p1", 100, 0)], [reversal("r1", 100, 3 * minute)])["p1"]?.id == "r1")
    }

    @Test func theReversalCanArriveBeforeThePayment() {
        #expect(Reversals.pair([payment("p1", 100, 3 * minute)], [reversal("r1", 100, 0)])["p1"]?.id == "r1")
    }

    @Test func theNearestPaymentOfTheAmountIsTheOneTakenBackAndOnlyOnce() {
        let payments = [payment("old", 100, 0), payment("near", 100, 60 * minute), payment("other", 250, 61 * minute)]
        #expect(Set(Reversals.pair(payments, [reversal("r1", 100, 62 * minute)]).keys) == ["near"])
        let both = Reversals.pair(payments, [reversal("r1", 100, 62 * minute), reversal("r2", 100, 63 * minute)])
        #expect(Set(both.keys) == ["near", "old"])
    }

    @Test func nothingIsTakenBackThatDoesNotMatch() {
        let payments = [payment("p1", 100, 0), payment("mine", 100, minute, manual: true)]
        #expect(Reversals.pair(payments, [reversal("r1", 150, minute)]).isEmpty)
        #expect(Reversals.pair(payments, [reversal("r1", 100, minute, sender: "OtherBank")]).isEmpty)
        #expect(Reversals.pair([payment("p1", 100, 0)], [reversal("r1", 100, Reversals.WINDOW_MILLIS + minute)]).isEmpty)
        #expect(Set(Reversals.pair(payments, [reversal("r1", 100, minute)]).keys) == ["p1"])
    }

    @Test func theReaderFindsAReversalsAmount() {
        let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS,
                               incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS, defaultCurrency: "OMR")
        let body = "Dear customer, your transaction on card for OMR 0.100 has been reversed and credited to " +
            "1111XXXXXXXX2222 on 09/11/2026 11:44:42. New Available Balance is OMR 5.250."
        #expect(parser.parse(body).skipped != nil)
        #expect(parser.reversalOf(body)?.amountMinor == 100)
        #expect(parser.reversalOf("Card of a/c 1111XXXXXXXX2222 used for OMR 0.100 at EXAMPLE PAY. Avl Bal OMR 5.250.") == nil)
    }
}

/// ScanWindow and ScanMerge have no Kotlin tests of their own (IncrementalScanTest covers
/// them through the scan); these pin the rules until the scan is ported.
@Suite struct ScanWindowTests {

    @Test func onlyWhatIsNewStartsBeforeTheMarkButNotBeforeTheFloor() {
        let p = ScanWindow.plan(full: false, sinceMillis: 0, highWaterMillis: 1_000_000, storedFingerprint: "f",
                                fingerprint: "f", overlapMillis: 100)
        #expect(!p.readEverything)
        #expect(p.fromMillis == 999_900)
        #expect(ScanWindow.plan(full: false, sinceMillis: 999_950, highWaterMillis: 1_000_000, storedFingerprint: "f",
                                fingerprint: "f", overlapMillis: 100).fromMillis == 999_950)
    }

    @Test func changedRulesOrNoMarkReadEverything() {
        #expect(ScanWindow.plan(full: false, sinceMillis: 5, highWaterMillis: 10, storedFingerprint: "a",
                                fingerprint: "b", overlapMillis: 1).reason == .RULES_CHANGED)
        #expect(ScanWindow.plan(full: false, sinceMillis: 5, highWaterMillis: 0, storedFingerprint: "a",
                                fingerprint: "a", overlapMillis: 1).reason == .NOTHING_READ_YET)
        let asked = ScanWindow.plan(full: true, sinceMillis: 5, highWaterMillis: 10, storedFingerprint: "a",
                                    fingerprint: "a", overlapMillis: 1)
        #expect(asked.readEverything && asked.fromMillis == 5 && asked.reason == .ASKED)
    }

    func txn(_ id: String, manual: Bool = false, amount: Int64 = 1) -> Txn {
        Txn(id: id, atMillis: 0, amountMinor: amount, currency: "OMR", type: .EXPENSE, merchant: nil, sender: "s",
            body: "b", categoryId: "other", categorySource: "auto", confidence: 90, manual: manual)
    }

    @Test func anIncrementalPassReplacesOnlyWhatItRead() {
        let previous = [txn("a"), txn("b"), txn("m", manual: true)]
        let merged = ScanMerge.records(previous: previous, scanned: [txn("a", amount: 2)], examinedIds: ["a", "b"],
                                       manuals: [txn("m", manual: true)])
        #expect(merged.map(\.id) == ["a", "m"])
        #expect(merged[0].amountMinor == 2)
        let kept = ScanMerge.records(previous: previous, scanned: [], examinedIds: ["a"], manuals: [])
        #expect(kept.map(\.id) == ["b"])
        #expect(ScanMerge.records(previous: previous, scanned: [], examinedIds: nil, manuals: []).isEmpty)
    }
}
