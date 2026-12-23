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
    /// When it happened: from Add, now unless another date is picked; from Review, the
    /// message's own time, which is not the user's to change.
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
    /// Frozen for this sheet, so the tiles don't move between two taps.
    @State private var use: [String: Int]?
    @State private var when = Date()

    var body: some View {
        let live = model.accounts.filter { !$0.archived }
        let code = currency ?? model.defaultCurrency
        let parsed = Numerals.decimal(amount)
        // A transfer needs two different ends, otherwise it isn't a movement at all.
        let transferValid = type != .TRANSFER || (from != nil && to != nil && from != to)
        let valid = parsed.map { $0 > 0 } == true && transferValid

        NavigationStack {
            Form {
                Section { KindPicker(kind: $type) }

                Section {
                    // The amount is what the form is for, so it is written large, and in the
                    // colour the record will have.
                    HStack(spacing: 8) {
                        AmountField(text: $amount, placeholder: Words.string("label_amount"),
                                    style: .title2, weight: .medium, color: ink,
                                    focusOnAppear: true, identifier: "amount")
                            .separatorFromHere()
                        CurrencySign(code: code, style: .title2, weight: 500)
                            .foregroundStyle(amount.isEmpty ? colors.onSurfaceVariant : Color(uiColor: ink))
                    }
                    CurrencyField(code: code) { currency = $0 }
                }

                Section {
                    if !live.isEmpty {
                        switch type {
                        case .EXPENSE:
                            accountPicker("sheet_from_account", "from-account", live, $from)
                        case .INCOME:
                            accountPicker("sheet_to_account", "to-account", live, $to)
                        case .TRANSFER:
                            accountPicker("sheet_from_account", "from-account", live, $from)
                            accountPicker("sheet_to_account", "to-account", live, $to)
                        }
                    }
                    date
                } footer: {
                    if !transferValid {
                        Text("sheet_two_accounts").foregroundStyle(colors.error)
                    }
                }

                if type != .TRANSFER {
                    Section {
                        TextField(text: $merchant) { Text("sheet_merchant_optional") }
                            .textInputAutocapitalization(.words)
                            .accessibilityIdentifier("merchant")
                    }
                    Section {
                        CategoryTiles(type: type, selected: categoryId, use: use ?? model.categoryUse) { categoryId = $0 }
                    } header: {
                        // The chosen one named, wherever the tiles have been swiped to.
                        HStack {
                            Text("label_category")
                            Spacer()
                            Text(verbatim: Categories.byId(categoryId).name)
                        }
                        .textCase(nil)
                    }
                } else {
                    Section {
                        Text("sheet_transfer_no_category")
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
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
                                            from: entry.from, to: entry.to,
                                            atMillis: Int64((when.timeIntervalSince1970 * 1000).rounded()))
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
                if let atMillis { when = Date(timeIntervalSince1970: Double(atMillis) / 1000) }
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

    /// Money out in red and money in in green, as in the records; a transfer is neither.
    private var ink: UIColor {
        switch type {
        case .EXPENSE: .systemRed
        case .INCOME: .riyalIncome
        case .TRANSFER: .label
        }
    }

    /// The day and the time it happened, up to now: a cash payment is often added the day after.
    @ViewBuilder private var date: some View {
        if atMillis == nil {
            DatePicker(selection: $when, in: ...Date(), displayedComponents: [.date, .hourAndMinute]) {
                Text("add_date", tableName: "IOS")
            }
            .latinDigits()
            .accessibilityIdentifier("add-date")
        } else {
            LabeledContent {
                Text(verbatim: Dates.pattern("d MMM yyyy, h:mm a").string(from: when))
            } label: {
                Text("add_date", tableName: "IOS")
            }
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
