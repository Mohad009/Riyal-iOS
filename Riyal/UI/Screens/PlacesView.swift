import RiyalEngine
import SwiftUI

/// Analysis's second tab (Android's `PlacesTab`): a period's spending by where it went,
/// biggest first, and a search over the names. It lives under Analysis because a shop's
/// total only means something over a period and an account, and Analysis has both.
/// Records that name no place are added up under the list, so what it shows never quietly
/// falls short of the period's spending.
///
/// A chain the bank names by branch is several rows for one place. Select (in the bar, or
/// a row's long press) starts choosing, a tap adds or drops a row, and Merge makes the
/// chosen rows one place under a name.
struct PlacesList<Header: View>: View {
    /// The records under the app's filter.
    let txns: [Txn]
    let currency: String
    let accountId: String?
    /// What sits above the list's first row (Analysis's Overview and Places), as its own
    /// section.
    let header: Header

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var query = ""
    @State private var choosing = false
    /// In the order chosen; read as a set.
    @State private var chosen: [String] = []
    @State private var naming = false

    var body: some View {
        @Bindable var model = model
        let slice = model.slice
        let spending = Stats.placesIn(txns, slice.start, slice.endExclusive, currency,
                                      accountId: accountId, groups: model.placeGroups)
        let q = query.kTrim
        let shown = q.isEmpty ? spending.places : spending.places.filter { $0.matches(q) }

        List {
            header
            Section {
                PeriodBar(slice: $model.slice, txns: txns)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if !shown.isEmpty {
                Section {
                    ForEach(shown, id: \.key) { place in
                        row(place, slice: slice)
                    }
                } header: {
                    line(Words.counted("count_places", shown.count),
                         shown.reduce(Int64(0)) { $0 + $1.amountMinor })
                }
            } else if !q.isEmpty {
                ContentUnavailableView {
                    Label { Text(verbatim: Words.string("places_no_match", q)) } icon: {
                        Image(systemName: "magnifyingglass")
                    }
                }
                .listRowBackground(Color.clear)
            } else if spending.unnamedCount == 0 {
                ContentUnavailableView {
                    Label { Text(verbatim: Words.string("places_empty_title", slice.title)) } icon: {
                        Image(systemName: "storefront")
                    }
                } description: {
                    Text("cat_detail_empty_subtitle")
                }
                .listRowBackground(Color.clear)
            }
            // It is no one place, so a search has nothing to say about it.
            if q.isEmpty && spending.unnamedCount > 0 {
                Section {
                    line(Words.counted("places_unnamed", spending.unnamedCount), spending.unnamedMinor)
                }
                .listRowBackground(Color.clear)
            }
        }
        .listSectionSpacing(.compact)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                    prompt: Text("places_search"))
        .toolbar {
            if !spending.places.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        choosing.toggle()
                        chosen = []
                    } label: {
                        Text(choosing ? "action_cancel" : "places_select")
                    }
                    .barInk()
                    .accessibilityIdentifier("places-select")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if choosing {
                choosingBar(canChooseMore: shown.contains { !chosen.contains($0.key) }, shown: shown)
            }
        }
        // A row that left the list (a new period, a merge) is no longer chosen.
        .onChange(of: spending.places.map(\.key)) { _, keys in
            chosen = chosen.filter(keys.contains)
        }
        .sheet(isPresented: $naming) {
            let names = spending.places.filter { chosen.contains($0.key) }.map { Bits.unmasked($0.name) }
            PlaceNameSheet(title: "places_merge_title", confirm: "places_merge",
                           message: Words.string("places_merge_body"),
                           initial: Stats.suggestedName(names), suggestions: names) { name in
                model.mergePlaces(Set(chosen), name)
                chosen = []
                choosing = false
            }
        }
    }

    @ViewBuilder
    private func row(_ place: Stats.Place, slice: TimeSlice) -> some View {
        if choosing {
            let on = chosen.contains(place.key)
            Button {
                toggle(place.key)
            } label: {
                PlaceRowLabel(place: place, currency: currency, chosen: on)
            }
            .foregroundStyle(colors.onSurface)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("place")
        } else {
            NavigationLink(value: Page.place(place.key, place.name, place.categoryId, slice, accountId)) {
                PlaceRowLabel(place: place, currency: currency, chosen: nil)
            }
            .contextMenu {
                Button {
                    choosing = true
                    if !chosen.contains(place.key) { chosen.append(place.key) }
                } label: {
                    Label { Text("places_select") } icon: { Image(systemName: "checkmark.circle") }
                }
            }
            .accessibilityIdentifier("place")
        }
    }

    private func toggle(_ key: String) {
        if let i = chosen.firstIndex(of: key) { chosen.remove(at: i) } else { chosen.append(key) }
    }

    /// How many rows are chosen, a way to take every row the search left, and Merge, which
    /// wants two at least.
    private func choosingBar(canChooseMore: Bool, shown: [Stats.Place]) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: Words.counted("places_selected", chosen.count))
                .riyalFont(.headline)
                .lineLimit(1)
            Spacer(minLength: 0)
            if canChooseMore {
                Button {
                    for p in shown where !chosen.contains(p.key) { chosen.append(p.key) }
                } label: {
                    Text("places_select_all")
                }
            }
            Button {
                naming = true
            } label: {
                Label { Text("places_merge") } icon: { Image(systemName: "arrow.triangle.merge") }
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.borderedProminent)
            .disabled(chosen.count < 2)
            .accessibilityIdentifier("places-merge")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    /// A quiet line: what it is on one side, what it comes to on the other.
    private func line(_ text: String, _ minor: Int64) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: text)
            Spacer(minLength: 0)
            MoneyText(minor: minor, currency: currency, sign: .NONE, role: .second)
        }
        .riyalFont(.subheadline)
        .foregroundStyle(colors.onSurfaceVariant)
        .textCase(nil)
    }
}

