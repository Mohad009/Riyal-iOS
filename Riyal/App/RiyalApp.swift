import SwiftUI

@main
struct RiyalApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            CapturedListView()
                .environment(model)
                .task {
                    await model.load()
                    model.autoScanOnLaunch(fresh: true)
                }
                .riyalTheme()
        }
    }
}
