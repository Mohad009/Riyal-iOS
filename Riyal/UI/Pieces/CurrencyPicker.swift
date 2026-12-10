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
    }
}
