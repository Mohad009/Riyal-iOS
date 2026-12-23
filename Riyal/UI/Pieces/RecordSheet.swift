import RiyalEngine
import SwiftUI

extension Txn: @retroactive Identifiable {}

extension View {
    /// Opens the record sheet for whichever record `txn` holds, wherever records are listed.
    func recordSheet(_ txn: Binding<Txn?>) -> some View {
        sheet(item: txn) { RecordSheet(txn: $0) }
    }
}

/// Everything you can do to one record from a tap (Android's `TxnEditSheet`): re-file it,
/// say which account it belongs to, or say it wasn't spending at all but a move between your
/// own accounts. With smart rules on (the default), remembering starts chosen, so one
/// correction teaches the app. Every change closes the sheet.
struct RecordSheet: View {
    let txn: Txn

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    /// Frozen for this sheet: filing changes the counts at once, and the chips must not
    /// rearrange behind the tap that is doing the filing.
    @State private var use: [String: Int]?
    @State private var makeRule = false
    @State private var pickingTransfer = false
    @State private var reading = false
    /// What the reading sheet saved; taught once it has gone, then this sheet goes too.
    @State private var shown: TemplateFields?

    private enum RuleChoice: Hashable { case once, remember, ask }

    private var pattern: String? {
        guard let m = txn.merchant, !m.kIsBlank else { return nil }
        return UserRule.patternOf(m)
    }

    private var marked: Bool { pattern.map { model.askEachTime.contains($0) } ?? false }

