import RiyalEngine
import SwiftUI

/// An amount as a field shows it to be edited: "12.5", no trailing zeros, no grouping.
private func plainAmount(_ minor: Int64, _ currency: String) -> String {
    "\(Money.toMajor(minor, currency))"
}

// MARK: - Budget

/// The budget, on Home under the net (Android's `BudgetCard`): a cap per expense category
/// for the period on screen, what is left of them, and whether the money is going faster
/// than the days. Being at 85% of a cap is fine on the 28th and alarming on the 8th, so the
/// pace is the part that earns its place.
///
/// The period is Home's: its date tiles drive it. A plan made for other dates that overlap
/// them says so. Switched on in Settings; not drawn while budgets are off.
struct BudgetSection: View {
    let slice: TimeSlice
    let currency: String

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var editing = false
    @State private var showAll = false

    private static let visibleLines = 3
    private static let dayMs: Int64 = 24 * 60 * 60 * 1000

    var body: some View {
        let plans = model.budgets
        // A plan belongs to the period it was made for: the one whose bounds match what the
        // user is looking at, not merely one that overlaps it.
        let plan = plans.first { $0.startMillis == slice.start && $0.endExclusiveMillis == slice.endExclusive }
            ?? plans.first { $0.overlaps(slice.start, slice.endExclusive) }
        let progress = plan.flatMap { $0.lines.isEmpty ? nil : Stats.budgetProgress($0, model.countedTxns, currency) }
        // A plan with no caps (an earlier build made them empty) is edited, not added to.
        let draft = plan ?? BudgetPlan(id: "", label: slice.title, startMillis: slice.start,
                                       endExclusiveMillis: slice.endExclusive)
        Section {
            if let progress {
                summary(progress, runs: plan.flatMap {
                    $0.startMillis != slice.start || $0.endExclusiveMillis != slice.endExclusive ? $0.label : nil
                })
            } else {
                let previous = plans.first { $0.endExclusiveMillis <= slice.start && !$0.lines.isEmpty }
                none(previous: previous, draft: draft)
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("budget_title").foregroundStyle(colors.onSurface)
                Spacer()
                if progress != nil {
                    Button { editing = true } label: { Text("action_edit") }
                        .font(.body)
                        .textCase(nil)
                        .accessibilityIdentifier("budget-edit")
                }
            }
        }
        // Home's section titles, all alike.
        .headerProminence(.increased)
        .sheet(isPresented: $editing) {
            BudgetEditor(plan: draft, currency: currency, before: slice.shifted(back: true))
        }
    }

