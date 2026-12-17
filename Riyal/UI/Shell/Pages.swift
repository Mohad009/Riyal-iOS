import RiyalEngine
import SwiftUI

/// The pages a tab pushes (Android's `PageActivity`s), with the system's push transition.
/// A page not built yet shows its title until its screen comes.
enum Page: Hashable {
    case review
    case needsCategory
    case liveCapture
    /// What the Shortcut has handed over (Settings' Live capture).
    case captured
    /// Settings › Lists.
    case lists
    /// Settings › Categories.
    case categories
    /// Settings › Deleted.
    case deleted
    /// Settings › Verbose log.
    case log
    /// Settings › Changelog.
    case changelog
    /// Settings › Privacy.
    case privacy
    /// Settings › Subscriptions (iOS only).
    case subscriptions
    /// A category's records over a period, for one account or all (nil).
    case category(String, TimeSlice, String?)
    /// A place's records over a period: its key, name and category, then as `category`.
    case place(String, String, String, TimeSlice, String?)
}

extension View {
    /// Where every tab's navigation goes for a `Page`.
    func pages() -> some View {
        navigationDestination(for: Page.self) { page in PageScreen(page: page) }
    }
}

/// The screen for a `Page`, for a push by value and for one made from code (Home's tray).
struct PageScreen: View {
    let page: Page

    var body: some View {
        switch page {
        case .liveCapture:
            LiveCaptureGuideView()
        case .captured:
            CapturedListView()
        case .lists:
            ListsView()
        case .categories:
            CategoriesView()
        case .deleted:
            DeletedView()
        case .log:
            LogView()
        case .changelog:
            ChangelogView()
        case .privacy:
            PrivacyView()
        case .subscriptions:
            SubscriptionsView()
        case .category(let id, let slice, let accountId):
            CategoryDetailView(categoryId: id, slice: slice, accountId: accountId)
        case .place(let key, let name, let categoryId, let slice, let accountId):
            PlaceDetailView(placeKey: key, placeName: name, categoryId: categoryId, slice: slice,
                            accountId: accountId)
        case .review:
            ReviewView()
        case .needsCategory:
            NeedsCategoryView()
        }
    }
}
