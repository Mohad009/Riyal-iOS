import RiyalEngine
import SwiftUI

/// The dashboard, laid out the way people read one in every finance app: the period, then
/// what came in, went out and is left over, the plans, and where the money went (Android's
/// `HomeScreen`). Every section has one job. The things that need the user are counted on
/// a bell in the bar and listed in its tray, rather than stacked as banners competing with
/// the figures; the records themselves are the Transactions tab's.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var askingAbout: SenderEvidence?
    /// The bell's tray is open.
    @State private var showAttention = false
    /// The row picked in the tray, acted on once the tray has gone.
    @State private var picked: Attention?
    /// A page a tray row opens.
    @State private var pushed: Page?
    /// The budget and the goal being edited, each in its sheet.
    @State private var editingBudget: BudgetPlan?
    @State private var editingGoal: Goal?

    /// How many senders that look like money Home asks about at once; the rest wait in Lists.
    private static let MONEY_SENDERS_SHOWN = 3

    var body: some View {
        @Bindable var model = model
        let txns = model.countedTxns
        let filter = model.filter
        let shown = filter.apply(txns)
        let slice = model.slice
        let currency = Stats.primaryCurrency(txns, model.defaultCurrency)
        let totals = Stats.totalsIn(shown, slice.start, slice.endExclusive, currency, accountId: filter.oneAccount)
        let top = Array(Stats.breakdownIn(shown, slice.start, slice.endExclusive, currency,
                                          accountId: filter.oneAccount).prefix(4))
        let items = attentionItems

        List {
            Section {
                PeriodBar(slice: $model.slice, txns: txns)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                if filter.count > 0 {
                    ActiveFilters()
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // A message from someone Riyal doesn't know, with money in it: the one thing here
            // that comes before the figures, since they are waiting on it. The newest; the
            // others are in the bell's tray.
            if let new = model.newSenders.first {
                Section {
                    NewSenderCard(new: new) { model.addNewSender(new.sender) } onRefuse: { model.turnAwaySender(new.sender) }
                }
            }

            Section { PeriodSummary(totals: totals, currency: currency) }

            // Plans for all of the money: the filter does not narrow them.
            if model.budgetsOn {
                BudgetSection(slice: slice, currency: currency) { editingBudget = $0 }
            }
            if model.goalsOn {
                GoalsSection(currency: currency) { editingGoal = $0 }
            }

            if !top.isEmpty {
                Section {
                    ForEach(top, id: \.categoryId) { s in topRow(s, currency) }
                } header: {
                    header("home_top_spending") {
                        model.showHomeSpendingInAnalysis()
                        model.tab = .analysis
                    }
                }
                .headerProminence(.increased)
            }

            // Nothing read yet: what the cards above are waiting for, unless it is an answer.
            if txns.isEmpty && model.newSenders.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label { Text("home_empty_title") } icon: { Image(systemName: "tray") }
                    } description: {
                        Text("home_ios_empty_detail", tableName: "IOS")
                    }
                }
            }
        }
        // The same large title as every tab, shrinking into the bar on scroll.
        .navigationTitle(Text("tab_home"))
        .listSectionSpacing(.compact)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { FilterButton() }
        }
        .modifier(BellItem(count: items.count) { showAttention = true })
        .sheet(isPresented: $showAttention, onDismiss: openPicked) {
            AttentionTray(items: items) { a in
                // The tray slides away first, then the row's page opens.
                picked = a
                showAttention = false
            }
        }
        .sheet(item: $editingBudget) { plan in
            BudgetEditor(plan: plan, currency: currency, before: slice.shifted(back: true))
        }
        .sheet(item: $editingGoal) { goal in
            GoalEditor(goal: goal, savedMinor: goal.id.isEmpty ? 0 : Goals.estimate(goal, txns).savedMinor)
        }
        // Answered or opened from elsewhere: an empty tray has nothing to show.
        .onChange(of: items.isEmpty) { _, empty in
            if empty { showAttention = false }
        }
        .navigationDestination(item: $pushed) { PageScreen(page: $0) }
        // A tapped notification's page, also when the tap launched the app.
        .onChange(of: model.homeOpens, initial: true) { _, page in
            guard let page else { return }
            model.homeOpens = nil
            showAttention = false
            pushed = page
        }
        .task { await openDemoSheet() }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        .alert(
            Text(verbatim: Words.string("money_ask_title", askingAbout.map { Banks.displayName($0.sender) } ?? "")),
            isPresented: Binding(get: { askingAbout != nil }, set: { if !$0 { askingAbout = nil } }),
            presenting: askingAbout
        ) { e in
            Button { model.readSender(e.sender) } label: { Text("money_read") }
            Button(role: .destructive) { model.excludeSender(e.sender) } label: { Text("money_not_mine") }
            Button(role: .cancel) {} label: { Text("action_cancel") }
        } message: { e in
            Text(verbatim: Words.moneyEvidence(e) + "\n\n" + Words.string("money_ask_body"))
        }
    }

    /// `-RiyalOpen budget` or `goal`: that sheet, opened once, for its screenshots (M21).
    private func openDemoSheet() async {
        guard let opens = AppModel.demoOpens, ["budget", "goal"].contains(opens), !Self.demoSheetShown else { return }
        Self.demoSheetShown = true
        while !model.storeReady { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .seconds(1))
        if opens == "budget" {
            editingBudget = model.budgets.first
        } else {
            editingGoal = Goal(id: "", name: "", targetMinor: 0, currency: model.defaultCurrency)
        }
    }

    @MainActor private static var demoSheetShown = false

    // MARK: - Needs your attention

    struct Attention: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let detail: String
        let page: Page?
        let action: (() -> Void)?
    }

    private var attentionItems: [Attention] {
        var items: [Attention] = []
        // iOS: a deleted or switched-off automation fails silently, so Home asks. One just
        // made has nothing to ask about until a week has gone by.
        switch model.captureHealth {
        case .fine, .waiting:
            break
        case .never:
            items.append(Attention(id: "capture", symbol: "tray.and.arrow.down",
                                   title: Words.string("home_ios_capture_never_title"),
                                   detail: Words.string("home_ios_capture_never_detail"),
                                   page: .liveCapture, action: nil))
        case .quiet(let days):
            items.append(Attention(id: "capture", symbol: "tray.and.arrow.down",
                                   title: Words.string("home_ios_capture_quiet_title"),
                                   detail: Words.string("home_ios_capture_quiet_detail", Words.counted("count_days", days)),
                                   page: .liveCapture, action: nil))
        case .empty:
            items.append(Attention(id: "capture", symbol: "tray.and.arrow.down",
                                   title: Words.string("capture_blank_title"),
                                   detail: Words.string("home_ios_capture_blank_detail"),
                                   page: .liveCapture, action: nil))
        }
        let transfers = model.pendingTransfers.count
        let reviews = model.pendingReviewCount
        if transfers > 0 || reviews > 0 {
            let parts = [transfers > 0 ? Words.counted("home_possible_transfers", transfers) : nil,
                         reviews > 0 ? Words.counted("home_unreadable_messages", reviews) : nil]
            items.append(Attention(id: "review", symbol: "tray", title: Words.string("review_title"),
                                   detail: parts.compactMap { $0 }.joined(separator: " · "),
                                   page: .review, action: nil))
        }
        if model.needsCategoryCount > 0 {
            items.append(Attention(id: "needs", symbol: "square.grid.2x2", title: Words.string("needs_title"),
                                   detail: Words.counted("count_records", model.needsCategoryCount),
                                   page: .needsCategory, action: nil))
        }
        // Each on its page with its message, to add or to turn away.
        for new in model.newSenders {
            items.append(Attention(id: "new-" + new.id, symbol: "building.columns",
                                   title: Words.string("new_sender_title", new.sender),
                                   detail: Words.string("new_sender_detail"), page: .captured, action: nil))
        }
        // A wallet or card named like no bank: left out until the user says it is theirs.
        for e in model.moneySenders.prefix(Self.MONEY_SENDERS_SHOWN) {
            items.append(Attention(id: "money-" + e.sender, symbol: "wallet.pass",
                                   title: Words.string("money_title", Banks.displayName(e.sender)),
                                   detail: Words.moneyEvidence(e), page: nil) { askingAbout = e })
        }
        // The setup checks the accounts too, so this is only for someone who skipped it.
        if model.accountsNeedConfirming {
            items.append(Attention(id: "accounts", symbol: "building.columns",
                                   title: Words.string("home_check_accounts_title"),
                                   detail: Words.string("home_check_accounts_subtitle",
                                                        Words.counted("count_accounts", model.accounts.count)),
                                   page: nil) { model.tab = .accounts })
        }
        return items
    }

    /// What a tray row does, once the tray is gone: a page, or its own action.
    private func openPicked() {
        guard let a = picked else { return }
        picked = nil
        if let page = a.page {
            pushed = page
        } else {
            a.action?()
        }
    }

    // MARK: - Top spending

    private func topRow(_ s: Stats.Slice, _ currency: String) -> some View {
        let category = Categories.byId(s.categoryId)
        return HStack(spacing: RowBadge.gap) {
            RowBadge(categoryId: category.id)
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: category.name).riyalFont(.body).lineLimit(1)
                    Spacer(minLength: 0)
                    MoneyText(minor: s.amountMinor, currency: currency, sign: .NONE, role: .row)
                        .layoutPriority(1)
                }
                ProgressView(value: Double(s.fraction))
                    .tint(colors.category(category.id))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("top-" + category.id)
    }

    /// A section's title, with its one way further in on the other side.
    private func header(_ title: LocalizedStringKey, seeAll: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(colors.onSurface)
            Spacer()
            Button(action: seeAll) { Text("home_see_all") }
                .font(.body)
                .accessibilityIdentifier("see-all")
        }
        .textCase(nil)
    }
}

