import SwiftUI

extension View {
    /// A floating control's button: Liquid Glass on iOS 26, a bordered button before it
    /// (owner, 2026-12-17: iOS 17 stays the minimum, custom glass only where there is
    /// glass). `prominent` is the tinted kind, for the one main action in view.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
}

extension View {
    /// On iOS 26 the tab bar shrinks while a list scrolls down and comes back on the way
    /// up, leaving the content the screen; before 26 the bar stays as it was.
    @ViewBuilder
    func tabBarShrinksOnScroll() -> some View {
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

extension CGFloat {
    /// The corners of a List's own cards, for a card drawn outside a List: iOS 26 rounded
    /// them more.
    static var cardCorner: CGFloat {
        if #available(iOS 26, *) { 26 } else { 10 }
    }
}

extension View {
    /// A card outside a List, looking like a List's: its colour on the page's grey (the
    /// next grey down, which these had, is the page's own in light mode, 2026-12-23).
    func card(_ colors: RiyalColors) -> some View {
        background(colors.surfaceContainer, in: .rect(cornerRadius: .cardCorner, style: .continuous))
    }
}
