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

    /// Whether Add (a record) is in the tab's bar. Only where records are shown: on
    /// Accounts it read as "add an account", on Settings as "add a setting" (owner,
    /// 2026-12-17; Android has Add on every tab).
    var addsRecords: Bool { self == .home || self == .transactions }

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

/// The app's window: the welcome and the setup on a first run, then the five tabs, with Add in
/// Home's and Transactions' toolbars (Android's floating toolbar and its Add button), the
/// notices over them (lifted above the tab bar),
/// and the drawn splash over all of it on a fresh start.
///
/// Each tab keeps its own navigation, and the tab view keeps every tab built once shown,
/// as Android's fragments stay laid out.
struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var splash = true
    /// Whether the app has been in the background since it was last on screen.
    @State private var wasAway = false
    /// The bottom safe area inside a tab (the tab bar and below) and outside the tabs (below
    /// only): their difference lifts the notices above the tab bar.
    @State private var tabInset: CGFloat = 0
    @State private var outerInset: CGFloat = 0

    var body: some View {
        Group {
            if !model.onboardingDone {
                OnboardingView { model.finishOnboarding() }
                    .notices(model.notices)
            } else if !model.setupDone {
                // Nothing true to show before the user's banks are taught.
                if let setup = model.setup {
                    SetupView(setup: setup)
                        .notices(model.notices)
                } else {
                    Color.clear.onAppear { model.startSetup() }
                }
            } else {
                tabs
            }
        }
        .overlay {
            if splash {
                LaunchSplash(
                    ready: { model.storeReady },
                    // Home's figures roll as the splash lifts.
                    onLeaving: { Rolls.shared.replay() },
                    onGone: {
                        splash = false
                        settle()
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
                    settle()
                }
            default:
                break
            }
        }
    }

    /// What waits for the app to be open and still: the scan on launch, once Home's figures
    /// have rolled in and the screen has drawn its first frames, so the two never fight for
    /// the phone (Android's `settle`, which builds its other tabs first; SwiftUI builds a
    /// tab when it is first shown).
    private func settle() {
        Task {
            try? await Task.sleep(for: .milliseconds(Self.SCAN_AFTER_MS))
            model.autoScanOnLaunch(fresh: true)
        }
    }

    /// After the app has opened, how long before the scan on launch starts.
    private static let SCAN_AFTER_MS = 400

    /// The five tabs, each with its own navigation; Add in the bar where `addsRecords`.
    private var tabs: some View {
        @Bindable var model = model
        return TabView(selection: $model.tab) {
            ForEach(MainTab.allCases) { t in
                NavigationStack {
                    screen(t)
                        .pages()
                        .toolbar {
                            if t.addsRecords {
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
                                    .barInk()
                                    .accessibilityIdentifier("add")
                                }
                            }
                        }
                }
                // How far up the tab bar reaches, for the notices over the tabs.
                .bottomInset { tabInset = $0 }
                .tabItem { Label { t.title } icon: { Image(systemName: t.symbol) } }
                .tag(t)
            }
        }
        .tabBarShrinksOnScroll()
        // Notices over every tab and page, raised above the tab bar. Shown inside each tab
        // instead (M18's first build), they never appeared on the iPhone, only on the
        // simulator (the owner, 2026-12-19); over the tabs they always did.
        .bottomInset { outerInset = $0 }
        .notices(model.notices, lift: max(0, tabInset - outerInset))
        // The launch scan's indicator, at the top where a pull's would be: iOS starts no
        // pull from code, and the launch scan opens no sheet.
        .overlay(alignment: .top) {
            if model.launchScanRunning {
                ProgressView()
                    .padding(10)
                    .background(.regularMaterial, in: .circle)
                    .padding(.top, 4)
                    .accessibilityLabel(Text("set_status_scanning"))
            }
        }
        .sheet(isPresented: $model.manualAddVisible) {
            ManualAddView(initialAmountMinor: AppModel.demoAdd?.amount, initialType: AppModel.demoAdd?.type)
        }
        .scanSheet(model)
    }

    /// Each tab's screen.
    @ViewBuilder
    private func screen(_ t: MainTab) -> some View {
        switch t {
        case .home:
            HomeView()
        case .transactions:
            TransactionsView()
        case .analysis:
            AnalysisView()
        case .accounts:
            AccountsView()
        case .settings:
            SettingsView()
        }
    }
}
