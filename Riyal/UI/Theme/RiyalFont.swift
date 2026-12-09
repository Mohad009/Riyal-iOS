import CoreText
import SwiftUI
import UIKit

/// The app's own faces, as Android's `Type.kt` sets them: Noto Sans for Latin, Noto Sans
/// Arabic UI for Arabic, drawn to sit together in either language. Whatever neither holds
/// (emoji, Cyrillic) comes from the system font.
///
/// Both files are the variable fonts Android ships (`res/font`, SIL OFL 1.1, the licence in
/// each file's name table), listed under `UIAppFonts`. Each is cut to its own script: the
/// Arabic file has no Latin letters or digits, so the figures in an Arabic line are Noto
/// Sans's. A weight is set on the `wght` axis, and both are drawn heavier than the weight
/// asked for, Arabic a step and Latin half one, so the two read alike (Android's
/// `ARABIC_HEAVIER`, `LATIN_HEAVIER`).
///
/// Sizes are iOS's text styles, scaled with Dynamic Type; "Bold Text" in Accessibility
/// adds two steps of weight, as the system font does.
enum RiyalFont {
    static let latinName = "NotoSans-Regular"
    static let arabicName = "NotoSansArabicUI-Regular"
    static let LATIN_HEAVIER = 50
    static let ARABIC_HEAVIER = 100

    /// The `wght` axis tag.
    private static let weightAxis = 0x7767_6874

    private static let cache = NSCache<NSString, UIFont>()

    /// Latin at `weight` (100–900), falling back to Arabic, then the system font.
    static func uiFont(size: CGFloat, weight: Int) -> UIFont {
        let key = "\(size)|\(weight)" as NSString
        if let font = cache.object(forKey: key) { return font }
        let arabic = descriptor(arabicName, weight + ARABIC_HEAVIER)
        let latin = descriptor(latinName, weight + LATIN_HEAVIER)
            .addingAttributes([.cascadeList: [arabic]])
        let font = UIFont(descriptor: latin, size: size)
        cache.setObject(font, forKey: key)
        return font
    }

    private static func descriptor(_ name: String, _ weight: Int) -> UIFontDescriptor {
        UIFontDescriptor(fontAttributes: [
            .name: name,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String):
                [weightAxis: min(max(weight, 100), 900)],
        ])
    }

    /// `style`'s size at the reader's Dynamic Type setting.
    static func size(_ style: UIFont.TextStyle, _ dynamicType: DynamicTypeSize) -> CGFloat {
        let standard = UITraitCollection(preferredContentSizeCategory: .large)
        let base = UIFont.preferredFont(forTextStyle: style, compatibleWith: standard).pointSize
        let reader = UITraitCollection(preferredContentSizeCategory: category(dynamicType))
        return UIFontMetrics(forTextStyle: style).scaledValue(for: base, compatibleWith: reader)
    }

    /// The font a view at `style` and `weight` is set in, for drawing to match it.
    static func uiFont(_ style: UIFont.TextStyle, weight: Int, dynamicType: DynamicTypeSize, boldText: Bool) -> UIFont {
        uiFont(size: size(style, dynamicType), weight: weight + (boldText ? 200 : 0))
    }

    static func font(_ style: UIFont.TextStyle, weight: Int, dynamicType: DynamicTypeSize, boldText: Bool) -> Font {
        Font(uiFont(style, weight: weight, dynamicType: dynamicType, boldText: boldText) as CTFont)
    }

    private static func category(_ size: DynamicTypeSize) -> UIContentSizeCategory {
        switch size {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

/// Sets the app's font for a text style, following Dynamic Type and Bold Text.
private struct RiyalFontModifier: ViewModifier {
    let style: UIFont.TextStyle
    let weight: Int
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.legibilityWeight) private var legibility

    func body(content: Content) -> some View {
        content.font(RiyalFont.font(style, weight: weight, dynamicType: dynamicType, boldText: legibility == .bold))
    }
}

extension View {
    /// The app's type at `style` (`.body`, `.headline`, `.largeTitle`, …) and `weight`
    /// (100–900, 400 regular, 500 medium, 600 semibold, 700 bold).
    func riyalFont(_ style: UIFont.TextStyle, weight: Int = 400) -> some View {
        modifier(RiyalFontModifier(style: style, weight: weight))
    }
}
