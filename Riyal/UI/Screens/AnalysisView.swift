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
    @State private var tab = AnalysisTab.overview

    private enum AnalysisTab: Hashable { case overview, places }

    var body: some View {
        let counted = model.countedTxns
        let currency = Stats.primaryCurrency(counted, model.defaultCurrency)
        // One account chosen narrows every figure to it, its transfers included; several,
        // or categories, are the records the figures are made of.
        let txns = model.filter.apply(counted)
        let accountId = model.filter.oneAccount

        Group {
            if tab == .places && !counted.isEmpty {
                PlacesList(txns: txns, currency: currency, accountId: accountId, header: AnyView(tabPicker))
            } else {
                overview(counted: counted, txns: txns, accountId: accountId, currency)
            }
        }
        .navigationTitle(Text("an_title"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { FilterButton() }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        // Sent by Home's Top spending: the period and filter are already Home's, so the
        // overview shows spending.
        .onAppear(perform: cameFromHome)
        .onChange(of: model.analysisFromHome) { cameFromHome() }
    }

    private func overview(counted: [Txn], txns: [Txn], accountId: String?, _ currency: String) -> some View {
        @Bindable var model = model
        let filter = model.filter
        let slice = model.slice
        let window = Stats.previousWindow(slice.start, slice.endExclusive)
        let totals = Stats.totalsIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        let previous = Stats.totalsIn(txns, window.0, window.1, currency, accountId: accountId)
        let moved = Stats.transferTotalIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        let slices = Stats.breakdownIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId, type: wheelType)
        let before = Dictionary(
            Stats.breakdownIn(txns, window.0, window.1, currency, accountId: accountId, type: wheelType)
                .map { ($0.categoryId, $0.amountMinor) },
            uniquingKeysWith: { a, _ in a })

        return List {
            if counted.isEmpty {
                ContentUnavailableView {
                    Label { Text("an_empty_title") } icon: { Image(systemName: "chart.pie") }
                } description: {
                    Text("an_empty_subtitle")
                }
                .listRowBackground(Color.clear)
            } else {
                tabPicker
                Section {
                    PeriodBar(slice: $model.slice, txns: txns)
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

                insights(txns, slice: slice, accountId: accountId, totals: totals, currency)
            }
        }
    }

    /// Overview and Places, at the top of either list. It scrolls with the list: pinned
    /// over it, its bar hid the large title. Its row has no insets, so it spans the width
    /// of the cards below.
    private var tabPicker: some View {
        Section {
            Picker(selection: $tab) {
                Text("an_tab_overview").tag(AnalysisTab.overview)
                Text("an_tab_places").tag(AnalysisTab.places)
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets())
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listSectionSpacing(.compact)
    }

    private func cameFromHome() {
        guard model.analysisFromHome else { return }
        tab = .overview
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
            .riyalFont(.caption1)
            .lineLimit(1)
            // The figure is what the card is for: larger and heavier than its name.
            MoneyText(minor: amount, currency: currency, sign: signed ? .NEGATIVE : .NONE,
                      style: .title3, weight: 700, roll: true, shrink: true)
                .foregroundStyle(ink)
            DeltaPill(now: amount, previous: previous, upIsGood: upIsGood)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Insights

    /// What the figures above don't say on their own, each only when it has something to
    /// say: the budget's pace, what changed most since the period before, what will land
    /// again, and the numbers behind the total.
    @ViewBuilder
    private func insights(_ txns: [Txn], slice: TimeSlice, accountId: String?, totals: Stats.MonthTotals,
                          _ currency: String) -> some View {
        let plan = model.budgetsOn
            ? model.budgets.first { $0.overlaps(slice.start, slice.endExclusive) && !$0.lines.isEmpty }
            : nil
        if let plan {
            pacing(Stats.budgetProgress(plan, txns, currency, accountId: accountId), currency)
        }
        let movers = Stats.biggestMovers(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        if !movers.isEmpty {
            moversSection(movers, slice: slice, accountId: accountId, currency)
        }
        let recurring = Stats.recurring(txns, currency, accountId: accountId)
        if !recurring.isEmpty {
            recurringSection(recurring, currency)
        }
        statistics(txns, slice: slice, accountId: accountId, totals: totals, currency)
    }

    private func pacing(_ progress: Stats.BudgetProgress, _ currency: String) -> some View {
        let state = progress.over ? "an_pacing_over" : progress.aheadOfPace ? "an_pacing_ahead" : "an_pacing_on_track"
        return Section {
            Text(verbatim: Words.string("an_pacing_line",
                                        Int((progress.elapsedFraction * 100).rounded()),
                                        progress.plan.label,
                                        Int((progress.fraction * 100).rounded()))
                 + Words.string(state))
                .riyalFont(.footnote)
                .foregroundStyle(progress.over ? colors.error
                                 : progress.aheadOfPace ? colors.tertiary : colors.onSurfaceVariant)
            ForEach(progress.lines, id: \.categoryId) { line in
                BudgetLineRow(line: line, currency: currency)
            }
        } header: {
            Text("an_pacing")
        }
    }

    private func moversSection(_ movers: [Stats.Mover], slice: TimeSlice, accountId: String?,
                               _ currency: String) -> some View {
        Section {
            ForEach(movers, id: \.categoryId) { mover in
                let up = mover.deltaMinor > 0
                NavigationLink(value: Page.category(mover.categoryId, slice, accountId)) {
                    HStack(spacing: 10) {
                        Circle().fill(colors.category(mover.categoryId)).frame(width: 10, height: 10)
                        Text(verbatim: Categories.byId(mover.categoryId).name).riyalFont(.subheadline)
                        Spacer(minLength: 8)
                        MoneyAwareText(text: Words.string(up ? "an_up_amount" : "an_down_amount",
                                                          Money.format(abs(mover.deltaMinor), currency)),
                                       style: .subheadline)
                            .foregroundStyle(up ? colors.error : colors.success)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("an_movers")
        } footer: {
            Text(verbatim: Words.string("an_movers_against", Words.counted("count_days", Int(slice.lengthDays))))
        }
    }

    private func recurringSection(_ recurring: [Stats.Recurring], _ currency: String) -> some View {
        Section {
            ForEach(recurring, id: \.self) { r in
                HStack(spacing: 10) {
                    CategoryIcon(categoryId: r.categoryId, size: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: r.merchant).riyalFont(.subheadline)
                        Text(verbatim: Words.string("an_recurring_line", Words.cadence(r.intervalDays),
                                                    r.occurrences, Self.day(r.nextAtMillis)))
                            .riyalFont(.caption2)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer(minLength: 8)
                    MoneyText(minor: r.typicalMinor, currency: currency, sign: .NONE, style: .subheadline)
                }
                .accessibilityElement(children: .combine)
            }
            // Followed there, with a reminder before each renews (iOS only).
            NavigationLink(value: Page.subscriptions) {
                Label { Text("subs_follow", tableName: "IOS").riyalFont(.subheadline) } icon: {
                    Image(systemName: "bell.badge").foregroundStyle(colors.primary)
                }
            }
        } header: {
            Text("an_recurring")
        } footer: {
            Text("an_recurring_note")
        }
    }

    private func statistics(_ txns: [Txn], slice: TimeSlice, accountId: String?, totals: Stats.MonthTotals,
                            _ currency: String) -> some View {
        let spread = Stats.spread(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        let biggest = Stats.biggestExpenseIn(txns, slice.start, slice.endExclusive, currency, accountId: accountId)
        let none = Words.string("an_none_yet")
        let saved = spread.savedFraction(totals.received, totals.spent)
        return Section {
            insightRow("bolt.fill", "an_biggest_expense", biggest.map {
                Words.string("an_named_amount", $0.merchant ?? Categories.byId($0.categoryId).name,
                             Money.format($0.amountMinor, $0.currency))
            } ?? none)
            insightRow("calendar", "an_heaviest_day", spread.busiestDayMillis.map {
                Words.string("an_named_amount", Self.day($0), Money.format(spread.busiestDayMinor, currency))
            } ?? none)
            insightRow("storefront", "an_normal_payment", spread.payments == 0 ? none
                       : Words.string("an_median_average", Money.format(spread.medianMinor, currency),
                                      Money.format(spread.averageMinor, currency)))
            // The rest as plain figures: they are read, not compared.
            statLine("an_payments", Words.string("an_payments_value", spread.payments, spread.deposits))
            statLine("an_days_with_spending", Words.string("an_days_value", spread.activeDays, spread.periodDays))
            statLine("an_average_per_day",
                     Money.format(Stats.avgSpentPerDayIn(totals.spent, slice.start, slice.endExclusive), currency))
            // Said in whichever direction is true: "kept −92%" is a riddle.
            if let saved {
                statLine(saved >= 0 ? "an_kept" : "an_overspent",
                         Words.string("an_percent", Int((abs(saved) * 100).rounded())),
                         ink: saved >= 0 ? colors.success : colors.error)
            }
        } header: {
            Text("an_stats")
        } footer: {
            if totals.otherCurrencyCount > 0 {
                Text(verbatim: Words.string("an_other_currencies", currency,
                                            Words.counted("count_transactions", totals.otherCurrencyCount)))
            }
        }
    }

    private func insightRow(_ symbol: String, _ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(colors.onTertiaryContainer)
                .frame(width: 38, height: 38)
                .background(colors.tertiaryContainer, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).riyalFont(.caption1, weight: 500).foregroundStyle(colors.onSurfaceVariant)
                MoneyAwareText(text: value, style: .subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statLine(_ label: LocalizedStringKey, _ value: String, ink: Color? = nil) -> some View {
        HStack {
            Text(label).riyalFont(.subheadline).foregroundStyle(colors.onSurfaceVariant)
            Spacer(minLength: 8)
            MoneyAwareText(text: value, style: .subheadline)
                .foregroundStyle(ink ?? colors.onSurface)
        }
        .accessibilityElement(children: .combine)
    }

    /// A day as Android's insights write it, "3 Sep".
    private static func day(_ millis: Int64) -> String {
        Dates.pattern("d MMM").string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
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
                // More coming in is good news, more going out is not.
                DeltaText(now: s.amountMinor, previous: before, upIsGood: wheelType == .INCOME)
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
