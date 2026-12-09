import Foundation

/// The fallback colour schemes, as Android's `ui/theme/Theme.kt` has them (warm gold from
/// the coin), and the money colours the scheme lacks. ARGB, for `Contrast`; the app turns
/// them into SwiftUI colours. Generated from Theme.kt; keep the two the same.
public struct Palette: Sendable {
    public let primary: Int32
    public let onPrimary: Int32
    public let primaryContainer: Int32
    public let onPrimaryContainer: Int32
    public let secondary: Int32
    public let onSecondary: Int32
    public let secondaryContainer: Int32
    public let onSecondaryContainer: Int32
    public let tertiary: Int32
    public let onTertiary: Int32
    public let tertiaryContainer: Int32
    public let onTertiaryContainer: Int32
    public let background: Int32
    public let onBackground: Int32
    public let surface: Int32
    public let onSurface: Int32
    public let surfaceVariant: Int32
    public let onSurfaceVariant: Int32
    public let outline: Int32
    public let outlineVariant: Int32
    public let surfaceContainerLowest: Int32
    public let surfaceContainerLow: Int32
    public let surfaceContainer: Int32
    public let surfaceContainerHigh: Int32
    public let surfaceContainerHighest: Int32
    public let inverseSurface: Int32
    public let inverseOnSurface: Int32
    public let inversePrimary: Int32

    /// Money out, and errors. Theme.kt leaves these to Material 3's defaults (1.5.0:
    /// `ColorLightTokens`/`ColorDarkTokens`, the baseline Error tones), copied here.
    public let error: Int32
    public let onError: Int32
    public let errorContainer: Int32
    public let onErrorContainer: Int32

    /// Money in, and success. Shown through `Contrast.legibleOn(_, card, TEXT_CONTRAST)`.
    public let success: Int32
    public let successContainer: Int32
    public let onSuccessContainer: Int32

    public static let light = Palette(
        primary: Int32(bitPattern: 0xFF7A_5900),
        onPrimary: Int32(bitPattern: 0xFFFF_FFFF),
        primaryContainer: Int32(bitPattern: 0xFFFF_DF9E),
        onPrimaryContainer: Int32(bitPattern: 0xFF26_1A00),
        secondary: Int32(bitPattern: 0xFF6C_5D3F),
        onSecondary: Int32(bitPattern: 0xFFFF_FFFF),
        secondaryContainer: Int32(bitPattern: 0xFFF6_E1BB),
        onSecondaryContainer: Int32(bitPattern: 0xFF25_1A04),
        tertiary: Int32(bitPattern: 0xFF4B_6546),
        onTertiary: Int32(bitPattern: 0xFFFF_FFFF),
        tertiaryContainer: Int32(bitPattern: 0xFFCD_EBC3),
        onTertiaryContainer: Int32(bitPattern: 0xFF09_2008),
        background: Int32(bitPattern: 0xFFFF_F8F0),
        onBackground: Int32(bitPattern: 0xFF1E_1B13),
        surface: Int32(bitPattern: 0xFFFF_F8F0),
        onSurface: Int32(bitPattern: 0xFF1E_1B13),
        surfaceVariant: Int32(bitPattern: 0xFFEC_E1CF),
        onSurfaceVariant: Int32(bitPattern: 0xFF4C_4639),
        outline: Int32(bitPattern: 0xFF7E_7667),
        outlineVariant: Int32(bitPattern: 0xFFCF_C5B4),
        surfaceContainerLowest: Int32(bitPattern: 0xFFFF_FFFF),
        surfaceContainerLow: Int32(bitPattern: 0xFFFA_F2E5),
        surfaceContainer: Int32(bitPattern: 0xFFF4_ECDF),
        surfaceContainerHigh: Int32(bitPattern: 0xFFEF_E6D9),
        surfaceContainerHighest: Int32(bitPattern: 0xFFE9_E1D4),
        inverseSurface: Int32(bitPattern: 0xFF33_3027),
        inverseOnSurface: Int32(bitPattern: 0xFFF7_F0E2),
        inversePrimary: Int32(bitPattern: 0xFFF4_BE48),
        error: Int32(bitPattern: 0xFFB3_261E),
        onError: Int32(bitPattern: 0xFFFF_FFFF),
        errorContainer: Int32(bitPattern: 0xFFF9_DEDC),
        onErrorContainer: Int32(bitPattern: 0xFF41_0E0B),
        success: Int32(bitPattern: 0xFF2E_7D32),
        successContainer: Int32(bitPattern: 0xFFC8_E6C9),
        onSuccessContainer: Int32(bitPattern: 0xFF0B_2E13)
    )

    public static let dark = Palette(
        primary: Int32(bitPattern: 0xFFF4_BE48),
        onPrimary: Int32(bitPattern: 0xFF40_2D00),
        primaryContainer: Int32(bitPattern: 0xFF5C_4300),
        onPrimaryContainer: Int32(bitPattern: 0xFFFF_DF9E),
        secondary: Int32(bitPattern: 0xFFD9_C5A0),
        onSecondary: Int32(bitPattern: 0xFF3B_2F15),
        secondaryContainer: Int32(bitPattern: 0xFF53_452A),
        onSecondaryContainer: Int32(bitPattern: 0xFFF6_E1BB),
        tertiary: Int32(bitPattern: 0xFFB1_CFA9),
        onTertiary: Int32(bitPattern: 0xFF1D_361B),
        tertiaryContainer: Int32(bitPattern: 0xFF33_4D30),
        onTertiaryContainer: Int32(bitPattern: 0xFFCD_EBC3),
        background: Int32(bitPattern: 0xFF16_130B),
        onBackground: Int32(bitPattern: 0xFFE9_E1D4),
        surface: Int32(bitPattern: 0xFF16_130B),
        onSurface: Int32(bitPattern: 0xFFE9_E1D4),
        surfaceVariant: Int32(bitPattern: 0xFF4C_4639),
        onSurfaceVariant: Int32(bitPattern: 0xFFCF_C5B4),
        outline: Int32(bitPattern: 0xFF98_9080),
        outlineVariant: Int32(bitPattern: 0xFF4C_4639),
        surfaceContainerLowest: Int32(bitPattern: 0xFF10_0E07),
        surfaceContainerLow: Int32(bitPattern: 0xFF1E_1B13),
        surfaceContainer: Int32(bitPattern: 0xFF22_1F17),
        surfaceContainerHigh: Int32(bitPattern: 0xFF2D_2A21),
        surfaceContainerHighest: Int32(bitPattern: 0xFF38_342B),
        inverseSurface: Int32(bitPattern: 0xFFE9_E1D4),
        inverseOnSurface: Int32(bitPattern: 0xFF33_3027),
        inversePrimary: Int32(bitPattern: 0xFF7A_5900),
        error: Int32(bitPattern: 0xFFF2_B8B5),
        onError: Int32(bitPattern: 0xFF60_1410),
        errorContainer: Int32(bitPattern: 0xFF8C_1D18),
        onErrorContainer: Int32(bitPattern: 0xFFF9_DEDC),
        success: Int32(bitPattern: 0xFF81_C784),
        successContainer: Int32(bitPattern: 0xFF1B_4322),
        onSuccessContainer: Int32(bitPattern: 0xFFC8_E6C9)
    )
}
