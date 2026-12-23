import RiyalEngine
import SwiftUI

/// Analysis answers what the rest of the app can't: where the money went, and whether that
/// is more or less than usual (Android's `AnalysisScreen`). Everything obeys the app's one
/// filter and the period at the top, and every figure is measured against the equally long
/// period before it, because a number with nothing to compare it to is just a number.
struct AnalysisView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Which side of the ledger the wheel shows.
    @State private var wheelType = TxnType.EXPENSE
    @State private var tab: AnalysisTab = AppModel.demoOpens == "places" ? .places : .overview
    /// A category's dot grows with the text beside it.
    @ScaledMetric(relativeTo: .body) private var dotSize: CGFloat = 10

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
                PlacesList(txns: txns, currency: currency, accountId: accountId, header: tabPicker)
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
                    Label {
                        // At the largest text its last word was cut.
                        Text("an_empty_title").fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "chart.pie")
                    }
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

                // The same card as Home's, with each figure against the period before.
                Section {
                    PeriodSummary(totals: totals, currency: currency, previous: previous,
                                  notesOtherCurrencies: false)
                    if moved > 0 { movedRow(moved, currency) }
                }

                Section {
                    wheel(slices, totals: totals, currency)
                    ForEach(slices, id: \.categoryId) { s in
                        NavigationLink(value: Page.category(s.categoryId, slice, accountId)) {
                            legendRow(s, before: before[s.categoryId] ?? 0, currency)
                        }
                        .accessibilityIdentifier("legend-" + s.categoryId)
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
        // Cards as close as Home's.
        .listSectionSpacing(.compact)
        .modifier(DemoScroll(to: ["insights", "stats"]))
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
            .accessibilityIdentifier("analysis-tabs")
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func cameFromHome() {
        guard model.analysisFromHome else { return }
        tab = .overview
        wheelType = .EXPENSE
        model.analysisFromHomeShown()
    }

    // MARK: - The headline figures

    /// What moved between the user's own accounts, on a line of its own: neither spending
    /// nor income, so shown apart from both.
    private func movedRow(_ moved: Int64, _ currency: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: TxnType.TRANSFER.symbol).foregroundStyle(colors.onSurfaceVariant)
            VStack(alignment: .leading, spacing: 2) {
                Text("an_moved_label").riyalFont(.body)
                Text("row_not_counted")
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MoneyText(minor: moved, currency: currency, sign: .NONE, role: .row, roll: true)
                .layoutPriority(1)
        }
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
            Label {
                Text(verbatim: Words.string("an_pacing_line",
                                            Int((progress.elapsedFraction * 100).rounded()),
                                            progress.plan.label,
                                            Int((progress.fraction * 100).rounded()))
                     + " " + Words.string(state))
            } icon: {
                Image(systemName: progress.symbol).foregroundStyle(colors.tone(progress))
            }
            .labelStyle(.inline)
            .riyalFont(.footnote)
            .id("insights")
            ForEach(progress.lines, id: \.categoryId) { line in
                BudgetLineRow(line: line, currency: currency)
            }
        } header: {
            header("an_pacing")
        }
        .headerProminence(.increased)
    }

    /// A section's title, as Home's are.
    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title).foregroundStyle(colors.onSurface).textCase(nil)
    }

    private func moversSection(_ movers: [Stats.Mover], slice: TimeSlice, accountId: String?,
                               _ currency: String) -> some View {
        Section {
            ForEach(movers, id: \.categoryId) { mover in
                let up = mover.deltaMinor > 0
                NavigationLink(value: Page.category(mover.categoryId, slice, accountId)) {
                    HStack(spacing: 10) {
                        Circle().fill(colors.category(mover.categoryId)).frame(width: dotSize, height: dotSize)
                        Text(verbatim: Categories.byId(mover.categoryId).name).riyalFont(.body)
                        Spacer(minLength: 0)
                        MoneyAwareText(text: Words.string(up ? "an_up_amount" : "an_down_amount",
                                                          Money.format(abs(mover.deltaMinor), currency)),
                                       style: .body, weight: 600)
                            .foregroundStyle(up ? colors.error : colors.success)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            header("an_movers")
        } footer: {
            Text(verbatim: Words.string("an_movers_against", Words.counted("count_days", Int(slice.lengthDays))))
        }
        .headerProminence(.increased)
    }

    private func recurringSection(_ recurring: [Stats.Recurring], _ currency: String) -> some View {
        Section {
            ForEach(recurring, id: \.self) { r in
                HStack(spacing: RowBadge.gap) {
                    RowBadge(categoryId: r.categoryId)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: r.merchant).riyalFont(.body)
                        Text(verbatim: Words.string("an_recurring_line", Words.cadence(r.intervalDays),
                                                    r.occurrences, Self.day(r.nextAtMillis)))
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer(minLength: 0)
                    MoneyText(minor: r.typicalMinor, currency: currency, sign: .NONE, role: .row)
                        .layoutPriority(1)
                }
                .accessibilityElement(children: .combine)
            }
            // Followed there, with a reminder before each renews (iOS only).
            NavigationLink(value: Page.subscriptions) {
                RowAction(symbol: "bell.badge", title: Text("subs_follow", tableName: "IOS"))
            }
        } header: {
            header("an_recurring")
        } footer: {
            Text("an_recurring_note")
        }
        .headerProminence(.increased)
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
            .id("stats")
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
            header("an_stats")
        } footer: {
            if totals.otherCurrencyCount > 0 {
                Text(verbatim: Words.string("an_other_currencies", currency,
                                            Words.counted("count_transactions", totals.otherCurrencyCount)))
            }
        }
        .headerProminence(.increased)
    }

    private func insightRow(_ symbol: String, _ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: RowBadge.gap) {
            // At the largest text its room goes to the words, which broke in the middle.
            if !typeSize.isAccessibilitySize {
                RowBadge(symbol: symbol, ink: colors.primary, fill: colors.primaryContainer)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).riyalFont(.subheadline).foregroundStyle(colors.onSurfaceVariant)
                MoneyAwareText(text: value, style: .body, weight: 600)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statLine(_ label: LocalizedStringKey, _ value: String, ink: Color? = nil) -> some View {
        HStack {
            Text(label).riyalFont(.body).foregroundStyle(colors.onSurfaceVariant)
            Spacer(minLength: 0)
            MoneyAwareText(text: value, style: .body, weight: 600)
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
            KindSwitch(kinds: [.EXPENSE, .INCOME], kind: $wheelType)
                .accessibilityIdentifier("wheel-kind")
            CategoryWheel(slices: slices) {
                VStack(spacing: 2) {
                    Text(wheelType == .EXPENSE ? "an_donut_spent" : "an_donut_received")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                    MoneyText(minor: wheelType == .EXPENSE ? totals.spent : totals.received, currency: currency,
                              sign: .NONE, role: .figure, roll: true)
                    Text(verbatim: slices.isEmpty ? Words.string("an_donut_nothing")
                         : Words.counted("count_categories", slices.count))
                        .riyalFont(.footnote)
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
            Circle().fill(colors.category(category.id)).frame(width: dotSize, height: dotSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: category.name).riyalFont(.body).lineLimit(1)
                // More coming in is good news, more going out is not.
                DeltaText(now: s.amountMinor, previous: before, upIsGood: wheelType == .INCOME)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                MoneyText(minor: s.amountMinor, currency: currency, sign: .NONE, role: .row)
                // Its share, under the amount rather than in a column of its own.
                Text(verbatim: Words.string("an_percent", Int((s.fraction * 100).rounded())))
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            .layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}
