import RiyalEngine
import SwiftUI
import UIKit

/// An amount's text field: the decimal pad, the figure always left to right, and the
/// Arabic pad's digits and decimal point turned into the app's Latin ones as they are
/// typed.
///
/// M17: in Arabic a typed amount never showed while the field was being edited; it
/// appeared once another field took the focus. The field held it (Save turned on), but
/// SwiftUI's field in a right-to-left screen, whether left in that direction or turned
/// round with the layout direction, edited the figure out of sight, the caret alone
/// beside the sign (`AmountEntryUITests`' screenshots). This is UIKit's own field, set
/// left to right as Arabic apps set a number's field, so SwiftUI's direction never
/// reaches the text it edits. In Arabic it sits right of the sign, as every amount does.
struct AmountField: UIViewRepresentable {
    @Binding var text: String
    /// The grey text while it is empty: what the field is, or, under a heading that already
    /// says so, a zero (`zero`).
    let placeholder: String
    /// What the field is, for VoiceOver, where the placeholder doesn't say.
    var label: String?
    var style: UIFont.TextStyle = .body
    var weight: UIFont.Weight = .regular
    /// The figure's colour, where it says which way the money goes (Add).
    var color: UIColor = .label
    /// Takes the keyboard as it first appears (Add's amount, which the form is for).
    var focusOnAppear = false
    var identifier: String?

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.semanticContentAttribute = .forceLeftToRight
        field.textAlignment = .left
        field.keyboardType = .decimalPad
        field.adjustsFontForContentSizeCategory = true
        field.font = Self.font(style, weight)
        field.textColor = color
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        // Wide as the row allows, as tall as its font.
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.accessibilityIdentifier = identifier
        if focusOnAppear {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.placeholder = placeholder
        if let label { field.accessibilityLabel = label }
        field.font = Self.font(style, weight)
        if field.textColor != color { field.textColor = color }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: UITextField, context: Context) -> CGSize? {
        let height = field.intrinsicContentSize.height
        return CGSize(width: proposal.width ?? field.intrinsicContentSize.width, height: height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// Nothing yet, in `currency`'s decimals: "0.000".
    static func zero(_ currency: String) -> String { Money.formatAmount(0, currency) }

    /// The system font at `style`'s size, scaled with Dynamic Type, its digits all one
    /// width so a figure doesn't shift as it is typed.
    private static func font(_ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> UIFont {
        let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: .init(preferredContentSizeCategory: .large)).pointSize
        return UIFontMetrics(forTextStyle: style).scaledFont(for: .monospacedDigitSystemFont(ofSize: size, weight: weight))
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AmountField

        init(parent: AmountField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            let typed = field.text ?? ""
            let latin = AmountEntry.latin(typed)
            if latin != typed {
                // Keep the caret where it was: the swap changes no lengths.
                let caret = field.selectedTextRange
                field.text = latin
                field.selectedTextRange = caret
            }
            if parent.text != latin { parent.text = latin }
        }
    }
}

extension View {
    /// A list row's divider starts under this view, as it would under a row's first text.
    /// The list can't see into UIKit's field, so without it the divider started under the
    /// currency sign beside it.
    func separatorFromHere() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

enum AmountEntry {
    /// `typed` with Arabic-Indic and Persian digits and the Arabic decimal and thousands
    /// marks in Latin, and nothing else changed.
    static func latin(_ typed: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in typed.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669: out.append(Unicode.Scalar(scalar.value - 0x0660 + 0x30)!)
            case 0x06F0...0x06F9: out.append(Unicode.Scalar(scalar.value - 0x06F0 + 0x30)!)
            case 0x066B: out.append(".")
            case 0x066C: out.append(",")
            default: out.append(scalar)
            }
        }
        return String(out)
    }
}

extension View {
    /// Figures in Latin digits, as everywhere else in Riyal, in a control iOS draws in the
    /// language's own digits: a date picker in Arabic showed ٢٠٢٦/١٢/١ (M18's walk).
    func latinDigits() -> some View { modifier(LatinDigits()) }
}

private struct LatinDigits: ViewModifier {
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        var components = Locale.Components(locale: locale)
        components.numberingSystem = "latn"
        return content.environment(\.locale, Locale(components: components))
    }
}
