import RiyalEngine
import SwiftUI

/// "Read it differently" (Android's `ReadingDialog`): the message, and chips for which of its
/// amounts moved, the balance after it, and who was paid. Saved, every message written like
/// it is read the same way. Android shows it as a dialog; on iOS a form of chips is a sheet.
struct ReadingSheet: View {
    let choices: ReadingChoices
    let start: ReadingPick
    let onSave: (TemplateFields) -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var pick: ReadingPick?

    var body: some View {
        let current = pick ?? start
        let fields = choices.fields(start, current)
        NavigationStack {
            Form {
                Section {
                    Text("reading_body").riyalFont(.subheadline)
                    Text(verbatim: choices.body)
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(colors.surfaceContainerLowest, in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(colors.outlineVariant))
                }
                ReadingPicker(choices: choices, pick: Binding(get: { pick ?? start }, set: { pick = $0 }))
            }
            .navigationTitle(Text("reading_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if let fields {
                            dismiss()
                            onSave(fields)
                        }
                    } label: {
                        Text("action_save")
                    }
                    .disabled(fields == nil)
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// The chips themselves, as sections of a form (Android's `ReadingPicker`): the parts of a
/// message the reader can get wrong for a whole kind of them. Review uses them too.
struct ReadingPicker: View {
    let choices: ReadingChoices
    @Binding var pick: ReadingPick

    var body: some View {
        if !choices.amounts.isEmpty {
            Section {
                row {
                    ForEach(Array(choices.amounts.enumerated()), id: \.offset) { i, c in
                        Chip(selected: pick.amount == i) { pick = pick.choosingAmount(i) } label: { amount(c) }
                            .fixedSize()
                    }
                }
            } header: {
                Text("reading_amount").textCase(nil)
            }
        }
        if choices.amounts.count >= 2 {
            Section {
                row {
                    Chip(selected: pick.balance == nil || pick.balance == TemplateFields.NO_BALANCE) {
                        pick.balance = TemplateFields.NO_BALANCE
                    } label: {
                        Text("reading_no_balance")
                    }
                    .fixedSize()
                    ForEach(Array(choices.amounts.enumerated()), id: \.offset) { i, c in
                        if i != pick.amount {
                            Chip(selected: pick.balance == i) { pick.balance = i } label: { amount(c) }
                                .fixedSize()
                        }
                    }
                }
            } header: {
                Text("reading_balance").textCase(nil)
            }
        }
        if !choices.shops.isEmpty {
            Section {
                row {
                    Chip(selected: pick.noShop) {
                        pick.noShop = true
                        pick.shop = nil
                    } label: {
                        Text("reading_no_shop")
                    }
                    .fixedSize()
                    ForEach(choices.shops, id: \.self) { s in
                        Chip(selected: pick.shop == s) {
                            pick.shop = s
                            pick.noShop = false
                        } label: {
                            Text(verbatim: s)
                        }
                        .fixedSize()
                    }
                }
            } header: {
                Text("reading_shop").textCase(nil)
            }
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { content() }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func amount(_ c: SmsParser.AmountChoice) -> some View {
        if let minor = c.minor {
            MoneyText(minor: minor, currency: c.currency, sign: .NONE, style: .subheadline)
        } else {
            Text(verbatim: c.raw)
        }
    }
}