/// What is waiting on the user, as a bell in the bar with how many things it is: kept out of
/// the way of the figures, and the count in the colour that means "for you to look at".
private struct AttentionBell: View {
    let count: Int
    /// Whether the bell draws its own count (before iOS 26; then the bar's badge does).
    var drawsCount = true
    /// A dot on the bell in place of the count.
    var dotted = false
    let action: () -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        // An offset is not mirrored: the count sits past the bell's far top corner either way.
        let outward: CGFloat = direction == .rightToLeft ? -8 : 8
        Button(action: action) {
            Label { Text("home_attention") } icon: {
                Image(systemName: dotted && count > 0 ? "bell.badge" : "bell")
                    .symbolRenderingMode(dotted ? .multicolor : .monochrome)
                    .overlay(alignment: .topTrailing) {
                        if drawsCount && count > 0 {
                            Text(verbatim: String(count))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(colors.onError)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(colors.error, in: .capsule)
                                .offset(x: outward, y: -8)
                                .accessibilityHidden(true)
                        }
                    }
            }
        }
        .barInk()
        .disabled(count == 0)
        .accessibilityValue(Text(verbatim: count > 0 ? String(count) : ""))
        .accessibilityIdentifier("bell")
    }
}

/// The bell in Home's bar. iOS 26's bar draws a button's symbol alone, so a count laid
/// over the bell never showed (the owner's iPhone check of M18): there the bar's own badge
/// says it; before 26 the bell draws its count.
private struct BellItem: ViewModifier {
    let count: Int
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// iOS 27 grows the bar's badge with the text and not the bell under it, whatever size
    /// the button asks for: at the largest sizes the count hid the bell, so the bell has a
    /// dot of its own there (M21). VoiceOver still says the count.
    private var dotted: Bool {
        if #available(iOS 27, *) { typeSize.isAccessibilitySize } else { false }
    }

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // Its figure as text, in Latin digits like every other (a plain count
                    // is written in the language's digits: ٢ in Arabic).
                    AttentionBell(count: count, drawsCount: false, dotted: dotted, action: action)
                        .badge(count > 0 && !dotted ? Text(verbatim: String(count)) : nil)
                }
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AttentionBell(count: count, action: action)
                }
            }
        }
    }
}

