import SwiftUI

/// A label inside a row, beside or under other things: its icon right by its words, however
/// many lines they take.
///
/// A `Label` anywhere in a List row, however deep, is given the list's own icon column, wide
/// enough for the largest icon (M21): right for the row's one label, which lines up with the
/// rows above and below, but in half a row or a chip it left a wide gap and cut "Expense" to
/// "Expen…" with room to spare.
struct InlineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

extension LabelStyle where Self == InlineLabelStyle {
    static var inline: InlineLabelStyle { InlineLabelStyle() }
}
