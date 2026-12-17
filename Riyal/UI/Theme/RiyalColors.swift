import RiyalEngine
import SwiftUI
import UIKit

extension Color {
    /// A colour stored as `0xAARRGGBB` (category colours, the engine's `Contrast`), in sRGB.
    init(argb: Int32) {
        let v = UInt32(bitPattern: argb)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: Double(v >> 24) / 255)
    }
}

extension UIColor {
    /// `0xRRGGBB` in sRGB.
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }

    /// A colour for light and dark, each with its own Increase Contrast shade.
    static func riyal(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) -> UIColor {
        UIColor { traits in
            let high = traits.accessibilityContrast == .high
            switch traits.userInterfaceStyle {
            case .dark: return UIColor(rgb: high ? darkHigh : dark)
            default: return UIColor(rgb: high ? lightHigh : light)
            }
        }
    }

    /// The app's one accent: the gold of the coin, dark enough on white (4.7:1) to be a
    /// button's text, bright on black. Owner, 2026-12-17: gold, on iOS's own backgrounds.
    static let riyalGold = UIColor.riyal(light: 0x9A6B00, dark: 0xF5C04A, lightHigh: 0x7A5500, darkHigh: 0xFFD47A)

    /// Money in, as text: the system green, at its Increase Contrast shade in light mode,
    /// where the plain one is too pale on white to read (2.2:1).
    static let riyalIncome = UIColor { traits in
        let style = traits.userInterfaceStyle == .dark ? traits : traits.modifyingTraits { $0.accessibilityContrast = .high }
        return UIColor.systemGreen.resolvedColor(with: style)
    }
}

/// The app's colours, iOS's own wherever iOS has one (owner, 2026-12-17: the iPhone way,
/// not Android's Material palette). System colours follow light, dark and Increase Contrast
/// by themselves; the one colour of the app's own is the gold accent.
///
/// The names are the roles the screens were written against (Android's `primary`,
/// `onSurfaceVariant`, `errorContainer`…), each now answered by its iOS equivalent:
/// text is `label`/`secondaryLabel`, surfaces the grouped backgrounds, chips and circles
/// the system fills, money out and in the system red and green, and the "containers"
/// a light wash of their colour rather than Material's brown tones.
struct RiyalColors: Sendable {
    let dark: Bool

    static let light = RiyalColors(dark: false)
    static let dark = RiyalColors(dark: true)

    static func of(_ scheme: ColorScheme) -> RiyalColors {
        scheme == .dark ? .dark : .light
    }

    // MARK: - Accent

    var primary: Color { Color(uiColor: .riyalGold) }
    /// Text or a glyph on the accent: white on the dark gold, black on the bright one.
    var onPrimary: Color { dark ? .black : .white }
    var primaryContainer: Color { primary.opacity(0.16) }
    var onPrimaryContainer: Color { Color(uiColor: .label) }

    // MARK: - Text and surfaces

    var onSurface: Color { Color(uiColor: .label) }
    var onSurfaceVariant: Color { Color(uiColor: .secondaryLabel) }
    /// Behind a whole screen that is not a list.
    var background: Color { Color(uiColor: .systemGroupedBackground) }
    /// A card or a field standing on a list's row.
    var surfaceContainerLowest: Color { Color(uiColor: .systemBackground) }
    var surfaceContainerHigh: Color { Color(uiColor: .tertiarySystemGroupedBackground) }
    var surfaceContainerHighest: Color { Color(uiColor: .tertiarySystemGroupedBackground) }
    var outlineVariant: Color { Color(uiColor: .separator) }

    /// A neutral chip or circle.
    var secondaryContainer: Color { Color(uiColor: .tertiarySystemFill) }
    var onSecondaryContainer: Color { Color(uiColor: .label) }

    /// "Look at this, soon": a balance to fill in, a budget running ahead, a renewal near.
    var tertiary: Color { Color(uiColor: .systemOrange) }
    var tertiaryContainer: Color { tertiary.opacity(0.15) }
    var onTertiaryContainer: Color { Color(uiColor: .label) }

    // MARK: - Money

    /// Money out, and errors.
    var error: Color { Color(uiColor: .systemRed) }
    var onError: Color { .white }
    var errorContainer: Color { error.opacity(0.14) }
    var onErrorContainer: Color { error }

    /// Money in.
    var success: Color { Color(uiColor: .riyalIncome) }
    var successContainer: Color { Color(uiColor: .systemGreen).opacity(0.15) }
    var onSuccessContainer: Color { success }

    // MARK: - Readable colours of the user's own

    /// The colour a row's card has (`secondarySystemGroupedBackground`), as ARGB, which
    /// `legible` tunes category colours against.
    var card: Int32 { dark ? Int32(bitPattern: 0xFF1C_1C1E) : Int32(bitPattern: 0xFFFF_FFFF) }

    /// `argb` moved in lightness, hue kept, just far enough to stand `ratio`:1 on the
    /// cards. Category colours were picked on white; on a dark card many sank.
    func legible(argb: Int32, ratio: Double = Contrast.GRAPHIC_CONTRAST) -> Color {
        Color(argb: Contrast.legibleOn(argb, card, ratio))
    }

    /// Black or white, for a tick or an icon drawn on `fill`.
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

/// At the root of every window: the colours for the appearance (they follow light and dark
/// as the system switches), the gold tint, and the system font at body size.
private struct RiyalTheme: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .environment(\.riyal, RiyalColors.of(scheme))
            .tint(Color(uiColor: .riyalGold))
    }
}

extension View {
    /// Put once around a window's content.
    func riyalTheme() -> some View {
        modifier(RiyalTheme())
    }
}
