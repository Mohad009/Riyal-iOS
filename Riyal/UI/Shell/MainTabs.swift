import RiyalEngine
import SwiftUI

/// The five tabs, in Android's order (`Tab` in `MainActivity.kt`).
enum MainTab: String, CaseIterable, Identifiable {
    case home, transactions, analysis, accounts, settings

    var id: String { rawValue }

    /// The label: Android's tab names, and an iOS one for Accounts, whose Android name
    /// ("Bank accounts") is its page title and too long for a tab bar.
    var title: Text {
        switch self {
        case .home: Text("tab_home_a11y")
        case .transactions: Text("tab_transactions")
        case .analysis: Text("tab_analysis")
        case .accounts: Text("tab_accounts", tableName: "IOS")
        case .settings: Text("tab_settings")
        }
    }

    /// SF Symbols closest to Android's `ic_nav_*`; the tab bar fills the chosen one.
    var symbol: String {
        switch self {
        case .home: "house"
        case .transactions: "list.bullet.rectangle"
        case .analysis: "chart.pie"
        case .accounts: "building.columns"
        case .settings: "gearshape"
        }
    }
}

/// The app's window: the welcome and the setup on a first run, then the five tabs, with Add in each
/// tab's toolbar (Android's floating toolbar and its Add button), the notices over them,
/// and the drawn splash over all of it on a fresh start.
///
/// Each tab keeps its own navigation, and the tab view keeps every tab built once shown,
/// as Android's fragments stay laid out.
struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var tab: MainTab = .home
    @State private var splash = true
    /// Whether the app has been in the background since it was last on screen.
    @State private var wasAway = false

    var body: some View {
        Group {
            if !model.onboardingDone {
                OnboardingView { model.finishOnboarding() }
            } else if !model.setupDone {
                // Nothing true to show before the user's banks are taught.
                if let setup = model.setup {
                    SetupView(setup: setup)
                } else {
                    Color.clear.onAppear { model.startSetup() }
                }
            } else {
                tabs
            }
        }
        .notices(model.notices)
        .overlay {
            if splash {
                LaunchSplash(
                    ready: { model.storeReady },
                    // Home's figures roll as the splash lifts.
                    onLeaving: { Rolls.shared.replay() },
                    onGone: {
                        splash = false
                        // The launch scan waits for the roll, on a phone with nothing else to do.
                        model.autoScanOnLaunch(fresh: true)
                    }
                )
            }
        }
        .task { await model.load() }
        .onChange(of: phase) { _, now in
            switch now {
            case .background:
                wasAway = true
            case .active:
                // Come back to after being away is a launch here: the Shortcut may have
                // handed messages over meanwhile, and iOS has no "leave with Back".
                if wasAway {
                    wasAway = false
                    model.autoScanOnLaunch(fresh: true)
                }
            default:
                break
            }
        }
    }

    /// The five tabs, each with its own navigation and Add in its toolbar.
    private var tabs: some View {
        @Bindable var model = model
        return TabView(selection: $tab) {
            ForEach(MainTab.allCases) { t in
                NavigationStack {
                    screen(t)
                        .toolbar {
                            ToolbarItem(placement: .primaryAction) {
                                Button {
                                    model.manualAddVisible = true
                                } label: {
                                    Label {
                                        Text("action_add_transaction")
                                    } icon: {
                                        Image(systemName: "plus")
                                    }
                                }
                            }
                        }
                }
                .tabItem { Label { t.title } icon: { Image(systemName: t.symbol) } }
                .tag(t)
            }
        }
        .sheet(isPresented: $model.manualAddVisible) {
            // The manual entry form comes with the record sheet (M6).
            NavigationStack {
                Color.clear
                    .navigationTitle(Text("action_add_transaction"))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .cancel) { model.manualAddVisible = false } label: { Text("action_cancel") }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// Each tab's screen. Home shows what the Shortcut has handed over until the real Home
    /// (M6); the others are their titles until their screens come.
    @ViewBuilder
    private func screen(_ t: MainTab) -> some View {
        switch t {
        case .home:
            CapturedListView()
        default:
            Color.clear.navigationTitle(t.title)
        }
    }
}
