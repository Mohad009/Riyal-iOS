import RiyalEngine
import SwiftUI

/// Teaching Riyal how the user's banks write, after Android's `SetupScreen`: read
/// everything, check the banks and accounts it found, then confirm or correct a few
/// messages. Each answer is about every message written the same way, and the questions
/// stop as soon as the answers say the reading can be trusted.
struct SetupView: View {
    let setup: SetupModel
    /// Set when the setup was opened again from Settings, where it can be left.
    var onClose: (() -> Void)? = nil

    @Environment(\.riyal) private var colors

    var body: some View {
        NavigationStack {
            Group {
                switch setup.step {
                case .history: SetupHistoryStep { setup.continueFromHistory() }
                case .capture: SetupCaptureStep { setup.continueFromCapture() }
                case .reading: SetupReadingStep()
                case .accounts: SetupAccountsStep(setup: setup)
                case .questions: SetupQuestionsStep(setup: setup)
                case .done: SetupDoneStep(setup: setup)
                }
            }
            .background(colors.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("setup_title").riyalFont(.headline, weight: 500)
                        Text(verbatim: Words.string("setup_step_of", setup.step.number, SetupModel.Step.count))
                            .riyalFont(.caption1)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    .accessibilityElement(children: .combine)
                }
                // The questions can wait: Skip ends the setup there. It is about the whole
                // step, so it sits with the step's name, out of the way of the answers.
                if setup.step == .questions {
                    ToolbarItem(placement: .primaryAction) {
                        Button { setup.finish() } label: { Text("setup_skip") }
                    }
                }
                if let onClose, setup.step != .done {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(action: onClose) { Text("action_close") }
                    }
                }
            }
        }
    }
}

// MARK: - Reading

private struct SetupReadingStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            Text("setup_reading_title")
                .riyalFont(.title3, weight: 500)
            Group {
                if case .running(let done, let total, _, let noun) = model.scanState, total > 0 {
                    Text(verbatim: Words.string("scan_progress", done, total, Words.string(noun)))
                    ProgressView(value: Double(done), total: Double(total))
                } else {
                    Text("scan_querying_ios", tableName: "IOS")
                    ProgressView(value: 0).opacity(0)
                }
            }
            .riyalFont(.subheadline)
            .foregroundStyle(colors.onSurfaceVariant)
            Text("setup_reading_note")
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Accounts

/// "Are these your banks and accounts?" Each bank is a section, each account a row. A
/// sender that is not a bank at all can be dropped, and one the first read missed added.
private struct SetupAccountsStep: View {
    let setup: SetupModel

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var dropping: String?
    @State private var addingSender = false
    @State private var editing: Account?

    private var live: [Account] { model.accounts.filter { !$0.archived } }

    /// Accounts by the sender that wrote about them, in the order they were found.
    private var byBank: [(sender: String, accounts: [Account])] {
        var order: [String] = []
        var groups: [String: [Account]] = [:]
        for a in live {
            let first = a.senderIds.sorted().first?.kTrim ?? ""
            let key = first.isEmpty ? a.bankName : first
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(a)
        }
        return order.map { ($0, groups[$0]!) }
    }

    /// Every sender that could be a bank the first read missed: none holding an account or
    /// offered above, and never a phone number or an advertiser.
    private var missing: [String] {
        let held = Set(model.accounts.flatMap(\.senderIds).map { $0.kTrim.lowercased() })
        let money = Set(model.moneySenders.map { $0.sender.kTrim.lowercased() })
        var seen = Set<String>()
        return model.senders
            .filter { s in
                let k = s.kTrim.lowercased()
                return !held.contains(k) && !money.contains(k) && s.contains(where: \.isLetter)
                    && !SenderLists.isAdvertSender(s) && !SenderLists.isPhoneNumber(s)
            }
            .sorted { $0.lowercased() < $1.lowercased() }
            .filter { seen.insert($0.kTrim.lowercased()).inserted }
    }