/// The bell's tray: everything waiting on the user, one row each, each opening its page.
private struct AttentionTray: View {
    let items: [HomeView.Attention]
    let onPick: (HomeView.Attention) -> Void

    @Environment(\.riyal) private var colors
    /// A two-line row's height and the bar above the rows, growing with the text size, so
    /// the sheet is as tall as its rows (the owner, 2026-12-18: half of it stood empty).
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 66
    @ScaledMetric(relativeTo: .headline) private var barHeight: CGFloat = 76

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { a in
                    Button { onPick(a) } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: a.title).riyalFont(.body).lineLimit(1)
                                    Text(verbatim: a.detail)
                                        .riyalFont(.footnote)
                                        .foregroundStyle(colors.onSurfaceVariant)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                            } icon: {
                                Image(systemName: a.symbol).foregroundStyle(colors.primary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(colors.onSurface)
                    .accessibilityIdentifier("attention-" + a.id)
                }
            }
            .navigationTitle(Text("home_attention"))
            .navigationBarTitleDisplayMode(.inline)
            // The rows right under the title, not a section's gap below it.
            .contentMargins(.top, 4, for: .scrollContent)
        }
        .presentationDetents([.height(barHeight + rowHeight * CGFloat(max(items.count, 1)) + 28), .large])
        .presentationDragIndicator(.visible)
    }
}
