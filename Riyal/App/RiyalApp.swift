import SwiftUI
import TipKit

@main
struct RiyalApp: App {
    // The one model the Shortcut's action reads through too (`AppModel.shared`).
    @State private var model = AppModel.shared

    init() {
        // The one-time tips (Transactions' swipes) keep whether they were seen on the phone.
        try? Tips.configure()
        // Before launch ends, so a tap on a capture notification that opened Riyal arrives.
        CaptureNotifier.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            MainTabs()
                .environment(model)
                .riyalTheme()
                // The demo in dark mode for the UI tests (`-RiyalAppearance dark`); nil otherwise.
                .preferredColorScheme(AppModel.demoScheme)
        }
    }
}
