import RiyalEngine
import SwiftUI

extension Subscription: @retroactive Identifiable {}

/// Settings › Subscriptions (M13, iOS only): the charges the user follows, what renews
/// soonest first, each with a reminder before it renews; then the steady charges found in
/// the records, to say yes or "not a subscription" to; and a way to add one by hand
/// (detection needs three charges, so new and yearly ones may not be found yet).
struct SubscriptionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The icons grow with the words beside them.
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 18
    @State private var editing: Subscription?

    var body: some View {
        let upcoming = Subscriptions.upcoming(model.subscriptions, model.countedTxns)
        let found = model.foundSubscriptions
        List {
            if upcoming.contains(where: { $0.subscription.remindDays > 0 }) {
                // Nothing to show once notifications are allowed.
                Section { NoticePermissionRow(showsAllowed: false) }
            }
            if upcoming.isEmpty && found.isEmpty {
                ContentUnavailableView {
                    Label { Text("subs_empty_title", tableName: "IOS") } icon: { Image(systemName: "repeat") }
                } description: {
                    Text("subs_empty_body", tableName: "IOS")
                }
                .listRowBackground(Color.clear)
                // As on the empty Accounts page.
                Section {
                    Button { editing = fresh } label: {
                        Label { Text("subs_add", tableName: "IOS") } icon: { Image(systemName: "plus") }
                    }
                }
            }
            if !upcoming.isEmpty {
                Section {
                    ForEach(upcoming, id: \.subscription.id) { u in
                        Button { editing = u.subscription } label: { row(u) }
                            .foregroundStyle(colors.onSurface)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { model.deleteSubscription(u.subscription.id) } label: {
                                    Label { Text("action_delete") } icon: { Image(systemName: "trash") }
                                }
                            }
                        .accessibilityIdentifier("subs-row")
                    }
                } header: {
                    Text("subs_coming_up", tableName: "IOS")
                } footer: {
                    Text("subs_footer", tableName: "IOS")
                }
            }
            if !found.isEmpty {
                Section {
                    ForEach(found, id: \.self) { f in foundRow(f) }
                } header: {
                    Text("subs_found", tableName: "IOS")
                } footer: {
                    Text("subs_found_footer", tableName: "IOS")
                }
            }
        }
        .navigationTitle(Text("subs_title", tableName: "IOS"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = fresh } label: {
                    Label { Text("subs_add", tableName: "IOS") } icon: { Image(systemName: "plus") }
                }
                .accessibilityIdentifier("subs-add")
            }
        }
        .sheet(item: $editing) { sub in
            // The next renewal as the list shows it, not the day saved, which may be long gone.
            SubscriptionEditor(subscription: sub,
                               next: sub.id.kIsBlank ? LocalDate.of(sub.renewsMillis)
                                   : Subscriptions.nextRenewal(sub, model.countedTxns))
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.refreshNoticeStatus() }
        }
    }

    /// A new one: a month from today, in the default currency.
    private var fresh: Subscription {
        let next = Subscription.Every.MONTH.after(LocalDate.now(), 1)
        return Subscription(id: "", name: "", amountMinor: 0, currency: model.defaultCurrency, every: .MONTH,
                            renewsMillis: next.atStartOfDay())
    }

    /// One followed: its name, when it renews (or a trial's last day) and its amount.
    private func row(_ u: Subscriptions.Upcoming) -> some View {
        let sub = u.subscription
        let line: String = if let trial = u.trialEnd {
            Words.string("subs_row_trial", SubscriptionWords.date(trial), SubscriptionWords.whenIn(u.daysLeft))
        } else {
            Words.string("subs_row_renews", SubscriptionWords.date(u.next), SubscriptionWords.whenIn(u.daysLeft))
        }
        return charge(sub.categoryId, sub.name, sub.amountMinor, sub.currency) {
            Text(verbatim: line)
                .riyalFont(.caption1)
                .foregroundStyle(u.daysLeft <= max(sub.remindDays, 1) ? colors.tertiary : colors.onSurfaceVariant)
            HStack(spacing: 4) {
                Text(verbatim: SubscriptionWords.every(sub.every))
                if sub.remindDays == 0 {
                    Image(systemName: "bell.slash").accessibilityLabel(Text("subs_remind_off", tableName: "IOS"))
                }
            }
            .riyalFont(.footnote)
            .foregroundStyle(colors.onSurfaceVariant)
        }
        .padding(.vertical, 2)
    }

    /// A charge's icon, name and what is said of it, its amount at the end; at the largest
    /// text sizes the amount goes under them, which it had left one letter's width (M21).
    private func charge(_ categoryId: String?, _ name: String, _ minor: Int64, _ currency: String,
                        @ViewBuilder about: () -> some View) -> some View {
        let large = typeSize.isAccessibilitySize
        let amount = MoneyText(minor: minor, currency: currency, sign: .NONE, role: .row)
        return HStack(alignment: large ? .top : .center, spacing: 12) {
            icon(categoryId)
            VStack(alignment: .leading, spacing: 2) {
                // A long word at the largest text is wider than the smallest iPhone's row.
                Text(verbatim: name).riyalFont(.body).lineLimit(large ? 2 : 1)
                    .minimumScaleFactor(large ? 0.8 : 1)
                about()
                if large { amount.padding(.top, 4) }
            }
            Spacer(minLength: 0)
            if !large { amount.layoutPriority(1) }
        }
        .accessibilityElement(children: .combine)
    }

    /// One found in the records, with yes and no under it.
    private func foundRow(_ f: Subscriptions.Found) -> some View {
        let r = f.recurring
        return VStack(alignment: .leading, spacing: 8) {
            charge(r.categoryId, r.merchant, r.typicalMinor, f.currency) {
                Text(verbatim: Words.string("an_recurring_line", Words.cadence(r.intervalDays), r.occurrences,
                                            SubscriptionWords.date(LocalDate.of(r.nextAtMillis))))
                    .riyalFont(.caption1)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            .accessibilityIdentifier("subs-found")
            let answers = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            answers {
                Button { model.confirmFound(f) } label: {
                    Label { Text("subs_yes", tableName: "IOS") } icon: { Image(systemName: "checkmark") }
                }
                .labelStyle(.inline)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("subs-yes")
                Button { model.turnDownFound(f) } label: {
                    Text("subs_no", tableName: "IOS")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("subs-no")
            }
            .riyalFont(.subheadline)
            .tint(colors.primary)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func icon(_ categoryId: String?) -> some View {
        if let categoryId {
            CategoryIcon(categoryId: categoryId, size: iconSize)
        } else {
            Image(systemName: "repeat")
                .font(.system(size: iconSize * 0.8, weight: .medium))
                .foregroundStyle(colors.onSecondaryContainer)
                .frame(width: iconSize * 1.75, height: iconSize * 1.75)
                .background(colors.secondaryContainer, in: .circle)
        }
    }
}

/// A subscription's name, amount, step, next renewal, a free trial's last day and the
/// reminder: new or changed.
private struct SubscriptionEditor: View {
    let subscription: Subscription

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var amount: String
    @State private var currency: String
    @State private var every: Subscription.Every
    @State private var renews: Date
    @State private var trial: Bool
    @State private var trialEnds: Date
    @State private var remindDays: Int
    @State private var deleting = false

    init(subscription: Subscription, next: LocalDate) {
        self.subscription = subscription
        let isNew = subscription.id.kIsBlank
        _name = State(initialValue: subscription.name)
        _amount = State(initialValue: isNew ? ""
            : "\(Money.toMajor(subscription.amountMinor, subscription.currency))")
        _currency = State(initialValue: subscription.currency)
        _every = State(initialValue: subscription.every)
        _renews = State(initialValue: Self.date(next))
        _trial = State(initialValue: subscription.trialEndsMillis != nil)
        _trialEnds = State(initialValue: subscription.trialEndsMillis.map { Self.date(LocalDate.of($0)) }
            ?? Self.date(next))
        _remindDays = State(initialValue: subscription.remindDays)
    }

    private var isNew: Bool { subscription.id.kIsBlank }

    /// Noon of the day, so a picker in any time zone shows that day.
    private static func date(_ d: LocalDate) -> Date {
        Date(timeIntervalSince1970: Double(d.atStartOfDay() + 12 * 3_600_000) / 1000)
    }

    private static func day(_ date: Date) -> LocalDate {
        LocalDate.of(Int64((date.timeIntervalSince1970 * 1000).rounded()))
    }

    var body: some View {
        let parsed = Numerals.decimal(amount).flatMap { $0 > 0 ? $0 : nil }
        NavigationStack {
            Form {
                Section {
                    TextField(text: $name) { Text("subs_name", tableName: "IOS") }
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("subs-name")
                }
                Section {
                    HStack(spacing: 6) {
                        AmountField(text: $amount, placeholder: AmountField.zero(currency), label: Words.string("label_amount"),
                                    identifier: "subs-amount")
                            .separatorFromHere()
                        CurrencySign(code: currency, style: .body)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    CurrencyField(code: currency) { currency = $0 }
                } header: {
                    Text("label_amount")
                }
                Section {
                    Picker(selection: $every) {
                        ForEach(Subscription.Every.allCases, id: \.self) { e in
                            Text(verbatim: SubscriptionWords.every(e)).tag(e)
                        }
                    } label: {
                        Text("subs_every", tableName: "IOS")
                    }
                    DatePicker(selection: $renews, displayedComponents: .date) {
                        Text("subs_next", tableName: "IOS")
                    }
                    .latinDigits()
                }
                Section {
                    Toggle(isOn: $trial) { Text("subs_trial", tableName: "IOS") }
                    if trial {
                        DatePicker(selection: $trialEnds, displayedComponents: .date) {
                            Text("subs_trial_until", tableName: "IOS")
                        }
                        .latinDigits()
                    }
                } footer: {
                    Text("subs_trial_footer", tableName: "IOS")
                }
                Section {
                    Picker(selection: $remindDays) {
                        ForEach(Subscriptions.REMIND_CHOICES, id: \.self) { d in
                            Text(verbatim: d == 0 ? Words.string("subs_remind_off")
                                 : Words.string("subs_remind_before", Words.counted("count_days", d)))
                                .tag(d)
                        }
                    } label: {
                        Text("subs_remind", tableName: "IOS")
                    }
                } footer: {
                    Text("subs_remind_footer", tableName: "IOS")
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) { deleting = true } label: {
                            Label { Text("action_delete") } icon: { Image(systemName: "trash") }
                        }
                    }
                }
            }
            .navigationTitle(Text(LocalizedStringKey(isNew ? "subs_new" : "subs_edit"), tableName: "IOS"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard let parsed else { return }
                        var kept = subscription
                        kept.name = name.kTrim
                        kept.amountMinor = Money.toMinor(parsed, currency)
                        kept.currency = currency
                        kept.every = every
                        kept.renewsMillis = Self.day(renews).atStartOfDay()
                        kept.trialEndsMillis = trial ? Self.day(trialEnds).atStartOfDay() : nil
                        kept.remindDays = remindDays
                        model.saveSubscription(kept)
                        dismiss()
                    } label: { Text("action_save") }
                        .disabled(name.kIsBlank || parsed == nil)
                }
            }
            .alert(Text("subs_delete_title", tableName: "IOS"), isPresented: $deleting) {
                Button(role: .destructive) {
                    model.deleteSubscription(subscription.id)
                    dismiss()
                } label: { Text("action_delete") }
                Button(role: .cancel) {} label: { Text("action_cancel") }
            } message: {
                Text(verbatim: Words.string("subs_delete_body", subscription.name))
            }
        }
    }
}
