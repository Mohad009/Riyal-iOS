import RiyalEngine
import SwiftUI

/// The pages a tab pushes (Android's `PageActivity`s), with the system's push transition.
/// A page not built yet shows its title until its screen comes.
enum Page: Hashable {
    case review
    case needsCategory
    case liveCapture
}

extension View {
    /// Where every tab's navigation goes for a `Page`.
    func pages() -> some View {
        navigationDestination(for: Page.self) { page in
            switch page {
            case .liveCapture:
                LiveCaptureGuideView()
            case .review:
                Color.clear.navigationTitle(Text("review_title"))
            case .needsCategory:
                Color.clear.navigationTitle(Text("needs_title"))
            }
        }
    }
}