    /// No caps for these dates yet: what a budget is for, and the one tap that starts it.
    @ViewBuilder
    private func none(previous: BudgetPlan?, draft: BudgetPlan) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.bar.doc.horizontal")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(colors.onSecondaryContainer)
                .frame(width: 40, height: 40)
                .background(colors.secondaryContainer, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Words.string("budget_none", slice.title)).riyalFont(.subheadline, weight: 500)
                Text("budget_none_body").riyalFont(.footnote).foregroundStyle(colors.onSurfaceVariant)
            }
        }
        // Last period's caps are usually this one's too, so carrying them over is the first
        // offer, one tap; starting afresh is the other.
        if let previous {
            Button {
                var copy = draft
                copy.lines = previous.lines
                model.saveBudget(copy, copiedFrom: previous)
            } label: {
                Label { Text(verbatim: Words.string("budget_copy_from", previous.label)) } icon: {
                    Image(systemName: "doc.on.doc")
                }
            }
            Button { editing = true } label: { Text("budget_start_fresh") }
            .accessibilityIdentifier("budget-start")
        } else {
            Button { editing = true } label: {
                Label { Text("budget_start") } icon: { Image(systemName: "plus") }
            }
            .accessibilityIdentifier("budget-start")
        }
    }

    /// A plan at a glance: what is left to spend, large, as the net is above it; the whole
    /// plan as one bar with where it should be by now; and the categories closest to their
    /// caps.
    @ViewBuilder
    private func summary(_ progress: Stats.BudgetProgress, runs: String?) -> some View {
        let plan = progress.plan
        let now = Prefs.nowMillis()
        let ended = now >= plan.endExclusiveMillis
        let tone = progress.over ? colors.error : progress.aheadOfPace ? colors.primary : colors.success
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(progress.over ? "budget_over_label" : "budget_left_label"))
                    .riyalFont(.subheadline, weight: 500)
                    .foregroundStyle(colors.onSurfaceVariant)
                MoneyText(minor: progress.over ? progress.totalSpentMinor - progress.totalCapMinor
                          : progress.totalCapMinor - progress.totalSpentMinor,
                          currency: currency, sign: .NONE, role: .figure, roll: true)
                    .foregroundStyle(progress.over ? colors.error : colors.onSurface)
                MoneyAwareText(text: Words.string("budget_of_total", Money.format(progress.totalCapMinor, currency)),
                               style: .subheadline)
                    .foregroundStyle(colors.onSurfaceVariant)
                if let runs {
                    Text(verbatim: Words.string("budget_plan_runs", runs))
                        .riyalFont(.caption1)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            PaceBar(fraction: progress.fraction, pace: ended ? 0 : progress.elapsedFraction, tone: tone)
            let pace = progress.over ? Words.string("budget_status_over")
                : ended ? Words.string("budget_status_within")
                : progress.aheadOfPace ? Words.string("budget_status_ahead")
                : Words.string("budget_status_on_pace")
            let days = ended ? Words.string("budget_ended")
                : now < plan.startMillis ? Words.string("budget_not_started")
                : Words.counted("budget_days_left", Int((plan.endExclusiveMillis - now + Self.dayMs - 1) / Self.dayMs))
            let status = Label {
                Text(verbatim: "\(pace) · \(days)")
                    .riyalFont(.subheadline, weight: 500)
            } icon: {
                Image(systemName: progress.over ? "exclamationmark.circle" : progress.aheadOfPace ? "info.circle"
                      : "checkmark.circle")
                    .font(.footnote)
            }
            .labelStyle(PaceLabelStyle())
            .foregroundStyle(tone)
            let spent = Text(verbatim: Words.string("budget_spent_pct", Int((progress.fraction * 100).rounded())))
                .riyalFont(.caption1, weight: 500)
                .foregroundStyle(colors.onSurfaceVariant)
            // Side by side while the line fits whole; at the larger text sizes the share
            // goes under it, rather than squeezing the line until words break.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    status.fixedSize()
                    Spacer(minLength: 8)
                    spent
                }
                VStack(alignment: .leading, spacing: 4) {
                    status
                    spent
                }
            }
        }
        .padding(.vertical, 4)
        // The plan's own order is by cap size, and showing the biggest caps would hide a
        // small category already over its limit, the one thing here worth interrupting
        // someone for. So the rows first shown are the closest to their caps.
        let shown = Stats.mostAtRisk(progress.lines, Self.visibleLines)
        let rest = progress.lines.filter { line in !shown.contains(line) }
        ForEach(shown, id: \.categoryId) { BudgetLineRow(line: $0, currency: currency) }
        if !rest.isEmpty {
            DisclosureGroup(isExpanded: $showAll) {
                ForEach(rest, id: \.categoryId) { BudgetLineRow(line: $0, currency: currency) }
            } label: {
                Text(verbatim: Words.counted("budget_more_lines", rest.count)).riyalFont(.subheadline)
            }
        }
        if progress.unbudgetedMinor > 0 {
            MoneyAwareText(text: Words.string("budget_outside", Money.format(progress.unbudgetedMinor, currency)),
                           style: .caption1)
                .foregroundStyle(colors.onSurfaceVariant)
        }
    }
}

/// The pace line's icon beside its first line of words, however many lines they take.
private struct PaceLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

/// The whole plan as one bar, with a thin mark where it would be if the money went evenly
/// across the days: being ahead shows long before the bar is full.
private struct PaceBar: View {
    let fraction: Float
    let pace: Float
    let tone: Color

