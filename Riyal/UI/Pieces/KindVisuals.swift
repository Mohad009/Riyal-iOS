import RiyalEngine
import SwiftUI

/// How each kind of record is named, marked and coloured, as Home's totals are (Android's
/// `typeLabel`, `typeIcon` and `typeTone` in `Sheets.kt`).
extension TxnType {
    var labelKey: LocalizedStringKey {
        switch self {
        case .EXPENSE: "label_expense"
        case .INCOME: "label_income"
        case .TRANSFER: "label_transfer"
        }
    }

    var symbol: String {
        switch self {
        case .EXPENSE: "arrow.up"
        case .INCOME: "arrow.down"
        case .TRANSFER: "arrow.left.arrow.right"
        }
    }
}

extension RiyalColors {
    /// Spending red, income green, a transfer neither: a fill and the ink on it.
    func tone(_ type: TxnType) -> (fill: Color, ink: Color) {
        switch type {
        case .EXPENSE: (self.errorContainer, self.onErrorContainer)
        case .INCOME: (self.successContainer, self.onSuccessContainer)
        case .TRANSFER: (self.secondaryContainer, self.onSecondaryContainer)
        }
    }
}

extension TxnSort {
    /// SF Symbols for Android's `ic_sym_*` beside each order.
    var symbol: String {
        switch self {
        case .NEWEST: "calendar"
        case .OLDEST: "clock.arrow.circlepath"
        case .BIGGEST_OUT: "arrow.up"
        case .BIGGEST_IN: "arrow.down"
        }
    }
}

extension RiyalColors {
    /// Home's colours for money out and in; "not a transaction" in the neutral one.
    func tone(_ kind: MessageKind) -> (fill: Color, ink: Color) {
        switch kind {
        case .OUT: tone(TxnType.EXPENSE)
        case .IN: tone(TxnType.INCOME)
        case .TRANSFER: tone(TxnType.TRANSFER)
        case .NONE: (self.secondaryContainer, self.onSecondaryContainer)
        }
    }
}

/// Which kind of record is being made, at the top of its form: iOS's segmented control, all
/// the kinds in one row (M21: as chips, the third sat alone on a second row). A section's
/// only row, it needs no card of its own.
struct KindPicker: View {
    var kinds: [TxnType] = [.EXPENSE, .INCOME, .TRANSFER]
    @Binding var kind: TxnType

    var body: some View {
        KindSwitch(kinds: kinds, kind: $kind)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("record-kind")
    }
}

/// The kinds as a segmented control, inside a card with other things (Analysis's wheel).
struct KindSwitch: View {
    let kinds: [TxnType]
    @Binding var kind: TxnType

    var body: some View {
        Picker(selection: $kind) {
            ForEach(kinds, id: \.self) { Text($0.labelKey).tag($0) }
        } label: {
            EmptyView()
        }
        .pickerStyle(.segmented)
    }
}
