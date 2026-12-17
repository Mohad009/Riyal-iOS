import SwiftUI
import UIKit

/// The app's type: the iPhone's own font, SF Pro, with SF Arabic for Arabic, at iOS's text
/// styles (owner, 2026-12-17: the system font instead of Android's Noto Sans). Sizes follow
/// Dynamic Type and every weight is there; "Bold Text" in Accessibility is honoured.
///
/// Views take it through `riyalFont(_:weight:)`, which hands SwiftUI a system text style.
/// `uiFont` gives the same font as a `UIFont`, for the money line, which draws a currency
/// sign at the font's own size and weight.
enum RiyalFont {

    /// The system font at `size` and `weight` (100–900).
    static func uiFont(size: CGFloat, weight: Int) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: uiWeight(weight))
    }

    /// `style`'s size at the reader's Dynamic Type setting.
    static func size(_ style: UIFont.TextStyle, _ dynamicType: DynamicTypeSize) -> CGFloat {
        let reader = UITraitCollection(preferredContentSizeCategory: category(dynamicType))
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: reader).pointSize
    }

    /// The font a view at `style` and `weight` is set in, for drawing to match it. Bold
    /// Text adds two steps of weight, as the system does to its own text.
    static func uiFont(_ style: UIFont.TextStyle, weight: Int, dynamicType: DynamicTypeSize, boldText: Bool) -> UIFont {
        uiFont(size: size(style, dynamicType), weight: weight + (boldText ? 200 : 0))
    }

    static func uiWeight(_ weight: Int) -> UIFont.Weight {
        switch weight {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    static func weight(_ weight: Int) -> Font.Weight {
        switch weight {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    /// SwiftUI's name for a UIKit text style.
    static func textStyle(_ style: UIFont.TextStyle) -> Font.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title1: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption1: .caption
        case .caption2: .caption2
        default: .body
        }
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

extension View {
    /// The system font at `style` (`.body`, `.headline`, `.largeTitle`, …) and `weight`
    /// (100–900: 400 regular, 500 medium, 600 semibold, 700 bold). Dynamic Type and Bold
    /// Text are the system's own.
    func riyalFont(_ style: UIFont.TextStyle, weight: Int = 400) -> some View {
        font(.system(RiyalFont.textStyle(style), weight: RiyalFont.weight(weight)))
    }
}