    @Environment(\.riyal) private var colors
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        ProgressView(value: Double(min(max(fraction, 0), 1)))
            .tint(tone)
            .overlay(alignment: .leading) {
                if pace > 0.02 && pace < 0.98 {
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(colors.onSurface)
                            .frame(width: 2, height: 14)
                            .offset(x: geo.size.width * CGFloat(pace) - 1)
                            .frame(maxHeight: .infinity)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityValue(Text(verbatim: Words.string("budget_spent_pct", Int((fraction * 100).rounded()))))
    }
}

/// The caps of one plan, set together and saved together (Android's `BudgetEditor`). The
/// category chips are the list of what is capped (tap one to cap it, again to drop it), and
/// each capped category gets its amount, with what went on it the period before as a guide.
private struct BudgetEditor: View {
    let plan: BudgetPlan
    let currency: String
    /// The period before this one, whose spending guides each cap.
    let before: TimeSlice

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    /// Each capped category with what is typed for it, biggest caps first, new ones last.
    @State private var caps: [(id: String, text: String)]
    @State private var deleting = false
    /// Frozen for this sheet, so the chips don't move between two taps.
    @State private var use: [String: Int]?

    init(plan: BudgetPlan, currency: String, before: TimeSlice) {
        self.plan = plan
        self.currency = currency
        self.before = before
        _caps = State(initialValue: plan.lines.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { (id: $0.key, text: plainAmount($0.value, currency)) })
    }

    var body: some View {
        let categories = Stats.rankCategories(Categories.forType(.EXPENSE), use ?? model.categoryUse)
        let amounts = caps.map { cap in Numerals.decimal(cap.text).flatMap { $0 > 0 ? $0 : nil } }
        let complete = !caps.isEmpty && amounts.allSatisfy { $0 != nil }
        let total = amounts.reduce(Int64(0)) { $0 + ($1.map { Money.toMinor($0, currency) } ?? 0) }
        let txns = model.countedTxns
        NavigationStack {
            Form {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHGrid(rows: Array(repeating: GridItem(.fixed(40), spacing: 8), count: 3), spacing: 8) {
                            ForEach(categories, id: \.id) { c in
                                let capped = caps.contains { $0.id == c.id }
                                Chip(selected: capped) {
                                    if capped { caps.removeAll { $0.id == c.id } } else { caps.append((id: c.id, text: "")) }
                                } label: {
                                    HStack(spacing: 6) {
                                        CategoryIcon(categoryId: c.id, size: 18)
                                        Text(verbatim: c.name)
                                    }
                                }
                                .fixedSize()
                                .accessibilityIdentifier("cap-" + c.id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text("budget_editor_hint")
                }

                if !caps.isEmpty {
                    Section {
                        ForEach(caps.indices, id: \.self) { i in
                            capRow(i, spentBefore: Stats.categoryTotalIn(txns, caps[i].id, before.start,
                                                                         before.endExclusive, currency))
                        }
                        LabeledContent {
                            MoneyText(minor: total, currency: currency, sign: .NONE, role: .row)
                        } label: {
                            Text("budget_total").riyalFont(.headline, weight: 500)
                        }
                    }
                }

                if !plan.id.kIsBlank {
                    Section {
                        Button(role: .destructive) { deleting = true } label: {
                            Label { Text("action_delete") } icon: { Image(systemName: "trash") }
                        }
                    }
                }
            }
            .navigationTitle(Text(verbatim: Words.string("budget_editor_title", plan.label)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        var saved = plan
                        saved.lines = Dictionary(zip(caps, amounts).map { ($0.id, Money.toMinor($1!, currency)) },
                                                 uniquingKeysWith: { a, _ in a })
                        model.saveBudget(saved)
                        dismiss()
                    } label: { Text("action_save") }
                        .disabled(!complete)
                }
            }
            .alert(Text("budget_delete_title"), isPresented: $deleting) {
                Button(role: .destructive) {
                    model.deleteBudget(plan.id)
                    dismiss()
                } label: { Text("action_delete") }
                Button(role: .cancel) {} label: { Text("action_cancel") }
            } message: {
                Text(verbatim: Words.string("budget_delete_body", plan.label))
            }
            .onAppear { if use == nil { use = model.categoryUse } }
        }
    }

    private func capRow(_ i: Int, spentBefore: Int64) -> some View {
        let id = caps[i].id
        return HStack(spacing: 10) {
            CategoryBadge(categoryId: id, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Categories.byId(id).name)
                    .riyalFont(.caption1)
                    .foregroundStyle(colors.onSurfaceVariant)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    let cap = Binding(get: { caps.indices.contains(i) ? caps[i].text : "" },
                                      set: { if caps.indices.contains(i) { caps[i].text = $0 } })
                    AmountField(text: cap, placeholder: Words.string("label_amount"), identifier: "cap-amount")
                        .separatorFromHere()
                    CurrencySign(code: currency, style: .body)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                if spentBefore > 0 {
                    MoneyAwareText(text: Words.string("budget_spent_before", Money.format(spentBefore, currency), before.title),
                                   style: .caption1)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            Button { caps.removeAll { $0.id == id } } label: {
                Label { Text("action_remove") } icon: { Image(systemName: "xmark.circle.fill") }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.borderless)
        }
    }
}

// MARK: - Goals

/// Goals, on Home under the budget (Android's `GoalsCard`): an amount to save towards, how
/// much of it is put by, and how long the rest takes at the rate money has been saved lately
/// (in days when it is close, else in months and, where salaries are in the records, in pay
/// days). A plan for all of the money, so the app's filter does not narrow it. Switched on
/// in Settings; not drawn while goals are off.
struct GoalsSection: View {
    let currency: String

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var editing: Goal?

    /// Under two months away, the wait is told in days.
    private static let daysShown = 60

    var body: some View {
        let goals = model.goals
        let txns = model.countedTxns
        let estimates = Dictionary(goals.map { ($0.id, Goals.estimate($0, txns)) }, uniquingKeysWith: { a, _ in a })
        Section {
            if goals.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "flag")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(colors.onSecondaryContainer)
                        .frame(width: 40, height: 40)
                        .background(colors.secondaryContainer, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("goals_none_title").riyalFont(.subheadline, weight: 500)
                        Text("goals_none_body").riyalFont(.footnote).foregroundStyle(colors.onSurfaceVariant)
                    }
                }
                Button { editing = fresh } label: {
                    Label { Text("goals_add") } icon: { Image(systemName: "plus") }
                }
                .accessibilityIdentifier("goal-add")
            } else {
                ForEach(goals, id: \.id) { goal in
                    if let estimate = estimates[goal.id] {
                        Button { editing = goal } label: { row(goal, estimate) }
                            .foregroundStyle(colors.onSurface)
                            .accessibilityIdentifier("goal-row")
                    }
                }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("goals_title").foregroundStyle(colors.onSurface)
                Spacer()
                if !goals.isEmpty {
                    Button { editing = fresh } label: { Text("goals_add") }
                        .font(.body)
                        .textCase(nil)
                        .accessibilityIdentifier("goal-add")
                }
            }
        } footer: {
            // What every estimate above goes by, so a date is never a figure from nowhere.
            if let pace = goals.first(where: { $0.currency == currency }).flatMap({ estimates[$0.id]?.monthlyMinor }),
               pace > 0 {
                MoneyAwareText(text: Words.string("goal_pace", Money.format(pace, currency)), style: .caption1)
            }
        }
        .headerProminence(.increased)
        .sheet(item: $editing) { goal in
            GoalEditor(goal: goal, savedMinor: estimates[goal.id]?.savedMinor ?? 0)
        }
    }

