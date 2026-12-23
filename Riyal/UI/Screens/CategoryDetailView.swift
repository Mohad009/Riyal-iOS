import RiyalEngine
import SwiftUI

/// Everything filed under one category for a period (Android's `CategoryDetailScreen`):
/// what it came to, how that compares with the period before, which names drove it, and
/// every record behind the number. Tapping a record re-files it, which is how a misread
/// message is fixed right where it is noticed.
struct CategoryDetailView: View {
    let categoryId: String

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    /// The period the caller was reading, not today's: this page answers for the figure
    /// that was tapped.
    @State private var slice: TimeSlice
    /// And the account, for the same reason.
    @State private var accountId: String?
    @State private var sort = TxnSort.NEWEST
    @State private var opened: Txn?

    init(categoryId: String, slice: TimeSlice, accountId: String?) {
        self.categoryId = categoryId
        _slice = State(initialValue: slice)
        _accountId = State(initialValue: accountId)
    }

    var body: some View {
        let txns = model.countedTxns
        let currency = Stats.primaryCurrency(txns, model.defaultCurrency)
        let category = Categories.byId(categoryId)
        let inCategory = sort.applyTo(txns.filter {
            $0.categoryId == categoryId && slice.contains($0.atMillis) && (accountId.map($0.touches) ?? true)
        })
        let total = inCategory.filter { $0.currency == currency }.reduce(Int64(0)) { $0 + $1.amountMinor }
        let window = Stats.previousWindow(slice.start, slice.endExclusive)
        let previous = Stats.categoryTotalIn(txns, categoryId, window.0, window.1, currency, accountId: accountId)
        let merchants = topMerchants(inCategory, currency)
        let live = model.accounts.filter { !$0.archived }

        List {
            Section {
                PeriodBar(slice: $slice, txns: txns)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                if live.count > 1 {
                    AccountChips(accountId: $accountId, accounts: live)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                HStack(spacing: 16) {
                    CategoryBadge(categoryId: categoryId, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        MoneyText(minor: total, currency: currency, sign: .NONE, role: .hero)
                            .foregroundStyle(category.income ? colors.success : colors.onSurface)
                        Text(verbatim: Words.string("cat_detail_in_period", Words.counted("count_records", inCategory.count),
                                                    slice.title))
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                        ComparisonLine(now: total, before: previous, currency: currency)
                    }
                }
                .padding(.vertical, 4)
            }

            if !merchants.isEmpty {
                Section {
                    ForEach(merchants, id: \.name) { m in
                        HStack {
                            Text(verbatim: m.name).riyalFont(.body).lineLimit(1)
                            Spacer(minLength: 0)
                            MoneyText(minor: m.amount, currency: currency, sign: .NONE, role: .row)
                                .layoutPriority(1)
                        }
                    }
                } header: {
                    Text("cat_detail_where").textCase(nil)
                }
            }

            Section {
                if inCategory.isEmpty {
                    ContentUnavailableView {
                        Label { Text(verbatim: Words.string("cat_detail_empty_title", slice.title)) } icon: {
                            Image(systemName: "calendar")
                        }
                    } description: {
                        Text("cat_detail_empty_subtitle")
                    }
                } else {
                    ForEach(inCategory, id: \.id) { txn in
                        SwipeableTxnRow(txn: txn, showAccount: accountId == nil) { opened = txn }
                            .accessibilityIdentifier("record")
                    }
                }
            } header: {
                Text("cat_detail_records").textCase(nil)
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(Text(verbatim: category.name))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { SortMenu(sort: $sort) }
        }
        .recordSheet($opened)
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        // An account deleted while chosen would leave the page empty with nothing to say why.
        .onChange(of: model.accounts) { _, now in
            if let id = accountId, !now.contains(where: { $0.id == id }) { accountId = nil }
        }
    }

    /// The five names that took the most, in the period's own currency.
    private func topMerchants(_ txns: [Txn], _ currency: String) -> [(name: String, amount: Int64)] {
        var order: [String] = []
        var sums: [String: Int64] = [:]
        for t in txns where t.currency == currency {
            guard let m = t.merchant?.kTrim, !m.isEmpty else { continue }
            if sums[m] == nil { order.append(m) }
            sums[m, default: 0] += t.amountMinor
        }
        // Biggest first; equal amounts keep the order the names first came in, as Kotlin's
        // stable sort does.
        let ranked = order.enumerated().sorted { a, b in
            let x = sums[a.element]!, y = sums[b.element]!
            return x != y ? x > y : a.offset < b.offset
        }
        return ranked.prefix(5).map { (name: $0.element, amount: sums[$0.element]!) }
    }
}

/// All, or one account (Android's `AccountChips`): the category and place pages' own
/// choice, opened on the account the figure was read under.
struct AccountChips: View {
    @Binding var accountId: String?
    let accounts: [Account]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Chip(selected: accountId == nil) { accountId = nil } label: { Text("label_all") }
                    .fixedSize()
                ForEach(accounts, id: \.id) { a in
                    Chip(selected: accountId == a.id) { accountId = a.id } label: {
                        Label { Text(verbatim: a.displayName) } icon: { Image(systemName: a.kind.symbol) }
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }
}

/// The order, as a button in the bar beside the filter (Android's `SortButton`): one sort
/// icon whatever the order, in the app's colour when it is not the usual newest first, plain
/// otherwise. Android shows the chosen order's icon, but Newest's is a calendar, which on
/// the iPhone read as "pick dates" (owner, 2026-12-17). Its menu names each order beside its
/// icon; the button's name for VoiceOver is the order chosen.
struct SortMenu: View {
    @Binding var sort: TxnSort

    @Environment(\.riyal) private var colors

    var body: some View {
        let ink = sort == .NEWEST ? colors.onSurface : colors.primary
        Menu {
            Picker(selection: $sort) {
                ForEach(TxnSort.allCases, id: \.self) { order in
                    Label { Text(LocalizedStringKey(order.label)) } icon: { Image(systemName: order.symbol) }
                        .tag(order)
                }
            } label: {
                EmptyView()
            }
        } label: {
            Label {
                Text(LocalizedStringKey(sort.label))
            } icon: {
                Image(systemName: "arrow.up.arrow.down").foregroundStyle(ink)
            }
        }
        .tint(ink)
        .accessibilityIdentifier("sort")
    }
}