    var body: some View {
        let live = model.accounts.filter { !$0.archived }
        NavigationStack {
            Form {
                about
                if txn.isTransfer {
                    transfer
                } else {
                    filing
                }
                if !live.isEmpty {
                    accounts(live)
                }
            }
            .navigationTitle(Text(txn.isTransfer ? "label_transfer" : "sheet_pick_category"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_close") }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $reading, onDismiss: {
            guard let fields = shown else { return }
            model.teachReading(sender: txn.sender, body: txn.body, fields: fields)
            dismiss()
        }) {
            let choices = ReadingChoices(txn.body, defaultCurrency: model.defaultCurrency)
            ReadingSheet(choices: choices,
                         start: choices.start(txn.originalAmountMinor ?? txn.amountMinor,
                                              txn.originalCurrency ?? txn.currency, txn.merchant)) { shown = $0 }
        }
        .onAppear {
            if use == nil {
                use = model.categoryUse
                makeRule = model.smartRules && pattern != nil && !marked
            }
        }
    }

    // MARK: - What the record is

    private var about: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                // At the largest text the amount goes under the name, which broke beside it.
                let heading = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                heading {
                    Text(verbatim: txn.merchant.map(Bits.unmasked) ?? txn.sender)
                        .riyalFont(.headline, weight: 500)
                        // All its lines: a row's height was shared out so that it lost one.
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    MoneyText(minor: txn.amountMinor, currency: txn.currency,
                              sign: txn.isTransfer ? .NONE : txn.isExpense ? .OUT : .IN,
                              role: .figure)
                        .layoutPriority(1)
                }
                BankMessage(txn.body, lines: 3, quiet: true)
                    .padding(.vertical, 4)
                // Bought abroad: what the bank charged, and what it counts as here.
                if txn.isConverted, let amount = txn.originalAmountMinor, let currency = txn.originalCurrency {
                    MoneyAwareText(text: Words.string("cur_counted_as", Money.format(amount, currency),
                                                      Money.format(txn.amountMinor, txn.currency)),
                                   style: .footnote)
                        .foregroundStyle(colors.primary)
                }
                if let reversal = model.reversed[txn.id] {
                    Text(verbatim: Words.string("sheet_reversed_note", Words.relativeTime(reversal.atMillis)))
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.primary)
                }
                if model.moneyBack.contains(txn.id) {
                    Text("sheet_money_back_note")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.primary)
                }
                // The reader took this message wrong (the fee for the amount, no shop, the
                // limit for the balance): put right here, it is put right for every message
                // written like it.
                if !txn.manual && txn.legIds.isEmpty
                    && !ReadingChoices(txn.body, defaultCurrency: model.defaultCurrency).amounts.isEmpty {
                    Button { reading = true } label: { Text("reading_wrong").riyalFont(.footnote, weight: 500) }
                        .buttonStyle(.borderless)
                        .padding(.top, 4)
                        .accessibilityIdentifier("reading-wrong")
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Its category, and the shop's other records

    @ViewBuilder private var filing: some View {
        Section {
            CategoryTiles(type: txn.type, selected: txn.categoryId, use: use ?? model.categoryUse) { id in
                model.setCategory(txn, id, rule: makeRule && !marked ? pattern : nil)
                dismiss()
            }
        }
        if let merchant = txn.merchant, pattern != nil {
            // What happens to this name's other records, as one choice: "always" and "ask
            // each time" as two controls could disagree.
            Section {
                Picker(selection: Binding(get: { marked ? RuleChoice.ask : makeRule ? .remember : .once },
                                          set: choose)) {
                    Text("sheet_rule_once").tag(RuleChoice.once)
                    Text("sheet_rule_remember").tag(RuleChoice.remember)
                    Text("sheet_rule_ask").tag(RuleChoice.ask)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
            } header: {
                Text(verbatim: Words.string("sheet_rule_title", Bits.unmasked(merchant))).textCase(nil)
            }
        }
    }

    private func choose(_ choice: RuleChoice) {
        guard let merchant = txn.merchant else { return }
        if choice == .ask {
            makeRule = false
            if !marked { model.setAskEachTime(merchant, true) }
        } else {
            if marked { model.setAskEachTime(merchant, false) }
            makeRule = choice == .remember
        }
    }

    // MARK: - A transfer

    private var transfer: some View {
        Section {
            Text("sheet_transfer_note")
                .riyalFont(.subheadline)
                .foregroundStyle(colors.onSurfaceVariant)
            // Only a transfer made of real records can go back to being them; one added by
            // hand has nothing underneath it to restore.
            if !txn.legIds.isEmpty {
                Button {
                    model.splitTransfer(txn)
                    dismiss()
                } label: {
                    Text(txn.legIds.count == 2 ? "sheet_split_back" : "sheet_undo_transfer")
                }
            }
        }
    }

    // MARK: - Its account

    @ViewBuilder
    private func accounts(_ live: [Account]) -> some View {
        if !txn.isTransfer {
            Section {
                chips(live, selected: txn.accountId, prefix: "account") { id in
                    model.setTxnAccount(txn, id)
                    dismiss()
                }
            } header: {
                Text("label_account").textCase(nil)
            } footer: {
                Text(txn.accountId == nil ? "sheet_account_unknown" : "sheet_account_move")
            }
        }
        // Needs somewhere for the money to have gone: an account this record isn't in.
        let others = live.filter { $0.id != txn.accountId }
        if !txn.isTransfer && !others.isEmpty {
            Section {
                if !pickingTransfer {
                    Button { pickingTransfer = true } label: { Text("sheet_was_transfer") }
                    .accessibilityIdentifier("was-transfer")
                } else {
                    Text(txn.isExpense ? "sheet_which_arrived" : "sheet_which_left")
                        .riyalFont(.subheadline, weight: 500)
                    chips(others, selected: nil, prefix: "transfer") { id in
                        if txn.isExpense {
                            model.markAsTransfer(txn, from: txn.accountId, to: id)
                        } else {
                            model.markAsTransfer(txn, from: id, to: txn.accountId)
                        }
                        dismiss()
                    }
                }
            }
        }
    }

    private func chips(_ accounts: [Account], selected: String?, prefix: String, onSelect: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(accounts, id: \.id) { a in
                    Chip(selected: a.id == selected) { onSelect(a.id) } label: { Text(verbatim: a.displayName) }
                        .fixedSize()
                        .accessibilityIdentifier(prefix + "-" + a.id)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
