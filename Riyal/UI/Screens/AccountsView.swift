import RiyalEngine
import SwiftUI

extension Account: @retroactive Identifiable {}

/// The bank account manager, and the first-run confirmation the app asks for once
/// (Android's `AccountsScreen`). Balances here are the app's only claim about how much
/// money exists, and they were read out of messages: a good first guess, not gospel. So
/// the page opens by saying so and asking the user to vouch for the numbers.
struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing: Account?
    /// The kind's icon column grows with the text beside it.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    var body: some View {
        let accounts = model.accounts
        List {
            if accounts.isEmpty {
                ContentUnavailableView {
                    Label { Text("acct_empty_title") } icon: { Image(systemName: "building.columns") }
                } description: {
                    Text("acct_empty_subtitle")
                }
                .listRowBackground(Color.clear)
            } else {
                if model.accountsNeedConfirming {
                    confirmBanner(accounts)
                }
                Section { total(accounts) }
                Section {
                    ForEach(accounts) { account in
                        Button { editing = account } label: { row(account) }
                            .foregroundStyle(colors.onSurface)
                            .accessibilityIdentifier("acct-" + account.id)
                    }
                }
            }
            // A row of its own with or without accounts: as the empty page's action, inside
            // a List, it was drawn as a tall column with no words (M21).
            Section { addButton }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(Text("tab_accounts", tableName: "IOS"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HelpButton(title: "tab_accounts", text: "help_accounts")
            }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        .sheet(item: $editing) { account in
            AccountEditor(account: account, isNew: !model.accounts.contains { $0.id == account.id })
        }
    }

    private var addButton: some View {
        Button { editing = model.blankAccount() } label: {
            Label { Text("acct_add") } icon: { Image(systemName: "plus") }
        }
        .accessibilityIdentifier("acct-add")
    }

    private func confirmBanner(_ accounts: [Account]) -> some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "building.columns")
                    .font(.title)
                VStack(alignment: .leading, spacing: 4) {
                    Text("acct_confirm_title").riyalFont(.headline)
                    // One sentence, and only the one this state needs.
                    Text(verbatim: Words.string(accounts.contains(where: \.needsBalance)
                                                ? "acct_confirm_missing" : "acct_confirm_ok",
                                                Words.counted("count_accounts", accounts.count)))
                        .riyalFont(.footnote)
                }
            }
            .foregroundStyle(colors.onPrimaryContainer)
            Button { model.confirmAccounts() } label: {
                Text("acct_confirm_button").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .listRowBackground(colors.primaryContainer)
    }

    /// What the open accounts hold, one figure per currency: adding across currencies
    /// would invent an exchange rate the app has no business guessing.
    private func total(_ accounts: [Account]) -> some View {
        var order: [String] = []
        var sums: [String: Int64] = [:]
        for a in accounts where !a.archived {
            if sums[a.currency] == nil { order.append(a.currency) }
            sums[a.currency, default: 0] += model.balances[a.id] ?? a.openingBalanceMinor
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text("acct_total").riyalFont(.subheadline).foregroundStyle(colors.onSurfaceVariant)
            // The screen's one large figure, as net is Home's. A balance is neither money
            // in nor out, so it is in the text colour, red only below zero.
            ForEach(order, id: \.self) { currency in
                let sum = sums[currency] ?? 0
                MoneyText(minor: sum, currency: currency, role: .hero, roll: true)
                    .foregroundStyle(sum < 0 ? colors.error : colors.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// Two lines: which account, and what is in it. Everything else is in the editor the
    /// row opens, which is where it can be changed.
    private func row(_ account: Account) -> some View {
        let balance = model.balances[account.id] ?? account.openingBalanceMinor
        let tint = account.color != 0 ? account.color : Categories.colorFor("other")
        let amount = MoneyText(minor: balance, currency: account.currency, role: .row, roll: true)
            .foregroundStyle(balance < 0 ? colors.error : colors.onSurface)
        let names = VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: account.displayName).riyalFont(.body, weight: 500)
            Text(LocalizedStringKey(account.needsBalance ? "acct_needs_balance" : account.shownKind.labelKey))
                .riyalFont(.footnote)
                .foregroundStyle(account.needsBalance ? colors.tertiaryText : colors.onSurfaceVariant)
        }
        // At the largest text sizes the balance goes under the name, as iOS's own rows do,
        // so the name is never squeezed to a letter a line.
        return HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
            Image(systemName: account.shownKind.symbol)
                .foregroundStyle(colors.legible(argb: tint))
                .frame(width: iconWidth)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    names
                    amount
                }
                Spacer(minLength: 0)
            } else {
                names
                Spacer(minLength: 0)
                amount.layoutPriority(1)
            }
        }
        .opacity(account.archived ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Everything about one account in one form (Android's `AccountEditorDialog`): what to
/// call it, which bank and what sort of account, what is in it, which digits and senders
/// route messages to it; and, for one already kept, Same account as… and Delete. The
/// setup's accounts step opens it too.
struct AccountEditor: View {
    let account: Account
    let isNew: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var bankName: String
    @State private var last4: String
    @State private var currency: String
    @State private var senders: String
    @State private var archived: Bool
    @State private var kind: AccountKind
    @State private var balance: String
    @State private var merging: Account?
    @State private var deleting = false

    init(account: Account, isNew: Bool) {
        self.account = account
        self.isNew = isNew
        _name = State(initialValue: account.name)
        _bankName = State(initialValue: account.bankName)
        _last4 = State(initialValue: account.last4 ?? "")
        _currency = State(initialValue: account.currency)
        _senders = State(initialValue: account.senderIds.sorted().joined(separator: ", "))
        _archived = State(initialValue: account.archived)
        _kind = State(initialValue: account.shownKind)
        _balance = State(initialValue: account.openingBalanceMinor == 0 && account.needsBalance ? ""
                         : Money.toMajorPlain(account.openingBalanceMinor, account.currency))
    }

    var body: some View {
        let targets = AppModel.mergeTargets(for: account, in: model.accounts)
        let canSave = !name.kIsBlank || !bankName.kIsBlank || !last4.kIsBlank
        NavigationStack {
            Form {
                Section {
                    TextField(text: $name, prompt: Text(verbatim: Account.defaultNameOf(bankName, last4.kIsBlank ? nil : last4))) {
                        Text("acct_nickname")
                    }
                    .accessibilityIdentifier("acct-name")
                } header: {
                    Text("acct_nickname")
                } footer: {
                    Text("acct_nickname_help")
                }

                Section {
                    bankField
                    Picker(selection: $kind) {
                        ForEach(AccountKind.allCases, id: \.self) { option in
                            Label { Text(LocalizedStringKey(option.labelKey)) } icon: { Image(systemName: option.symbol) }
                                .tag(option)
                        }
                    } label: {
                        Text("acct_kind")
                    }
                }

                Section {
                    HStack {
                        AmountField(text: $balance, placeholder: AmountField.zero(currency),
                                    label: Words.string(isNew ? "acct_balance_now" : "acct_opening_balance"),
                                    identifier: "acct-balance")
                            .separatorFromHere()
                        CurrencySign(code: currency, style: .body)
                    }
                    CurrencyField(code: currency) { currency = $0 }
                } header: {
                    Text(isNew ? "acct_balance_now" : "acct_opening_balance")
                } footer: {
                    if isNew {
                        Text("acct_balance_new_help")
                    } else {
                        Text(verbatim: Words.string("acct_balance_asof", Dates.pattern("dd MMM yyyy, h:mm a")
                            .string(from: Date(timeIntervalSince1970: Double(account.openingAtMillis) / 1000))))
                    }
                }

                Section {
                    TextField(text: $last4, prompt: Text(verbatim: "1234")) { Text("acct_last4") }
                        .keyboardType(.numberPad)
                        .onChange(of: last4) { _, typed in
                            let digits = String(Numerals.latin(typed).filter { $0.isASCII && $0.isNumber }.prefix(6))
                            if digits != typed { last4 = digits }
                        }
                        .accessibilityIdentifier("acct-last4")
                    // A bank can quote other digits where the account usually goes; when
                    // one of those became an account, this is how it is put back.
                    if !isNew && !targets.isEmpty {
                        Menu {
                            ForEach(targets) { target in
                                Button { merging = target } label: {
                                    Label { Text(verbatim: target.displayName) } icon: { Image(systemName: target.shownKind.symbol) }
                                }
                            }
                        } label: {
                            Label { Text("acct_same_as") } icon: { Image(systemName: "arrow.triangle.merge") }
                        }
                        .accessibilityIdentifier("acct-same-as")
                    }
                } header: {
                    Text("acct_last4")
                }

                Section {
                    TextField(text: $senders, prompt: Text("acct_senders_placeholder"), axis: .vertical) {
                        Text("acct_senders")
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                } header: {
                    Text("acct_senders")
                } footer: {
                    Text("acct_senders_help")
                }

                Section {
                    Toggle(isOn: $archived) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("acct_archived")
                            Text("acct_archived_detail").riyalFont(.footnote).foregroundStyle(colors.onSurfaceVariant)
                        }
                    }
                    .accessibilityIdentifier("acct-archived")
                }

                if !isNew {
                    Section {
                        Button(role: .destructive) { deleting = true } label: {
                            Label { Text("action_delete") } icon: { Image(systemName: "trash") }
                        }
                    }
                }
            }
            .riyalFont(.body)
            .navigationTitle(Text(isNew ? "acct_add_title" : "acct_edit_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.saveAccount(edited())
                        dismiss()
                    } label: {
                        Text("action_save")
                    }
                    .disabled(!canSave)
                }
            }
            .alert(Text(verbatim: Words.string("acct_merge_title", merging?.displayName ?? "")),
                   isPresented: Binding(get: { merging != nil }, set: { if !$0 { merging = nil } }),
                   presenting: merging) { target in
                Button { model.mergeAccount(account, into: target); dismiss() } label: { Text("acct_merge") }
                Button(role: .cancel) {} label: { Text("action_cancel") }
            } message: { target in
                Text(verbatim: Words.string("acct_merge_body", account.displayName, target.displayName))
            }
            .alert(Text(verbatim: Words.string("delete_title", account.displayName)), isPresented: $deleting) {
                Button(role: .destructive) { model.deleteAccount(account.id); dismiss() } label: { Text("action_delete") }
                Button(role: .cancel) {} label: { Text("action_cancel") }
            } message: {
                Text("acct_delete_body")
            }
        }
    }

    /// The bank, typed or picked from the ones the app knows by name.
    private var bankField: some View {
        let typed = bankName.kTrim
        let suggestions = Banks.KNOWN.filter { typed.isEmpty || $0.localizedCaseInsensitiveContains(typed) }
        return HStack {
            Image(systemName: "building.columns").foregroundStyle(colors.onSurfaceVariant)
            TextField(text: $bankName) { Text("label_bank") }
                .autocorrectionDisabled()
                .accessibilityIdentifier("acct-bank")
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { bank in
                        Button { bankName = bank } label: {
                            if bank == bankName {
                                Label { Text(verbatim: Account.bankLabel(bank)) } icon: { Image(systemName: "checkmark") }
                            } else {
                                Text(verbatim: Account.bankLabel(bank))
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .accessibilityLabel(Text("label_bank"))
            }
        }
    }

    private func edited() -> Account {
        let minor = Numerals.decimal(balance).map { Money.toMinor($0, currency) } ?? 0
        var out = account
        out.name = name.kTrim
        out.bankName = bankName.kTrim
        out.last4 = last4.kIsBlank ? nil : last4.kTrim
        out.currency = currency
        out.openingBalanceMinor = minor
        // A figure typed in is true as of now, so the opening moment moves with it and
        // older records stop counting twice.
        if minor != account.openingBalanceMinor { out.openingAtMillis = Prefs.nowMillis() }
        out.senderIds = Set(senders.split(separator: ",").map { String($0).kTrim }.filter { !$0.isEmpty })
        out.archived = archived
        out.needsBalance = false
        out.kind = kind
        return out
    }
}
