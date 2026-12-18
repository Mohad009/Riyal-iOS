import RiyalEngine
import SwiftUI

/// Every currency the app knows, with its flag, its name in the app's language and its
/// sign, searchable by either the name or the code (Android's `CurrencyPickerSheet`).
struct CurrencyPickerSheet: View {
    let selected: String
    let onPick: (String) -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let shown = Currencies.all.filter { matches($0) }
        NavigationStack {
            List(shown, id: \.code) { info in
                Button {
                    onPick(info.code)
                    dismiss()
                } label: {
                    HStack(spacing: 14) {
                        Text(verbatim: info.flag).font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStringKey(info.nameKey)).riyalFont(.body)
                            Text(verbatim: info.code)
                                .riyalFont(.footnote)
                                .foregroundStyle(colors.onSurfaceVariant)
                        }
                        Spacer(minLength: 8)
                        if info.code == selected {
                            Image(systemName: "checkmark").foregroundStyle(colors.primary)
                        } else {
                            // Each sign fitted in the same round slot, so the column lines up.
                            CurrencySign(code: info.code, style: .subheadline)
                                .foregroundStyle(colors.onSurfaceVariant)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .frame(width: 24)
                                .frame(width: 36, height: 36)
                                .background(colors.surfaceContainerHighest, in: .circle)
                        }
                    }
                }
                .foregroundStyle(colors.onSurface)
                .accessibilityAddTraits(info.code == selected ? .isSelected : [])
            }
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView { Label { Text("cur_none_match") } icon: { Image(systemName: "magnifyingglass") } }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("cur_search"))
            .navigationTitle(Text("cur_pick_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
            }
        }
    }

    /// Whether a search finds this currency, by its code or its name.
    private func matches(_ info: CurrencyInfo) -> Bool {
        let q = Stats.searchKey(query)
        return q.isEmpty || Stats.searchKey(info.code).contains(q) || Stats.searchKey(Words.string(info.nameKey)).contains(q)
    }
}

/// A form row that shows a currency, by its sign and name, and opens the picker when
/// tapped (Android's `CurrencyField`).
struct CurrencyField: View {
    let code: String
    let onPick: (String) -> Void

    @Environment(\.riyal) private var colors
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    // The sign, not the flag: the field is about the money's currency, and
                    // the sign is how that money is written everywhere else in the app.
                    CurrencySign(code: code, style: .body)
                    Text(verbatim: Currencies.of(code).map { Words.string($0.nameKey) } ?? code)
                }
                .foregroundStyle(colors.onSurfaceVariant)
            } label: {
                Text("label_currency").foregroundStyle(colors.onSurface)
            }
        }
        .sheet(isPresented: $open) { CurrencyPickerSheet(selected: code, onPick: onPick) }
        .accessibilityIdentifier("currency")
    }
}

/// What each currency is worth in the default one, which is how purchases abroad are
/// counted (Android's `ExchangeRatesSheet`). The pegged ones are fixed and say so; the rest
/// can be corrected one at a time.
struct ExchangeRatesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var editing: CurrencyInfo?

    var body: some View {
        let base = model.defaultCurrency
        // Read so a saved rate shows at once.
        let overrides = model.fxOverrides
        let rows = Currencies.all.filter { $0.code != base && matches($0) }
        NavigationStack {
            List {
                Section {
                    Text("cur_rates_intro")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                Section {
                    ForEach(rows, id: \.code) { info in
                        row(info, base: base, custom: overrides[info.code] != nil)
                    }
                }
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView { Label { Text("cur_none_match") } icon: { Image(systemName: "magnifyingglass") } }
                }
            }
            .searchable(text: $query, prompt: Text("cur_search"))
            .navigationTitle(Text("cur_rates_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("action_close") }
                }
            }
            .sheet(item: $editing) { info in
                RateEditor(info: info, base: base)
            }
        }
    }

    private func row(_ info: CurrencyInfo, base: String, custom: Bool) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: info.flag).font(.system(size: 26))
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(info.nameKey)).riyalFont(.body)
                let line = Words.string("cur_rate_line", info.code,
                                        base + " " + (ExchangeRates.text(of: info.code, in: base) ?? "?"))
                MoneyAwareText(text: line + (custom ? " · " + Words.string("cur_rate_custom") : ""),
                               style: .footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            if info.pegged {
                Text("cur_fixed_peg")
                    .riyalFont(.caption1, weight: 500)
                    .foregroundStyle(colors.onSurfaceVariant)
            } else {
                Button { editing = info } label: {
                    Label { Text(verbatim: Words.string("cur_rate_edit_title", info.code)) } icon: {
                        Image(systemName: "pencil")
                    }
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func matches(_ info: CurrencyInfo) -> Bool {
        let q = Stats.searchKey(query)
        return q.isEmpty || Stats.searchKey(info.code).contains(q) || Stats.searchKey(Words.string(info.nameKey)).contains(q)
    }
}

extension CurrencyInfo: @retroactive Identifiable {
    // Public: the type is the engine's, so the conformance's witness must be as visible.
    public var id: String { code }
}

/// One floating rate, typed in the default currency (Android's `RateDialog`), or put back
/// to the built-in one.
private struct RateEditor: View {
    let info: CurrencyInfo
    let base: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(info: CurrencyInfo, base: String) {
        self.info = info
        self.base = base
        _text = State(initialValue: ExchangeRates.text(of: info.code, in: base) ?? "")
    }

    var body: some View {
        let value = ExchangeRates.typed(text)
        NavigationStack {
            Form {
                Section {
                    HStack {
                        AmountField(text: $text, placeholder: Words.string("cur_rate_edit_label", info.code))
                            .separatorFromHere()
                        CurrencySign(code: base, style: .body)
                    }
                } header: {
                    Text(verbatim: Words.string("cur_rate_edit_label", info.code))
                }
                if Currencies.isOverridden(info.code) {
                    Section {
                        Button {
                            model.setRate(info.code, omrPerUnit: nil)
                            dismiss()
                        } label: { Text("cur_rate_reset") }
                    }
                }
            }
            .navigationTitle(Text(verbatim: Words.string("cur_rate_edit_title", Words.string(info.nameKey))))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if let value {
                            model.setRate(info.code, omrPerUnit: ExchangeRates.omrPerUnit(perBase: value, base: base))
                        }
                        dismiss()
                    } label: { Text("action_save") }
                        .disabled(value == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
