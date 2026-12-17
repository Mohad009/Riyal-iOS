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
