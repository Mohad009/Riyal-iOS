import RiyalEngine
import SwiftUI

/// The backlog of records the scan could not place, as decisions rather than rows (Android's
/// `NeedsCategoryScreen`). One name is one row, filed in its sheet; one answer files every record under it and
/// is saved as a rule, so the same shop is never asked about twice. Biggest money first: the
/// few largest names are where a total is wrong, and the tail can wait.
///
/// One answer is the fast path, not the only one: a name's records can be ticked out of it,
/// because "everything from this shop is groceries" is usually true and occasionally not.
struct NeedsCategoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    /// Frozen for the whole page: working a backlog files record after record, and the
    /// categories have to sit still while the list is emptied.
    @State private var use: [String: Int]?
    /// The name whose sheet is open.
    @State private var openKey: String?
    @State private var confirmLeave = false
    /// Every record waiting on this visit, for the progress row.
    @State private var seen: Set<String> = []

    /// A name, the same across rescans: its name and its side.
    private static func key(_ g: Stats.MerchantGroup) -> String { g.merchant.lowercased() + "|" + g.type.rawValue }

    var body: some View {
        let txns = model.txns
        let currency = Stats.primaryCurrency(txns, model.defaultCurrency)
        let groups = Stats.unfiledByMerchant(txns, currency, archived: model.archivedIds, deferred: model.deferredIds)
        // Records that name nobody can't be batched: there is nothing to key a rule on.
        let unnamed = Stats.unfiled(txns, archived: model.archivedIds, deferred: model.deferredIds)
            .filter { $0.merchant?.kIsBlank ?? true }
        let records = groups.reduce(0) { $0 + $1.count }
        // Only the ones still here: a deferred id whose record has gone would inflate it.
        let waitingLater = txns.count { model.deferredIds.contains($0.id) }
        let waiting = Set(groups.flatMap(\.txnIds) + unnamed.map(\.id))

        List {
            if groups.isEmpty && unnamed.isEmpty {
                // "Everything is filed" and "nothing was decided about them" must not read
                // alike.
                ContentUnavailableView {
                    Label { Text(waitingLater > 0 ? "needs_left_title" : "needs_all_filed_title") } icon: {
                        Image(systemName: "square.grid.2x2")
                    }
                } description: {
                    Text(verbatim: waitingLater > 0
                         ? Words.string("needs_left_subtitle", Words.counted("count_records", waitingLater))
                         : Words.string("needs_nothing_waiting"))
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    SiftBar(waiting: waiting, seen: seen)
                }
                // One row per name, biggest money first; a tap opens its sheet.
                if !groups.isEmpty {
                    Section {
                        ForEach(groups.map { (key: Self.key($0), group: $0) }, id: \.key) { entry in
                            Button { openKey = entry.key } label: { MerchantRow(group: entry.group) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("needs-row")
                        }
                    } header: {
                        Text(verbatim: Words.string("needs_intro", Words.counted("count_records", records),
                                                    Words.counted("count_places", groups.count)))
                    }
                }
                if !unnamed.isEmpty {
                    Section {
                        Text(verbatim: Words.string("needs_unnamed", Words.counted("count_records", unnamed.count)))
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    } header: {
                        Text("needs_cant_group")
                    }
                }
                // Last, and worded as what it is: the thing to reach for once the names
                // worth answering have been answered.
                Section {
                    Button { confirmLeave = true } label: { Text("needs_leave_button") }
                }
            }
        }
        .listSectionSpacing(.compact)
        .onChange(of: waiting, initial: true) { _, now in seen.formUnion(now) }
        .navigationTitle(Text("needs_title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { HelpButton(title: "needs_title", text: "help_needs_category") }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        .sheet(isPresented: Binding(get: { openKey != nil }, set: { if !$0 { openKey = nil } })) {
            if let key = openKey, let i = groups.firstIndex(where: { Self.key($0) == key }) {
                let group = groups[i]
                MerchantSheet(group: group, use: use ?? model.categoryUse) { categoryId, ids in
                    // Filing the whole name opens the next in its place, so a backlog is
                    // worked through without going back to the list each time.
                    if ids.count == group.count {
                        openKey = i + 1 < groups.count ? Self.key(groups[i + 1]) : nil
                    }
                    model.fileMerchant(group, categoryId, ids)
                }
                // A fresh sheet's choices for each name.
                .id(key)
            }
        }
        // Said before anything happens: leaving a backlog under Other is fine to want and
        // bad to do silently, so it is never mistaken for "sorted".
        .alert(Text("needs_leave_title"), isPresented: $confirmLeave) {
            Button { model.deferAll(groups.flatMap(\.txnIds) + unnamed.map(\.id)) } label: { Text("needs_leave_confirm") }
            Button(role: .cancel) {} label: { Text("action_cancel") }
        } message: {
            Text(verbatim: Words.string("needs_leave_body", Words.counted("count_records", records + unnamed.count)))
        }
        .onAppear { if use == nil { use = model.categoryUse } }
    }
}

/// A name in the list: who, how many, how much. The name takes two lines before it is cut,
/// and the amount keeps its full width.
private struct MerchantRow: View {
    let group: Stats.MerchantGroup
    /// In the list, where a tap opens the name's sheet; not in the sheet itself.
    var opens = true

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let tone = colors.tone(group.type)
        // At the largest text sizes the name, its line and the amount stack, as iOS's own
        // rows do, so the name is never squeezed out.
        if typeSize.isAccessibilitySize {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: group.merchant).riyalFont(.body)
                    detail
                    MoneyText(minor: group.amountMinor, currency: group.currency, sign: .NONE, role: .row)
                }
                Spacer(minLength: 0)
                chevron
            }
            .contentShape(.rect)
        } else {
            HStack(spacing: 12) {
                Image(systemName: group.type.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tone.ink)
                    .frame(width: 36, height: 36)
                    .background(tone.fill, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: group.merchant).riyalFont(.body).lineLimit(2)
                    detail
                }
                Spacer(minLength: 8)
                MoneyText(minor: group.amountMinor, currency: group.currency, sign: .NONE, role: .row)
                    .fixedSize()
                    .layoutPriority(1)
                chevron
            }
            .contentShape(.rect)
        }
    }

    private var detail: some View {
        let marked = model.askEachTime.contains(UserRule.patternOf(group.merchant))
        return Text(verbatim: marked ? Words.string("needs_always_asked")
                    : Words.string("needs_group_line", Words.counted("count_records", group.count),
                                   Words.string(group.type == .INCOME ? "label_income" : group.type == .EXPENSE ? "label_expense" : "label_transfer")))
            .riyalFont(.footnote)
            .foregroundStyle(colors.onSurfaceVariant)
    }

    @ViewBuilder private var chevron: some View {
        if opens {
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
    }
}

