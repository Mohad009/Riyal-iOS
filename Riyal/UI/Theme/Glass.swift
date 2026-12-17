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
