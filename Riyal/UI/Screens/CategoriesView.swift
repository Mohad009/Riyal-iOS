import RiyalEngine
import SwiftUI

/// Every category, split into what is spent and what is earned, each with what it came to
/// over the chosen period (Android's `CategoriesScreen`). Tapping one opens its records.
/// This is also where custom categories are made and edited.
struct CategoriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var slice = TimeSlice.thisMonth()
    @State private var editing: RiyalEngine.Category?
    @State private var showEmpty = false

    var body: some View {
        let txns = model.countedTxns
        // Read so a new, renamed or deleted category rebuilds the list from the registry.
        let _ = model.categories
        let currency = Stats.primaryCurrency(txns, model.defaultCurrency)
        let expenses = Stats.breakdownIn(txns, slice.start, slice.endExclusive, currency, type: .EXPENSE)
        let incomes = Stats.breakdownIn(txns, slice.start, slice.endExclusive, currency, type: .INCOME)
        // An expression, not a loop: `body` is a view builder, which takes no statements.
        let counts = Dictionary(txns.lazy.filter { slice.contains($0.atMillis) }.map { ($0.categoryId, 1) },
                                uniquingKeysWith: +)
        let all = Categories.forType(.EXPENSE) + Categories.forType(.INCOME)
        let empty = all.filter { (counts[$0.id] ?? 0) == 0 }
        let moved = Stats.transferTotalIn(txns, slice.start, slice.endExclusive, currency)

        let spending = used(Categories.forType(.EXPENSE), counts)
        let earning = used(Categories.forType(.INCOME), counts)

        List {
            Section {
                PeriodBar(slice: $slice, txns: txns)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // A heading only over something: a month with nothing in it showed two of them,
            // bare (M21).
            if !spending.isEmpty {
                Section {
                    ForEach(spending, id: \.id) { cat in
                        let row = expenses.first { $0.categoryId == cat.id }
                        categoryRow(cat, row, count: counts[cat.id] ?? 0, currency)
                    }
                } header: {
                    Text("cats_spending")
                }
            }

            if !earning.isEmpty || moved > 0 {
                Section {
                    ForEach(earning, id: \.id) { cat in
                        let row = incomes.first { $0.categoryId == cat.id }
                        categoryRow(cat, row, count: counts[cat.id] ?? 0, currency)
                    }
                } header: {
                    if !earning.isEmpty { Text("cats_income") }
                } footer: {
                    if moved > 0 {
                        MoneyAwareText(text: Words.string("cats_transfers_note", "\u{2066}" + Money.format(moved, currency) + "\u{2069}"),
                                       style: .caption1)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                }
            }

            // The categories with nothing in them are still worth having (they are what a
            // record is filed into next), but this page is for reading a period, so they
            // wait folded under one row.
            if !empty.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showEmpty) {
                        ForEach(empty, id: \.id) { cat in
                            categoryRow(cat, nil, count: 0, currency)
                        }
                    } label: {
                        Text(verbatim: Words.string("cats_empty_header", empty.count)).riyalFont(.subheadline, weight: 500)
                    }
                    .accessibilityIdentifier("cats-empty")
                }
            }

            Section {
                Button {
                    editing = RiyalEngine.Category("", "", color: Categories.PALETTE.randomElement() ?? 0, custom: true)
                } label: {
                    RowAction(symbol: "plus", title: Text("cats_add"))
                }
                .accessibilityIdentifier("cats-add")
            }

            // What the app has been taught lives in Settings › Lists, with the senders and
            // what is ignored; this page keeps a way there.
            Section {
                NavigationLink(value: Page.lists) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("cats_learned_title").riyalFont(.body)
                            Text("cats_learned_in_lists").riyalFont(.footnote).foregroundStyle(colors.onSurfaceVariant)
                        }
                    } icon: {
                        Image(systemName: "line.3.horizontal.decrease.circle").foregroundStyle(colors.primary)
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(Text("cats_title"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HelpButton(title: "cats_title", text: "help_categories")
            }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        .sheet(item: $editing) { cat in
            CategoryEditor(category: cat)
        }
    }

    private func categoryRow(_ cat: RiyalEngine.Category, _ row: Stats.Slice?, count: Int, _ currency: String) -> some View {
        let amount = row?.amountMinor ?? 0
        let fraction = Double(row?.fraction ?? 0)
        // At the largest text the amount goes under the name and the badge's room to both:
        // the name was cut to three dots.
        let large = typeSize.isAccessibilitySize
        let heading = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        return NavigationLink(value: Page.category(cat.id, slice, nil)) {
            HStack(spacing: RowBadge.gap) {
                if !large { RowBadge(categoryId: cat.id) }
                VStack(alignment: .leading, spacing: 4) {
                    heading {
                        Text(verbatim: cat.name)
                            .riyalFont(.body)
                            .lineLimit(large ? 3 : 1)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        MoneyText(minor: amount, currency: currency, sign: .NONE, role: .row)
                            .layoutPriority(1)
                            .foregroundStyle(amount == 0 ? colors.onSurfaceVariant
                                             : cat.income ? colors.success : colors.onSurface)
                    }
                    Text(verbatim: count == 0 ? Words.string("cats_nothing_in_period")
                         : Words.string(cat.income ? "cats_share_of_income" : "cats_share_of_spending",
                                        Words.counted("count_records", count), Int((fraction * 100).rounded())))
                        .riyalFont(.caption1)
                        .foregroundStyle(colors.onSurfaceVariant)
                    if amount > 0 {
                        ProgressView(value: min(max(fraction, 0), 1))
                            .tint(colors.category(cat.id))
                    }
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if cat.custom {
                Button { editing = cat } label: { Label { Text("action_edit") } icon: { Image(systemName: "pencil") } }
                    .tint(colors.primary)
            }
        }
        .contextMenu {
            if cat.custom {
                Button { editing = cat } label: { Label { Text("action_edit") } icon: { Image(systemName: "pencil") } }
            }
        }
    }

    /// The categories worth a row, most used first; the empty ones wait folded. Ordering by
    /// what is in them is the point: the one carrying the period should not be the ninth row.
    private func used(_ cats: [RiyalEngine.Category], _ counts: [String: Int]) -> [RiyalEngine.Category] {
        cats.filter { (counts[$0.id] ?? 0) > 0 }.sorted { (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0) }
    }
}

extension RiyalEngine.Category: @retroactive Identifiable {}

/// Make or change a custom category: its name, which side of the ledger (only when new,
/// since the pickers that offer it depend on it), its icon and its colour, with the
/// category as it will look at the top (Android's `CategoryEditorDialog`).
struct CategoryEditor: View {
    let category: RiyalEngine.Category

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var income: Bool
    @State private var color: Int32
    @State private var icon: String
    @State private var deleting = false

    init(category: RiyalEngine.Category) {
        self.category = category
        _name = State(initialValue: category.name)
        _income = State(initialValue: category.income)
        _color = State(initialValue: category.color != 0 ? category.color : Categories.PALETTE[0])
        _icon = State(initialValue: category.icon.kIsBlank ? CategoryIcons.KEYS[0] : category.icon)
    }

    private var isNew: Bool { category.id.kIsBlank }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        let (circle, ink) = Contrast.badgeColours(color, colors.card)
                        CategoryGlyph(iconKey: icon, color: Color(argb: ink))
                            .frame(width: 28, height: 28)
                            .frame(width: 56, height: 56)
                            .background(Color(argb: circle), in: .circle)
                        TextField(text: $name) { Text("label_name") }
                            .riyalFont(.body)
                            .accessibilityIdentifier("cats-name")
                    }
                }
                if isNew {
                    Section {
                        KindPicker(kinds: [.EXPENSE, .INCOME],
                                   kind: Binding(get: { income ? .INCOME : .EXPENSE }, set: { income = $0 == .INCOME }))
                    }
                }
                Section {
                    // Three rows that scroll sideways, as on Android.
                    ScrollViewReader { reader in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHGrid(rows: Array(repeating: GridItem(.fixed(40), spacing: 8), count: 3), spacing: 8) {
                                ForEach(CategoryIcons.KEYS, id: \.self) { key in
                                    pick(checked: key == icon, fill: colors.legible(argb: color)) { icon = key } content: {
                                        CategoryGlyph(iconKey: key, color: key == icon ? inkOn(color) : colors.onSurfaceVariant)
                                            .frame(width: 22, height: 22)
                                    }
                                    .id(key)
                                    .accessibilityLabel(Text(verbatim: key))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onAppear { reader.scrollTo(icon, anchor: .center) }
                    }
                } header: {
                    Text("label_icon")
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 8)], spacing: 8) {
                        ForEach(Categories.PALETTE, id: \.self) { swatch in
                            pick(checked: swatch == color, fill: colors.legible(argb: swatch),
                                 rest: colors.legible(argb: swatch)) { color = swatch } content: {
                                if swatch == color {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(inkOn(swatch))
                                        .accessibilityLabel(Text("cats_selected"))
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("label_colour")
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) { deleting = true } label: {
                            Label { Text("action_delete") } icon: { Image(systemName: "trash") }
                        }
                    }
                }
            }
            .navigationTitle(Text(LocalizedStringKey(isNew ? "cats_new_title" : "cats_edit_title")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if isNew {
                            model.addCategory(name, income: income, color: color, icon: icon)
                        } else {
                            model.updateCategory(category.id, name: name, color: color, icon: icon)
                        }
                        dismiss()
                    } label: { Text("action_save") }
                        .disabled(name.kIsBlank)
                }
            }
            .alert(Text(verbatim: Words.string("delete_title", category.name)), isPresented: $deleting) {
                Button(role: .destructive) {
                    model.deleteCategory(category.id)
                    dismiss()
                } label: { Text("action_delete") }
                Button(role: .cancel) {} label: { Text("action_cancel") }
            } message: {
                Text(verbatim: Words.string("cats_delete_body",
                                            Categories.byId(category.income ? Categories.DEFAULT_INCOME
                                                            : Categories.DEFAULT_EXPENSE).name))
            }
        }
    }

    /// Ink that reads on a swatch as this theme draws it.
    private func inkOn(_ argb: Int32) -> Color {
        colors.inkFor(argb: Contrast.legibleOn(argb, colors.card, Contrast.GRAPHIC_CONTRAST))
    }

    /// One choice of icon or colour: `rest` until picked, then `fill`, in a rounder square.
    private func pick<Content: View>(checked: Bool, fill: Color, rest: Color? = nil, action: @escaping () -> Void,
                                     @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: 40, height: 40)
                .background(checked ? fill : (rest ?? colors.surfaceContainerHighest),
                            in: .rect(cornerRadius: checked ? 12 : 20))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}
