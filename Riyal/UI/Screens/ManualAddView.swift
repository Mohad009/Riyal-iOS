import RiyalEngine
import SwiftUI

/// What the manual form ends with.
struct ManualEntry {
    let amountMinor: Int64
    let currency: String
    let type: TxnType
    let merchant: String?
    let categoryId: String
    let from: String?
    let to: String?
}

/// Full-control manual entry (Android's `ManualTxnDialog`): the kind, the amount and its
/// currency, the account or accounts it touched, who it was with, and its category. Android
/// shows a dialog over the tabs; iOS opens a form sheet, from Add or from Review.
struct ManualAddView: View {
    var title: LocalizedStringKey = "action_add_transaction"
    /// When it happened: now from Add, the message's time from Review.
    var atMillis: Int64?
    /// What the message already said, when this form is finishing a decision rather than
    /// starting one. Retyping a figure printed in the message is the work the app exists
    /// to avoid.
    var initialAmountMinor: Int64?
    var initialCurrency: String?
    var initialType: TxnType?
    /// Where the entry goes; nil adds it as a record of its own.
    var onSave: ((ManualEntry) -> Void)?

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss

    @State private var type = TxnType.EXPENSE
    @State private var amount = ""
    @State private var currency: String?
    @State private var merchant = ""
    @State private var categoryId = Categories.DEFAULT_EXPENSE
    @State private var from: String?
    @State private var to: String?
    /// Frozen for this sheet, so the chips don't move between two taps.
    @State private var use: [String: Int]?
    @State private var when = Prefs.nowMillis()

    var body: some View {
        let live = model.accounts.filter { !$0.archived }
        let code = currency ?? model.defaultCurrency
        let parsed = Numerals.decimal(amount)
        // A transfer needs two different ends, otherwise it isn't a movement at all.
        let transferValid = type != .TRANSFER || (from != nil && to != nil && from != to)
        let valid = parsed.map { $0 > 0 } == true && transferValid

        NavigationStack {
            Form {
                Section {
                    // As Review asks it: money out and in side by side, and a transfer, which
                    // is neither, on the row under them.
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(TxnType.allCases.sorted { order($0) < order($1) }, id: \.self) { option in
                            let tone = colors.tone(option)
                            Chip(selected: type == option, fill: tone.fill, ink: tone.ink) {
                                type = option
                            } label: {
                                Label { Text(option.labelKey) } icon: { Image(systemName: option.symbol) }
                            }
                            .accessibilityIdentifier("add-kind-\(option)")
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                }

                Section {
                    // The amount is what the form is for, so it is written large.
                    HStack(spacing: 8) {
                        AmountField(text: $amount, placeholder: Words.string("label_amount"),
                                    style: .title2, weight: .medium, focusOnAppear: true, identifier: "amount")
                            .separatorFromHere()
                        CurrencySign(code: code, style: .title2, weight: 500)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    CurrencyField(code: code) { currency = $0 }
                }

                if !live.isEmpty {
                    Section {
                        switch type {
                        case .EXPENSE:
                            accountPicker("sheet_from_account", "from-account", live, $from)
                        case .INCOME:
                            accountPicker("sheet_to_account", "to-account", live, $to)
                        case .TRANSFER:
                            accountPicker("sheet_from_account", "from-account", live, $from)
                            accountPicker("sheet_to_account", "to-account", live, $to)
                        }
                    } footer: {
                        if !transferValid {
                            Text("sheet_two_accounts").foregroundStyle(colors.error)
                        }
                    }
                }

                if type != .TRANSFER {
                    Section {
                        TextField(text: $merchant) { Text("sheet_merchant_optional") }
                            .textInputAutocapitalization(.words)
                            .accessibilityIdentifier("merchant")
                    }
                    Section {
                        CategoryChips(type: type, selected: categoryId, use: use ?? model.categoryUse) { categoryId = $0 }
                            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    } header: {
                        Text("label_category").textCase(nil)
                    }
                } else {
                    Section {
                        Text("sheet_transfer_no_category")
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                }

                Section {
                    Text(verbatim: Words.string("sheet_date", Dates.pattern("dd MMM yyyy, h:mm a")
                        .string(from: Date(timeIntervalSince1970: Double(when) / 1000))))
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard let parsed, valid else { return }
                        let name = merchant.kTrim
                        let entry = ManualEntry(
                            amountMinor: Money.toMinor(parsed, code), currency: code, type: type,
                            merchant: name.isEmpty || type == .TRANSFER ? nil : name,
                            categoryId: type == .TRANSFER ? Categories.defaultFor(.TRANSFER) : categoryId,
                            from: type == .INCOME ? nil : from,
                            to: type == .EXPENSE ? nil : to)
                        dismiss()
                        if let onSave {
                            onSave(entry)
                        } else {
                            model.addManual(amountMinor: entry.amountMinor, currency: entry.currency, type: entry.type,
                                            merchant: entry.merchant, categoryId: entry.categoryId,
                                            from: entry.from, to: entry.to, atMillis: when)
                        }
                    } label: {
                        Text("action_save")
                    }
                    .disabled(!valid)
                    .accessibilityIdentifier("save")
                }
            }
            .onChange(of: type) { _, now in categoryId = Categories.defaultFor(now) }
            .onAppear {
                guard use == nil else { return }
                use = model.categoryUse
                when = atMillis ?? Prefs.nowMillis()
                if let initialType {
                    type = initialType
                    categoryId = Categories.defaultFor(initialType)
                }
                currency = initialCurrency
                if let initialAmountMinor {
                    amount = Money.formatAmount(initialAmountMinor, initialCurrency ?? model.defaultCurrency)
                        .replacingOccurrences(of: ",", with: "")
                }
                from = live.first?.id
                to = (live.count > 1 ? live[1] : live.first)?.id
            }
        }
    }

    /// Expense and income first, then the transfer.
    private func order(_ t: TxnType) -> Int {
        switch t {
        case .EXPENSE: 0
        case .INCOME: 1
        case .TRANSFER: 2
        }
    }

    private func accountPicker(_ label: LocalizedStringKey, _ id: String, _ live: [Account], _ selection: Binding<String?>) -> some View {
        Picker(selection: selection) {
            ForEach(live, id: \.id) { a in
                Label { Text(verbatim: a.displayName) } icon: { Image(systemName: a.kind.symbol) }
                    .tag(Optional(a.id))
            }
        } label: {
            Text(label)
        }
        .accessibilityIdentifier(id)
    }
}
