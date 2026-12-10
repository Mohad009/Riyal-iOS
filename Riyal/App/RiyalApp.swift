import SwiftUI
import TipKit

@main
struct RiyalApp: App {
    @State private var model = AppModel()

    init() {
        // The one-time tips (Transactions' swipes) keep whether they were seen on the phone.
        try? Tips.configure()
    }

    var body: some Scene {
        WindowGroup {
            MainTabs()
                .environment(model)
                .riyalTheme()
        }
    }
}
