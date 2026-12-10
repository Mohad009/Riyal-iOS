import RiyalEngine
import SwiftUI
import TipKit

/// Transactions' two pages: the records that count, and the ones archived.
enum TxnPage: Hashable {
    case records, archived
}

/// Every record, searched, filtered and sorted (Android's `TransactionsScreen`). Accounts
/// and categories are the app's one filter, held on Home and Analysis as here; the kind of
/// record and the order are this list's own. The filters, the search, the kind and the order
/// apply to both pages.
struct TransactionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.layoutDirection) private var direction
    @State private var page = TxnPage.records
    @State private var kind: TxnType?
    @State private var sort = TxnSort.NEWEST
    @State private var query = ""
    @State private var opened: Txn?

    private let swipeTip = SwipeTip()

    var body: some View {
        let filter = model.filter
        let trimmed = query.kTrim
        let archivedIds = model.archivedIds
        let matching = model.recordIndex.find(trimmed).filter { t in
            filter.admits(t) && (kind == nil || t.type == kind)
        }
        let records = matching.filter { page == .archived ? archivedIds.contains($0.id) : !archivedIds.contains($0.id) }

        List {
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
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowSeparator(.hidden)
                }
                list(records, archived: page == .archived, oneAccount: filter.accounts.count == 1)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { controls(archivedCount: archivedIds.count) }
        .navigationTitle(Text("tab_transactions"))
        .searchable(text: $query, prompt: Text("txn_search"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { FilterButton() }
            // Sort and Filters live in the bar, not the chip row, so all three kinds fit.
            ToolbarItem(placement: .topBarTrailing) { sortMenu }
        }
        .recordSheet($opened)
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
    }

    // MARK: - Over the list

    /// The two pages, the kinds, and what the filter holds, pinned over the list.
    private func controls(archivedCount: Int) -> some View {
        VStack(spacing: 8) {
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
            .padding(.horizontal, 16)

            // One row, four chips: the answers to "what kind of thing am I looking at?".
            // Categories and accounts have dozens of options each and live in the sheet.
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Chip(selected: kind == nil) { kind = nil } label: { Text("label_all") }
                    ForEach(TxnType.allCases, id: \.self) { type in
                        let tone = colors.tone(type)
                        Chip(selected: kind == type, fill: tone.fill, ink: tone.ink) {
                            kind = kind == type ? nil : type
                        } label: {
                            Label { Text(type.labelKey) } icon: { Image(systemName: type.symbol) }
                                .labelStyle(.titleAndIcon)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)

            if model.filter.count > 0 {
                ActiveFilters()
            }
        }
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var sortMenu: some View {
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
            // Filled while the order is not the usual one, as the filter's button is.
            Label {
                Text(LocalizedStringKey(sort.label))
            } icon: {
                Image(systemName: sort == .NEWEST ? "arrow.up.arrow.down.circle" : "arrow.up.arrow.down.circle.fill")
            }
        }
    }

    // MARK: - The records

    @ViewBuilder
    private func list(_ records: [Txn], archived: Bool, oneAccount: Bool) -> some View {
        // Sorted by date the list reads as days; sorted by size it reads as one ranking,
        // and day headers would just chop the ranking into meaningless pieces.
        if sort.byDate {
            ForEach(Days.grouped(sort.applyTo(records)), id: \.day) { group in
                Section {
                    ForEach(group.txns, id: \.id) { txn in
                        row(txn, archived: archived, showDate: false, showAccount: !oneAccount)
                    }
                } header: {
                    dayHeader(group.day, group.txns)
                }
            }
        } else {
            Section {
                ForEach(sort.applyTo(records), id: \.id) { txn in
                    row(txn, archived: archived, showDate: true, showAccount: !oneAccount)
                }
            }
        }
    }

    /// A record and its swipes: dragged right it archives (or brings back from the archive),
    /// dragged left it is removed. Screen directions in both languages, as on Android, so the
    /// tip's words hold in Arabic too. A swipe only uncovers its button; nothing happens
    /// until that is tapped.
    private func row(_ txn: Txn, archived: Bool, showDate: Bool, showAccount: Bool) -> some View {
        let rtl = direction == .rightToLeft
        return Button { opened = txn } label: {
            TxnRow(txn: txn, accounts: model.accounts, showDate: showDate, showAccount: showAccount,
                   reversed: model.reversed[txn.id] != nil)
        }
        .foregroundStyle(colors.onSurface)
        .swipeActions(edge: rtl ? .trailing : .leading, allowsFullSwipe: false) {
            Button {
                swipeTip.invalidate(reason: .actionPerformed)
                model.archive(txn, !archived)
            } label: {
                Label {
                    Text(archived ? "row_unarchive" : "row_archive")
                } icon: {
                    Image(systemName: archived ? "tray.and.arrow.up" : "archivebox")
                }
            }
            .tint(colors.primary)
        }
        .swipeActions(edge: rtl ? .leading : .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                swipeTip.invalidate(reason: .actionPerformed)
                model.remove(txn)
            } label: {
                Label { Text(LocalizedStringKey(AppModel.removeLabel(txn))) } icon: { Image(systemName: "trash") }
            }
        }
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
            Spacer(minLength: 8)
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
/// goes when closed, or once a swipe has been used.
struct SwipeTip: Tip {
    var title: Text { Text("tour_ios_swipe_title", tableName: "IOS") }
    var message: Text? { Text("tour_ios_swipe_text", tableName: "IOS") }
    var image: Image? { Image(systemName: "hand.draw") }
}
