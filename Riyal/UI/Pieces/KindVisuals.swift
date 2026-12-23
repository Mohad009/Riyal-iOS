import RiyalEngine
import SwiftUI
import UIKit

/// How each kind of record is named, marked and coloured, as Home's totals are (Android's
/// `typeLabel`, `typeIcon` and `typeTone` in `Sheets.kt`).
extension TxnType {
    var labelKey: LocalizedStringKey { LocalizedStringKey(labelName) }

    /// The same as the string's name, for text built outside SwiftUI (`Words.string`).
    var labelName: String {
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
/// The chosen one stands in its money's colour: red for an expense, green for an income, iOS's
/// own grey for a transfer, which is neither (the owner, 2026-12-23). SwiftUI's segmented
/// picker takes no colour, so this is the control it is made of.
struct KindSwitch: UIViewRepresentable {
    let kinds: [TxnType]
    @Binding var kind: TxnType

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl()
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        // As wide as it is given, as tall as it is.
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        let titles = kinds.map { Words.string($0.labelName) }
        if (0..<control.numberOfSegments).map({ control.titleForSegment(at: $0) ?? "" }) != titles {
            control.removeAllSegments()
            for (i, title) in titles.enumerated() { control.insertSegment(withTitle: title, at: i, animated: false) }
        }
        let chosen = kinds.firstIndex(of: kind) ?? UISegmentedControl.noSegment
        if control.selectedSegmentIndex != chosen { control.selectedSegmentIndex = chosen }
        control.selectedSegmentTintColor = kind.switchFill
        control.setTitleTextAttributes([.foregroundColor: kind.switchFill == nil ? UIColor.label : .white], for: .selected)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView control: UISegmentedControl, context: Context) -> CGSize? {
        let own = control.intrinsicContentSize
        // Asked for its best width (nil) or for as much as it wants (infinite), it says its own.
        guard let width = proposal.width, width.isFinite else { return own }
        return CGSize(width: width, height: own.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject {
        var parent: KindSwitch

        init(parent: KindSwitch) { self.parent = parent }

        @objc func changed(_ control: UISegmentedControl) {
            let i = control.selectedSegmentIndex
            if parent.kinds.indices.contains(i) { parent.kind = parent.kinds[i] }
        }
    }
}

private extension TxnType {
    /// What the chosen kind stands on: the system's red and green in the shades iOS keeps
    /// for Increase Contrast on white, in the dark too, as the words on them are white (on
    /// the plain ones they are 3.6 and 2.2 to 1).
    var switchFill: UIColor? {
        let strong = UITraitCollection { $0.userInterfaceStyle = .light; $0.accessibilityContrast = .high }
        return switch self {
        case .EXPENSE: UIColor.systemRed.resolvedColor(with: strong)
        case .INCOME: UIColor.systemGreen.resolvedColor(with: strong)
        case .TRANSFER: nil
        }
    }
}
