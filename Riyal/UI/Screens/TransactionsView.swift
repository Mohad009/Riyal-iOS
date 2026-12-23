import RiyalEngine
import SwiftUI
import TipKit

/// Transactions' two pages: the records that count, and the ones archived.
enum TxnPage: Hashable, Sendable {
    case records, archived
}

/// Every record, searched, filtered and sorted (Android's `TransactionsScreen`). Accounts
/// and categories are the app's one filter, held on Home and Analysis as here; the kind of
/// record and the order are this list's own. The filters, the search, the kind and the order
/// apply to both pages.
struct TransactionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var page = TxnPage.records
    @State private var kind: TxnType?
    @State private var sort = TxnSort.NEWEST
    @State private var query = ""
    @State private var opened: Txn?
    @MainActor private static var demoRecordShown = false
    /// How much of the list the List is given: the newest first, more on a tap at its end
    /// (M17: a long history made the first open slow, the List laying out every day's
    /// section at once; 14.3 s on a ten-year demo store, 9 s in parts).
    @State private var reach = TransactionsView.STEP

    /// Days (or ranked records) handed to the List at a time.
    static let STEP = 60

    private let swipeTip = SwipeTip()

    var body: some View {
        let filter = model.filter
        let trimmed = query.kTrim
        let archivedIds = model.archivedIds
        // Kept on the model, worked out once per change (M17: slow on the first open).
        let shown = model.recordList(RecordListKey(page: page, kind: kind, sort: sort, query: trimmed, filter: filter))
        let records = shown.records

        List {
            // The pages, the kinds and the filter scroll with the records: pinned over the
            // list they took a third of the screen, and their bar hid the large title.
            controls(archivedCount: archivedIds.count)
            if records.isEmpty {
                empty(trimmed)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                // The archive's rows bring records back rather than archive them, which is
                // not what the tip says, so it shows over the records only.
                if page == .records {
                    TipView(swipeTip)
                        .tint(colors.primary)
                        // The cards' own colour: it had none in light mode.
                        .tipBackground(colors.surfaceContainer)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowSeparator(.hidden)
                }
                list(shown, archived: page == .archived, oneAccount: filter.accounts.count == 1)
            }
        }
        // A new order starts at its top. Left alone, the list keeps whichever row was first
        // on screen, wherever the new order puts it: the middle of the list, as often as
        // not. A list with a new identity is a fresh one, scrolled to its start.
        .id(sort)
        .navigationTitle(Text("tab_transactions"))
        .navigationBarTitleDisplayMode(.large)
        // In the navigation bar under the title, tucked away as the list scrolls.
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                    prompt: Text("txn_search"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { FilterButton() }
            // Sort and Filters live in the bar, not the chip row, so all three kinds fit.
            ToolbarItem(placement: .topBarTrailing) { SortMenu(sort: $sort) }
        }
        .recordSheet($opened)
        // `-RiyalOpen record`: one record's sheet, for its screenshots (M22), its category one
        // the picker has to be swiped to.
        .task {
            guard AppModel.demoOpens == "record", !Self.demoRecordShown else { return }
            Self.demoRecordShown = true
            while !model.storeReady { try? await Task.sleep(for: .milliseconds(50)) }
            try? await Task.sleep(for: .seconds(1))
            opened = model.txns.first { $0.categoryId == "entertainment" }
        }
        // Another list starts from its newest part again.
        .onChange(of: RecordListKey(page: page, kind: kind, sort: sort, query: trimmed, filter: filter)) {
            reach = Self.STEP
        }
        // A tap felt as a record is archived, brought back or removed, however it was done.
        .sensoryFeedback(.success, trigger: archivedIds)
        .sensoryFeedback(.impact(weight: .medium), trigger: model.bin.count)
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
    }

    // MARK: - Over the list

    /// The two pages, the kinds, and what the filter holds, at the top of the list. Their
    /// rows have no insets of their own, so they span the width of the cards below.
    private func controls(archivedCount: Int) -> some View {
        Section {
            Picker(selection: $page) {
                Text("txn_tab_records").tag(TxnPage.records)
                if archivedCount == 0 {
                    Text("txn_tab_archived").tag(TxnPage.archived)
                } else {
                    Text(verbatim: Words.string("txn_archived_count", archivedCount)).tag(TxnPage.archived)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
            .accessibilityIdentifier("txn-pages")

            // One row, four chips: the answers to "what kind of thing am I looking at?".
            // Categories and accounts have dozens of options each and live in the sheet.
            // Without their symbols where those don't fit (the smallest iPhones), rather than
            // the last one cut; sideways only at the largest text.
            ViewThatFits(in: .horizontal) {
                kinds(symbols: true)
                kinds(symbols: false)
                ScrollView(.horizontal) { kinds(symbols: true) }
                    .scrollIndicators(.hidden)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            if model.filter.count > 0 {
                ActiveFilters()
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listSectionSpacing(.compact)
    }

    private func kinds(symbols: Bool) -> some View {
        HStack(spacing: 6) {
            Chip(selected: kind == nil) { kind = nil } label: { Text("label_all") }
                .fixedSize()
                .accessibilityIdentifier("kind-all")
            ForEach(TxnType.allCases, id: \.self) { type in
                let tone = colors.tone(type)
                Chip(selected: kind == type, fill: tone.fill, ink: tone.ink) {
                    kind = kind == type ? nil : type
                } label: {
                    if symbols {
                        Label { Text(type.labelKey) } icon: { Image(systemName: type.symbol) }
                    } else {
                        Text(type.labelKey)
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("kind-\(type)")
            }
        }
    }

    // MARK: - The records

    @ViewBuilder
    private func list(_ shown: RecordList, archived: Bool, oneAccount: Bool) -> some View {
        // Sorted by date the list reads as days; sorted by size it reads as one ranking,
        // and day headers would just chop the ranking into meaningless pieces.
        if sort.byDate {
            ForEach(shown.days.prefix(reach), id: \.day) { group in
                Section {
                    ForEach(group.txns, id: \.id) { txn in
                        row(txn, archived: archived, showDate: false, showAccount: !oneAccount)
                    }
                } header: {
                    dayHeader(group.day, group.txns)
                }
            }
            if shown.days.count > reach { more }
        } else {
            Section {
                ForEach(shown.records.prefix(reach * 5), id: \.id) { txn in
                    row(txn, archived: archived, showDate: true, showAccount: !oneAccount)
                }
                if shown.records.count > reach * 5 { more }
            }
        }
    }

    /// The end of what the List holds so far: a tap brings the next part. A button, not
    /// a row that loads as it appears: walking the whole list (VoiceOver, the UI test) made
    /// that one load part after part until the app stopped answering.
    private var more: some View {
        Button { reach += Self.STEP } label: {
            Label { Text("txn_show_earlier", tableName: "IOS") } icon: { Image(systemName: "clock.arrow.circlepath") }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderless)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("show-earlier")
    }

    private func row(_ txn: Txn, archived: Bool, showDate: Bool, showAccount: Bool) -> some View {
        SwipeableTxnRow(txn: txn, archived: archived, showDate: showDate, showAccount: showAccount) { opened = txn }
            .accessibilityIdentifier("record")
    }

    /// A day's name, and what went out that day in each currency it was spent in.
    private func dayHeader(_ day: LocalDate, _ txns: [Txn]) -> some View {
        var order: [String] = []
        var spent: [String: Int64] = [:]
        for t in txns where t.type == .EXPENSE {
            if spent[t.currency] == nil { order.append(t.currency) }
            spent[t.currency, default: 0] += t.amountMinor
        }
        let line = order.map { "− " + Money.format(spent[$0]!, $0) }.joined(separator: " · ")
        return HStack {
            Text(verbatim: Days.label(day))
            Spacer(minLength: 0)
            if !line.isEmpty {
                MoneyAwareText(text: line, style: .footnote)
            }
        }
        .riyalFont(.footnote, weight: 500)
        .foregroundStyle(colors.onSurfaceVariant)
        .textCase(nil)
    }

    // MARK: - Nothing to show

    private func empty(_ trimmed: String) -> some View {
        Group {
            if !trimmed.isEmpty {
                ContentUnavailableView {
                    Label { Text(verbatim: Words.string("txn_no_match", trimmed)) } icon: {
                        Image(systemName: "magnifyingglass")
                    }
                }
            } else {
                let narrowed = kind != nil || model.filter.count > 0
                ContentUnavailableView {
                    Label { Text("txn_empty_title") } icon: { Image(systemName: page == .archived ? "archivebox" : "tray") }
                } description: {
                    if page == .archived && !narrowed {
                        Text("txn_empty_archived")
                    } else if narrowed {
                        Text("txn_empty_filtered")
                    } else {
                        Text("txn_empty_none")
                    }
                }
            }
        }
    }
}

/// Swiping is the only way to archive or remove a record and nothing on screen says so.
/// Android opens the first row each way by itself, once; iOS cannot open a row's swipe from
/// code, so the first time the list has records a tip over it says what each way does. It
/// goes when closed, or once a swipe has been used. Its words are few, as the first record
/// waits under it.
struct SwipeTip: Tip {
    var title: Text { Text("tour_ios_swipe_title", tableName: "IOS") }
    var message: Text? { Text("tour_ios_swipe_text", tableName: "IOS") }
    var image: Image? { Image(systemName: "hand.draw") }
}
