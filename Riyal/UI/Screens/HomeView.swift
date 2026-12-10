import RiyalEngine
import SwiftUI

/// The dashboard, laid out the way people read one in every finance app: the period, then
/// what came in, went out and is left over, then anything waiting on them, where the
/// money went, and the latest records (Android's `HomeScreen`). The things that need the
/// user are one list rather than a stack of banners.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var askingAbout: SenderEvidence?
    @State private var opened: Txn?

    /// How many senders that look like money Home asks about at once; the rest wait in Lists.
    private static let MONEY_SENDERS_SHOWN = 3

    var body: some View {
        @Bindable var model = model
        let txns = model.countedTxns
        let filter = model.filter
        let shown = filter.apply(txns)
        let slice = model.homeSlice
        let currency = Stats.primaryCurrency(txns, model.defaultCurrency)
        let totals = Stats.totalsIn(shown, slice.start, slice.endExclusive, currency, accountId: filter.oneAccount)
        let top = Array(Stats.breakdownIn(shown, slice.start, slice.endExclusive, currency,
                                          accountId: filter.oneAccount).prefix(4))
        // The newest records of the period chosen above, so the dates switch the list too.
        let recent = Days.grouped(Array(shown.filter { slice.contains($0.atMillis) }
            .sorted { $0.atMillis > $1.atMillis }
            .prefix(8)))

        List {
            Section {
                PeriodBar(slice: $model.homeSlice, txns: txns)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                if filter.count > 0 {
                    ActiveFilters()
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section { summary(totals, currency) }

            // Plans for all of the money: the filter does not narrow them.
            if model.budgetsOn {
                BudgetSection(slice: slice, currency: currency)
            }
            if model.goalsOn {
                GoalsSection(currency: currency)
            }

            attention

            if !top.isEmpty {
                Section {
                    ForEach(top, id: \.categoryId) { s in topRow(s, currency) }
                } header: {
                    header("home_top_spending") {
                        model.showHomeSpendingInAnalysis()
                        model.tab = .analysis
                    }
                }
            }

            if recent.isEmpty {
                Section {
                    if txns.isEmpty {
                        ContentUnavailableView {
                            Label { Text("home_empty_title") } icon: { Image(systemName: "tray") }
                        } description: {
                            Text("home_ios_empty_detail", tableName: "IOS")
                        }
                    } else {
                        // Records exist, just none in these dates.
                        ContentUnavailableView {
                            Label { Text(verbatim: Words.string("home_period_empty", slice.title)) } icon: {
                                Image(systemName: "calendar")
                            }
                        } description: {
                            Text("home_period_empty_hint")
                        }
                    }
                } header: {
                    Text("home_recent_transactions").riyalFont(.headline, weight: 500).textCase(nil)
                }
            } else {
                ForEach(Array(recent.enumerated()), id: \.element.day) { i, group in
                    Section {
                        ForEach(group.txns, id: \.id) { txn in
                            Button { opened = txn } label: {
                                TxnRow(txn: txn, accounts: model.accounts, showDate: false,
                                       reversed: model.reversed[txn.id] != nil)
                            }
                            .foregroundStyle(colors.onSurface)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 8) {
                            if i == 0 {
                                header("home_recent_transactions") { model.tab = .transactions }
                            }
                            Text(verbatim: Days.label(group.day))
                                .riyalFont(.footnote, weight: 500)
                                .foregroundStyle(colors.onSurfaceVariant)
                                .textCase(nil)
                        }
                    }
                }
            }
        }
        .navigationTitle(Text("tab_home"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { FilterButton() }
        }
        .recordSheet($opened)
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

    /// What the period came to: what is left, large, with what went out and came in as two
    /// tiles under it. Net is the figure people open a money app to read.
    private func summary(_ totals: Stats.MonthTotals, _ currency: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("home_net")
                .riyalFont(.subheadline, weight: 500)
                .foregroundStyle(colors.onSurfaceVariant)
            MoneyText(minor: totals.net, currency: currency, sign: .NEGATIVE, style: .largeTitle, weight: 700,
                      roll: true, shrink: true)
                .foregroundStyle(totals.net < 0 ? colors.error : colors.onSurface)
            HStack(spacing: 8) {
                tile("arrow.up", "label_expense", totals.spent, currency,
                     colors.errorContainer, colors.onErrorContainer)
                tile("arrow.down", "label_income", totals.received, currency,
                     colors.successContainer, colors.onSuccessContainer)
            }
            .padding(.top, 10)
            if totals.otherCurrencyCount > 0 {
                Text(verbatim: Words.string("home_other_currencies",
                                            Words.counted("count_transactions", totals.otherCurrencyCount)))
                    .riyalFont(.caption1)
                    .foregroundStyle(colors.onSurfaceVariant)
                    .padding(.top, 8)
            }
        }
        .padding(.vertical, 8)
    }

    /// One side of the net on a tile of its own colour: an arrow and its name, small, over
    /// its total, which has the line to itself.
    private func tile(_ symbol: String, _ label: LocalizedStringKey, _ minor: Int64, _ currency: String,
                      _ fill: Color, _ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label { Text(label) } icon: { Image(systemName: symbol) }
                .riyalFont(.caption1, weight: 500)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
            MoneyText(minor: minor, currency: currency, sign: .NONE, style: .headline, weight: 500,
                      roll: true, shrink: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(fill, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Needs your attention

    private struct Attention: Identifiable {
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

    @ViewBuilder private var attention: some View {
        let items = attentionItems
        if !items.isEmpty {
            Section {
                ForEach(items) { a in
                    if let page = a.page {
                        NavigationLink(value: page) { attentionRow(a) }
                    } else if let action = a.action {
                        Button(action: action) {
                            HStack {
                                attentionRow(a)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .foregroundStyle(colors.onSurface)
                    }
                }
            } header: {
                Text("home_attention").riyalFont(.headline, weight: 500).textCase(nil)
            }
        }
    }

    private func attentionRow(_ a: Attention) -> some View {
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
    }

    // MARK: - Top spending

    private func topRow(_ s: Stats.Slice, _ currency: String) -> some View {
        let category = Categories.byId(s.categoryId)
        return HStack(spacing: 12) {
            CategoryBadge(categoryId: category.id, size: 36)
            VStack(spacing: 6) {
                HStack {
                    Text(verbatim: category.name).riyalFont(.subheadline).lineLimit(1)
                    Spacer(minLength: 8)
                    MoneyText(minor: s.amountMinor, currency: currency, sign: .NONE, style: .subheadline)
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
        HStack {
            Text(title).riyalFont(.headline, weight: 500).foregroundStyle(colors.onSurface)
            Spacer()
            Button(action: seeAll) { Text("home_see_all").riyalFont(.subheadline, weight: 500) }
        }
        .textCase(nil)
    }
}
