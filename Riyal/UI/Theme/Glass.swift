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

extension CGFloat {
    /// How far a List's cards stand from the screen's edge, for what stands outside a List:
    /// 16 points on most iPhones, 20 on the widest. Asked of the window's own page, since
    /// `scenePadding` is 16 on those too, and the setup's buttons and the notices came out
    /// wider than the cards there (2026-12-23).
    @MainActor static var cardMargin: CGFloat {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        if let page = window?.rootViewController { return page.systemMinimumLayoutMargins.leading }
        // Asked before there is a window: by the width iOS changes it at.
        return UIScreen.main.bounds.width >= 414 ? 20 : 16
    }
}

extension View {
    /// A card outside a List, looking like a List's: its colour on the page's grey (the
    /// next grey down, which these had, is the page's own in light mode, 2026-12-23).
    func card(_ colors: RiyalColors) -> some View {
        background(colors.surfaceContainer, in: .rect(cornerRadius: .cardCorner, style: .continuous))
    }
}