    var body: some View {
        let groups = byBank
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("setup_accounts_title")
                        .riyalFont(.title2, weight: 500)
                    Text(verbatim: live.isEmpty
                         ? Words.string("setup_accounts_none")
                         : Words.string("setup_accounts_found",
                                        Words.counted("count_accounts", live.count),
                                        Words.counted("count_banks", groups.count)))
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            ForEach(groups, id: \.sender) { group in
                Section {
                    ForEach(group.accounts, id: \.id) { account in
                        Button { editing = account } label: { accountRow(account) }
                            .foregroundStyle(colors.onSurface)
                    }
                } header: {
                    bankHeader(group.sender, bankName: group.accounts.first?.bankName ?? "")
                }
            }
            // Named like no bank, but their balances move with their amounts.
            if !model.moneySenders.isEmpty {
                Section {
                    ForEach(model.moneySenders, id: \.sender) { e in
                        HStack(spacing: 12) {
                            Image(systemName: "wallet.pass").foregroundStyle(colors.onSurfaceVariant)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: Banks.displayName(e.sender)).riyalFont(.body)
                                Text(verbatim: Words.moneyEvidence(e))
                                    .riyalFont(.footnote)
                                    .foregroundStyle(colors.onSurfaceVariant)
                            }
                            Spacer()
                            Button {
                                model.includeSender(e.sender)
                                setup.reread()
                            } label: { Text("money_read") }
                            .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    sectionNote("setup_money_title", "setup_money_body")
                }
            }
            if !missing.isEmpty {
                Section {
                    Button { addingSender = true } label: { Text("setup_add_sender") }
                } header: {
                    sectionNote("setup_missing_title", "setup_missing_body")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { setup.confirmAccounts() } label: {
                Label {
                    Text(live.isEmpty ? "setup_continue" : "setup_accounts_right")
                } icon: {
                    Image(systemName: "checkmark")
                }
                .riyalFont(.headline, weight: 500)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        // A figure the bank never quoted, or a name, is fixed right here.
        .sheet(item: $editing) { account in
            AccountEditor(account: account, isNew: false)
        }
        .sheet(isPresented: $addingSender) {
            SenderPicker(senders: missing) { sender in
                addingSender = false
                model.includeSender(sender)
                setup.reread()
            }
        }
        .alert(
            Text(verbatim: Words.string("setup_not_my_bank_title", dropping ?? "")),
            isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }),
            presenting: dropping
        ) { sender in
            Button(role: .destructive) {
                model.excludeSender(sender)
                dropping = nil
            } label: { Text("setup_not_my_bank") }
            Button(role: .cancel) { dropping = nil } label: { Text("action_cancel") }
        } message: { _ in
            Text("setup_not_my_bank_body")
        }
    }

    private func bankHeader(_ sender: String, bankName: String) -> some View {
        let label = Account.bankLabel(bankName)
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: label.isEmpty ? sender : label)
                    .riyalFont(.headline, weight: 500)
                    .foregroundStyle(colors.onSurface)
                Text(verbatim: Words.string("setup_bank_sender", sender))
                    .riyalFont(.footnote)
            }
            .textCase(nil)
            Spacer()
            Button { dropping = sender } label: { Text("setup_not_my_bank").textCase(nil) }
                .buttonStyle(.borderless)
                .riyalFont(.subheadline)
        }
    }

    private func accountRow(_ account: Account) -> some View {
        let balance = model.balances[account.id] ?? account.openingBalanceMinor
        return HStack(spacing: 12) {
            Image(systemName: account.shownKind.symbol)
                .foregroundStyle(colors.onSurfaceVariant)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: account.shortName).riyalFont(.body)
                Text(LocalizedStringKey(account.needsBalance ? "acct_needs_balance" : account.shownKind.labelKey))
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            Spacer()
            MoneyText(minor: balance, currency: account.currency, role: .row)
                .foregroundStyle(balance < 0 ? colors.error : colors.onSurface)
        }
    }

    private func sectionNote(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).riyalFont(.subheadline, weight: 500).foregroundStyle(colors.onSurface)
            Text(body).riyalFont(.footnote)
        }
        .textCase(nil)
    }

}