/// One place: its name, how many records and under what (or, merged, what it was made of)
/// and what they came to. `chosen` is nil unless rows are being chosen, when a tick stands
/// where its badge was.
private struct PlaceRowLabel: View {
    let place: Stats.Place
    let currency: String
    let chosen: Bool?

    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the largest text the amount goes under the name, which it left no room beside it,
        // and the badge makes way for both; the tick stays, as it says what is chosen.
        let large = typeSize.isAccessibilitySize
        let words = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: RowBadge.gap))
        let detail = Words.counted("count_records", place.count) + " · " +
            (place.merged ? place.mergedFrom.map(Bits.unmasked).joined(separator: ", ")
                          : Categories.byId(place.categoryId).name)
        HStack(spacing: RowBadge.gap) {
            if let chosen {
                // The tick in the badge's own room, so the names don't move as choosing starts.
                RowBadge(categoryId: place.categoryId).hidden().overlay {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(chosen ? colors.primary : colors.onSurfaceVariant)
                }
            } else if !large {
                RowBadge(categoryId: place.categoryId)
            }
            words {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Bits.unmasked(place.name))
                        .riyalFont(.body)
                        .lineLimit(large ? 3 : 1)
                    Text(verbatim: detail)
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                        .lineLimit(large ? 3 : 1)
                }
                // All the room up to the amount, as a record's name has.
                .frame(maxWidth: .infinity, alignment: .leading)
                MoneyText(minor: place.amountMinor, currency: currency, sign: .NONE, role: .row)
                    .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A name for a merged place, written or picked from the names it is made of (Android's
/// `PlaceNameDialog`). Merging and renaming both ask it, with their own title and button.
struct PlaceNameSheet: View {
    let title: LocalizedStringKey
    let confirm: LocalizedStringKey
    var message: String?
    let suggestions: [String]
    let onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    /// Enough names to pick from without the sheet outgrowing the screen.
    private static let maxSuggestions = 6

    init(title: LocalizedStringKey, confirm: LocalizedStringKey, message: String? = nil, initial: String,
         suggestions: [String], onConfirm: @escaping (String) -> Void) {
        self.title = title
        self.confirm = confirm
        self.message = message
        self.suggestions = suggestions
        self.onConfirm = onConfirm
        _name = State(initialValue: initial)
    }

    var body: some View {
        var seen = Set<String>()
        let picks = suggestions.filter { seen.insert($0).inserted }.prefix(Self.maxSuggestions)
        NavigationStack {
            Form {
                Section {
                    TextField(text: $name) { Text("label_name") }
                        .riyalFont(.body)
                } footer: {
                    if let message { Text(verbatim: message) }
                }
                // The names it is made of, a tap away, for when one of them is the name.
                if !picks.isEmpty {
                    Section {
                        ForEach(Array(picks), id: \.self) { s in
                            Button {
                                name = s
                            } label: {
                                HStack {
                                    Text(verbatim: s).lineLimit(1)
                                    Spacer()
                                    if name.kTrim == s { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onConfirm(name.kTrim)
                        dismiss()
                    } label: {
                        Text(confirm)
                    }
                    .disabled(name.kIsBlank)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// One place's records for a period (Android's `PlaceDetailScreen`): what they came to,
/// how that compares with the period before, and every record behind the number, which
/// swipe and re-file as they do anywhere. A merged place can be renamed, and the names it
/// was made of separated again.
struct PlaceDetailView: View {
    let placeKey: String
    let placeName: String
    let categoryId: String

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    /// The period and account the row was read under, as a category page opens with them.
    @State private var slice: TimeSlice
    @State private var accountId: String?
    @State private var sort = TxnSort.NEWEST
    @State private var opened: Txn?
    @State private var renaming = false

    init(placeKey: String, placeName: String, categoryId: String, slice: TimeSlice, accountId: String?) {
        self.placeKey = placeKey
        self.placeName = placeName
        self.categoryId = categoryId
        _slice = State(initialValue: slice)
        _accountId = State(initialValue: accountId)
    }

    var body: some View {
        let txns = model.countedTxns
        let groups = model.placeGroups
        let group = groups.first { $0.id == placeKey }
        let currency = Stats.primaryCurrency(txns, model.defaultCurrency)
        let records = sort.applyTo(Stats.recordsAt(txns, placeKey, slice.start, slice.endExclusive, currency,
                                                   accountId: accountId, groups: groups))
        let total = records.reduce(Int64(0)) { $0 + $1.amountMinor }
        let window = Stats.previousWindow(slice.start, slice.endExclusive)
        let previous = Stats.recordsAt(txns, placeKey, window.0, window.1, currency, accountId: accountId, groups: groups)
            .reduce(Int64(0)) { $0 + $1.amountMinor }
        // By name; equal names by key, as a dictionary has no order of its own.
        let mergedFrom = group.map { Stats.placeNames(txns, $0.members) }?
            .sorted { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key } ?? []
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
                        Text(verbatim: Words.string("cat_detail_in_period", Words.counted("count_records", records.count),
                                                    slice.title))
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                        ComparisonLine(now: total, before: previous, currency: currency)
                    }
                }
                .padding(.vertical, 4)

                // What it was made of matters when undoing a merge, not when reading the
                // place, so it waits folded under its count.
                if let group {
                    DisclosureGroup {
                        ForEach(mergedFrom, id: \.key) { member in
                            HStack {
                                Text(verbatim: Bits.unmasked(member.value))
                                    .riyalFont(.subheadline)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Button {
                                    model.separatePlace(group.id, member: member.key, memberName: member.value,
                                                        placeName: group.name)
                                } label: {
                                    Text("place_separate")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    } label: {
                        LabeledContent {
                            Text(verbatim: Words.counted("count_places", mergedFrom.count))
                        } label: {
                            Text("place_merged_from")
                        }
                        .riyalFont(.subheadline)
                    }
                }
            }

            Section {
                if records.isEmpty {
                    ContentUnavailableView {
                        Label { Text(verbatim: Words.string("cat_detail_empty_title", slice.title)) } icon: {
                            Image(systemName: "calendar")
                        }
                    } description: {
                        Text("cat_detail_empty_subtitle")
                    }
                } else {
                    ForEach(records, id: \.id) { txn in
                        SwipeableTxnRow(txn: txn, showAccount: accountId == nil) { opened = txn }
                            .accessibilityIdentifier("record")
                    }
                }
            } header: {
                Text("cat_detail_records").textCase(nil)
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(Text(verbatim: Bits.unmasked(group?.name ?? placeName)))
        .toolbar {
            if group != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { renaming = true } label: {
                        Label { Text("place_rename") } icon: { Image(systemName: "pencil") }
                    }
                    .barInk()
                }
            }
            ToolbarItem(placement: .topBarTrailing) { SortMenu(sort: $sort) }
        }
        .recordSheet($opened)
        .sheet(isPresented: $renaming) {
            if let group {
                PlaceNameSheet(title: "place_rename_title", confirm: "action_save", initial: group.name,
                               suggestions: mergedFrom.map { Bits.unmasked($0.value) }) { name in
                    model.renamePlace(group.id, name)
                }
            }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        // Separated down to one name, a merged place is gone, and so is its page.
        .onChange(of: group == nil) { _, gone in
            if gone && placeKey.hasPrefix(PlaceGroup.ID_PREFIX) { dismiss() }
        }
        .onChange(of: model.accounts) { _, now in
            if let id = accountId, !now.contains(where: { $0.id == id }) { accountId = nil }
        }
    }
}
