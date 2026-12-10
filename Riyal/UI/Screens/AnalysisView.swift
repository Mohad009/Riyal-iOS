import RiyalEngine
import SwiftUI

/// Analysis answers what the rest of the app can't: where the money went, and whether that
/// is more or less than usual (Android's `AnalysisScreen`). Everything obeys the app's one
/// filter and the period at the top, and every figure is measured against the equally long
/// period before it, because a number with nothing to compare it to is just a number.
struct AnalysisView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    /// Which side of the ledger the wheel shows.
    @State private var wheelType = TxnType.EXPENSE

    var body: some View {
        @Bindable var model = model
        let counted = model.countedTxns
        let currency = Stats.primaryCurrency(counted, model.prefs.defaultCurrency)
        let filter = model.filter
        // One account chosen narrows every figure to it, its transfers included; several,
        // or categories, are the records the figures are made of.
        let txns = filter.apply(counted)
        let accountId = filter.oneAccount
        let slice = model.analysisSlice
        let window = Stats.previousWindow(slice.start, slice.endExclusive)
        let totals = Stats.totalsIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        let previous = Stats.totalsIn(txns, window.0, window.1, currency, accountId: accountId)
        let moved = Stats.transferTotalIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        let slices = Stats.breakdownIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId, type: wheelType)
        let before = Dictionary(
            Stats.breakdownIn(txns, window.0, window.1, currency, accountId: accountId, type: wheelType)
                .map { ($0.categoryId, $0.amountMinor) },
            uniquingKeysWith: { a, _ in a })

        List {
            if counted.isEmpty {
                ContentUnavailableView {
                    Label { Text("an_empty_title") } icon: { Image(systemName: "chart.pie") }
                } description: {
                    Text("an_empty_subtitle")
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    PeriodBar(slice: $model.analysisSlice, txns: txns)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    // What the filter holds scopes everything below.
                    if filter.count > 0 {
                        ActiveFilters()
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                // The headline numbers, compact: Home already makes them large, and the
                // wheel below is what this screen is for.
                Section { kpis(totals, previous, moved: moved, currency) }

                Section {
                    wheel(slices, totals: totals, currency)
                    ForEach(slices, id: \.categoryId) { s in
                        NavigationLink(value: Page.category(s.categoryId, slice, accountId)) {
                            legendRow(s, before: before[s.categoryId] ?? 0, currency)
                        }
                    }
                    if slices.isEmpty {
                        Text(wheelType == .EXPENSE ? "an_no_spending" : "an_no_income")
                            .riyalFont(.subheadline)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                }

                // Cash flow and the running total, two views of the same period.
                Section {
                    AnalysisCharts(
                        flow: Stats.cashflow(txns, slice.start, slice.endExclusive, currency, accountId: accountId),
                        trend: Stats.cumulativeTrend(txns, slice.start, slice.endExclusive, currency, accountId: accountId),
                        currency: currency)
                }
            }
        }
        .navigationTitle(Text("an_title"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { FilterButton() }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        // Sent by Home's Top spending: the period and filter are already Home's, so the
        // wheel shows spending.
        .onAppear(perform: cameFromHome)
        .onChange(of: model.analysisFromHome) { cameFromHome() }
    }

    private func cameFromHome() {
        guard model.analysisFromHome else { return }
        wheelType = .EXPENSE
        model.analysisFromHomeShown()
    }

    // MARK: - The headline figures

    /// The period's three figures side by side, each with its pill against the period
    /// before, and what moved between the user's own accounts on a line of its own:
    /// neither spending nor income, so shown apart from both.
    private func kpis(_ totals: Stats.MonthTotals, _ previous: Stats.MonthTotals, moved: Int64,
                      _ currency: String) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 0) {
                kpi("home_net", symbol: nil, totals.net, previous.net, currency,
                    ink: totals.net < 0 ? colors.error : colors.onSurface, upIsGood: true, signed: true)
                Divider().frame(height: 56)
                kpi("label_expense", symbol: TxnType.EXPENSE.symbol, totals.spent, previous.spent, currency,
                    ink: colors.error, upIsGood: false)
                Divider().frame(height: 56)
                kpi("label_income", symbol: TxnType.INCOME.symbol, totals.received, previous.received, currency,
                    ink: colors.success, upIsGood: true)
            }
            if moved > 0 {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: TxnType.TRANSFER.symbol).foregroundStyle(colors.onSurfaceVariant)
                    Text("an_moved_label").riyalFont(.subheadline)
                    Spacer(minLength: 8)
                    MoneyText(minor: moved, currency: currency, sign: .NONE, style: .subheadline, weight: 500, roll: true)
                    Text("row_not_counted")
                        .riyalFont(.caption2)
                        .foregroundStyle(colors.onSecondaryContainer)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(colors.secondaryContainer, in: .capsule)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func kpi(_ label: LocalizedStringKey, symbol: String?, _ amount: Int64, _ previous: Int64, _ currency: String,
                     ink: Color, upIsGood: Bool, signed: Bool = false) -> some View {
        VStack(spacing: 4) {
            Label {
                Text(label).foregroundStyle(colors.onSurfaceVariant)
            } icon: {
                if let symbol { Image(systemName: symbol).foregroundStyle(ink) }
            }
            .labelStyle(.titleAndIcon)
            .riyalFont(.caption1, weight: 500)
            .lineLimit(1)
            MoneyText(minor: amount, currency: currency, sign: signed ? .NEGATIVE : .NONE,
                      style: .headline, weight: 600, roll: true, shrink: true)
                .foregroundStyle(ink)
            DeltaPill(now: amount, previous: previous, upIsGood: upIsGood)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - The wheel

    private func wheel(_ slices: [Stats.Slice], totals: Stats.MonthTotals, _ currency: String) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach([TxnType.EXPENSE, .INCOME], id: \.self) { type in
                    let tone = colors.tone(type)
                    Chip(selected: wheelType == type, fill: tone.fill, ink: tone.ink) { wheelType = type } label: {
                        Label { Text(type.labelKey) } icon: { Image(systemName: type.symbol) }
                    }
                }
            }
            CategoryWheel(slices: slices) {
                VStack(spacing: 2) {
                    Text(wheelType == .EXPENSE ? "an_donut_spent" : "an_donut_received")
                        .riyalFont(.caption1)
                        .foregroundStyle(colors.onSurfaceVariant)
                    MoneyText(minor: wheelType == .EXPENSE ? totals.spent : totals.received, currency: currency,
                              sign: .NONE, style: .title2, weight: 500, roll: true, shrink: true)
                    Text(verbatim: slices.isEmpty ? Words.string("an_donut_nothing")
                         : Words.counted("count_categories", slices.count))
                        .riyalFont(.caption1)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                .padding(.horizontal, 28)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func legendRow(_ s: Stats.Slice, before: Int64, _ currency: String) -> some View {
        let category = Categories.byId(s.categoryId)
        return HStack(spacing: 10) {
            Circle().fill(colors.category(category.id)).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: category.name).riyalFont(.subheadline)
                DeltaText(now: s.amountMinor, previous: before)
            }
            Spacer(minLength: 8)
            MoneyText(minor: s.amountMinor, currency: currency, sign: .NONE, style: .subheadline)
            Text(verbatim: Words.string("an_percent", Int((s.fraction * 100).rounded())))
                .riyalFont(.caption1)
                .foregroundStyle(colors.onSurfaceVariant)
                .frame(minWidth: 36, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