/// Every sender that could be a bank the first read missed, searchable, one tap to read it.
private struct SenderPicker: View {
    let senders: [String]
    let onPick: (String) -> Void

    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let key = Stats.searchKey(query)
        let shown = key.isEmpty ? senders : senders.filter { Stats.searchKey($0).contains(key) }
        NavigationStack {
            List(shown, id: \.self) { sender in
                Button { onPick(sender) } label: {
                    Label { Text(verbatim: sender) } icon: { Image(systemName: "message") }
                }
            }
            .overlay {
                if shown.isEmpty {
                    Text(verbatim: Words.string("lists_no_match", query.kTrim))
                        .riyalFont(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: Text("lists_search"))
            .navigationTitle(Text("setup_add_sender"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
            }
        }
    }
}

// MARK: - Questions

/// One message at a time: what the bank wrote, what Riyal made of it, yes or no. "No"
/// opens the answer, category first, since a bank's message is far more often read the
/// right way round and filed under the wrong category than the other way about. Every
/// answer can be stepped back to and changed.
private struct SetupQuestionsStep: View {
    let setup: SetupModel

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var correcting = false

    var body: some View {
        // Read so the view follows the flow, which is not itself observed.
        let _ = setup.revision
        if let flow = setup.flow, let q = flow.question {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ProgressView(value: Double(flow.progress))
                    Text(verbatim: Words.string("setup_question_count", flow.asked + 1, max(flow.questionsLeft, 1)))
                        .riyalFont(.subheadline, weight: 500)
                        .foregroundStyle(colors.onSurfaceVariant)
                    Text("setup_question_title")
                        .riyalFont(.title2, weight: 500)
                    QuestionCard(question: q)
                    if let answer = flow.previous {
                        Label {
                            Text(verbatim: answer.confirmed
                                 ? Words.string("setup_you_said_yes")
                                 : Words.string("setup_you_said", said(answer)))
                        } icon: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                    }
                    if correcting {
                        Correction(question: q, previous: flow.previous.flatMap { $0.confirmed ? nil : $0 }) { kind, category in
                            correcting = false
                            setup.answer(right: false, kind: kind, categoryId: category)
                        } onCancel: {
                            correcting = false
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .id(q.key + "#\(flow.asked)")
            .safeAreaInset(edge: .bottom) {
                if !correcting { answers(canStepBack: flow.canStepBack) }
            }
        } else {
            Color.clear
        }
    }

    private func said(_ answer: SetupFlow.Answer) -> String {
        [Words.string(answer.kind.labelKey), answer.categoryId.map { Categories.byId($0).name }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// Back on the leading side, opposite the answers, so it is never hit by mistake for
    /// one, and only once there is an answer to go back to.
    private func answers(canStepBack: Bool) -> some View {
        HStack(spacing: 12) {
            if canStepBack {
                Button { setup.stepBack() } label: {
                    Image(systemName: "chevron.backward")
                        .accessibilityLabel(Text("setup_previous"))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
            }
            Spacer()
            Button { correcting = true } label: {
                Label { Text("setup_no") } icon: { Image(systemName: "xmark") }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            Button { setup.answer(right: true) } label: {
                Label { Text("setup_yes") } icon: { Image(systemName: "checkmark") }
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .riyalFont(.headline, weight: 500)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

/// The message as the bank wrote it, and what Riyal made of it.
private struct QuestionCard: View {
    let question: SetupFlow.Question

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        let q = question
        let tint: Color = switch q.guess {
        case .OUT: colors.error
        case .IN: colors.success
        default: colors.onSurfaceVariant
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                let bank = Account.bankLabel(q.sender)
                Text(verbatim: bank.isEmpty ? q.sender : bank).riyalFont(.subheadline, weight: 500)
                Spacer()
                Text(verbatim: Dates.pattern("d MMM uuuu").string(from: Date(timeIntervalSince1970: Double(q.atMillis) / 1000)))
                    .riyalFont(.caption1)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            Text(verbatim: q.body)
                .riyalFont(.subheadline)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceContainerLowest, in: .rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(colors.outlineVariant))
            Divider()
            Text("setup_read_as")
                .riyalFont(.subheadline, weight: 500)
                .foregroundStyle(colors.onSurfaceVariant)
            HStack(spacing: 10) {
                Image(systemName: q.guess.symbol).foregroundStyle(tint)
                Text(LocalizedStringKey(q.guess.labelKey)).riyalFont(.headline, weight: 500)
                Spacer()
                if let amount = q.amountMinor, let currency = q.currency {
                    MoneyText(minor: amount, currency: currency,
                              sign: q.guess == .OUT ? .OUT : (q.guess == .IN ? .IN : .NONE),
                              role: .row)
                        .foregroundStyle(tint)
                }
            }
            if let txn = q.txn, q.guess.direction != nil {
                HStack(spacing: 10) {
                    CategoryIcon(categoryId: txn.categoryId, size: 22)
                    Text(verbatim: Categories.byId(txn.categoryId).name).riyalFont(.body)
                }
                let details = [txn.merchant, model.accounts.first { $0.id == txn.accountId }?.displayName]
                    .compactMap { $0 }
                    .filter { !$0.kIsBlank }
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: " · "))
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            if q.similar > 0 {
                Text(verbatim: Words.counted("setup_similar", q.similar))
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.primary)
            }
        }
        .padding(16)
        .background(colors.surfaceContainerHighest, in: .rect(cornerRadius: 12))
    }
}

/// What the message really was. The reading stays unless the user changes it: a "no" is
/// usually about the category, so the categories come first, and the other kinds are a
/// tap away. A reading with no category of its own (a transfer, not a transaction) can
/// only be wrong in its kind, so that opens on the kinds.
private struct Correction: View {
    let question: SetupFlow.Question
    let previous: SetupFlow.Answer?
    let onSave: (MessageKind, String?) -> Void
    let onCancel: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var kind: MessageKind
    @State private var choosingKind: Bool
    @State private var category: String?
    /// The order the chips stand in, frozen while the answer is open.
    @State private var use: [String: Int]?

    init(question: SetupFlow.Question, previous: SetupFlow.Answer?,
         onSave: @escaping (MessageKind, String?) -> Void, onCancel: @escaping () -> Void) {
        self.question = question
        self.previous = previous
        self.onSave = onSave
        self.onCancel = onCancel
        let kind = previous?.kind ?? question.guess
        _kind = State(initialValue: kind)
        _choosingKind = State(initialValue: question.guess.direction == nil || (previous != nil && previous!.kind != question.guess))
        _category = State(initialValue: Correction.category(for: kind, question: question, previous: previous))
    }

    private static func type(_ kind: MessageKind) -> TxnType? {
        switch kind {
        case .OUT: .EXPENSE
        case .IN: .INCOME
        default: nil
        }
    }

    /// The category the answer opens on for `kind`: the one answered before, else the
    /// record's, else the default, whichever fits that side of the ledger.
    private static func category(for kind: MessageKind, question: SetupFlow.Question, previous: SetupFlow.Answer?) -> String? {
        guard let type = type(kind) else { return nil }
        let fits = { (id: String) in Categories.byId(id).income == (type == .INCOME) }
        if let c = previous?.categoryId, fits(c) { return c }
        if let c = question.txn?.categoryId, fits(c) { return c }
        return Categories.defaultFor(type)
    }

    var body: some View {
        let type = Self.type(kind)
        VStack(alignment: .leading, spacing: 12) {
            if let type {
                Text("setup_which_category").riyalFont(.headline, weight: 500)
                CategoryChips(type: type, selected: category ?? Categories.defaultFor(type),
                              use: use ?? model.categoryUse) { category = $0 }
            }
            if choosingKind {
                Text("setup_what_was_it").riyalFont(.headline, weight: 500)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(MessageKind.allCases, id: \.self) { option in
                        Chip(selected: kind == option) {
                            kind = option
                            category = Correction.category(for: option, question: question, previous: previous)
                        } label: {
                            Label { Text(LocalizedStringKey(option.labelKey)) } icon: { Image(systemName: option.symbol) }
                        }
                    }
                }
            } else {
                Button { choosingKind = true } label: {
                    Text(verbatim: Words.string("setup_kind_wrong", Words.string(question.guess.labelKey)))
                }
                .buttonStyle(.borderless)
            }
            HStack {
                Spacer()
                Button(role: .cancel, action: onCancel) { Text("action_cancel") }
                    .buttonStyle(.bordered)
                Button { onSave(kind, type == nil ? nil : category) } label: { Text("setup_save_answer") }
                    .buttonStyle(.borderedProminent)
            }
            .buttonBorderShape(.capsule)
        }
        .padding(16)
        .background(colors.surfaceContainerHighest, in: .rect(cornerRadius: 12))
        .onAppear { if use == nil { use = model.categoryUse } }
    }
}

/// A choice chip: Material's filter chip as a capsule button, filled when chosen.
struct Chip<Content: View>: View {
    let selected: Bool
    /// The chosen chip's fill and ink, where its colour says something (a kind of record).
    var fill: Color? = nil
    var ink: Color? = nil
    let action: () -> Void
    @ViewBuilder let label: () -> Content

    @Environment(\.riyal) private var colors

    var body: some View {
        Button(action: action) {
            label()
                .riyalFont(.subheadline, weight: selected ? 500 : 400)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(selected ? ink ?? colors.onSecondaryContainer : colors.onSurfaceVariant)
                .background(selected ? fill ?? colors.secondaryContainer : Color.clear, in: .capsule)
                .overlay(Capsule().strokeBorder(selected ? Color.clear : colors.outlineVariant))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The one category picker: the categories for the side of the ledger as tiles of one
/// width, two to a row (one at the largest text sizes), in the order the user files into
/// most. The six used most show first, with the chosen one among them, and the rest are
/// a tap away (M17: three rows scrolling sideways, each chip its own width, read as
/// scattered and were cut off at the edges).
struct CategoryChips: View {
    let type: TxnType
    let selected: String
    let use: [String: Int]
    let onSelect: (String) -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingAll = false

    /// Shown before "Show all": three rows.
    private static let FEW = 6

    var body: some View {
        let cats = Stats.rankCategories(Categories.forType(type), use)
        // Folding away only two would save nothing.
        let folds = cats.count > Self.FEW + 2
        let shown = showingAll || !folds ? cats : Self.few(cats, selected)
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        let rows = stride(from: 0, to: shown.count, by: columns).map { Array(shown[$0..<min($0 + columns, shown.count)]) }
        VStack(alignment: .leading, spacing: 10) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(rows, id: \.first!.id) { row in
                    GridRow {
                        ForEach(row, id: \.id) { c in tile(c) }
                        if row.count < columns {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
            if folds {
                Button {
                    withAnimation(.snappy) { showingAll.toggle() }
                } label: {
                    Text(showingAll ? "cats_show_fewer_ios" : "cats_show_all_ios", tableName: "IOS")
                        .riyalFont(.subheadline, weight: 500)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
                .accessibilityIdentifier("show-all-categories")
            }
        }
    }

    /// The first few in rank, the chosen one taking the last place if it isn't among them.
    private static func few(_ cats: [RiyalEngine.Category], _ selected: String) -> [RiyalEngine.Category] {
        var out = Array(cats.prefix(FEW))
        if !out.contains(where: { $0.id == selected }), let chosen = cats.first(where: { $0.id == selected }) {
            out[out.count - 1] = chosen
        }
        return out
    }

    /// One category: its icon and name (two lines before it is cut), the chosen one tinted
    /// and ticked.
    private func tile(_ c: RiyalEngine.Category) -> some View {
        let chosen = c.id == selected
        return Button { onSelect(c.id) } label: {
            HStack(spacing: 8) {
                CategoryIcon(categoryId: c.id, size: 20)
                Text(verbatim: c.name)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if chosen {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(colors.primary)
                }
            }
            .riyalFont(.subheadline, weight: chosen ? 600 : 400)
            .foregroundStyle(colors.onSurface)
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(chosen ? colors.primaryContainer : colors.secondaryContainer,
                        in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                if chosen {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(colors.primary, lineWidth: 1.5)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("category-" + c.id)
    }
}

// MARK: - Done

/// Done: a tick draws itself, what was learned is said once, and the app opens by itself
/// two seconds on. A button here only asked for a tap that meant nothing.
private struct SetupDoneStep: View {
    let setup: SetupModel

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ring: CGFloat = 0
    @State private var tick: CGFloat = 0

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            ZStack {
                Circle()
                    .fill(colors.primary)
                    .scaleEffect(ring)
                TickShape()
                    .trim(from: 0, to: tick)
                    .stroke(colors.onPrimary, style: StrokeStyle(lineWidth: 96 * 0.075, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 96, height: 96)
            // A tick is the same way round in Arabic.
            .drawnAsIs()
            .accessibilityHidden(true)
            Text("setup_done_title")
                .riyalFont(.title2, weight: 500)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: [
                Words.counted("count_accounts", model.accounts.count(where: { !$0.archived })),
                Words.counted("count_records", model.countedTxns.count),
                Words.counted("setup_kinds_taught", setup.taught),
            ].joined(separator: " · "))
                .riyalFont(.subheadline)
                .foregroundStyle(colors.onSurfaceVariant)
                .multilineTextAlignment(.center)
            Text("setup_done_body")
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .task {
            if reduceMotion {
                ring = 1
                tick = 1
            } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { ring = 1 }
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.42)) { tick = 1 }
            }
            // The demo opened on this step stays on it, to be shot.
            guard AppModel.demoSetupStep != .done else { return }
            try? await Task.sleep(for: .seconds(2))
            model.closeSetup()
        }
    }
}

/// The tick, in a unit square as Android draws it.
private struct TickShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.29, y: rect.minY + rect.height * 0.52))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.67))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.72, y: rect.minY + rect.height * 0.37))
        return p
    }
}
