import Foundation
import RiyalEngine
import SwiftUI
import Testing
@testable import Riyal

/// The window's parts: the tabs' names, the notices, the splash's sign, and the engine's
/// words coming from the app's string tables.
@MainActor
@Suite struct ShellTests {

    @Test func everyTabIsNamedInBothTables() {
        #expect(MainTab.allCases.count == 5)
        for key in ["tab_home_a11y", "tab_transactions", "tab_analysis", "tab_accounts", "tab_settings",
                    "action_add_transaction", "action_cancel", "app_name",
                    "onboarding_pitch", "onboarding_ios_hand_title", "onboarding_ios_hand_detail",
                    "onboarding_promise_stays_title", "onboarding_ios_stays_detail",
                    "onboarding_promise_matters_title", "onboarding_promise_matters_detail",
                    "onboarding_promise_control_title", "onboarding_promise_control_detail",
                    "onboarding_ios_start"] {
            #expect(AppStrings.format(key) != nil, "\(key) has no string")
        }
        #expect(AppStrings.format("no_such_key") == nil)
    }

    /// The live-capture guide's video (M21): a file left out of the app shows no error,
    /// only a guide without it.
    @Test func theGuidesVideoIsInTheApp() {
        #expect(Bundle.main.url(forResource: "LiveCaptureGuide", withExtension: "mp4") != nil)
    }

    @Test func theEnginesWordsComeFromTheAppsTables() {
        let strings = AppStrings()
        #expect(strings.string("tab_home_a11y", []) == "Home")
        #expect(strings.string("tab_accounts", []) == "Accounts")
        #expect(strings.plural("count_accounts", 1) == "1 account")
        #expect(strings.plural("count_accounts", 3) == "3 accounts")
        #expect(strings.string("no_such_key", []) == "no_such_key")
    }

    @Test func aNewNoticeReplacesTheOldAndOnlyItsOwnDismissalTakesIt() throws {
        let notices = Notices()
        notices.show("First")
        let first = try #require(notices.current)
        #expect(first.seconds == 4)
        notices.show("Second", action: "Undo") {}
        let second = try #require(notices.current)
        #expect(second.text == "Second")
        #expect(second.seconds == 10)
        // The first one's timer running out must not take the second away.
        notices.dismiss(first.id)
        #expect(notices.current?.id == second.id)
        notices.dismiss(second.id)
        #expect(notices.current == nil)
    }

    @Test func theSplashSignFillsItsFrame() {
        let rect = CGRect(x: 0, y: 0, width: 150, height: 80)
        // Control points included, as the fitting measures them.
        let box = RialSign().path(in: rect).cgPath.boundingBox
        #expect(!box.isEmpty)
        // Its own bounds fitted: as wide as the frame allows, centred, never outside it.
        #expect(abs(box.width - 150) < 1 || abs(box.height - 80) < 1)
        #expect(box.minX >= -0.5 && box.maxX <= 150.5 && box.minY >= -0.5 && box.maxY <= 80.5)
        #expect(abs(box.midX - 75) < 1 && abs(box.midY - 40) < 1)
    }

    @Test func theSplashTealReadsOnBothBackgrounds() {
        for scheme in [ColorScheme.light, .dark] {
            let bg = LaunchSplash.background(scheme)
            let teal = Contrast.legibleOn(LaunchSplash.BRAND_TEAL, bg, Contrast.TEXT_CONTRAST)
            #expect(Contrast.contrast(teal, bg) >= Contrast.TEXT_CONTRAST - 0.01)
        }
    }
}
