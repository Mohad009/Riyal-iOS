import SwiftUI

@main
struct RiyalApp: App {
    var body: some Scene {
        WindowGroup {
            CapturedListView()
                .riyalTheme()
        }
    }
}