    private var fresh: Goal { Goal(id: "", name: "", targetMinor: 0, currency: currency) }

    /// One goal: its name and how much of it is there, the bar, and when the rest will be.
    private func row(_ goal: Goal, _ estimate: Goals.Estimate) -> some View {
        let tone = estimate.reached ? colors.success : colors.primary
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: goal.name).riyalFont(.body).lineLimit(1)
                Spacer(minLength: 8)
                // Floored, so a goal one baisa short never reads 100%.
                Text(verbatim: Words.string("an_percent", Int(estimate.fraction * 100)))
                    .riyalFont(.subheadline, weight: 500)
                    .foregroundStyle(tone)
            }
            StillWaveBar(fraction: Double(estimate.fraction), color: tone)
            MoneyAwareText(text: Words.string("goal_progress", Money.format(estimate.savedMinor, goal.currency),
                                              Money.format(goal.targetMinor, goal.currency)),
                           style: .caption1, weight: 500)
                .foregroundStyle(colors.onSurfaceVariant)
            when(estimate, tone)
        }
        .padding(.vertical, 4)
    }

    /// When the rest will be saved, at the rate of the last full months.
    @ViewBuilder
    private func when(_ estimate: Goals.Estimate, _ tone: Color) -> some View {
        if estimate.reached {
            Label { Text("goal_reached") } icon: { Image(systemName: "checkmark.circle") }
                .riyalFont(.caption1, weight: 500)
                .foregroundStyle(tone)
        } else {
            Text(verbatim: eta(estimate))
                .riyalFont(.caption1, weight: 500)
                .foregroundStyle(colors.onSurfaceVariant)
        }
    }

    private func eta(_ estimate: Goals.Estimate) -> String {
        guard let monthly = estimate.monthlyMinor else { return Words.string("goal_no_pace") }
        guard monthly > 0 else { return Words.string("goal_not_closer") }
        guard let days = estimate.daysLeft, let months = estimate.monthsLeft else { return Words.string("goal_too_far") }
        if days < Self.daysShown { return Words.string("goal_eta_days", Words.counted("count_days", days)) }
        let at = Dates.pattern("MMMM yyyy").string(from: Date().addingTimeInterval(Double(days) * 86_400))
        let wait = Words.counted("count_months", months)
        if let pays = estimate.salariesLeft {
            return Words.string("goal_eta_salaries", wait, Words.counted("count_salaries", pays), at)
        }
        return Words.string("goal_eta_months", wait, at)
    }
}

