import CoreText
import RiyalEngine
import SwiftUI
import Testing
import UIKit
@testable import Riyal

/// The theme on a real iOS runtime: the fonts load, Arabic falls back to its own face, the
/// weight reaches the variable axis, and Android's colours arrive unchanged.
@Suite struct ThemeTests {

    /// The family of the font CoreText actually draws each run of `text` in.
    func families(_ text: String, _ font: UIFont) -> [String] {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        return runs.map { run in
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let used = attrs[kCTFontAttributeName as String] as! CTFont
            return CTFontCopyFamilyName(used) as String
        }
    }

    @Test func bothFontFilesAreRegistered() {
        #expect(UIFont(name: RiyalFont.latinName, size: 12) != nil, "NotoSans.ttf missing from UIAppFonts or the bundle")
        #expect(UIFont(name: RiyalFont.arabicName, size: 12) != nil, "NotoSansArabicUI.ttf missing from UIAppFonts or the bundle")
    }

    @Test func latinIsNotoSansAndArabicFallsBackToNotoSansArabicUI() {
        let font = RiyalFont.uiFont(size: 17, weight: 400)
        #expect(families("Paid", font) == ["Noto Sans"])
        #expect(families("دفعت", font) == ["Noto Sans Arabic UI"])
    }

    @Test func theWeightIsSetOnTheVariableAxisHeavierThanAsked() {
        let font = RiyalFont.uiFont(size: 17, weight: 400) as CTFont
        let variation = CTFontCopyVariation(font) as? [NSNumber: NSNumber]
        #expect(variation?[NSNumber(value: 0x7767_6874)]?.intValue == 400 + RiyalFont.LATIN_HEAVIER)
    }

    @Test func textStylesKeepTheirSystemSizesAndGrowWithDynamicType() {
        #expect(RiyalFont.size(.body, .large) == 17)
        #expect(RiyalFont.size(.body, .accessibility3) > RiyalFont.size(.body, .xxxLarge))
        #expect(RiyalFont.size(.caption1, .large) < RiyalFont.size(.body, .large))
    }

    @Test func androidColoursArriveUnchanged() {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(argb: Int32(bitPattern: 0x807A_5900))).getRed(&r, green: &g, blue: &b, alpha: &a)
        #expect(Int((r * 255).rounded()) == 0x7A)
        #expect(Int((g * 255).rounded()) == 0x59)
        #expect(Int((b * 255).rounded()) == 0x00)
        #expect(Int((a * 255).rounded()) == 0x80)
    }

    @Test func eachAppearanceHasItsOwnScheme() {
        #expect(RiyalColors.of(.light).palette.primary == Palette.light.primary)
        #expect(RiyalColors.of(.dark).palette.primary == Palette.dark.primary)
    }
}
