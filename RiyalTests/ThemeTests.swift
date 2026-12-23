import CoreText
import RiyalEngine
import SwiftUI
import Testing
import UIKit
@testable import Riyal

/// The theme on a real iOS runtime: the system font in both scripts, iOS's text sizes, and
/// the system's colours.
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

    @Test func latinAndArabicAreTheSystemFont() {
        let font = RiyalFont.uiFont(size: 17, weight: 400)
        #expect(font.familyName == UIFont.systemFont(ofSize: 17).familyName)
        // Arabic falls back to SF Arabic (the family's name varies by release), never a
        // bundled face.
        #expect(families("دفعت", font).allSatisfy { !$0.contains("Noto") })
    }

    @Test func weightsMapToTheSystemsSteps() {
        #expect(RiyalFont.uiWeight(400) == .regular)
        #expect(RiyalFont.uiWeight(500) == .medium)
        #expect(RiyalFont.uiWeight(600) == .semibold)
        #expect(RiyalFont.uiWeight(700) == .bold)
        #expect(RiyalFont.uiWeight(900) == .black)
    }

    @Test func textStylesKeepTheirSystemSizesAndGrowWithDynamicType() {
        #expect(RiyalFont.size(.body, .large) == 17)
        #expect(RiyalFont.size(.body, .accessibility3) > RiyalFont.size(.body, .xxxLarge))
        #expect(RiyalFont.size(.caption1, .large) < RiyalFont.size(.body, .large))
    }

    @Test func storedColoursArriveUnchanged() {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(argb: Int32(bitPattern: 0x807A_5900))).getRed(&r, green: &g, blue: &b, alpha: &a)
        #expect(Int((r * 255).rounded()) == 0x7A)
        #expect(Int((g * 255).rounded()) == 0x59)
        #expect(Int((b * 255).rounded()) == 0x00)
        #expect(Int((a * 255).rounded()) == 0x80)
    }

    /// Money in and a word of notice are readable as text on white; the accent is the system's own blue.
    @Test func incomeReadsAndTheAccentIsTheSystems() {
        func argb(_ color: UIColor, _ style: UIUserInterfaceStyle) -> Int32 {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            let red = UInt32((r * 255).rounded()), green = UInt32((g * 255).rounded()), blue = UInt32((b * 255).rounded())
            let v: UInt32 = 0xFF00_0000 | (red << 16) | (green << 8) | blue
            return Int32(bitPattern: v)
        }
        #expect(UIColor.riyalAccent == UIColor.systemBlue)
        #expect(Contrast.contrast(argb(.riyalIncome, .light), Int32(bitPattern: 0xFFFF_FFFF)) >= 3)
        // Orange words too, which are small print.
        #expect(Contrast.contrast(argb(.riyalNotice, .light), Int32(bitPattern: 0xFFFF_FFFF)) >= 4)
    }

    @Test func eachAppearanceHasItsOwnCard() {
        #expect(RiyalColors.of(.light).card == Int32(bitPattern: 0xFFFF_FFFF))
        #expect(RiyalColors.of(.dark).card == Int32(bitPattern: 0xFF1C_1C1E))
    }
}