extension Goal: @retroactive Identifiable {}

/// A goal's name, its amount and what is saved towards it now (Android's `GoalEditor`).
/// Saying a different amount saved starts the count again from now; leaving it as it was
/// keeps the goal counting from where it began.
private struct GoalEditor: View {
    let goal: Goal
    let savedMinor: Int64

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var target: String
    @State private var saved: String
    @State private var deleting = false
    private let savedBefore: String

    init(goal: Goal, savedMinor: Int64) {
        self.goal = goal
        self.savedMinor = savedMinor
        let isNew = goal.id.kIsBlank
        _name = State(initialValue: goal.name)
        _target = State(initialValue: isNew ? "" : plainAmount(goal.targetMinor, goal.currency))
        let before = isNew ? "" : plainAmount(savedMinor, goal.currency)
        savedBefore = before
        _saved = State(initialValue: before)
    }

    private var isNew: Bool { goal.id.kIsBlank }

    var body: some View {
        let currency = goal.currency
        let targetAmount = Numerals.decimal(target).flatMap { $0 > 0 ? $0 : nil }
        let savedAmount: Decimal? = saved.kIsBlank ? 0 : Numerals.decimal(saved).flatMap { $0 >= 0 ? $0 : nil }
        NavigationStack {
            Form {
                Section {
                    TextField(text: $name) { Text("goal_name") }
                        .textInputAutocapitalization(.sentences)
                        .accessibilityIdentifier("goal-name")
                } header: {
                    Text("goal_name")
                }
                Section {
                    amountField($target, "goal_target", currency)
                } header: {
                    Text("goal_target")
                }
                Section {
                    amountField($saved, "goal_saved", currency)
                } header: {
                    Text("goal_saved")
                } footer: {
                    Text("goal_saved_hint")
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) { deleting = true } label: {
                            Label { Text("action_delete") } icon: { Image(systemName: "trash") }
                        }
                    }
                }
            }
            .navigationTitle(Text(LocalizedStringKey(isNew ? "goal_new" : "goal_edit")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard let targetAmount, let savedAmount else { return }
                        var kept = goal
                        kept.name = name.kTrim
                        kept.targetMinor = Money.toMinor(targetAmount, currency)
                        if isNew || saved != savedBefore {
                            kept.startMinor = Money.toMinor(savedAmount, currency)
                            kept.sinceMillis = Prefs.nowMillis()
                        }
                        model.saveGoal(kept)
                        dismiss()
                    } label: { Text("action_save") }
                        .disabled(name.kIsBlank || targetAmount == nil || savedAmount == nil)
                }
            }
            .alert(Text("goal_delete_title"), isPresented: $deleting) {
                Button(role: .destructive) {
                    model.deleteGoal(goal.id)
                    dismiss()
                } label: { Text("action_delete") }
                Button(role: .cancel) {} label: { Text("action_cancel") }
            } message: {
                Text(verbatim: Words.string("goal_delete_body", goal.name))
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func amountField(_ text: Binding<String>, _ label: String, _ currency: String) -> some View {
        HStack(spacing: 6) {
            AmountField(text: text, placeholder: Words.string(label), identifier: label)
                .separatorFromHere()
            CurrencySign(code: currency, style: .body)
                .foregroundStyle(colors.onSurfaceVariant)
        }
    }
}
