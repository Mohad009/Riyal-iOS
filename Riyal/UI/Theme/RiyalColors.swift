import RiyalEngine
import SwiftUI

extension Color {
    /// An Android colour, `0xAARRGGBB`, in sRGB as Android draws it.
    init(argb: Int32) {
        let v = UInt32(bitPattern: argb)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: Double(v >> 24) / 255)
    }
}

/// The app's colours for one appearance: Android's schemes from `Theme.kt` (`Palette` in the
/// engine), read as `colors.primary`, `colors.surfaceContainerHighest` and so on.
///
/// Android takes its whole scheme from the wallpaper on Android 12 and later; iOS offers no
/// such colours, so the iPhone always shows the fallback schemes, the coin's warm gold.
/// Colours that are adjusted to stay readable (`legible`, `inkFor`) go through the engine's
/// `Contrast`, the same arithmetic as Android's, so both apps pick the same shade.
@dynamicMemberLookup
struct RiyalColors: Sendable {
    let palette: Palette

    static let light = RiyalColors(palette: .light)
    static let dark = RiyalColors(palette: .dark)

    static func of(_ scheme: ColorScheme) -> RiyalColors {
        scheme == .dark ? .dark : .light
    }

    /// Any role of the scheme, as a colour.
    subscript(dynamicMember role: KeyPath<Palette, Int32>) -> Color {
        Color(argb: palette[keyPath: role])
    }

    /// Money in: Android's `successColor()`, the green moved until it reads as text on this
    /// theme's cards. Declared here, so it wins over the scheme's raw `success`.
    var success: Color {
        legible(argb: palette.success, ratio: Contrast.TEXT_CONTRAST)
    }

    /// The card colour that `legible` is tuned against (M3's `surfaceContainerHighest`).
    var card: Int32 { palette.surfaceContainerHighest }

    /// `argb` moved in lightness, hue kept, just far enough to stand `ratio`:1 on this
    /// theme's cards. Category colours were picked on white; on a cream or dark card many
    /// faded or sank. Android's `legible`.
    func legible(argb: Int32, ratio: Double = Contrast.GRAPHIC_CONTRAST) -> Color {
        Color(argb: Contrast.legibleOn(argb, card, ratio))
    }

    /// Black or white, for a tick or an icon drawn on `fill`. Android's `inkFor`.
    func inkFor(argb fill: Int32) -> Color {
        Color(argb: Contrast.inkOn(fill))
    }
}

private struct RiyalColorsKey: EnvironmentKey {
    static let defaultValue = RiyalColors.light
}

extension EnvironmentValues {
    /// The colours for the current appearance, set by `riyalTheme()` at the root.
    var riyal: RiyalColors {
        get { self[RiyalColorsKey.self] }
        set { self[RiyalColorsKey.self] = newValue }
    }
}

/// At the root of every window: the scheme for the appearance (it follows light and dark
/// as the system switches), the app's tint, and its type.
private struct RiyalTheme: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let colors = RiyalColors.of(scheme)
        content
            .environment(\.riyal, colors)
            .tint(colors.primary)
            .riyalFont(.body)
    }
}

extension View {
    /// Android's `RiyalTheme { }`: put once around a window's content.
    func riyalTheme() -> some View {
        modifier(RiyalTheme())
    }
}
