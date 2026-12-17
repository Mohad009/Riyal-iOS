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
    /// The category badges grow with the text beside them.
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 36
    @State private var askingAbout: SenderEvidence?
    /// The bell's tray is open.
    @State private var showAttention = false
    /// The row picked in the tray, acted on once the tray has gone.
    @State private var picked: Attention?
    /// A page a tray row opens.
    @State private var pushed: Page?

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

            summary(totals, currency)

            // Plans for all of the money: the filter does not narrow them.
            if model.budgetsOn {
                BudgetSection(slice: slice, currency: currency)
            }
            if model.goalsOn {
                GoalsSection(currency: currency)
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

            // Nothing read yet: what the cards above are waiting for.
            if txns.isEmpty {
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
            ToolbarItem(placement: .topBarTrailing) {
                AttentionBell(count: items.count) { showAttention = true }
            }
        }
        .sheet(isPresented: $showAttention, onDismiss: openPicked) {
            AttentionTray(items: items) { a in
                // The tray slides away first, then the row's page opens.
                picked = a
                showAttention = false
            }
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

    // MARK: - Summary

    /// What the period came to, as one card: what is left, the screen's one large figure,
    /// then what went out and came in side by side under it. Net is the figure people open
    /// a money app to read; the colours stay on the small arrows, the figures in the text
    /// colour, as iOS's own summaries have them.
    @ViewBuilder
    private func summary(_ totals: Stats.MonthTotals, _ currency: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text("home_net")
                    .riyalFont(.subheadline)
                    .foregroundStyle(colors.onSurfaceVariant)
                MoneyText(minor: totals.net, currency: currency, sign: .NEGATIVE, role: .hero, roll: true)
                    .foregroundStyle(totals.net < 0 ? colors.error : colors.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)

            // Side by side when both fit whole at their size, one under the other when not
            // (a small iPhone, large text): never one smaller than the other, never cut.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    side("arrow.up.circle.fill", "label_expense", totals.spent, currency, colors.error)
                    Divider()
                    side("arrow.down.circle.fill", "label_income", totals.received, currency, colors.success)
                }
                // The divider as tall as the two sides, and no taller.
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 12) {
                    side("arrow.up.circle.fill", "label_expense", totals.spent, currency, colors.error, whole: false)
                    side("arrow.down.circle.fill", "label_income", totals.received, currency, colors.success,
                         whole: false)
                }
            }
            .padding(.vertical, 4)

            if totals.otherCurrencyCount > 0 {
                Text(verbatim: Words.string("home_other_currencies",
                                            Words.counted("count_transactions", totals.otherCurrencyCount)))
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
        }
    }

    /// One side of the net: its arrow in the colour of money out or in, its name, and its
    /// total, larger than the name. `whole`: at its full width, for `ViewThatFits` to see
    /// whether two fit side by side; stacked, a figure wider than the screen shrinks.
    @ViewBuilder
    private func side(_ symbol: String, _ label: LocalizedStringKey, _ minor: Int64, _ currency: String,
                      _ tint: Color, whole: Bool = true) -> some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(label).foregroundStyle(colors.onSurfaceVariant)
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }
            .riyalFont(.subheadline)
            .lineLimit(1)
            if whole {
                MoneyText(minor: minor, currency: currency, sign: .NONE, style: MoneyRole.figure.style,
                          weight: MoneyRole.figure.weight, roll: true)
                    .foregroundStyle(colors.onSurface)
            } else {
                MoneyText(minor: minor, currency: currency, sign: .NONE, role: .figure, roll: true)
                    .foregroundStyle(colors.onSurface)
            }
        }
        if whole {
            content
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        } else {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        }
    }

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
        // iOS: a deleted or switched-off automation fails silently, so Home asks.
        switch model.captureHealth {
        case .fine:
            break
        case .never:
            items.append(Attention(id: "capture", symbol: "bolt.horizontal.circle",
                                   title: Words.string("home_ios_capture_never_title"),
                                   detail: Words.string("home_ios_capture_never_detail"),
                                   page: .liveCapture, action: nil))
        case .quiet(let days):
            items.append(Attention(id: "capture", symbol: "bolt.horizontal.circle",
                                   title: Words.string("home_ios_capture_quiet_title"),
                                   detail: Words.string("home_ios_capture_quiet_detail", Words.counted("count_days", days)),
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
        return HStack(spacing: 12) {
            CategoryBadge(categoryId: category.id, size: badgeSize)
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: category.name).riyalFont(.body).lineLimit(1)
                    Spacer(minLength: 8)
                    MoneyText(minor: s.amountMinor, currency: currency, sign: .NONE, role: .row)
                        .layoutPriority(1)
                }
                ProgressView(value: Double(s.fraction))
                    .tint(colors.category(category.id))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A section's title, with its one way further in on the other side.
    private func header(_ title: LocalizedStringKey, seeAll: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(colors.onSurface)
            Spacer()
            Button(action: seeAll) { Text("home_see_all") }
                .font(.body)
        }
        .textCase(nil)
    }
}

/// What is waiting on the user, as a bell in the bar with how many things it is: kept out of
/// the way of the figures, and the count in the colour that means "for you to look at".
private struct AttentionBell: View {
    let count: Int
    let action: () -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        // An offset is not mirrored: the count sits past the bell's far top corner either way.
        let outward: CGFloat = direction == .rightToLeft ? -8 : 8
        Button(action: action) {
            Label { Text("home_attention") } icon: {
                Image(systemName: "bell")
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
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
        .disabled(count == 0)
        .accessibilityValue(Text(verbatim: count > 0 ? String(count) : ""))
    }
}

/// The bell's tray: everything waiting on the user, one row each, each opening its page.
private struct AttentionTray: View {
    let items: [HomeView.Attention]
    let onPick: (HomeView.Attention) -> Void

    @Environment(\.riyal) private var colors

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
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(colors.onSurface)
                }
            }
            .navigationTitle(Text("home_attention"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
