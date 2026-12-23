import SwiftUI

/// The colour of a button in a page's bar (owner, 2026-12-23): the text's own, and the blue
/// only while it has something on (a filter set, another order), so the blue says something.
/// Its symbol has no ring of its own: iOS 26 stands each in round glass already.
private struct BarInk: ViewModifier {
    let on: Bool

    @Environment(\.riyal) private var colors

    func body(content: Content) -> some View {
        content.tint(on ? colors.primary : colors.onSurface)
    }
}

extension View {
    /// For a button in a page's bar. Before its `.sheet` or `.alert`, which would take the
    /// colour for their own buttons.
    func barInk(on: Bool = false) -> some View {
        modifier(BarInk(on: on))
    }
}
