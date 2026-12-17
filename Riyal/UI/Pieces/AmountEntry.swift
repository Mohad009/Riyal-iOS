import RiyalEngine
import SwiftUI

extension View {
    /// An amount's text field: the decimal pad, laid out left to right, and the Arabic
    /// pad's digits and decimal point turned into the app's Latin ones as they are typed.
    ///
    /// M17: in Arabic a typed amount never showed. The field held it (Save turned on) but
    /// a right-to-left field drew a line of Arabic-Indic digits out of sight, the caret
    /// alone at its edge (the simulator's UI test, `AmountEntryUITests`). Every amount in
    /// the app is a left-to-right figure; its field now is too, so the figure sits beside
    /// the sign as it does everywhere else.
    func amountEntry(_ text: Binding<String>) -> some View {
        keyboardType(.decimalPad)
            .environment(\.layoutDirection, .leftToRight)
            .onChange(of: text.wrappedValue) { _, typed in
                let latin = AmountEntry.latin(typed)
                if latin != typed { text.wrappedValue = latin }
            }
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
