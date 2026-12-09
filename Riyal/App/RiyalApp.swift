import SwiftUI

@main
struct RiyalApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainTabs()
                .environment(model)
                .riyalTheme()
        }
    }
}