/// One decision, in a sheet: the name, the categories to put it in, which of its records
/// go, and whether to ask each time. A tap only picks a category and Save files the ticked
/// records, so nothing vanishes on a stray tap. A name marked "ask each time" is still one
/// decision; what it loses is the memory, which the sheet says.
private struct MerchantSheet: View {
    let group: Stats.MerchantGroup
    let use: [String: Int]
    let onFile: (String, Set<String>) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var excluded: Set<String> = []
    /// Which messages are open: deciding between two records usually means reading both.
    @State private var showing: Set<String> = []
    @State private var choosing = false
    /// The category picked, waiting for Save. Nothing is preselected: showing the fallback
    /// as a choice made is how a backlog gets "confirmed" without being read.
    @State private var picked: String?

    var body: some View {
        let marked = model.askEachTime.contains(UserRule.patternOf(group.merchant))
        let chosen = Set(group.txnIds).subtracting(excluded)
        NavigationStack {
            Form {
                Section {
                    MerchantRow(group: group, opens: false)
                }
                Section {
                    CategoryChips(type: group.type, selected: picked ?? "", use: use) { picked = $0 }
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                } header: {
                    Text("needs_file_as")
                } footer: {
                    Text(verbatim: chosen.isEmpty ? Words.string("needs_nothing_ticked")
                         : chosen.count < group.count ? Words.string("needs_files_some", chosen.count, group.count)
                         : marked ? Words.string("needs_files_all_asked", group.count)
                         : Words.string("needs_files_all_future", group.count))
                        .foregroundStyle(chosen.isEmpty ? colors.error : colors.onSurfaceVariant)
                }
                Section {
                    DisclosureGroup(isExpanded: $choosing) {
                        // Opened on purpose, so every record, not the first few behind another tap.
                        ForEach(group.txns, id: \.id) { txn in recordRow(txn) }
                        // Only worth a control once there is a mixed state to get out of.
                        if !excluded.isEmpty {
                            Button { excluded = [] } label: { Text(verbatim: Words.string("needs_select_all", group.count)) }
                                .buttonStyle(.borderless)
                        }
                    } label: {
                        LabeledContent {
                            Text(verbatim: Words.string("needs_chosen_of", chosen.count, group.count))
                        } label: {
                            Text("needs_choose_records")
                        }
                    }
                    // Marking someone while working the backlog, rather than filing them
                    // first and undoing it afterwards.
                    Toggle(isOn: Binding(get: { marked }, set: { model.setAskEachTime(group.merchant, $0) })) {
                        Text("needs_always_ask_name")
                    }
                }
            }
            .navigationTitle(Text("needs_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_close") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if let picked { onFile(picked, chosen) }
                    } label: {
                        Text("action_save")
                    }
                    .disabled(picked == nil || chosen.isEmpty)
                }
            }
        }
        // A card whose records changed under it starts from "all of them" again.
        .onChange(of: group.txnIds) {
            excluded = []
            showing = []
        }
    }

    /// One record: enough to recognise it, a tick to leave it out, and the message it was
    /// read from. The tick and the message are separate targets, so reading never quietly
    /// changes what is about to be filed.
    private func recordRow(_ txn: Txn) -> some View {
        let date = Date(timeIntervalSince1970: Double(txn.atMillis) / 1000)
        let isShowing = showing.contains(txn.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    if excluded.contains(txn.id) { excluded.remove(txn.id) } else { excluded.insert(txn.id) }
                } label: {
                    Image(systemName: excluded.contains(txn.id) ? "circle" : "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(excluded.contains(txn.id) ? colors.onSurfaceVariant : colors.primary)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(excluded.contains(txn.id) ? [] : .isSelected)
                Button {
                    if isShowing { showing.remove(txn.id) } else { showing.insert(txn.id) }
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: Dates.pattern("d MMM yy").string(from: date)).riyalFont(.subheadline)
                            Text(verbatim: Words.string("row_account_time", Dates.pattern("h:mm a").string(from: date), txn.sender))
                                .riyalFont(.caption1)
                                .foregroundStyle(colors.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        MoneyText(minor: txn.amountMinor, currency: txn.currency, sign: .NONE, role: .row)
                        Image(systemName: "envelope")
                            .foregroundStyle(isShowing ? colors.primary : colors.onSurfaceVariant)
                            .accessibilityLabel(Text(isShowing ? "needs_hide_message" : "needs_read_message"))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if isShowing {
                // Quoted, not restated: the bank's own words, in a block of their own.
                Text(verbatim: txn.body)
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(colors.surfaceContainerLowest, in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(colors.outlineVariant))
            }
        }
    }
}
