import Foundation
import Testing
@testable import RiyalEngine

/// Prefs keeps Android's keys and defaults; a throwaway suite per test.
@Suite struct PrefsTests {

    func withPrefs(_ body: (Prefs) throws -> Void) rethrows {
        let name = "riyal-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(Prefs(defaults))
    }

    @Test func defaultsMatchAndroid() {
        withPrefs { p in
            #expect(p.defaultCurrency == "OMR")
            #expect(p.bankSendersOnly)
            #expect(p.scanOnLaunch)
            #expect(p.autoConfirmTransfers)
            #expect(!p.budgetsEnabled)
            #expect(p.scanRangeMonths == 0)
            #expect(p.scanHighWaterMillis == 0)
            #expect(p.expenseKeywords == Prefs.DEFAULT_EXPENSE_KEYWORDS)
            #expect(p.excludedSenders.isEmpty)
        }
    }

    @Test func valuesRoundTrip() {
        withPrefs { p in
            p.scanHighWaterMillis = 1_780_000_000_123
            p.excludedSenders = ["examplemart", "exampletel"]
            p.expenseKeywords = ["spent", "spent", "paid"]
            #expect(p.scanHighWaterMillis == 1_780_000_000_123)
            #expect(p.excludedSenders == ["examplemart", "exampletel"])
            #expect(p.expenseKeywords == ["spent", "paid"])
            p.resetKeywords()
            #expect(p.expenseKeywords == Prefs.DEFAULT_EXPENSE_KEYWORDS)
        }
    }

    @Test func startingFreshSetsAFloorAndAWindowDoesNot() {
        withPrefs { p in
            p.applyScanHistory(.fromNow, nowMillis: 5_000)
            #expect(p.scanSinceMillis == 5_000)
            p.applyScanHistory(.year)
            #expect(p.scanRangeMonths == 12)
            #expect(p.scanSinceMillis == 0)
        }
    }

    @Test func wipeKeepsWhetherBackupsCarryMessages() {
        withPrefs { p in
            p.backupIncludeMessages = false
            p.onboardingDone = true
            p.wipe()
            #expect(!p.onboardingDone)
            #expect(!p.backupIncludeMessages)
        }
    }
}
